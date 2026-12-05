begin;

create table public.charwali_ersatzwarteliste (
  hand_id uuid not null,
  tisch_id uuid not null references public.charwali_tische(id) on delete cascade,
  spieler_id uuid not null,
  meldung_nr bigint generated always as identity,
  status text not null default 'wartet' check (status in ('wartet','vermittelt','beendet')),
  primary key (hand_id,spieler_id)
);
create unique index charwali_ersatz_ein_warteplatz on public.charwali_ersatzwarteliste(spieler_id)
  where status='wartet';
alter table public.charwali_ersatzwarteliste enable row level security;
revoke all on public.charwali_ersatzwarteliste from public, anon, authenticated, service_role;

-- Called with the table row locked. Do not touch the live hand, even if a
-- slow worker discovers an expired confirmation before the fourth round ends.
create function public.charwali_ersatz_vermitteln(p_tisch uuid)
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
  frei integer := 0;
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
      where e.hand_id=hand and e.status='wartet';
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
      frei := frei+1;
    end if;
    rueckmeldungen := rueckmeldungen-absent.key;
  end loop;

  -- Assign by arrival to each vacated seat. Only a balance check is performed.
  -- All public non-training admission RPCs take the same per-account lock.
  if frei>0 or rueckmeldungen='{}' then
    for sitz in select value::integer from jsonb_array_elements_text(coalesce(status->'ersatzSitze','[]'))
    loop
      if not exists (select from public.charwali_sitzplaetze s where s.tisch_id=p_tisch and s.platz_nummer=sitz and s.spieler_id is null) then continue; end if;
      for kandidat in select e.spieler_id,e.meldung_nr from public.charwali_ersatzwarteliste e
        where e.hand_id=hand and e.status='wartet' order by e.meldung_nr
      loop
        -- A busy first candidate remains first. Retry on the next worker tick.
        if not pg_try_advisory_xact_lock(hashtextextended('charwali-sitz:'||kandidat.spieler_id::text,0)) then
          update public.charwali_spiele set spielstatus=status||jsonb_build_object('rueckmeldungen',rueckmeldungen)
            where id=spiel.id;
          return;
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
  end if;

  if rueckmeldungen='{}' then
    update public.charwali_ersatzwarteliste q set status='beendet' where q.hand_id=hand and q.status='wartet';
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
end
$$;

