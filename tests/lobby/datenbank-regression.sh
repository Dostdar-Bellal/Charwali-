#!/usr/bin/env bash
set -euo pipefail

# Der Container hat weder Netzwerkzugang noch veröffentlichte Ports.
cd -- "$(dirname -- "$0")/../.."
db="charwali-test-$$"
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
for migration in supabase/migrations/*.sql; do
  if [[ "$migration" == *202612040003_* ]]; then
    sql < tests/lobby/wartezeiten-bestand.sql
  fi
  if [[ "$migration" == *202612050001_* ]]; then
    sql < tests/spielerprofil/bestandskonto-vorher.sql
  fi
  if [[ "$migration" == *202612060007_* ]]; then
    sql < tests/lobby/infovideo-altbestand.sql
  fi
  sql < "$migration"
  if [[ "$migration" == *202612060007_* ]]; then
    sql < tests/lobby/infovideo-altbestand-nachher.sql
  fi
done
sql < tests/spielerprofil/bestandskonto-nachher.sql
echo 'PostgreSQL: Bestandskonto, Guthaben und Administratorrechte nach Profilmigration und Umbenennung erhalten'
sql < tests/lobby/wartezeiten.sql
sql < tests/kommunikation/datenbank.sql
echo "PostgreSQL: Tischkommunikation, Sitzwechsel, Spam-Schutz, Administration und Guthaben geprüft"
sql < tests/offline-fristen/datenbank.sql
echo "PostgreSQL: Offline-Fristen, Altstand, gebuchter Topf und Wiederöffnung des Chats geprüft"
sql < tests/gebuehren/abrechnung.sql
sql <<'SQL'
begin;
insert into auth.users values ('00000000-0000-4000-8000-000000000001'), ('00000000-0000-4000-8000-000000000002');
insert into public.charwali_administratoren values ('00000000-0000-4000-8000-000000000001');
insert into public.spielstaende values ('00000000-0000-4000-8000-000000000002', '{"token":200,"bestehend":true}', now());
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000001';
do $$ begin
  assert public.charwali_ist_administrator();
  assert public.charwali_administration() ? 'tische';
end $$;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000002';
set local request.jwt.claims = '{"user_metadata":{"is_admin":true,"spieler_name":"Dostdar"}}';
do $$
declare
  status jsonb;
  gewinn jsonb;
  wiederholung jsonb;
  anfrage uuid := gen_random_uuid();
begin
  assert not public.charwali_ist_administrator();
  begin
    perform public.charwali_administration();
    raise exception 'Unberechtigter Zugriff';
  exception when insufficient_privilege then null;
  end;
  assert not has_table_privilege('public.charwali_administratoren', 'insert,select,update,delete');
  status := public.charwali_gluecksrad_status();
  assert status->'preise' = '[{"token":5,"wahrscheinlichkeit":30},{"token":10,"wahrscheinlichkeit":30},{"token":20,"wahrscheinlichkeit":20},{"token":50,"wahrscheinlichkeit":15},{"token":100,"wahrscheinlichkeit":4},{"token":200,"wahrscheinlichkeit":1}]';
  gewinn := public.charwali_gluecksrad_drehen(anfrage);
  assert (gewinn->>'naechsterDreh')::timestamptz - (gewinn->>'serverzeit')::timestamptz = interval '12 hours';
  assert (gewinn->>'gewinn')::int in (5,10,20,50,100,200);
  wiederholung := public.charwali_gluecksrad_drehen(anfrage);
  assert wiederholung->'gewinn' = gewinn->'gewinn';
  assert public.charwali_gluecksrad_drehen(gen_random_uuid())->>'gewinn' is null;
end $$;
reset role;
do $$
begin
  assert (select count(*) from public.charwali_gluecksrad_gewinne where spieler_id='00000000-0000-4000-8000-000000000002') = 1;
  assert (select (s.spielstand->>'token')::integer = 200 + g.token
    from public.spielstaende s join public.charwali_gluecksrad_gewinne g on g.spieler_id = s.id
    where s.id='00000000-0000-4000-8000-000000000002');
  assert (select spielstand->>'bestehend' from public.spielstaende where id='00000000-0000-4000-8000-000000000002') = 'true';
end $$;
rollback;
SQL
echo 'PostgreSQL: Gebührenregression, Konto-ID, Metadaten, Gewinnchancen, 12-Stunden-Sperre und einmalige Gutschrift bestanden'

sql < tests/lobby/infovideo.sql
konto='00000000-0000-4000-8000-000000000003'
sitzung="set role authenticated; set request.jwt.claim.sub = '$konto';"
sql -c "$sitzung select public.charwali_infovideo_drehen();" >/dev/null &
bonus_eins=$!
sql -c "$sitzung select public.charwali_infovideo_drehen();" >/dev/null &
bonus_zwei=$!
sql -c "$sitzung select public.charwali_gluecksrad_drehen(gen_random_uuid());" >/dev/null &
freidreh_eins=$!
sql -c "$sitzung select public.charwali_gluecksrad_drehen(gen_random_uuid());" >/dev/null &
freidreh_zwei=$!
wait "$bonus_eins"
wait "$bonus_zwei"
wait "$freidreh_eins"
wait "$freidreh_zwei"

sql <<'SQL'
set request.jwt.claim.sub = '00000000-0000-4000-8000-000000000003';
do $$
declare
  spieler uuid := auth.uid();
  videopreis integer;
  tagespreis integer;
  bestand jsonb;
  sperre jsonb;
begin
  select gewinn into strict videopreis from public.charwali_infovideo where spieler_id = spieler;
  select token into strict tagespreis from public.charwali_gluecksrad_gewinne where spieler_id = spieler;
  assert videopreis in (5,10,20,50,100,200);
  assert public.charwali_infovideo_drehen()->>'gewinn' = videopreis::text;
  select spielstand into strict bestand from public.spielstaende where id = spieler;
  assert bestand = jsonb_build_object('token', videopreis + tagespreis, 'bestehend', true);
  sperre := public.charwali_gluecksrad_status()->'naechsterDreh';
  assert (public.charwali_gluecksrad_drehen(gen_random_uuid())->>'gewinn') is null;
  assert public.charwali_gluecksrad_status()->'naechsterDreh' = sperre;
end
$$;
SQL
echo 'PostgreSQL: Videozeit, Kontoabgrenzung, Rollback, parallele Bonus-Einlösung und parallele Freidrehs bestanden'
