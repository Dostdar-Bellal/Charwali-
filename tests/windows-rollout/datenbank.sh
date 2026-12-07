#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
docker_bin=$(command -v docker)
pwsh_bin=${CHARWALI_PWSH:-pwsh}
tmp=$(mktemp -d)
db="charwali-windows-fixture-$$"
network="charwali-windows-test-$$"
image=${CHARWALI_TEST_IMAGE:-postgres:17-alpine}
project=abcdefghijklmnopqrst
fake_host="db.$project.supabase.co"
pooler_host=aws-0-eu-central-1.pooler.supabase.com
wrong_host=aws-1-eu-central-1.pooler.supabase.com
test_password='Synthetic:pass\word'
trap '"$docker_bin" rm -fv "$db" >/dev/null 2>&1 || true; "$docker_bin" network rm "$network" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=Charwali isolated test CA' \
  -keyout "$tmp/ca.key" -out "$tmp/ca.crt" >/dev/null 2>&1
openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$fake_host" \
  -keyout "$tmp/server.key" -out "$tmp/server.csr" >/dev/null 2>&1
printf 'subjectAltName=DNS:%s,DNS:%s\nextendedKeyUsage=serverAuth\n' "$fake_host" "$pooler_host" >"$tmp/tls.ext"
openssl x509 -req -in "$tmp/server.csr" -CA "$tmp/ca.crt" -CAkey "$tmp/ca.key" -CAcreateserial \
  -days 1 -extfile "$tmp/tls.ext" -out "$tmp/server.crt" >/dev/null 2>&1

# Test-DNS mit Supabase-förmigem Namen ausschließlich in einem internen Docker-Netz.
"$docker_bin" network create --internal "$network" >/dev/null
"$docker_bin" run --rm -d --name "$db" --network "$network" --network-alias "$fake_host" \
  --network-alias "$pooler_host" --network-alias "$wrong_host" \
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
create extension hstore;
create extension pg_stat_statements;
create extension pgcrypto;
create extension "uuid-ossp";
create role "postgres.abcdefghijklmnopqrst" login password 'Synthetic:pass\word';
grant select on public.spielstaende, public.charwali_tische to "postgres.abcdefghijklmnopqrst";
create role charwali_archiv_leser;
create role "Charwali Archiv Eigentum";
create table public.archiv_probe (notiz hstore);
insert into public.archiv_probe values ('typ=>test');
alter table public.archiv_probe owner to "Charwali Archiv Eigentum";
grant select on public.archiv_probe to charwali_archiv_leser;
create role supabase_admin superuser nologin;
create role "Charwali Trigger Owner" superuser nologin;
create function public.archiv_event_test() returns event_trigger language plpgsql as $$begin end$$;
create event trigger issue_graphql_placeholder on ddl_command_end execute function public.archiv_event_test();
create event trigger issue_pg_cron_access on ddl_command_end execute function public.archiv_event_test();
create event trigger issue_pg_graphql_access on ddl_command_end execute function public.archiv_event_test();
create event trigger issue_pg_net_access on ddl_command_end execute function public.archiv_event_test();
create event trigger pgrst_ddl_watch on ddl_command_end execute function public.archiv_event_test();
create event trigger pgrst_drop_watch on sql_drop execute function public.archiv_event_test();
alter event trigger issue_graphql_placeholder owner to supabase_admin;
alter event trigger issue_pg_cron_access owner to supabase_admin;
alter event trigger issue_pg_graphql_access owner to supabase_admin;
alter event trigger issue_pg_net_access owner to supabase_admin;
alter event trigger pgrst_ddl_watch owner to supabase_admin;
alter event trigger pgrst_drop_watch owner to "Charwali Trigger Owner";
do $$
begin
  begin
    alter event trigger pgrst_drop_watch owner to charwali_archiv_leser;
    raise exception 'expected PostgreSQL to reject an unprivileged event-trigger owner';
  exception when insufficient_privilege then
    if SQLERRM not like 'permission denied to change owner%' then raise; end if;
  end;
end
$$;
SQL
if [[ "${CHARWALI_TEST_VAULT:-0}" == 1 ]]; then
  "$docker_bin" exec "$db" psql -X -U postgres -v ON_ERROR_STOP=1 -c 'create extension supabase_vault'
fi
"$docker_bin" exec "$db" pg_dump -U postgres -Fc postgres >"$tmp/charwali backup.dump"
printf 'defekt\n' >"$tmp/defekt.dump"

