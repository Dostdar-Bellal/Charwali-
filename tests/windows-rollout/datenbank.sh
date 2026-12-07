#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
docker_bin=$(command -v docker)
pwsh_bin=${CHARWALI_PWSH:-pwsh}
tmp=$(mktemp -d)
db="charwali-windows-fixture-$$"
network="charwali-windows-test-$$"
image=postgres:17-alpine
project=abcdefghijklmnopqrst
fake_host="db.$project.supabase.co"
test_password='Synthetic:pass\word'
trap '"$docker_bin" rm -fv "$db" >/dev/null 2>&1 || true; "$docker_bin" network rm "$network" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=Charwali isolated test CA' \
  -keyout "$tmp/ca.key" -out "$tmp/ca.crt" >/dev/null 2>&1
openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$fake_host" \
  -keyout "$tmp/server.key" -out "$tmp/server.csr" >/dev/null 2>&1
printf 'subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\n' "$fake_host" >"$tmp/tls.ext"
openssl x509 -req -in "$tmp/server.csr" -CA "$tmp/ca.crt" -CAkey "$tmp/ca.key" -CAcreateserial \
  -days 1 -extfile "$tmp/tls.ext" -out "$tmp/server.crt" >/dev/null 2>&1

# Test-DNS mit Supabase-förmigem Namen ausschließlich in einem internen Docker-Netz.
"$docker_bin" network create --internal "$network" >/dev/null
"$docker_bin" run --rm -d --name "$db" --network "$network" --network-alias "$fake_host" \
  -e "POSTGRES_PASSWORD=$test_password" -e POSTGRES_HOST_AUTH_METHOD=scram-sha-256 \
  --entrypoint sleep "$image" 2147483647 >/dev/null
"$docker_bin" cp "$tmp/server.key" "$db:/tmp/server.key"
"$docker_bin" cp "$tmp/server.crt" "$db:/tmp/server.crt"
"$docker_bin" exec "$db" sh -ec 'chown postgres /tmp/server.key; chmod 600 /tmp/server.key; chmod 644 /tmp/server.crt'
"$docker_bin" exec -d "$db" sh -c 'exec docker-entrypoint.sh postgres -c ssl=on -c ssl_cert_file=/tmp/server.crt -c ssl_key_file=/tmp/server.key >/tmp/start.log 2>&1'
for i in {1..30}; do
  if "$docker_bin" exec "$db" pg_isready -q -h 127.0.0.1; then break; fi
  sleep 1
done
if ! "$docker_bin" exec "$db" pg_isready -q -h 127.0.0.1; then
  "$docker_bin" exec "$db" cat /tmp/start.log
  exit 1
fi
"$docker_bin" exec -i "$db" psql -X -U postgres -v ON_ERROR_STOP=1 -q <<'SQL'
create table public.spielstaende (id bigint primary key, spielstand jsonb not null);
insert into public.spielstaende select i,jsonb_build_object('token',token,'marker',i)
from (values (1,75),(2,50),(3,75),(4,70),(5,100),(6,100)) as x(i,token);
create table public.charwali_tische (id bigint primary key);
insert into public.charwali_tische select generate_series(1,5);
SQL
"$docker_bin" exec "$db" pg_dump -U postgres -Fc postgres >"$tmp/charwali backup.dump"
printf 'defekt\n' >"$tmp/defekt.dump"

# Nur der temporäre Client wechselt in das Testnetz; Restore-Container bleiben netzlos.
mkdir "$tmp/bin"
cat >"$tmp/bin/docker" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == run && "$*" == *charwali-pgclient-* ]]; then
  shift
  exec "$CHARWALI_TEST_DOCKER" run --network "$CHARWALI_TEST_NETWORK" "$@"
fi
exec "$CHARWALI_TEST_DOCKER" "$@"
WRAPPER
chmod +x "$tmp/bin/docker"
export PATH="$tmp/bin:$PATH" XDG_CACHE_HOME="$tmp/cache" XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data"
export CHARWALI_TEST_DOCKER="$docker_bin" CHARWALI_TEST_NETWORK="$network"
export CHARWALI_TEST_BACKUP="$tmp/charwali backup.dump" CHARWALI_TEST_CA="$tmp/ca.crt"
export CHARWALI_TEST_DB_PASSWORD="$test_password"
export CHARWALI_TEST_PROJECT="$project" CHARWALI_TEST_DOCKER_IMAGE="$image"
export LC_ALL=C.UTF-8
run() {
  "$pwsh_bin" -NoLogo -NoProfile -File tests/windows-rollout/ablauf.ps1 "$@"
}
abbruch() {
  local meldung="$1"; shift
  if run "$@" >"$tmp/error.log" 2>&1 || ! grep -Fq "$meldung" "$tmp/error.log"; then
    cat "$tmp/error.log"
    exit 1
  fi
}
run -NurWiederherstellung
run -MitTls
abbruch 'certificate verify failed' -OhneCa
abbruch 'archive' -MitTls -Backup "$tmp/defekt.dump"
"$docker_bin" exec "$db" psql -X -U postgres -v ON_ERROR_STOP=1 -q -c \
  "update public.spielstaende set spielstand=spielstand||'{\"marker\":42}' where id=1"
abbruch 'Online-Guthabensatz weicht' -MitTls
[[ "$("$docker_bin" exec "$db" psql -X -U postgres -qAt -c "select count(*)=6 and sum((spielstand->>'token')::int)=470 from public.spielstaende")" == t ]]
[[ -z "$("$docker_bin" ps -a --filter name=charwali-restore- --filter name=charwali-pgclient- --format '{{.Names}}')" ]]
echo 'PASS PostgreSQL 17 Docker-Restore, TLS, defektes Archiv, Datenabweichung und Aufraeumen'
