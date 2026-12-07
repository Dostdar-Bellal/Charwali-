#!/usr/bin/env bash
set -euo pipefail

# Der Container hat weder Netzwerkzugang noch veröffentlichte Ports.
cd -- "$(dirname -- "$0")/../.."
db="charwali-api-test-$$"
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
korrektur="supabase/migrations/202612070001_charwali_api_rechte.sql"
for migration in supabase/migrations/*.sql; do
  [[ "$migration" != "$korrektur" ]] || break
  sql < "$migration"
done
sql < tests/api-rechte/altbestand.sql
sql < "$korrektur"
sql < tests/api-rechte/nachher.sql
sql < supabase/pruefung/charwali_api_rechte.sql > /dev/null
echo 'PASS Alt-ACLs, RLS, RPCs, Profilpflege, Spielverteilung, Standardrechte und Bestand (6 Konten / 470 Token)'
