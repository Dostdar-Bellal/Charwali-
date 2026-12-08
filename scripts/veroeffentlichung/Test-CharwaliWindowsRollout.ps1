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
    [string]$SupabaseContainer = 'supabase_db_Charwali-Online-Test',
    [switch]$NurWiederherstellung,
    [switch]$GuthabenPruefsummeAusgeben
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
if (-not (Test-Path -LiteralPath $Backup -PathType Leaf)) { throw 'Sicherungsdatei fehlt.' }
$backupPath = (Resolve-Path -LiteralPath $Backup).Path
. (Join-Path $PSScriptRoot 'docker-werkzeuge.ps1')
. (Join-Path $PSScriptRoot 'restore-supabase.ps1')
$script:rolloutDocker = (Get-Command docker -CommandType Application -TotalCount 1).Source

$oldEncoding = $OutputEncoding
$OutputEncoding = New-Object Text.UTF8Encoding($false, $true)
$restore = $null
try {
    $imageId = Get-RestoreImageId $RestoreImage $SupabaseContainer
    if ($imageId -cnotmatch '^sha256:[0-9a-f]{64}$') { throw 'Keine eindeutige lokale Image-ID ermittelt.' }
    $dockerName = 'charwali-restore-' + [Guid]::NewGuid().ToString('N')
    $startArgs = @('run','--rm','-d','--name',$dockerName,'--network','none','--pull','never',
        '--no-healthcheck','--label','io.charwali.restore=isolated','--tmpfs','/tmp','--tmpfs','/var/lib/postgresql/data',
        '--entrypoint','sleep',$imageId,'2147483647')
    Invoke-RolloutDocker -Argumente $startArgs | Out-Null
    $restore = $dockerName
    Send-RolloutFile $backupPath $restore /tmp/charwali.dump
    $toc = Invoke-RolloutDocker -Argumente @('exec','-e','LC_ALL=C',$restore,'pg_restore','-l','/tmp/charwali.dump')
    $erweiterungen = @(foreach ($zeile in $toc) {
        if ($zeile -cmatch '^\s*\d+;\s+\d+\s+\d+\s+EXTENSION\s+-\s+(\S+)\s*$') { $Matches[1] }
    })
    $vorhanden = Invoke-RolloutDocker -Argumente @('exec',$restore,'sh','-ec',
        'for f in $(pg_config --sharedir)/extension/*.control; do basename $f .control; done')
    $fehlend = @($erweiterungen | Where-Object { $_ -cnotin $vorhanden })
    if ($fehlend) { throw "Fehlende Erweiterungen im lokalen Restore-Image: $($fehlend -join ', ')" }
    Write-Host "Archiv-Erweiterungen: $($erweiterungen -join ', ')"
    Initialize-RestoreServer $restore $erweiterungen
    $db = @('exec','-i',$restore,'psql','-X','--no-password','-h','127.0.0.1','-U','postgres','-v','ON_ERROR_STOP=1','-qAt')
    $version = Invoke-RolloutDocker -Argumente ($db + @('-d','postgres','-c','show server_version_num'))
    if ($version -notmatch '^17[0-9]{4}$') { throw 'Fuer den Wiederherstellungstest wird PostgreSQL 17 erwartet.' }

    $restoreArgs = @('--no-password','-h','127.0.0.1','-U','postgres','-d','charwali_backup_test','/tmp/charwali.dump')
    Add-RestoreEventTriggerOwners $restore $db $toc
    Test-RestoreSchema $restore $db $restoreArgs
    Invoke-RolloutDocker -Argumente ($db + @('-d','postgres','-c','create database charwali_backup_test template template0'))
    Invoke-RolloutDocker -Argumente (@('exec',$restore,'pg_restore','--exit-on-error','--single-transaction') + $restoreArgs)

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

if ($GuthabenPruefsummeAusgeben) {
    Write-Host "Guthabenpruefsumme der wiederhergestellten Sicherung: $fingerabdruck"
}
