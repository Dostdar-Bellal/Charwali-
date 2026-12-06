#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$0")/../.."
db="charwali-verteilung-cron-test-$$"
tests="tests/automatische-verteilung"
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
sql < "$tests/altfunktion.sql"
korrektur="supabase/migrations/202612060006_charwali_automatische_verteilung.sql"
for migration in supabase/migrations/*.sql; do
  [[ "$migration" != "$korrektur" ]] || break
  sql < "$migration"
done
sql < "$tests/gebuchter-altstand.sql"
vorher="$(sql 2>&1 <<'SQL'
begin;
select public.charwali_fristen_abarbeiten();
rollback;
SQL
)"
if [[ "$vorher" != *"konnte nicht verarbeitet werden (P0001): Nicht angemeldet."* ]]; then
  echo "Erwarteter Windows-Fehler fehlt: $vorher" >&2
  exit 1
fi
[[ "$(sql -c "select phase||':'||(spielstatus->>'revision')||':'||(spielstatus->>'topf')
  from public.charwali_spiele where tisch_id='ce000000-0000-4000-8000-000000000001';")" == 'neuerGeber:238:20' ]]
[[ "$(sql -c 'select count(*) from public.charwali_spieler_karten;')" == '0' ]]
echo 'PASS Vor der Korrektur: P0001 Nicht angemeldet, Revision 238 und Topf 20 unverändert'

# Die Anmeldung bleibt auch nach dem Upgrade der manuelle Vertrauenspfad.
sql -c "select cron.alter_job(jobid,active=>false) from cron.job where jobname='charwali-fristen';" >/dev/null
sql < "$korrektur"
sql <<'SQL'
begin;
set local role authenticated;
set local request.jwt.claim.sub='cb000000-0000-4000-8000-000000000002';
do $$
declare tisch uuid := 'ce000000-0000-4000-8000-000000000001';
begin
  begin
    perform public.charwali_spiel_aktion(tisch,238,'verteilen','{}');
    raise exception 'Mitspieler durfte anstelle des Gebers austeilen.';
  exception when insufficient_privilege then null;
  end;
end
$$;
set local request.jwt.claim.sub='cb000000-0000-4000-8000-000000000005';
do $$
declare tisch uuid := 'ce000000-0000-4000-8000-000000000001';
begin
  begin
    perform public.charwali_spiel_aktion(tisch,238,'verteilen','{}');
    raise exception 'Unbeteiligtes Konto durfte austeilen.';
  exception when insufficient_privilege or raise_exception then
    assert sqlerrm<>'Unbeteiligtes Konto durfte austeilen.';
  end;
end
$$;
set local request.jwt.claim.sub='cb000000-0000-4000-8000-000000000001';
do $$
declare tisch uuid := 'ce000000-0000-4000-8000-000000000001';
begin
  assert public.charwali_spiel_aktion(tisch,237,'verteilen','{}')->>'erfolg'='false';
  assert public.charwali_spiel_aktion(tisch,238,'verteilen','{}')->>'erfolg'='true';
  assert (select count(*)=1 from public.charwali_spieler_karten where tisch_id=tisch);
end
$$;
reset role;
do $$
begin
  assert (select count(*)=4 and bool_and(login is not distinct from 'cb000000-0000-4000-8000-000000000001'::uuid)
    from test_verteilung.schreibkontext);
end
$$;
rollback;
SQL
echo 'PASS Manueller Pfad: nur angemeldeter Geber mit aktueller Revision, eigene Karten privat'

[[ "$(sql -c "select schedule from cron.job where jobname='charwali-fristen';")" == '1 second' ]]
sql -c "select cron.alter_job(jobid,active=>true) from cron.job where jobname='charwali-fristen';" >/dev/null
for ((i=0;i<20;i++)); do
  phase="$(sql -c "select phase from public.charwali_spiele where tisch_id='ce000000-0000-4000-8000-000000000001';")"
  [[ "$phase" != 'verteilen' ]] || break
  sleep 1
done
[[ "$phase" == 'verteilen' ]]
# Weitere reguläre Ticks dürfen weder Karten noch Buchungen duplizieren.
sleep 3
sql < "$tests/nach-migration.sql"
echo 'PASS Echtes pg_cron ohne Spieleranmeldung: vier Hände, 52 Karten, gleiche Hand und gleicher Topf'
echo 'PASS Wiederholte Ticks: Guthaben, Konten, Sitze und Gebührenjournal identisch'
