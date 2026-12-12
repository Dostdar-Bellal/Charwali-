-- Aufgerufen erst nach atomarer Installation der 33 bekannten Migrationen.
do $$
begin
  if current_setting('wal_level') <> 'logical'
    or not exists (select from pg_publication where pubname='supabase_realtime' and pubinsert and pubupdate and pubdelete)
    or not exists (select from pg_publication_tables where pubname='supabase_realtime'
    and schemaname='public' and tablename='charwali_spiele')
    or not exists (select from pg_publication_tables where pubname='supabase_realtime'
    and schemaname='public' and tablename='charwali_sitzplaetze')
  then raise exception 'Realtime-Publikation ist unvollständig.'; end if;

  if exists (
    select from pg_class c join pg_namespace n on n.oid=c.relnamespace
    cross join (values ('anon'),('authenticated')) r(name)
    where n.nspname='public' and (c.relname like 'charwali\_%' or c.relname='spielstaende')
      and c.relkind in ('r','p','v','m','f')
      and (has_table_privilege(r.name,c.oid,'insert,update,delete,truncate,references,trigger')
        or has_any_column_privilege(r.name,c.oid,'insert,references')
        or exists (select from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
          and has_column_privilege(r.name,c.oid,a.attnum,'update')
          and (r.name<>'authenticated' or c.relname<>'charwali_sitzplaetze'
            or a.attname not in ('bereit','zuletzt_aktiv'))))
  ) or (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname like 'charwali\_%'
      and has_function_privilege('authenticated',p.oid,'execute')) <> 34
    or exists (select from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname like 'charwali\_%' and p.oid <> 'public.charwali_konto_api_pruefen()'::regprocedure and has_function_privilege('anon',p.oid,'execute'))
    or has_any_column_privilege('anon','public.spielstaende','select')
    or not has_column_privilege('authenticated','public.spielstaende','spielstand','select')
    or not has_table_privilege('authenticated','public.charwali_spiele','select')
    or not has_table_privilege('authenticated','public.charwali_sitzplaetze','select')
    or exists (select from pg_class c where c.oid in ('public.spielstaende'::regclass,
        'public.charwali_profile'::regclass,'public.charwali_spieler_karten'::regclass) and not c.relrowsecurity)
  then raise exception 'Unerwartete API-Rechte oder fehlende RLS.'; end if;

  if not exists (select from cron.job where jobname='charwali-fristen' and schedule='1 second'
      and command='select public.charwali_fristen_abarbeiten()' and database=current_database() and username=current_user)
    or not exists (select from cron.job where jobname='charwali-tischreserve' and schedule='* * * * *'
      and command='select public.charwali_tischreserve_pflegen()' and database=current_database() and username=current_user)
    or not exists (select from cron.job where jobname='charwali-kommunikation-loeschen' and schedule='10 seconds'
      and command='select public.charwali_kommunikation_bereinigen()' and database=current_database() and username=current_user)
    or (select count(*) from cron.job where jobname like 'charwali-%') <> 3
  then raise exception 'Unerwartete pg_cron-Aufgabe, Rolle, Zieldatenbank oder Zeitplan.'; end if;
end $$;

do $$
begin
  if charwali_konto.aktuelle_bedingungen() is distinct from '2026-12-13-v2'
    or not has_function_privilege('anon','public.charwali_konto_api_pruefen()','execute')
    or exists (select from unnest(array['public.charwali_konto_status()',
      'public.charwali_konto_bestaetigen(text,boolean,boolean)','public.charwali_konto_deaktivieren()',
      'public.charwali_konto_wiederherstellen()','public.charwali_konto_api_pruefen()']) as t(fn)
      where not has_function_privilege('authenticated',fn,'execute'))
    or (select count(*) from pg_policy where polname='charwali_konto_aktiv' and not polpermissive) <> 6
  then raise exception 'Kontozugang oder v2 fehlt'; end if;
end $$;
