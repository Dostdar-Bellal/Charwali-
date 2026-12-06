begin;

-- Die Tischnummer bleibt der technische Schlüssel der RPCs.
-- Ältere Installationen erlauben nur die fünf ursprünglichen Tischnummern.
alter table public.charwali_tische
  drop constraint if exists charwali_tische_tisch_nummer_check,
  alter column tisch_nummer set not null,
  add constraint charwali_tische_tisch_nummer_check check (tisch_nummer > 0),
  add column gruppenplatz integer,
  add column automatisch_inaktiv boolean not null default false,
  add column frei_seit timestamptz;

-- Einen bestehenden eindeutigen Index weiterverwenden.
do $$
begin
  if not exists (
    select from pg_index i
    join pg_attribute a on a.attrelid=i.indrelid and a.attnum=i.indkey[0]
    where i.indrelid='public.charwali_tische'::regclass and a.attname='tisch_nummer'
      and i.indisunique and i.indisvalid and i.indnkeyatts=1 and i.indpred is null
  ) then
    alter table public.charwali_tische add unique (tisch_nummer);
  end if;
end
$$;

with nummeriert as (
  select id, row_number() over (partition by einsatz order by tisch_nummer, id)::integer as platz
  from public.charwali_tische where einsatz in (5,10,20,50,100)
)
update public.charwali_tische t set gruppenplatz=n.platz from nummeriert n where n.id=t.id;

create unique index charwali_tische_gruppenplatz on public.charwali_tische (einsatz, gruppenplatz);
create index charwali_tische_aktive_gruppe on public.charwali_tische (einsatz, gruppenplatz desc)
  where not wartung and not automatisch_inaktiv;
create index charwali_tische_inaktive_gruppe on public.charwali_tische (einsatz, gruppenplatz)
  where not wartung and automatisch_inaktiv;
create index charwali_sitzplaetze_belegte_konten on public.charwali_sitzplaetze (spieler_id,tisch_id)
  where spieler_id is not null;
create index charwali_ersatzwarteliste_offener_tisch on public.charwali_ersatzwarteliste (tisch_id)
  where status='wartet';

create sequence public.charwali_zusaetzliche_tischnummer as integer;
select setval('public.charwali_zusaetzliche_tischnummer', greatest(5, coalesce(max(tisch_nummer),0)))
from public.charwali_tische;
revoke all on sequence public.charwali_zusaetzliche_tischnummer from public, anon, authenticated, service_role;

create function public.charwali_tisch_vollstaendig_frei(p_id uuid, p_zeit timestamptz)
returns boolean language sql stable
set search_path = pg_catalog, public, pg_temp
as $$
  select (select count(*)=4 and bool_and(spieler_id is null and not bereit and status='frei')
            from public.charwali_sitzplaetze where tisch_id=p_id)
    and not exists (select from public.charwali_spiele g where g.tisch_id=p_id and (
      g.phase not in ('bereit','warten')
      or not public.charwali_tisch_freigebbar(g.phase,g.spielstatus)
      or coalesce(g.spielstatus->'rueckmeldungen','{}')<>'{}' or g.spielstatus ? 'ersatzSitze'))
    and not exists (select from public.charwali_tischeinladungen e
      where e.tisch_id=p_id and e.endet_am>p_zeit)
    and not exists (select from public.charwali_ersatzwarteliste q where q.tisch_id=p_id and q.status='wartet')
$$;

-- Ein Aufrufer kann bereits einen Tisch gesperrt haben. Nach der
-- Gruppensperre nur ungesperrte weitere Tische übernehmen (SKIP LOCKED).
create function public.charwali_tischreserve_sichern(p_einsatz integer)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  zeit timestamptz;
  tisch uuid;
  platz integer;
begin
  if p_einsatz is null or p_einsatz not in (5,10,20,50,100) then return; end if;
  perform pg_advisory_xact_lock(1294483284,p_einsatz);
  zeit := clock_timestamp();
  if exists (select from public.charwali_tische t
    where t.einsatz=p_einsatz and not t.wartung and not t.automatisch_inaktiv
      and public.charwali_tisch_vollstaendig_frei(t.id,zeit)
    order by t.gruppenplatz desc limit 1) then
    return;
  end if;

  select t.id into tisch from public.charwali_tische t
    where t.einsatz=p_einsatz and not t.wartung and t.automatisch_inaktiv
      and public.charwali_tisch_vollstaendig_frei(t.id,zeit)
    order by t.gruppenplatz limit 1 for update skip locked;
  if found then
    update public.charwali_tische set automatisch_inaktiv=false, frei_seit=zeit where id=tisch;
    return;
  end if;

  select coalesce(max(gruppenplatz),0)+1 into platz from public.charwali_tische where einsatz=p_einsatz;
  insert into public.charwali_tische(tisch_nummer,einsatz,gruppenplatz,frei_seit)
    values (nextval('public.charwali_zusaetzliche_tischnummer'),p_einsatz,platz,zeit) returning id into tisch;
  insert into public.charwali_sitzplaetze(tisch_id,platz_nummer,status,bereit)
    select tisch,n,'frei',false from generate_series(1,4) n;
  insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,aktualisiert_am,spielstatus)
    values (tisch,'bereit',0,zeit,'{"topf":0,"revision":0}');
