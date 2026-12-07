begin isolation level repeatable read read only;
select current_database() as datenbank,current_user as rolle,
  (select count(*) from public.spielstaende) as guthabenkonten,
  (select sum((spielstand->>'token')::integer) from public.spielstaende) as token,
  (select count(*) from public.charwali_tische) as tische,
  (select extversion from pg_extension where extname='pg_cron') as cron_installiert,
  current_setting('wal_level') as wal_level,
  (select setting from pg_catalog.pg_settings where name='shared_preload_libraries') as vorgeladene_erweiterungen,
  exists (select from pg_publication where pubname='supabase_realtime' and not puballtables) as realtime_publikation;
select (to_regclass('supabase_migrations.schema_migrations') is not null) as hat_ledger \gset
\if :hat_ledger
  select count(*) as installierte_migrationen from supabase_migrations.schema_migrations;
\else
  select 0 as installierte_migrationen;
\endif
-- OPTIONALER_GUTHABENABGLEICH
commit;
