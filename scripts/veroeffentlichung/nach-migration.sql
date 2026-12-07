do $$
begin
  if exists (
    (select datensatz from pg_temp.charwali_guthaben_vorher
      except all select to_jsonb(s) from public.spielstaende s)
    union all
    (select to_jsonb(s) from public.spielstaende s
      except all select datensatz from pg_temp.charwali_guthaben_vorher)
  ) then raise exception 'Mindestens eine vollständige Guthabenzeile weicht ab. Gesamte Migration zurückgerollt.'; end if;

  if not exists (select from pg_publication_tables where pubname='supabase_realtime'
    and schemaname='public' and tablename='charwali_spiele')
  then alter publication supabase_realtime add table public.charwali_spiele; end if;
end $$;

-- Bis zur Prüfsummenfreigabe dürfen die Jobs keine Sitze oder Spiele verändern.
select cron.alter_job(jobid,active=>false) from cron.job where jobname in
  ('charwali-fristen','charwali-tischreserve','charwali-kommunikation-loeschen');
select 'Guthabenvergleich' as pruefung, count(*) as identische_datensaetze,
  sum((datensatz->'spielstand'->>'token')::integer) as token
from pg_temp.charwali_guthaben_vorher;

-- Änderungsnachweis zwischen Migration, Tischfreigabe und Workerstart.
create schema charwali_rollout;
revoke all on schema charwali_rollout from public, anon, authenticated, service_role;
create table charwali_rollout.guthaben (
  singleton boolean primary key check (singleton),
  pruefsumme text not null,
  workerstart timestamptz
);
alter table charwali_rollout.guthaben enable row level security;
revoke all on table charwali_rollout.guthaben from public, anon, authenticated, service_role;
insert into charwali_rollout.guthaben values (true,
  (select encode(sha256(convert_to(jsonb_agg(to_jsonb(s) order by s.id)::text,'UTF8')),'hex')
    from public.spielstaende s),null);
