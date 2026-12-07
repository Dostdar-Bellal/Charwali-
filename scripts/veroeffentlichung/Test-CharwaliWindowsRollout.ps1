[CmdletBinding()]
param(
    [string]$Backup = (Join-Path $env:USERPROFILE 'Charwali-Backup/charwali-online-vor-veroeffentlichung-neu.dump'),
    [string]$OnlineProjekt,
    [string]$DbHost,
    [ValidateRange(1,65535)][int]$DbPort = 5432,
    [string]$TlsCa,
    [Security.SecureString]$DbPasswort,
    [string]$DockerImage = 'postgres:17',
    [string]$RestoreImage,
    [switch]$NurWiederherstellung
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (-not $NurWiederherstellung) {
    if ($OnlineProjekt -cnotmatch '^[a-z0-9]{20}$') { throw 'Supabase-Projektreferenz angeben.' }
    if (-not $DbHost) { $DbHost = "db.$OnlineProjekt.supabase.co" }
    if ($DbHost -ceq "db.$OnlineProjekt.supabase.co") { $DbUser = 'postgres' }
    elseif ($DbHost -cmatch '^aws-[0-9]+-[a-z0-9-]+\.pooler\.supabase\.com$' -and $DbPort -eq 5432) {
        $DbUser = "postgres.$OnlineProjekt"
    } else { throw 'Direkte Projektadresse oder Session-Pooler auf Port 5432 angeben.' }
}
if (-not $RestoreImage) { $RestoreImage = $DockerImage }
if (-not (Test-Path -LiteralPath $Backup -PathType Leaf)) { throw 'Sicherungsdatei fehlt.' }
$backupPath = (Resolve-Path -LiteralPath $Backup).Path
. (Join-Path $PSScriptRoot 'docker-werkzeuge.ps1')
$script:rolloutDocker = (Get-Command docker -CommandType Application -TotalCount 1).Source

$oldEncoding = $OutputEncoding
$OutputEncoding = New-Object Text.UTF8Encoding($false, $true)
$restore = $null
try {
    $dockerName = 'charwali-restore-' + [Guid]::NewGuid().ToString('N')
    # Fresh cluster in RAM, with no network or access to existing Docker volumes.
    $startArgs = @('run','--rm','-d','--name',$dockerName,'--network','none',
        '--tmpfs','/var/lib/postgresql/data','--tmpfs','/tmp','-e','PGDATA=/var/lib/postgresql/data',
        '-e','POSTGRES_HOST_AUTH_METHOD=trust',$RestoreImage,'-c','listen_addresses=127.0.0.1')
    Invoke-RolloutDocker -Argumente $startArgs | Out-Null
    $restore = $dockerName
    $db = @('exec','-i',$restore,'psql','-X','--no-password','-h','127.0.0.1','-U','postgres','-v','ON_ERROR_STOP=1','-qAt')
    $bereit = $false
    for ($i = 0; $i -lt 60; $i++) {
        $test = & $script:rolloutDocker exec $restore pg_isready -q -h 127.0.0.1 -U postgres 2>$null
        if ($LASTEXITCODE -eq 0) { $bereit = $true; break }
        Start-Sleep -Seconds 1
    }
    if (-not $bereit) { throw 'Der isolierte PostgreSQL-Container wurde nicht bereit.' }
    $version = Invoke-RolloutDocker -Argumente ($db + @('-d','postgres','-c','show server_version_num'))
    if ($version -notmatch '^17[0-9]{4}$') { throw 'Fuer den Wiederherstellungstest wird PostgreSQL 17 erwartet.' }

    $rollen = @'
do $$
declare rolle text;
begin
  foreach rolle in array array['anon','authenticated','service_role','authenticator','dashboard_user',
    'supabase_admin','supabase_auth_admin','supabase_storage_admin','supabase_realtime_admin',
    'supabase_functions_admin','supabase_read_only_user','supabase_replication_admin','supabase_etl_admin','pgbouncer']
  loop
    if not exists (select from pg_roles where rolname=rolle) then
      execute format('create role %I nologin',rolle);
    end if;
  end loop;
end
$$;
create database charwali_backup_test template template0;
'@
    Invoke-RolloutDocker -Argumente ($db + @('-d','postgres','-f','-')) -Eingabe $rollen
    Send-RolloutFile $backupPath $restore /tmp/charwali.dump
    Invoke-RolloutDocker -Argumente @('exec',$restore,'pg_restore','-l','/tmp/charwali.dump') | Out-Null
    Invoke-RolloutDocker -Argumente @('exec',$restore,'pg_restore','--exit-on-error','--single-transaction',
        '--no-owner','--no-acl','--no-tablespaces','--no-password','-h','127.0.0.1','-U','postgres',
        '-d','charwali_backup_test','/tmp/charwali.dump')

    $pruefung = @'
begin isolation level repeatable read read only;
set local timezone = 'UTC';
set local datestyle = 'ISO, YMD';
set local row_security = off;
do $$begin
  if (select count(*) from public.spielstaende) <> 6 or
     (select sum((spielstand->>'token')::integer) from public.spielstaende) is distinct from 470::bigint or
     (select count(*) from public.charwali_tische) <> 5
  then raise exception 'Sicherung entspricht nicht dem erwarteten Altbestand (6 Guthaben, 470 Token, 5 Tische).';
  end if;
end$$;
select encode(sha256(convert_to(jsonb_agg(to_jsonb(s) order by s.id)::text,'UTF8')),'hex') from public.spielstaende s;
commit;
'@
    $fingerabdruck = Invoke-RolloutDocker -Argumente ($db + @('-d','charwali_backup_test','-f','-')) -Eingabe $pruefung
    if ($fingerabdruck -cnotmatch '^[0-9a-f]{64}$') { throw 'Der wiederhergestellte Guthabenbestand konnte nicht geprueft werden.' }
    Write-Host 'Restore bestanden: PostgreSQL 17, 6 Guthaben, 470 Token, 5 Tische.'
} finally {
    if ($restore) { Remove-RolloutContainer $restore }
    $OutputEncoding = $oldEncoding
}
if (-not $NurWiederherstellung) {
    $parameter = @{
        Phase = 'Pruefen'
        Docker = $true
        DockerImage = $DockerImage
        DbHost = $DbHost
        DbPort = $DbPort
        DbUser = $DbUser
        OnlineProjekt = $OnlineProjekt
        ErwartetesGuthaben = $fingerabdruck
    }
    if ($TlsCa) { $parameter.TlsCa = $TlsCa }
    if ($DbPasswort) { $parameter.DbPasswort = $DbPasswort }
    & (Join-Path $PSScriptRoot 'Start-CharwaliRollout.ps1') @parameter
}