end
$$;

create function public.charwali_tischreserve_pflegen()
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  stufe integer;
  tisch record;
  frei boolean;
  reserve uuid;
  zeit timestamptz;
begin
  foreach stufe in array array[5,10,20,50,100] loop
    -- Bei laufendem Beitritt übernimmt der Beitritt die Reserve.
    if not pg_try_advisory_xact_lock(1294483284,stufe) then continue; end if;
    perform public.charwali_tischreserve_sichern(stufe);
    zeit := clock_timestamp();
    -- Den freien Tisch mit der kleinsten Kennung bevorzugt in der Lobby halten.
    select t.id into reserve from public.charwali_tische t
      where t.einsatz=stufe and not t.wartung and not t.automatisch_inaktiv
        and public.charwali_tisch_vollstaendig_frei(t.id,zeit)
      order by t.gruppenplatz limit 1;

    for tisch in select t.id,t.frei_seit,t.gruppenplatz from public.charwali_tische t
      where t.einsatz=stufe and not t.wartung and not t.automatisch_inaktiv and (
        (t.frei_seit is null and public.charwali_tisch_vollstaendig_frei(t.id,zeit))
        or (t.frei_seit is not null and (t.frei_seit <= zeit - interval '15 minutes'
          or not public.charwali_tisch_vollstaendig_frei(t.id,zeit))))
      order by t.gruppenplatz for update skip locked
    loop
      -- Nach der Zeilensperre mit einem frischen Snapshot prüfen.
      frei := public.charwali_tisch_vollstaendig_frei(tisch.id,zeit);
      if not frei and tisch.frei_seit is not null then
        update public.charwali_tische set frei_seit=null where id=tisch.id;
      elsif frei and tisch.frei_seit is null then
        update public.charwali_tische set frei_seit=zeit where id=tisch.id;
      elsif frei and tisch.gruppenplatz>1 and tisch.id<>reserve
          and tisch.frei_seit <= zeit - interval '15 minutes' then
        update public.charwali_tische set automatisch_inaktiv=true, frei_seit=null where id=tisch.id;
      end if;
    end loop;
  end loop;
end
$$;

-- Die bestehenden Beitritts-, Reservierungs- und Kontoprüfungen weiterverwenden.
alter function public.charwali_tisch_beitreten(integer) rename to charwali_tisch_beitreten_vor_reserve;
alter function public.charwali_tischeinladung_beitreten(uuid) rename to charwali_einladung_beitreten_vor_reserve;

