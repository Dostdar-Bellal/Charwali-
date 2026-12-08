begin isolation level repeatable read read only;
set local search_path = pg_catalog, public, pg_temp;
set local row_security = off;
set local timezone = 'UTC';
set local datestyle = 'ISO, YMD';

select (to_regclass('supabase_migrations.schema_migrations') is not null) as hat_ledger \gset
\if :hat_ledger
do $$begin
  if exists (select from supabase_migrations.schema_migrations) then
    raise exception 'Die Online-Erstinstallation verlangt ein leeres Migrationsledger.';
  end if;
end$$;
\endif

do $$begin
  if (select count(*) from public.spielstaende) <> 6
    or (select sum((spielstand->>'token')::integer) from public.spielstaende) is distinct from 470::bigint
    or (select array_agg(tisch_nummer order by tisch_nummer) from public.charwali_tische) is distinct from array[1,2,3,4,5]
  then raise exception 'Ausgangsbestand weicht ab: erwartet sind 6 Guthaben, 470 Token und Tische 1 bis 5.'; end if;
  if exists (select from public.charwali_spiele where phase not in ('auswertung','vierling','fertig')
    and (spielstatus ? 'handId' or coalesce(spielstatus->>'einsatzGebucht','false') <> 'false'
      or coalesce(spielstatus->>'topf','0') <> '0'))
  then raise exception 'Aktive oder ungeklärte gebuchte Hand. Rollout abgebrochen.'; end if;
  if not exists (select from pg_available_extensions where name='pg_cron')
    or current_setting('shared_preload_libraries') !~ '(^|[,[:space:]])pg_cron([,[:space:]]|$)'
  then raise exception 'pg_cron muss bereitgestellt und vorgeladen sein.'; end if;
  if current_setting('wal_level') <> 'logical' or not exists (
    select from pg_publication where pubname='supabase_realtime' and not puballtables
      and pubinsert and pubupdate and pubdelete)
  then raise exception 'Gezielte Supabase-Realtime-Publikation fehlt.'; end if;
end $$;

select
  (select encode(sha256(convert_to(jsonb_agg(to_jsonb(s) order by s.id)::text,'UTF8')),'hex') from public.spielstaende s) as guthaben,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(u) order by u.id), '[]'::jsonb)::text,'UTF8')),'hex') from auth.users u) as konten,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(p) order by p.id), '[]'::jsonb)::text,'UTF8')),'hex') from public.charwali_profile p) as profile
\gset
\echo CHARWALI_AUSGANG :guthaben :konten :profile
commit;
