begin;

create table public.charwali_infovideo (
  spieler_id uuid primary key references auth.users(id) on delete cascade,
  abschnitt smallint not null default 0 check (abschnitt between 0 and 4),
  gestartet_am timestamptz not null default clock_timestamp(),
  zuletzt_bestaetigt timestamptz not null default clock_timestamp(),
  gewinn integer references public.charwali_gluecksrad_preise(token),
  gebucht_am timestamptz,
  check ((gewinn is null) = (gebucht_am is null)),
  check (gewinn is null or abschnitt = 4)
);
alter table public.charwali_infovideo enable row level security;
revoke all on public.charwali_infovideo from public, anon, authenticated, service_role;

create function public.charwali_infovideo_status()
returns jsonb language sql stable security definer
set search_path = pg_catalog, pg_temp
as $$
  select coalesce((
    select jsonb_build_object('abschnitt', abschnitt, 'gewinn', gewinn)
    from public.charwali_infovideo where spieler_id = auth.uid()
  ), '{"abschnitt":0,"gewinn":null}'::jsonb)
$$;

-- Ein gewertetes Segment entspricht vier Sekunden des 16-Sekunden-Videos.
-- Etwas Toleranz fängt Zeitabweichungen zwischen Browser und Server ab.
create function public.charwali_infovideo_fortschritt(p_abschnitt integer)
returns integer language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  spieler uuid := auth.uid();
  fortschritt public.charwali_infovideo%rowtype;
begin
  if spieler is null then raise exception 'Bitte zuerst anmelden.' using errcode = '42501'; end if;
  if p_abschnitt is null or p_abschnitt not between 0 and 4 then
    raise exception 'Ungültiger Videoabschnitt.' using errcode = '22023';
  end if;
  if p_abschnitt = 0 then
    insert into public.charwali_infovideo (spieler_id) values (spieler) on conflict do nothing;
  end if;
  select * into fortschritt from public.charwali_infovideo where spieler_id = spieler for update;
  if not found then return 0; end if;
  if p_abschnitt = fortschritt.abschnitt + 1
     and clock_timestamp() >= fortschritt.zuletzt_bestaetigt + interval '3.75 seconds'
     and (p_abschnitt <> 4 or clock_timestamp() >= fortschritt.gestartet_am + interval '16 seconds') then
    update public.charwali_infovideo set abschnitt = p_abschnitt, zuletzt_bestaetigt = clock_timestamp()
      where spieler_id = spieler;
    return p_abschnitt;
  end if;
  return fortschritt.abschnitt;
end
$$;

create function public.charwali_infovideo_drehen()
returns jsonb language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  spieler uuid := auth.uid();
  bestand jsonb;
  fortschritt public.charwali_infovideo%rowtype;
  gewinn_token integer;
  los integer;
  zeit timestamptz;
begin
  if spieler is null then raise exception 'Bitte zuerst anmelden.' using errcode = '42501'; end if;

  -- Dieselbe Guthabenzeile wie beim täglichen Dreh und den Spielbuchungen sperren.
  select spielstand into bestand from public.spielstaende where id = spieler for update;
  select * into fortschritt from public.charwali_infovideo where spieler_id = spieler for update;
  if not found or fortschritt.abschnitt <> 4 then
    raise exception 'Das Informationsvideo muss vollständig angesehen werden.' using errcode = '42501';
  end if;
  if fortschritt.gewinn is not null then
    return jsonb_build_object('gewinn', fortschritt.gewinn);
  end if;
  if coalesce(bestand->>'token', '') !~ '^[0-9]+$' then
    raise exception 'Kein gültiges Token-Guthaben gefunden.';
  end if;

  -- Dieselbe unverzerrte Ziehung und Gewichtung wie beim täglichen Dreh.
  loop
    los := get_byte(uuid_send(gen_random_uuid()), 0);
    exit when los < 200;
  end loop;
  select token into strict gewinn_token from (
    select token, sum(wahrscheinlichkeit) over (order by token) as grenze
    from public.charwali_gluecksrad_preise
  ) preise where grenze > los % 100 order by grenze
  limit 1;

  zeit := clock_timestamp();
  update public.spielstaende
    set spielstand = jsonb_set(bestand, '{token}', to_jsonb((bestand->>'token')::bigint + gewinn_token), false),
        aktualisiert_am = zeit
    where id = spieler;
  update public.charwali_infovideo set gewinn = gewinn_token, gebucht_am = zeit where spieler_id = spieler;
  return jsonb_build_object('gewinn', gewinn_token);
end
$$;

revoke execute on function public.charwali_infovideo_status(), public.charwali_infovideo_fortschritt(integer),
  public.charwali_infovideo_drehen() from public, anon, authenticated, service_role;
grant execute on function public.charwali_infovideo_status(), public.charwali_infovideo_fortschritt(integer),
  public.charwali_infovideo_drehen() to authenticated;

notify pgrst, 'reload schema';
commit;