# Nur der temporäre Client wechselt in das Testnetz; Restore-Container bleiben netzlos.
mkdir "$tmp/bin"
cat >"$tmp/bin/docker" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == run && "$*" == *charwali-pgclient-* ]]; then
  shift
  if [[ "${CHARWALI_TEST_BUNDLE:-}" ]]; then
    client=$("$CHARWALI_TEST_DOCKER" run --network "$CHARWALI_TEST_NETWORK" "$@")
    "$CHARWALI_TEST_DOCKER" exec "$client" sh -ec 'rm -f /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/cert.pem /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem'
    if [[ "$CHARWALI_TEST_BUNDLE" == alternative ]]; then
      "$CHARWALI_TEST_DOCKER" exec -i "$client" sh -ec 'mkdir -p /etc/pki/tls/certs; cat > /etc/pki/tls/certs/ca-bundle.crt' <"$CHARWALI_TEST_CA"
    fi
    printf '%s\n' "$client"
    exit
  fi
  exec "$CHARWALI_TEST_DOCKER" run --network "$CHARWALI_TEST_NETWORK" "$@"
fi
if [[ "${1:-}" == rm && "${4:-}" == charwali-restore-* ]]; then
  restore=$4
  result=$("$CHARWALI_TEST_DOCKER" exec "$restore" psql -X -U postgres -h 127.0.0.1 \
    -d charwali_backup_test -Atqc "select to_regclass('public.archiv_probe') is not null" 2>/dev/null || true)
  if [[ "$result" == t ]]; then
    "$CHARWALI_TEST_DOCKER" exec "$restore" psql -X -U postgres -h 127.0.0.1 \
      -d charwali_backup_test -Atqc "select
        (select pg_get_userbyid(relowner)='Charwali Archiv Eigentum' from pg_class where oid='public.archiv_probe'::regclass)
        and has_table_privilege('charwali_archiv_leser','public.archiv_probe','select')
        and (select notiz->'typ'='test' from public.archiv_probe)
        and (select count(*)=6 and bool_and(r.rolsuper and not r.rolcanlogin and r.rolname =
          case when e.evtname='pgrst_drop_watch' then 'Charwali Trigger Owner' else 'supabase_admin' end)
          from pg_event_trigger e join pg_roles r on r.oid=e.evtowner
          where e.evtname in ('issue_graphql_placeholder','issue_pg_cron_access','issue_pg_graphql_access',
            'issue_pg_net_access','pgrst_ddl_watch','pgrst_drop_watch'))
        and not exists (select from pg_roles where rolname in ('Charwali Archiv Eigentum','charwali_archiv_leser')
          and (rolsuper or rolcanlogin))" >>"$CHARWALI_TEST_ARCHIV_NACHWEIS"
  fi
fi
exec "$CHARWALI_TEST_DOCKER" "$@"
WRAPPER
chmod +x "$tmp/bin/docker"
export PATH="$tmp/bin:$PATH" XDG_CACHE_HOME="$tmp/cache" XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data"
export CHARWALI_TEST_DOCKER="$docker_bin" CHARWALI_TEST_NETWORK="$network"
export CHARWALI_TEST_BACKUP="$tmp/charwali backup.dump" CHARWALI_TEST_CA="$tmp/ca.crt"
export CHARWALI_TEST_DB_PASSWORD="$test_password"
export CHARWALI_TEST_PROJECT="$project" CHARWALI_TEST_DOCKER_IMAGE="$image"
export CHARWALI_TEST_SOURCE="$db" CHARWALI_TEST_ARCHIV_NACHWEIS="$tmp/archiv.log"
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
[[ -s "$tmp/archiv.log" ]]
if grep -vxq t "$tmp/archiv.log"; then
  echo 'Eigentuemer, Event-Trigger oder archivierte Grants entsprechen nicht der Vorlage.'
  exit 1
fi
if [[ "${CHARWALI_TEST_VAULT:-0}" == 1 ]]; then
  abbruch 'Fehlende Erweiterungen im lokalen Restore-Image: supabase_vault' -NurWiederherstellung -RestoreImage postgres:17-alpine
fi
CHARWALI_TEST_BUNDLE=alternative run -Pooler
CHARWALI_TEST_BUNDLE=leer abbruch 'certificate verify failed' -OhneCa
abbruch 'does not match host name' -FalscherHostname
abbruch 'archive' -MitTls -Backup "$tmp/defekt.dump"
"$docker_bin" exec "$db" psql -X -U postgres -v ON_ERROR_STOP=1 -q -c \
  "update public.spielstaende set spielstand=spielstand||'{\"marker\":42}' where id=1"
abbruch 'Online-Guthabensatz weicht' -MitTls
[[ "$("$docker_bin" exec "$db" psql -X -U postgres -qAt -c "select count(*)=6 and sum((spielstand->>'token')::int)=470 from public.spielstaende")" == t ]]
[[ -z "$("$docker_bin" ps -a --filter name=charwali-restore- --filter name=charwali-pgclient- --format '{{.Names}}')" ]]
echo 'PASS PostgreSQL 17 Docker-Restore, TLS, defektes Archiv, Datenabweichung und Aufraeumen'
