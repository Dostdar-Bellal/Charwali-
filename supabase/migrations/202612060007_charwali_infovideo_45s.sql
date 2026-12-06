begin;

-- Die kürzere Videoversion darf nach der Umstellung keinen Fortschritt mehr melden.
revoke execute on function public.charwali_infovideo_fortschritt(integer) from authenticated;

-- Teilfortschritt gehört zum alten Video. Freigeschaltete und gebuchte Drehs bleiben erhalten.
lock table public.charwali_infovideo in share row exclusive mode;
delete from public.charwali_infovideo where abschnitt < 4 and gewinn is null;

-- Vier Abschnitte zu je 11,25 Sekunden. Der letzte Abschnitt erfordert 45 Sekunden.
create function public.charwali_infovideo_fortschritt_45s(p_abschnitt integer)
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
    update public.charwali_infovideo
      set gestartet_am = clock_timestamp(), zuletzt_bestaetigt = clock_timestamp()
      where spieler_id = spieler and abschnitt = 0;
  end if;
  select * into fortschritt from public.charwali_infovideo where spieler_id = spieler for update;
  if not found then return 0; end if;
  if p_abschnitt = fortschritt.abschnitt + 1
     and clock_timestamp() >= fortschritt.zuletzt_bestaetigt + interval '11 seconds'
     and (p_abschnitt <> 4 or clock_timestamp() >= fortschritt.gestartet_am + interval '45 seconds') then
    update public.charwali_infovideo set abschnitt = p_abschnitt, zuletzt_bestaetigt = clock_timestamp()
      where spieler_id = spieler;
    return p_abschnitt;
  end if;
  return fortschritt.abschnitt;
end
$$;

revoke execute on function public.charwali_infovideo_fortschritt_45s(integer)
  from public, anon, authenticated, service_role;
grant execute on function public.charwali_infovideo_fortschritt_45s(integer) to authenticated;

notify pgrst, 'reload schema';
commit;
