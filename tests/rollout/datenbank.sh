#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
# Der bereitgestellte Container muss frisch sein und Netzwerkmodus none haben.
db="charwali-rollout-cron-test"
[[ "$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$db")" == none ||
   "$(docker inspect -f '{{len .NetworkSettings.Networks}}' "$db")" == 0 ]]
[[ "$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$db")" == 0 ]]
sql() { docker exec -i "$db" psql -X -U postgres -qAt -v ON_ERROR_STOP=1 "$@"; }
[[ "$(sql -c "select to_regclass('public.spielstaende') is null and to_regclass('auth.users') is null")" == t ]]
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/psql" <<'WRAPPER'
#!/usr/bin/env bash
exec docker exec -i -e PGSSLMODE -e PGCLIENTENCODING charwali-rollout-cron-test psql "$@"
WRAPPER
chmod +x "$tmp/psql"
export PATH="$tmp:$PATH"
export XDG_CACHE_HOME="$tmp/cache" XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data"
export LC_ALL=C.UTF-8
pwsh_bin=${CHARWALI_PWSH:-pwsh}
rollout() {
  "$pwsh_bin" -NoLogo -NoProfile -File scripts/veroeffentlichung/Start-CharwaliRollout.ps1     -Isoliert -DbHost 127.0.0.1 -WartungsfensterBestaetigt -Phase "$@"
}
abbruch() {
  local meldung="$1"; shift
  if rollout "$@" >"$tmp/error.log" 2>&1 || ! grep -Fq "$meldung" "$tmp/error.log"; then
    cat "$tmp/error.log" >&2
    exit 1
  fi
}
# psql-\ir ist im Container nur mit beiden Quelldateien verfügbar.
{
  cat tests/rollout/altbestand.sql | sed '/^\\ir /,$d'
  cat tests/gebuehren/basisschema.sql
  sed '1,/^\\ir /d' tests/rollout/altbestand.sql
} | sql
rollout Pruefen
ausgang=$(rollout RolloutVorpruefung | sed -n 's/^CHARWALI_AUSGANG //p')
read -r guthaben_hash konten_hash profile_hash <<<"$ausgang"
[[ ${#guthaben_hash} == 64 && ${#konten_hash} == 64 && ${#profile_hash} == 64 ]]
abbruch 'pg_cron muss' Migrieren
rollout CronEinrichten
rollout CronEinrichten

# Später SQL-Fehler muss auch alle vorigen DDL-Änderungen und die Ledger-Einträge zurückrollen.
sql -c 'create table public.charwali_anzeigen (id integer)'
abbruch 'already exists' Migrieren
[[ "$(sql -c "select to_regclass('supabase_migrations.schema_migrations') is null and to_regclass('public.charwali_trainingraeume') is null and (select count(*)=0 from cron.job)")" == t ]]
sql -c 'drop table public.charwali_anzeigen'

# Der Startguthaben-Backfill würde dem siebten Konto Guthaben zuordnen. Der Vergleich muss dies abbrechen.
sql -c "insert into auth.users values ('a1000000-0000-4000-8000-000000000007');
  insert into public.charwali_profile values ('a1000000-0000-4000-8000-000000000007','Test Ohne Guthaben')"
abbruch 'Guthabenzeile weicht ab' Migrieren
[[ "$(sql -c "select count(*)=6 from public.spielstaende")" == t ]]
sql -c "delete from public.charwali_profile where spieler_name='Test Ohne Guthaben';
  delete from auth.users where id='a1000000-0000-4000-8000-000000000007'"
abbruch 'Online-Guthabensatz weicht' Migrieren -ErwartetesGuthaben "$(printf '%064d' 0)"
abbruch 'Konten oder Profile weichen' Migrieren -ErwarteteKonten "$(printf '%064d' 0)" -ErwarteteProfile "$profile_hash"
rollout Migrieren -ErwartetesGuthaben "$guthaben_hash" -ErwarteteKonten "$konten_hash" -ErwarteteProfile "$profile_hash"
[[ "$(sql -c "select count(*)=31 from supabase_migrations.schema_migrations")" == t ]]
[[ "$(sql -c "select count(*)=3 and bool_and(not active) from cron.job")" == t ]]
abbruch 'Tischfreigabe fehlt' WorkerStart

# Gleicher Tokenwert bei abweichenden Metadaten reicht für die Abnahme nicht aus.
sql -c "update public.spielstaende set spielstand=spielstand||'{\"abweichung\":true}' where id='a1000000-0000-4000-8000-000000000001'"
abbruch 'Guthabenbestand seit der Migration abweichend' TischPruefen
sql -c "update public.spielstaende set spielstand=spielstand-'abweichung' where id='a1000000-0000-4000-8000-000000000001'"

sql -c "insert into auth.users values ('a1000000-0000-4000-8000-000000000007')"
abbruch 'Kontenbestand seit der Migration abweichend' TischPruefen
sql -c "delete from auth.users where id='a1000000-0000-4000-8000-000000000007'"
sql -c "update public.charwali_profile set land_code='DE' where id='a1000000-0000-4000-8000-000000000005'"
abbruch 'Profilbestand seit der Migration abweichend' TischPruefen
sql -c "update public.charwali_profile set land_code=null where id='a1000000-0000-4000-8000-000000000005'"

pruefung=$(rollout TischPruefen 2>&1) || { echo "$pruefung"; exit 1; }
fingerabdruck=$(sed -n 's/.*Prüfsumme für die Freigabe: \([0-9a-f]\{64\}\).*/\1/p' <<<"$pruefung")
[[ ${#fingerabdruck} == 64 ]]
abbruch 'Prüfsumme stimmt nicht überein' TischFreigeben -Freigabe "$(printf '%064d' 0)"
rollout TischFreigeben -Freigabe "$fingerabdruck"
rollout TischFreigeben -Freigabe "$fingerabdruck"
[[ "$(sql -c 'select not exists ((select * from test_rollout.guthaben except all select * from public.spielstaende)
   union all (select * from public.spielstaende except all select * from test_rollout.guthaben))')" == t ]]

abbruch 'fehlt ein erfolgreicher Lauf' Abnahme -WarteSekunden 0
sql < tests/rollout/worker-altbestand.sql
rollout WorkerStart
rollout Abnahme -WarteSekunden 100
[[ "$(sql -c "select not exists (select from public.charwali_tischkommunikation where nachricht='Ablaufprobe')")" == t ]]
rollout WorkerStop
[[ "$(sql -c 'select bool_and(not active) from cron.job')" == t ]]
sql < tests/rollout/realtime.sql
echo 'PASS PowerShell-Rollout, atomare Fehlerfaelle, vollstaendige Guthaben, Archiv, Rechte, Publikation und drei echte Cronjobs'
