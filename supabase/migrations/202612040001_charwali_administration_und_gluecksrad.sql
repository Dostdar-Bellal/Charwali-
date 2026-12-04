begin;

create table public.charwali_administratoren (
  spieler_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.charwali_administratoren enable row level security;
revoke all on public.charwali_administratoren from public, anon, authenticated, service_role;

create function public.charwali_ist_administrator()
returns boolean language sql stable security definer
set search_path = pg_catalog, pg_temp
as $$
  select exists (select 1 from public.charwali_administratoren where spieler_id=auth.uid())
$$;

create table public.charwali_spielabschluesse (
  hand_id uuid primary key,
  tisch_id uuid not null,
  abgeschlossen_am timestamptz not null
);
alter table public.charwali_spielabschluesse enable row level security;
revoke all on public.charwali_spielabschluesse from public, anon, authenticated, service_role;

create function public.charwali_abschluss_erfassen()
returns trigger language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
begin
  if new.phase in ('auswertung','vierling','fertig')
     and new.spielstatus->>'handId' is not null then
    insert into public.charwali_spielabschluesse
      values ((new.spielstatus->>'handId')::uuid, new.tisch_id, clock_timestamp())
      on conflict (hand_id) do nothing;
  end if;
  return new;
end
$$;

create trigger charwali_abschluss_erfassen
after update of phase on public.charwali_spiele
for each row when (new.phase is distinct from old.phase)
execute function public.charwali_abschluss_erfassen();

-- Bestehende Belege können vollständige reguläre Hände und Vierlinge
-- belegen. Ältere gebührenfreie Hände sind nur aus noch vorhandenen
-- abgeschlossenen Spielständen mit Hand-ID rekonstruierbar.
insert into public.charwali_spielabschluesse
select b.hand_id,b.tisch_id,b.gebucht_am
from public.charwali_gebuehrenbuchungen b
join public.charwali_tische t on t.id=b.tisch_id
where b.runde=4 or (b.runde=1 and b.brutto=4::bigint*t.einsatz)
on conflict (hand_id) do nothing;

insert into public.charwali_spielabschluesse
select (s.spielstatus->>'handId')::uuid,s.tisch_id,coalesce(s.aktualisiert_am,now())
from public.charwali_spiele s
where s.phase in ('auswertung','vierling','fertig')
  and s.spielstatus->>'handId' is not null
on conflict (hand_id) do nothing;

create index charwali_gebuehrenbuchungen_zeit
  on public.charwali_gebuehrenbuchungen (gebucht_am desc, hand_id desc, runde desc);

create function public.charwali_administration(p_seite integer default 0)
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
      select b.hand_id,b.runde,t.tisch_nummer,b.brutto,b.gebuehr,b.netto,b.gebucht_am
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
        left join abschluesse a on a.tisch_id=t.id
        where t.tisch_nummer between 1 and 5),
      'buchungen',(select coalesce(jsonb_agg(to_jsonb(seite)
        order by gebucht_am desc,hand_id desc,runde desc),'[]') from seite)
    ) from summen s where s.gesamt=1
  );
end
$$;

create table public.charwali_gluecksrad_preise (
  token integer primary key,
  wahrscheinlichkeit integer not null check (wahrscheinlichkeit between 1 and 100)
);
insert into public.charwali_gluecksrad_preise values (5,30),(10,30),(20,20),(50,15),(100,4),(200,1);
alter table public.charwali_gluecksrad_preise enable row level security;
revoke all on public.charwali_gluecksrad_preise from public, anon, authenticated, service_role;

create table public.charwali_gluecksrad_gewinne (
  spieler_id uuid not null,
  anfrage_id uuid not null,
  quelle text not null default 'kostenlos' check (quelle='kostenlos'),
  token integer not null references public.charwali_gluecksrad_preise(token),
  gebucht_am timestamptz not null,
  primary key (spieler_id,anfrage_id)
);
alter table public.charwali_gluecksrad_gewinne enable row level security;
revoke all on public.charwali_gluecksrad_gewinne from public, anon, authenticated, service_role;
create index charwali_gluecksrad_letzter_dreh
  on public.charwali_gluecksrad_gewinne (spieler_id, gebucht_am desc) where quelle='kostenlos';

create function public.charwali_gluecksrad_status()
returns jsonb language sql stable security definer
set search_path = pg_catalog, pg_temp
as $$
  select jsonb_build_object(
    'serverzeit',statement_timestamp(),
    'naechsterDreh',(
      select gebucht_am + interval '24 hours' from public.charwali_gluecksrad_gewinne
      where spieler_id=auth.uid() and quelle='kostenlos'
      order by gebucht_am desc limit 1
    ),
    'preise',(select jsonb_agg(to_jsonb(p) order by p.token) from public.charwali_gluecksrad_preise p),
    'werbedrehAktiv',false
  )
$$;

create function public.charwali_gluecksrad_drehen(p_anfrage_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  spieler uuid := auth.uid();
  bestand jsonb;
  gewinn integer;
  zeit timestamptz;
  naechster_dreh timestamptz;
  los integer;
begin
  if spieler is null then raise exception 'Bitte zuerst anmelden.' using errcode='42501'; end if;
  if p_anfrage_id is null then raise exception 'Anfrage-ID fehlt.' using errcode='22023'; end if;

  -- Dieselbe Guthabenzeile sperren, die auch Spielbuchungen verwenden.
  select spielstand into bestand from public.spielstaende where id=spieler for update;
  if coalesce(bestand->>'token','') !~ '^[0-9]+$' then
    raise exception 'Kein gültiges Token-Guthaben gefunden.';
  end if;
  zeit := clock_timestamp();
  select gebucht_am + interval '24 hours' into naechster_dreh
    from public.charwali_gluecksrad_gewinne
    where spieler_id=spieler and quelle='kostenlos' order by gebucht_am desc limit 1;

  select token into gewinn from public.charwali_gluecksrad_gewinne
    where spieler_id=spieler and anfrage_id=p_anfrage_id;
  if found or zeit < naechster_dreh then
    return jsonb_build_object('gewinn',gewinn,'serverzeit',zeit,'naechsterDreh',naechster_dreh);
  end if;

  -- Das erste Byte der kryptografisch zufälligen UUID hat keine
  -- Versionsbits. 0 bis 199 liefern je zwei Werte für jedes Prozent.
  loop
    los := get_byte(uuid_send(gen_random_uuid()),0);
    exit when los < 200;
  end loop;
  select token into strict gewinn from (
    select token, sum(wahrscheinlichkeit) over (order by token) as grenze
    from public.charwali_gluecksrad_preise
  ) preise where grenze > los % 100 order by token limit 1;

  insert into public.charwali_gluecksrad_gewinne (spieler_id,anfrage_id,token,gebucht_am)
    values (spieler,p_anfrage_id,gewinn,zeit);
  update public.spielstaende
    set spielstand=jsonb_set(bestand,'{token}',to_jsonb((bestand->>'token')::bigint+gewinn),false),
        aktualisiert_am=zeit
    where id=spieler;
  return jsonb_build_object('gewinn',gewinn,'serverzeit',zeit,'naechsterDreh',zeit + interval '24 hours');
end
$$;

revoke execute on function public.charwali_abschluss_erfassen() from public, anon, authenticated, service_role;
revoke execute on function public.charwali_ist_administrator(), public.charwali_administration(integer),
  public.charwali_gluecksrad_status(), public.charwali_gluecksrad_drehen(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.charwali_ist_administrator(), public.charwali_administration(integer),
  public.charwali_gluecksrad_status(), public.charwali_gluecksrad_drehen(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
