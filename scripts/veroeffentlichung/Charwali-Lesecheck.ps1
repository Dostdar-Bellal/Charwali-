$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$bin='C:\Program Files\PostgreSQL\17\bin'
$dir=Join-Path $env:USERPROFILE 'Charwali-Backup'
$ca=Join-Path ([Environment]::GetFolderPath('Desktop')) 'prod-ca-2021.crt'
$ziel=Join-Path $dir ('charwali-v2-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N')+'.dump')
$teil=$ziel+'.partial'
$server='aws-1-eu-central-1.pooler.supabase.com'
$projekt='usgmhzenfqiytukdoruu'
$verbindung=@('-h',$server,'-p','5432','-U',"postgres.$projekt",'-d','postgres','-w')
foreach($file in @($ca,"$bin\psql.exe","$bin\pg_dump.exe","$bin\pg_restore.exe")){
 if(!(Test-Path -LiteralPath $file -PathType Leaf)){throw "Fehlt: $file"}
}
if(!(Test-Path -LiteralPath $dir -PathType Container)){throw "Fehlt: $dir"}
$sql=@'
begin isolation level repeatable read read only;
set local search_path = pg_catalog, public, pg_temp;
set local row_security = off;
set local timezone = 'UTC';
set local datestyle = 'ISO, YMD';

do $guard$
begin
  if (select array_agg(version::text order by version) from supabase_migrations.schema_migrations)
      is distinct from array['202612010001','202612010002','202612020001','202612020002','202612030001','202612030002','202612030003','202612040001','202612040002','202612040003','202612050001','202612050002','202612050003','202612050004','202612050005','202612050006','202612050007','202612050008','202612050009','202612050010','202612050011','202612060001','202612060002','202612060003','202612060004','202612060005','202612060006','202612060007','202612060008','202612070001','202612070002'] then
    raise exception 'Charwali-Neu: Erwartet werden die 31 Originalversionen bis 202612070002. Update gestoppt.';
  end if;
  if to_regnamespace('charwali_konto') is not null then
    raise exception 'Kontoschema bereits vorhanden. Bestand vor Update klaeren.';
  end if;
end
$guard$;
select
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(s) order by s.id), '[]'::jsonb)::text,'UTF8')),'hex') from public.spielstaende s) as guthaben,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(u) order by u.id), '[]'::jsonb)::text,'UTF8')),'hex') from auth.users u) as konten,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(p) order by p.id), '[]'::jsonb)::text,'UTF8')),'hex') from public.charwali_profile p) as profile
\gset
\echo CHARWALI_AUSGANG :guthaben :konten :profile
rollback;

'@
$set=@{PGSSLMODE='verify-full';PGSSLROOTCERT=$ca;PGSERVICE=$null;PGHOSTADDR=$null;PGOPTIONS=$null;PGCONNECT_TIMEOUT='15';PGCLIENTENCODING='UTF8';PGGSSENCMODE='disable'}
$alt=@{}
$enc=$OutputEncoding
try {
 $OutputEncoding=New-Object System.Text.UTF8Encoding($false)
 foreach($key in $set.Keys){
   $alt[$key]=[Environment]::GetEnvironmentVariable($key)
   [Environment]::SetEnvironmentVariable($key,$set[$key])
 }
 Write-Host "Nur lesend: $projekt / $server"
 $passwort=$null
 try {
   $passwort=Read-Host -AsSecureString -Prompt 'Supabase-Datenbankpasswort'
   if(!$passwort -or $passwort.Length -eq 0){throw 'Kein Passwort eingegeben.'}
   $env:PGPASSWORD=[System.Net.NetworkCredential]::new('', $passwort).Password
   $r=$sql | & "$bin\psql.exe" -X -q -v ON_ERROR_STOP=1 @verbindung
   if($LASTEXITCODE -ne 0 -or @($r | Where-Object {$_ -cmatch '^CHARWALI_AUSGANG [a-f0-9]{64} [a-f0-9]{64} [a-f0-9]{64}$'}).Count -ne 1){throw 'Vorpruefung gestoppt. Keine neue Sicherung.'}
   Write-Host 'VORPRUEFUNG OK: 31 Originalversionen. Datensicherung startet.'
   & "$bin\pg_dump.exe" @verbindung -Fc --lock-wait-timeout=10000 -f $teil
   if($LASTEXITCODE -ne 0){throw 'Dump fehlgeschlagen. Keine .partial-Datei verwenden.'}
 } finally {
   Remove-Item -LiteralPath Env:PGPASSWORD -ErrorAction SilentlyContinue
   if($null -ne $passwort){$passwort.Dispose()}
 }
 $toc=& "$bin\pg_restore.exe" -l $teil
 if($LASTEXITCODE -ne 0){throw 'Archivverzeichnis nicht lesbar.'}
 foreach($table in @('auth users','public charwali_profile','public spielstaende')){
  if(!($toc -match " TABLE DATA $table ")){throw "Tabellendaten fehlen: $table"}
 }
 & "$bin\pg_restore.exe" --file=- $teil | Out-Null
 if($LASTEXITCODE -ne 0){throw 'Archiv nicht vollstaendig lesbar.'}
 $hash=(Get-FileHash -LiteralPath $teil -Algorithm SHA256).Hash
 [IO.File]::Move($teil,$ziel)
 Write-Host "SICHERUNG OK: $([IO.Path]::GetFileName($ziel)) / $((Get-Item -LiteralPath $ziel).Length) Bytes"
 Write-Host "SHA256 $hash"
} finally {
 $OutputEncoding=$enc
 foreach($key in $alt.Keys){[Environment]::SetEnvironmentVariable($key,$alt[$key])}
}
