begin;

create function public.charwali_startguthaben_anlegen()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  insert into public.spielstaende (id, spielstand, aktualisiert_am)
    select new.id, '{"token":100}'::jsonb, now()
    where exists (select from auth.users u where u.id=new.id)
    on conflict (id) do nothing;
  return new;
end
$$;

revoke execute on function public.charwali_startguthaben_anlegen() from public, anon, authenticated;

-- Complete signup atomically, after any existing account setup has run.
create constraint trigger charwali_startguthaben_anlegen
after insert on public.charwali_profile
deferrable initially deferred
for each row execute function public.charwali_startguthaben_anlegen();

-- Repair missing balances for registered profiles. The primary key also
-- protects balances initialized concurrently or during earlier setup.
insert into public.spielstaende (id, spielstand, aktualisiert_am)
  select p.id, '{"token":100}'::jsonb, now()
  from public.charwali_profile p
  join auth.users u on u.id=p.id
  where not exists (select from public.spielstaende g where g.id=p.id)
  on conflict (id) do nothing;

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
      -- Also include replacements assigned on earlier ticks of this hand.
      update public.charwali_sitzplaetze s
        set bereit=exists (
          select from public.charwali_ersatzwarteliste q
          where q.hand_id=hand and q.tisch_id=p_tisch and q.spieler_id=s.spieler_id
            and q.status='vermittelt'
        )
        where s.tisch_id=p_tisch;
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

commit;