create function public.charwali_ersatz_melden(p_tisch_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  konto uuid := auth.uid();
  tisch public.charwali_tische%rowtype;
  hand uuid;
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
  select (s.spielstatus->>'handId')::uuid into hand from public.charwali_spiele s where s.tisch_id=p_tisch_id
    and exists (select from jsonb_each_text(coalesce(s.spielstatus->'rueckmeldungen','{}')) r
                where r.value::timestamptz>clock_timestamp());
  if hand is null then raise exception 'Die Vormerkfrist ist abgelaufen.'; end if;
  update public.charwali_ersatzwarteliste e set status='beendet' where e.spieler_id=konto and e.status='wartet' and e.hand_id<>hand;
  insert into public.charwali_ersatzwarteliste as e (hand_id,tisch_id,spieler_id) values(hand,p_tisch_id,konto)
    on conflict(hand_id,spieler_id) do update set status='wartet',meldung_nr=default where e.status='beendet';
  return jsonb_build_object('erfolg',true);
end
$$;

-- Include only counts (and the caller's own queue state) in the lobby.
drop function public.charwali_tischbelegung();
create function public.charwali_tischbelegung()
returns table (tisch_id uuid, besetzt integer, reserviert integer, ersatz_gesucht integer,
  vorgemerkt boolean, vermittelt boolean, serverzeit timestamptz)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select t.id,
    (select count(spieler_id)::integer from public.charwali_sitzplaetze s where s.tisch_id=t.id),
    public.charwali_tisch_reserviert(t.id,statement_timestamp()),
    (select count(*)::integer from jsonb_each_text(coalesce(g.spielstatus->'rueckmeldungen','{}')) r
      where r.value::timestamptz>statement_timestamp()),
    exists (select from public.charwali_ersatzwarteliste q where q.tisch_id=t.id and q.spieler_id=auth.uid() and q.status='wartet'),
    exists (select from public.charwali_ersatzwarteliste q join public.charwali_sitzplaetze s
      on s.tisch_id=q.tisch_id and s.spieler_id=q.spieler_id
      where q.tisch_id=t.id and q.spieler_id=auth.uid() and q.status='vermittelt'), statement_timestamp()
  from public.charwali_tische t left join public.charwali_spiele g on g.tisch_id=t.id
  where auth.uid() is not null
$$;

alter function public.charwali_tisch_beitreten(integer) rename to charwali_tisch_beitreten_vor_ersatz;
alter function public.charwali_tischeinladung_beitreten(uuid) rename to charwali_tischeinladung_beitreten_vor_ersatz;
revoke all on function public.charwali_tisch_beitreten_vor_ersatz(integer),
  public.charwali_tischeinladung_beitreten_vor_ersatz(uuid) from public, anon, authenticated, service_role;

create function public.charwali_sitzkonto_sperren(p_tisch uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  perform 1 from public.charwali_tische where id=p_tisch for update;
  perform pg_advisory_xact_lock(hashtextextended('charwali-sitz:'||auth.uid()::text,0));
  if exists (select from public.charwali_sitzplaetze where spieler_id=auth.uid() and tisch_id<>p_tisch) then
    raise exception 'Verlasse zuerst deinen anderen Spieltisch.';
  end if;
end
$$;

create function public.charwali_tisch_beitreten(p_tisch_nummer integer)
returns table (tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform public.charwali_sitzkonto_sperren((select t.id from public.charwali_tische t where t.tisch_nummer=p_tisch_nummer));
  return query select * from public.charwali_tisch_beitreten_vor_ersatz(p_tisch_nummer);
end
$$;

create function public.charwali_tischeinladung_beitreten(p_code uuid)
returns table (tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform public.charwali_sitzkonto_sperren((select e.tisch_id from public.charwali_tischeinladungen e where e.code=p_code));
  return query select * from public.charwali_tischeinladung_beitreten_vor_ersatz(p_code);
end
$$;

-- A separate gate keeps prior actions and their privileges intact.
alter function public.charwali_spiel_aktion(uuid,bigint,text,jsonb) rename to charwali_spiel_aktion_vor_aufdeckfrist;
revoke all on function public.charwali_spiel_aktion_vor_aufdeckfrist(uuid,bigint,text,jsonb)
  from public, anon, authenticated, service_role;

create function public.charwali_spiel_aktion(p_tisch_id uuid,p_revision bigint,p_aktion text,p_argumente jsonb)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  konto uuid := auth.uid();
  spiel public.charwali_spiele%rowtype;
  rueckmeldungen jsonb;
  frist timestamptz;
begin
  if p_aktion not in ('aufdecken','aufdeckfrist_pruefen','anwesenheit_bestaetigen','weiterspielen','verlassen') then
    return public.charwali_spiel_aktion_vor_aufdeckfrist(p_tisch_id,p_revision,p_aktion,p_argumente);
  end if;
  if konto is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  perform 1 from public.charwali_tische where id=p_tisch_id and not wartung for update;
  if not found then raise exception 'Dieser Tisch ist nicht verfügbar.'; end if;
  if not exists (select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and spieler_id=konto) then
    if p_aktion='aufdeckfrist_pruefen' then return jsonb_build_object('erfolg',true); end if;
    raise insufficient_privilege using message='Du sitzt nicht an diesem Tisch.';
  end if;

  if p_aktion='aufdecken' then return public.charwali_aufdecken(p_tisch_id,p_revision,false); end if;
  if p_aktion='aufdeckfrist_pruefen' then
    perform public.charwali_aufdecken(p_tisch_id,null,true);
    perform public.charwali_ersatz_vermitteln(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  end if;

  select * into spiel from public.charwali_spiele where tisch_id=p_tisch_id for update;
  rueckmeldungen := coalesce(spiel.spielstatus->'rueckmeldungen','{}');
  if p_aktion='anwesenheit_bestaetigen' then
    frist := (rueckmeldungen->>konto::text)::timestamptz;
    if frist is null or clock_timestamp()>=frist or p_argumente->>'handId' is distinct from spiel.spielstatus->>'handId' then
      perform public.charwali_ersatz_vermitteln(p_tisch_id);
      return jsonb_build_object('erfolg',false,'meldung','Die Rückmeldefrist ist abgelaufen oder bereits bestätigt.');
    end if;
    update public.charwali_spiele set spielstatus=spiel.spielstatus || jsonb_build_object(
      'rueckmeldungen',rueckmeldungen-konto::text,'revision',(spiel.spielstatus->>'revision')::bigint+1)
      where id=spiel.id;
    update public.charwali_sitzplaetze set zuletzt_aktiv=clock_timestamp()
      where tisch_id=p_tisch_id and spieler_id=konto;
    perform public.charwali_ersatz_vermitteln(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  end if;

  if rueckmeldungen<>'{}' or spiel.spielstatus ? 'ersatzSitze' then
    return jsonb_build_object('erfolg',false,'meldung','Die Rückmeldefrist am Tisch läuft noch.');
  end if;
  return public.charwali_spiel_aktion_vor_aufdeckfrist(p_tisch_id,p_revision,p_aktion,p_argumente);
end
$$;

revoke all on function public.charwali_ersatz_vermitteln(uuid), public.charwali_sitzkonto_sperren(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.charwali_spiel_aktion(uuid,bigint,text,jsonb), public.charwali_tischbelegung(),
  public.charwali_ersatz_melden(uuid), public.charwali_tisch_beitreten(integer),
  public.charwali_tischeinladung_beitreten(uuid) from public, anon;
grant execute on function public.charwali_spiel_aktion(uuid,bigint,text,jsonb), public.charwali_tischbelegung(),
  public.charwali_ersatz_melden(uuid), public.charwali_tisch_beitreten(integer),
  public.charwali_tischeinladung_beitreten(uuid) to authenticated;

create or replace function public.charwali_tisch_bereinigen(p_tisch_id uuid)
returns integer language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  anzahl integer;
begin
  perform 1 from public.charwali_tische where id=p_tisch_id and not wartung
    for update skip locked;
  if not found then return 0; end if;

  if exists (
    select 1 from public.charwali_spiele s where s.tisch_id=p_tisch_id
      and (not public.charwali_tisch_freigebbar(s.phase,s.spielstatus)
        or coalesce(s.spielstatus->'rueckmeldungen','{}')<>'{}' or s.spielstatus ? 'ersatzSitze')
  ) then
    return 0;
  end if;

  perform 1 from public.charwali_sitzplaetze where tisch_id=p_tisch_id
    order by platz_nummer for update;
  update public.charwali_sitzplaetze
    set spieler_id=null, spieler_name=null, status='frei', bereit=false, zuletzt_aktiv=null
    where tisch_id=p_tisch_id and spieler_id is not null
      and coalesce(zuletzt_aktiv, '-infinity'::timestamptz) < now() - interval '90 seconds'
      and not exists (select from public.charwali_spiele g where g.tisch_id=p_tisch_id
        and g.phase in ('auswertung','vierling','fertig') and (g.spielstatus->'verwarnungen') ? spieler_id::text);
  get diagnostics anzahl = row_count;
  perform public.charwali_auf_mitspieler_warten(p_tisch_id);
  return anzahl;
end
$$;

notify pgrst, 'reload schema';
commit;