create function public.charwali_tisch_beitreten(p_tisch_nummer integer)
returns table (tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  tisch public.charwali_tische%rowtype;
begin
  if auth.uid() is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  select t.* into tisch from public.charwali_tische t where t.tisch_nummer=p_tisch_nummer for update;
  if not found or tisch.automatisch_inaktiv then
    raise no_data_found using message='Dieser Tisch ist nicht mehr verfügbar. Wähle einen anderen Tisch.';
  end if;
  return query select * from public.charwali_tisch_beitreten_vor_reserve(p_tisch_nummer);
  if tisch.frei_seit is not null then
    update public.charwali_tische set frei_seit=null where id=tisch.id;
  end if;
  perform public.charwali_tischreserve_sichern(tisch.einsatz);
end
$$;

create function public.charwali_tischeinladung_beitreten(p_code uuid)
returns table (tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  tisch public.charwali_tische%rowtype;
begin
  if auth.uid() is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  select t.* into tisch from public.charwali_tische t
    join public.charwali_tischeinladungen e on e.tisch_id=t.id where e.code=p_code for update of t;
  if not found or tisch.automatisch_inaktiv then
    raise exception 'Die Einladung ist ungültig oder der Tisch ist nicht verfügbar.';
  end if;
  return query select * from public.charwali_einladung_beitreten_vor_reserve(p_code);
  if tisch.frei_seit is not null then
    update public.charwali_tische set frei_seit=null where id=tisch.id;
  end if;
  perform public.charwali_tischreserve_sichern(tisch.einsatz);
end
$$;

revoke all on function public.charwali_tisch_vollstaendig_frei(uuid,timestamptz),
  public.charwali_tischreserve_sichern(integer), public.charwali_tischreserve_pflegen(),
  public.charwali_tisch_beitreten_vor_reserve(integer), public.charwali_einladung_beitreten_vor_reserve(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.charwali_tisch_beitreten(integer),
  public.charwali_tischeinladung_beitreten(uuid) from public, anon;
grant execute on function public.charwali_tisch_beitreten(integer),
  public.charwali_tischeinladung_beitreten(uuid) to authenticated;

create function public.charwali_tischbelegung(p_tisch_id uuid)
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
  where not t.automatisch_inaktiv and auth.uid() is not null
    and (p_tisch_id is null or t.id=p_tisch_id)
$$;

create or replace function public.charwali_tischbelegung()
returns table (tisch_id uuid, besetzt integer, reserviert integer, ersatz_gesucht integer,
  vorgemerkt boolean, vermittelt boolean, serverzeit timestamptz)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select * from public.charwali_tischbelegung(null::uuid)
$$;

revoke all on function public.charwali_tischbelegung(uuid) from public, anon;
grant execute on function public.charwali_tischbelegung(uuid) to authenticated;

-- Ein Snapshot für die Lobby, ohne fremde Konto-IDs zu übertragen.
create function public.charwali_lobby_tische()
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce(jsonb_agg(to_jsonb(b) || jsonb_build_object(
    'id',t.id,'tisch_nummer',t.tisch_nummer,'einsatz',t.einsatz,'gruppenplatz',t.gruppenplatz,
    'wartung',t.wartung,'vollstaendig_frei',not t.wartung and b.besetzt=0 and b.reserviert=0
      and public.charwali_tisch_vollstaendig_frei(t.id,b.serverzeit),'eigener_sitz',exists (select from public.charwali_sitzplaetze s
      where s.tisch_id=t.id and s.spieler_id=auth.uid()))
    order by t.einsatz,t.gruppenplatz),'[]'::jsonb)
  from public.charwali_tischbelegung() b join public.charwali_tische t on t.id=b.tisch_id
  where t.gruppenplatz is not null
$$;

revoke all on function public.charwali_lobby_tische() from public, anon;
grant execute on function public.charwali_lobby_tische() to authenticated;

-- Auch die Gebührenübersicht muss zusätzliche und inaktive Tische erfassen.
create or replace function public.charwali_administration(p_seite integer default 0)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  berlin timestamp := now() at time zone 'Europe/Berlin';
begin
  if not public.charwali_ist_administrator() then
    raise exception 'Administratorberechtigung erforderlich.' using errcode='42501';
  end if;
  if p_seite is null or p_seite < 0 then
    raise exception 'Ungültige Seite.' using errcode='22023';
  end if;

  return (
    with summen as (
      select grouping(tisch_id) as gesamt, tisch_id, count(*) as buchungen,
        jsonb_build_object(
          'heute', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('day',berlin) at time zone 'Europe/Berlin'),0),
          'woche', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('week',berlin) at time zone 'Europe/Berlin'),0),
          'monat', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('month',berlin) at time zone 'Europe/Berlin'),0),
          'jahr', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('year',berlin) at time zone 'Europe/Berlin'),0),
          'gesamt', coalesce(sum(gebuehr),0)
        ) as einnahmen
      from public.charwali_gebuehrenbuchungen
      group by grouping sets ((), (tisch_id))
    ), abschluesse as (
      select tisch_id,count(*) as spiele from public.charwali_spielabschluesse group by tisch_id
    ), seite as (
      select b.hand_id,b.runde,t.tisch_nummer,b.brutto,b.gebuehr,b.netto,b.gebucht_am,b.grund
      from public.charwali_gebuehrenbuchungen b
      left join public.charwali_tische t on t.id=b.tisch_id
      order by b.gebucht_am desc,b.hand_id desc,b.runde desc
      limit 25 offset (p_seite::bigint*25)
    )
    select jsonb_build_object(
      'einnahmen',s.einnahmen,'buchungenAnzahl',s.buchungen,
      'spiele',(select coalesce(sum(spiele),0) from abschluesse),
      'tische',(select coalesce(jsonb_agg(jsonb_build_object(
        'nummer',t.tisch_nummer,'einnahmen',x.einnahmen,'spiele',coalesce(a.spiele,0)
      ) order by t.tisch_nummer),'[]') from public.charwali_tische t
        left join summen x on x.gesamt=0 and x.tisch_id=t.id
        left join abschluesse a on a.tisch_id=t.id),
      'buchungen',(select coalesce(jsonb_agg(to_jsonb(seite)
        order by gebucht_am desc,hand_id desc,runde desc),'[]') from seite)
    ) from summen s where s.gesamt=1
  );
end
$$;

select public.charwali_tischreserve_pflegen();
do $$
begin
  if exists (select from pg_extension where extname='pg_cron') then
    perform cron.schedule('charwali-tischreserve','* * * * *','select public.charwali_tischreserve_pflegen()');
  end if;
end
$$;

notify pgrst, 'reload schema';
commit;
