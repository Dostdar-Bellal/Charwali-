begin;

-- Die Historie eines Werbeangebots beeinflusst nur dessen eigene Wartezeit.
-- Gutschriften bleiben bis zur serverseitigen Anbieteranbindung gesperrt:
-- Diese Migration stellt ausschließlich den Status bereit.
create table public.charwali_werbebelohnungen (
  spieler_id uuid not null,
  art text not null check (art in ('gluecksrad','token')),
  gebucht_am timestamptz not null,
  primary key (spieler_id,art,gebucht_am)
);
alter table public.charwali_werbebelohnungen enable row level security;
revoke all on public.charwali_werbebelohnungen from public, anon, authenticated, service_role;

create or replace function public.charwali_gluecksrad_status()
returns jsonb language sql stable security definer
set search_path = pg_catalog, pg_temp
as $$
  select jsonb_build_object(
    'serverzeit',statement_timestamp(),
    'naechsterDreh',(
      select gebucht_am + interval '12 hours' from public.charwali_gluecksrad_gewinne
      where spieler_id=auth.uid() and quelle='kostenlos'
      order by gebucht_am desc limit 1
    ),
    'preise',(select jsonb_agg(to_jsonb(p) order by p.token) from public.charwali_gluecksrad_preise p),
    'werbedrehAktiv',false,
    'werbung',(
      select jsonb_object_agg(option.art, jsonb_build_object(
        'aktiv',false,
        'wartezeitMinuten',option.minuten,
        'garantierteToken',option.token,
        'naechsteBelohnung',(
          select gebucht_am + make_interval(mins => option.minuten)
          from public.charwali_werbebelohnungen
          where spieler_id=auth.uid() and art=option.art
          order by gebucht_am desc limit 1
        )
      ))
      from (values ('gluecksrad',30,null::integer), ('token',15,10)) option(art,minuten,token)
    )
  )
$$;

create or replace function public.charwali_gluecksrad_drehen(p_anfrage_id uuid)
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
  select gebucht_am + interval '12 hours' into naechster_dreh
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
  return jsonb_build_object('gewinn',gewinn,'serverzeit',zeit,'naechsterDreh',zeit + interval '12 hours');
end
$$;

notify pgrst, 'reload schema';
commit;
