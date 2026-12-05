begin;

create or replace function public.charwali_ersatz_melden(p_tisch_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  konto uuid := auth.uid();
  tisch public.charwali_tische%rowtype;
  hand uuid;
  nummer bigint;
begin
  if konto is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  select * into tisch from public.charwali_tische where id=p_tisch_id and not wartung for update;
  if not found then raise exception 'Dieser Tisch ist nicht verfügbar.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('charwali-sitz:'||konto::text,0));
  if exists (select from public.charwali_sitzplaetze where spieler_id=konto) then
    raise exception 'Du sitzt bereits an einem Tisch.';
  end if;
  if exists (select from public.charwali_trainingssitze where konto_id=konto and aktiv) then
    raise exception 'Beende zuerst dein Trainingsspiel.';
  end if;
  if not exists (select from public.spielstaende g join public.charwali_profile p on p.id=g.id where g.id=konto
      and case when g.spielstand->>'token' ~ '^[0-9]+$' then (g.spielstand->>'token')::numeric>=tisch.einsatz else false end) then
    raise exception 'Dein Guthaben reicht für den nächsten Einsatz an diesem Tisch nicht aus.';
  end if;
  select (s.spielstatus->>'handId')::uuid into hand from public.charwali_spiele s
    where s.tisch_id=p_tisch_id;
  select e.meldung_nr into nummer from public.charwali_ersatzwarteliste e
    where e.hand_id=hand and e.tisch_id=p_tisch_id and e.spieler_id=konto and e.status='wartet';
  if found then
    return jsonb_build_object('erfolg',true,'meldung_nr',nummer);
  end if;
  if hand is null or not exists (
    select from public.charwali_spiele s
    cross join lateral jsonb_each_text(coalesce(s.spielstatus->'rueckmeldungen','{}')) r
    where s.tisch_id=p_tisch_id and r.value::timestamptz>clock_timestamp()
  ) then raise exception 'Die Vormerkfrist ist abgelaufen.'; end if;
  update public.charwali_ersatzwarteliste e set status='beendet'
    where e.spieler_id=konto and e.status='wartet' and e.hand_id<>hand;
  insert into public.charwali_ersatzwarteliste as e (hand_id,tisch_id,spieler_id)
    values(hand,p_tisch_id,konto)
    on conflict(hand_id,spieler_id) do update set status='wartet',meldung_nr=default
      where e.status='beendet' and e.tisch_id=excluded.tisch_id
    returning meldung_nr into strict nummer;
  return jsonb_build_object('erfolg',true,'meldung_nr',nummer);
end
$$;

create or replace function public.charwali_ersatz_vermitteln(p_tisch uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  spiel public.charwali_spiele%rowtype;
  status jsonb;
  rueckmeldungen jsonb;
  absent record;
  kandidat record;
  sitz integer;
  zeit timestamptz;
  hand uuid;
  geber uuid;
  tischeinsatz integer;
begin
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch for update;
  if not found then return; end if;
  hand := (spiel.spielstatus->>'handId')::uuid;
  update public.charwali_ersatzwarteliste e set status='beendet'
    where e.tisch_id=p_tisch and e.hand_id is distinct from hand and e.status='wartet';

  status := spiel.spielstatus;
  rueckmeldungen := coalesce(status->'rueckmeldungen','{}');
  if rueckmeldungen='{}' and not (status ? 'ersatzSitze') then
    update public.charwali_ersatzwarteliste e set status='beendet'
      where e.tisch_id=p_tisch and e.hand_id=hand and e.status='wartet';
    return;
  end if;
  if spiel.phase not in ('auswertung','vierling','fertig') or status->>'topf' is distinct from '0' then return; end if;
  zeit := clock_timestamp();
  select einsatz into strict tischeinsatz from public.charwali_tische where id=p_tisch;
  for absent in select key, value from jsonb_each_text(rueckmeldungen)
    where value::timestamptz<=zeit order by value,key
  loop
    update public.charwali_sitzplaetze set spieler_id=null,spieler_name=null,zuletzt_aktiv=null,
      status='frei',bereit=false where tisch_id=p_tisch and spieler_id=absent.key::uuid
      returning platz_nummer into sitz;
    if found then
      status := status || jsonb_build_object('ersatzSitze',coalesce(status->'ersatzSitze','[]')||to_jsonb(sitz));
    end if;
    rueckmeldungen := rueckmeldungen-absent.key;
  end loop;

  -- Assign by arrival to each vacated seat. Only a balance check is performed.
  -- All public non-training admission RPCs take the same per-account lock.
  for sitz in select value::integer from jsonb_array_elements_text(coalesce(status->'ersatzSitze','[]'))
  loop
    if not exists (select from public.charwali_sitzplaetze s where s.tisch_id=p_tisch and s.platz_nummer=sitz and s.spieler_id is null) then continue; end if;
    for kandidat in select e.spieler_id,e.meldung_nr from public.charwali_ersatzwarteliste e
      where e.tisch_id=p_tisch and e.hand_id=hand and e.status='wartet' order by e.meldung_nr
    loop
      -- A busy first candidate remains first. Retry on the next worker tick.
      if not pg_try_advisory_xact_lock(hashtextextended('charwali-sitz:'||kandidat.spieler_id::text,0)) then
        raise lock_not_available using message='Ersatzkonto wird gerade verarbeitet.';
      end if;
      if exists (select from public.charwali_sitzplaetze where spieler_id=kandidat.spieler_id)
        or exists (select from public.charwali_trainingssitze where konto_id=kandidat.spieler_id and aktiv)
        or not exists (
          select from public.spielstaende g join public.charwali_profile p on p.id=g.id
          where g.id=kandidat.spieler_id and case when g.spielstand->>'token' ~ '^[0-9]+$'
            then (g.spielstand->>'token')::numeric>=tischeinsatz else false end
        ) then
        update public.charwali_ersatzwarteliste set status='beendet' where hand_id=hand and spieler_id=kandidat.spieler_id;
        continue;
      end if;
      update public.charwali_sitzplaetze s set spieler_id=kandidat.spieler_id,spieler_name=p.spieler_name,
        status='besetzt',bereit=false,zuletzt_aktiv=zeit from public.charwali_profile p
        where s.tisch_id=p_tisch and s.platz_nummer=sitz and s.spieler_id is null and p.id=kandidat.spieler_id;
      if found then
        update public.charwali_ersatzwarteliste set status='vermittelt' where hand_id=hand and spieler_id=kandidat.spieler_id;
      end if;
      exit;
    end loop;
  end loop;

  if rueckmeldungen='{}' then
    update public.charwali_ersatzwarteliste q set status='beendet' where q.tisch_id=p_tisch and q.hand_id=hand and q.status='wartet';
    if status ? 'ersatzSitze' then
      geber := case when spiel.phase='vierling' then spiel.kartengeber_id
        else (status->'rundeErgebnisse'->-1->>'gewinnerId')::uuid end;
      if not exists (select from public.charwali_sitzplaetze where tisch_id=p_tisch and spieler_id=geber) then geber := null; end if;
      update public.charwali_spiele set phase='bereit',kartengeber_id=geber,aktuelle_runde=0,
        sortier_start=null,sortier_ende=null,aktualisiert_am=zeit,
        spielstatus=jsonb_build_object('topf',0,'revision',(status->>'revision')::bigint+1)
        where id=spiel.id;
      delete from public.charwali_spieler_karten where tisch_id=p_tisch;
      update public.charwali_sitzplaetze set bereit=false where tisch_id=p_tisch and bereit;
      return;
    end if;
  end if;
  if status->'rueckmeldungen' is distinct from rueckmeldungen then
    update public.charwali_spiele set spielstatus=status||jsonb_build_object('rueckmeldungen',rueckmeldungen,
      'revision',(status->>'revision')::bigint+1) where id=spiel.id;
  end if;
exception when lock_not_available then
  -- Roll back seat changes together with the queue updates. Retry in FIFO
  -- order on the next tick without publishing a temporarily vacant seat.
  return;
end
$$;

create or replace function public.charwali_sitzkonto_sperren(p_tisch uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  perform 1 from public.charwali_tische where id=p_tisch for update;
  perform pg_advisory_xact_lock(hashtextextended('charwali-sitz:'||auth.uid()::text,0));
  if exists (select from public.charwali_spiele g where g.tisch_id=p_tisch and
        (coalesce(g.spielstatus->'rueckmeldungen','{}')<>'{}' or g.spielstatus ? 'ersatzSitze'))
      and not exists (select from public.charwali_sitzplaetze s where s.tisch_id=p_tisch and s.spieler_id=auth.uid()) then
    raise exception 'An diesem Tisch läuft noch die Ersatzplatzvergabe.';
  end if;
  if exists (select from public.charwali_sitzplaetze where spieler_id=auth.uid() and tisch_id<>p_tisch) then
    raise exception 'Verlasse zuerst deinen anderen Spieltisch.';
  end if;
end
$$;

notify pgrst, 'reload schema';
commit;
