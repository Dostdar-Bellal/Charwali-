#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$0")/../.."
db="charwali-loeschung-cron-test-$$"
tests="tests/kommunikationsloeschung"
docker run -d --name "$db" -e POSTGRES_HOST_AUTH_METHOD=trust --entrypoint bash postgres:16 -c '
  apt-get update -qq &&
  apt-get install -y --no-install-recommends postgresql-16-cron &&
  exec docker-entrypoint.sh postgres -c listen_addresses=127.0.0.1 -c shared_preload_libraries=pg_cron -c cron.use_background_workers=on
' >/dev/null
trap 'docker rm -f -v "$db" >/dev/null' EXIT
sql() { docker exec -i "$db" psql -X -U postgres -qAt -v ON_ERROR_STOP=1 "$@"; }
for ((i=0;i<90;i++)); do
  if [[ "$(sql -h 127.0.0.1 -c "select current_setting('shared_preload_libraries')" 2>/dev/null || true)" == 'pg_cron' ]]; then
    break
  fi
  if [[ "$(docker inspect -f '{{.State.Running}}' "$db")" != 'true' ]]; then
    docker logs "$db" >&2
    exit 1
  fi
  sleep 1
done
if [[ "$(sql -h 127.0.0.1 -c "select current_setting('shared_preload_libraries')")" != 'pg_cron' ]]; then
  docker logs "$db" >&2
  exit 1
fi

sql <<'SQL'
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant usage on schema auth to authenticated, anon;
SQL
sql < tests/gebuehren/basisschema.sql
korrektur="supabase/migrations/202612060008_charwali_kommunikation_loeschfristen.sql"
for migration in supabase/migrations/*.sql; do
  [[ "$migration" != "$korrektur" ]] || break
  sql < "$migration"
done
sql < "$tests/bestand.sql"
sql < "$korrektur"
[[ "$(sql -c "select schedule from cron.job where jobname='charwali-kommunikation-loeschen' and active")" == '10 seconds' ]]
# Die Fachtests fokussieren den Löschjob. Der Fristenworker ist in dieser Fixture
# abgeschaltet, damit er die Spielzustandsvergleiche nicht durch reguläre Jobs ändert.
sql -c "select cron.alter_job(jobid,active=>false) from cron.job where jobname in ('charwali-fristen','charwali-tischreserve','charwali-kommunikation-loeschen');" >/dev/null
sql < "$tests/pruefen.sql"
sql < "$tests/parallel.sql" >/dev/null &
parallel=$!

for ((i=0;i<20;i++)); do
  status="$(sql -c "select exists (select from pg_stat_activity where application_name='charwali-loeschtest-parallel' and wait_event='PgSleep')")"
  [[ "$status" != t ]] || break
  sleep .25
done
[[ "$status" == t ]]
# Melden kurz vor Ablauf. Die Meldung hält die Originalzeile bis zum
# Commit; der Löschjob muss parallel andere Zeilen bearbeiten können.
sql -c "update public.charwali_tischkommunikation
  set erstellt_am=clock_timestamp()-interval '23 hours 59 minutes 54 seconds' where id=3"
sql <<'SQL' >/dev/null &
begin;
set local application_name='charwali-loeschtest-meldung';
set local role authenticated;
set local request.jwt.claim.sub='cd000000-0000-4000-8000-000000000002';
select public.charwali_tischkommunikation_melden('ce000000-0000-4000-8000-000000000001',3);
select pg_sleep(22);
commit;
SQL
gesperrt=$!
for ((i=0;i<20;i++)); do
  status="$(sql -c "select exists (select from pg_stat_activity where application_name='charwali-loeschtest-meldung' and wait_event='PgSleep')")"
  [[ "$status" != t ]] || break
  sleep .25
done
[[ "$status" == t ]]
sleep 6
sql -c "select cron.alter_job(jobid,active=>true) from cron.job where jobname='charwali-kommunikation-loeschen'" >/dev/null
for ((i=0;i<30;i++)); do
  status="$(sql -c 'select exists (select from public.charwali_tischkommunikation where id=6)')"
  [[ "$status" != f ]] || break
  sleep .5
done
[[ "$status" == f ]]
[[ "$(sql -c "select count(*) from pg_stat_activity where application_name in ('charwali-loeschtest-parallel','charwali-loeschtest-meldung') and wait_event='PgSleep'")" == 2 ]]
[[ "$(sql -c "select count(*) from public.charwali_tischkommunikation where id=3")" == 1 ]]
wait "$parallel"
wait "$gesperrt"
for ((i=0;i<30;i++)); do
  status="$(sql -c "select exists (select from public.charwali_tischkommunikation where id=3)")"
  [[ "$status" != f ]] || break
  sleep .5
done
[[ "$status" == f ]]

sql <<'SQL'
do $$
begin
  assert auth.uid() is null;
  assert (select array_agg(id order by id) from public.charwali_tischkommunikation)=array[5,7]::bigint[];
  assert (select count(*)=3 and bool_and(gemeldeter_spieler_id is not distinct from
      'cd000000-0000-4000-8000-000000000001'::uuid)
    from public.charwali_rueckmeldungen
    where (meldung_id=1 and status='offen' and nachricht like '%Beleg Chat')
       or (meldung_id=2 and status='in_bearbeitung' and nachricht like '%😊')
       or (meldung_id=3 and status='offen' and nachricht like '%Parallele Meldung'));
  assert not exists (select from public.charwali_rueckmeldungen where nachricht in ('Erledigtes Feedback','Erledigte Meldung'));
  assert (select count(*)=2 from public.charwali_rueckmeldungen
    where nachricht in ('Erledigter Altbestand','Wiedereröffneter Fall'));
  assert (select bestand=test_loeschung.spielbestand() from test_loeschung.vorher);
  assert exists (select from cron.job_run_details d join cron.job j using (jobid)
    where j.jobname='charwali-kommunikation-loeschen' and d.status='succeeded');
  assert not exists (select from cron.job_run_details d join cron.job j using (jobid)
    where j.jobname='charwali-kommunikation-loeschen' and d.status='failed');
end
$$;
SQL
echo 'PASS pg_cron: abgelaufene Inhalte gelöscht, Sperre übersprungen und im Folgelauf verarbeitet'
echo 'PASS parallele Spielaktion, Meldebeweise, Rückmeldungsfristen und bitgleiche fachliche Bestandszeilen'
