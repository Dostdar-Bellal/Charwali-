#!/usr/bin/env bash
set -euo pipefail

# Der Container hat weder Netzwerkzugang noch veröffentlichte Ports.
cd -- "$(dirname -- "$0")/../.."
db="charwali-altblockaden-test-$$"
docker run --rm -d --network none --name "$db" -e POSTGRES_HOST_AUTH_METHOD=trust postgres:16-alpine >/dev/null
trap 'docker stop "$db" >/dev/null' EXIT
sql() { docker exec -i "$db" psql -X -U postgres -q -v ON_ERROR_STOP=1 "$@"; }
for i in {1..30}; do
  if docker exec "$db" pg_isready -U postgres >/dev/null 2>&1 && [ "$(sql -Atc 'select 1' 2>/dev/null)" = 1 ]; then break; fi
  sleep 1
done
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
sql -c 'insert into public.charwali_tische(tisch_nummer,einsatz) select n,e from unnest(array[5,10,20,50,100]) with ordinality as x(e,n);
  insert into public.charwali_sitzplaetze(tisch_id,platz_nummer)
  select id,n from public.charwali_tische cross join generate_series(1,4) n;'
for migration in supabase/migrations/*.sql; do sql < "$migration"; done
sql < tests/altblockaden/altbestand.sql
wartung=supabase/wartung/202612070003_charwali_altblockaden_freigeben.sql
pruefung=$(sql < "$wartung" 2>&1) || { echo "$pruefung"; exit 1; }
pruefsumme=$(sed -n 's/.*Prüfsumme für die Freigabe: \([0-9a-f]\{64\}\).*/\1/p' <<<"$pruefung")
[[ ${#pruefsumme} == 64 ]]

abbruch_erwartet() {
  local meldung
  if meldung=$(sql -v freigabe="$pruefsumme" < "$wartung" 2>&1); then
    echo "Fehler hätte zum Abbruch führen müssen: $1" >&2
    exit 1
  fi
  if [[ "$meldung" != *"$1"* ]]; then echo "$meldung" >&2; exit 1; fi
}
sql -c 'begin; lock table public.charwali_sitzplaetze in row exclusive mode; select pg_sleep(5); rollback;' >/dev/null &
sperre=$!
for i in {1..30}; do
  [[ "$(sql -Atc "select exists (select from pg_locks where relation='public.charwali_sitzplaetze'::regclass and mode='RowExclusiveLock' and granted)")" == t ]] && break
  sleep .1
done
abbruch_erwartet 'could not obtain lock'
wait "$sperre"

sql <<'SQL'
update public.charwali_spiele g set spielstatus=g.spielstatus||jsonb_build_object('revision',8)
from public.charwali_tische t where t.id=g.tisch_id and t.tisch_nummer=2;
SQL
abbruch_erwartet 'Prüfsumme stimmt nicht überein'
sql <<'SQL'
update public.charwali_spiele g set spielstatus=g.spielstatus||jsonb_build_object('revision',7,'handId',gen_random_uuid())
from public.charwali_tische t where t.id=g.tisch_id and t.tisch_nummer=2;
SQL
abbruch_erwartet 'Kein zweifelsfreier historischer Spielstatus'
sql <<'SQL'
update public.charwali_spiele g set spielstatus=z.spiel->'spielstatus'
from test_altblockaden.ziele z where z.id=g.tisch_id and z.tisch->>'tisch_nummer'='2';
SQL
sql <<'SQL'
create table public.charwali_private_karten (spiel_id uuid not null);
insert into public.charwali_private_karten
select (z.spiel->>'id')::uuid from test_altblockaden.ziele z where z.tisch->>'tisch_nummer'='2';
SQL
abbruch_erwartet 'Karten, Einladungen oder offene Ersatzvorgänge vorhanden'
sql -c 'delete from public.charwali_private_karten'
[[ "$(sql -Atc "select to_regclass('public.charwali_altblockaden_archiv') is null")" == t ]]
sql -v freigabe="$pruefsumme" < "$wartung"
sql < tests/altblockaden/nachher.sql
sql < tests/altblockaden/spiel.sql
echo "PASS Kartengeber, Sortieren, vier Runden, Gebühren, Fortsetzung, Lobby und erneuter Beitritt"
sql -c "set role authenticated; set request.jwt.claim.sub='a1000000-0000-4000-8000-000000000001'; select public.charwali_tisch_beitreten(1);"
sql -v freigabe="$pruefsumme" < "$wartung"
[[ "$(sql -Atc "select count(*) from public.charwali_sitzplaetze where spieler_id='a1000000-0000-4000-8000-000000000001'")" == 1 ]]
echo 'PASS Altblockierung, Parallelzugriff, veraltete Prüfsumme, Hand-Schutz, Archiv, Wiederholung, Guthaben und Beitritte'
