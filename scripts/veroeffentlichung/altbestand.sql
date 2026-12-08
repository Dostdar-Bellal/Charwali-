lock table public.spielstaende, public.charwali_profile, public.charwali_tische, public.charwali_sitzplaetze, public.charwali_spiele
  in share row exclusive mode nowait;

do $$
begin
  if (select count(*) from public.spielstaende) <> 6
    or (select sum((spielstand->>'token')::integer) from public.spielstaende) is distinct from 470::bigint
    or (select array_agg(tisch_nummer order by tisch_nummer) from public.charwali_tische) is distinct from array[1,2,3,4,5]
  then raise exception 'Ausgangsbestand weicht ab: erwartet sind 6 Guthaben, 470 Token und Tische 1 bis 5.'; end if;

  if exists (select from public.charwali_spiele where phase not in ('auswertung','vierling','fertig')
    and (spielstatus ? 'handId' or coalesce(spielstatus->>'einsatzGebucht','false') <> 'false'
      or coalesce(spielstatus->>'topf','0') <> '0'))
  then raise exception 'Aktive oder ungeklärte gebuchte Hand. Migration abgebrochen.'; end if;

  if not exists (select from pg_extension where extname='pg_cron')
    or current_setting('cron.database_name',true) is distinct from current_database()
    or current_setting('cron.log_run',true) is distinct from 'on'
  then raise exception 'pg_cron muss für diese Datenbank geladen und mit Ausführungsprotokoll aktiviert sein.'; end if;

  if exists (select from cron.job where jobname like 'charwali-%') then
    raise exception 'Vor der ersten Migration sind bereits CHARWALI-Cronjobs vorhanden.';
  end if;
  if current_setting('wal_level') <> 'logical' or not exists (
    select from pg_publication where pubname='supabase_realtime' and not puballtables
      and pubinsert and pubupdate and pubdelete)
  then
    raise exception 'Gezielte Supabase-Realtime-Publikation fehlt.';
  end if;
end $$;

create temp table charwali_guthaben_vorher on commit drop as
  select to_jsonb(s) as datensatz from public.spielstaende s;

-- Only hashes leave the query. No account data or credentials in rollout logs.
create temp table charwali_identitaeten_vorher on commit drop as
  select
    (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(u) order by u.id), '[]'::jsonb)::text,'UTF8')),'hex')
      from auth.users u) as konten,
    (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(p) order by p.id), '[]'::jsonb)::text,'UTF8')),'hex')
      from public.charwali_profile p) as profile;
