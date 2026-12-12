[CmdletBinding()]
param(
    [ValidateSet('Update31','UpdateVorpruefung','RolloutVorpruefung','Pruefen','CronEinrichten','Migrieren','TischPruefen','TischFreigeben','WorkerStart','WorkerStop','Abnahme')]
    [string]$Phase = 'Pruefen',
    [Parameter(Mandatory)][string]$DbHost,
    [ValidateRange(1,65535)][int]$DbPort = 5432,
    [ValidatePattern('^[a-zA-Z0-9_]+$')][string]$Datenbank = 'postgres',
    [ValidatePattern('^[a-zA-Z0-9_.-]+$')][string]$DbUser = 'postgres',
    [string]$OnlineProjekt,
    [switch]$Isoliert,
    [switch]$WartungsfensterBestaetigt,
    [string]$Backup,
    [string]$NeueSicherung,
    [ValidatePattern('^[0-9a-f]{64}$')][string]$Freigabe,
    [ValidateRange(0,600)][int]$WarteSekunden = 90,
    [switch]$Docker,
    [string]$DockerImage = 'postgres:17',
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]*$')][string]$LokalerDbContainer,
    [string]$TlsCa,
    [Security.SecureString]$DbPasswort,
    [ValidatePattern('^[0-9a-f]{64}$')][string]$ErwartetesGuthaben,
    [ValidatePattern('^[0-9a-f]{64}$')][string]$ErwarteteKonten,
    [ValidatePattern('^[0-9a-f]{64}$')][string]$ErwarteteProfile,
    [ValidatePattern('^[0-9a-f]{64}$')][string]$ErwarteterSpielstand
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$readOnly = $Phase -in @('UpdateVorpruefung','RolloutVorpruefung','Pruefen','TischPruefen','Abnahme')
foreach ($name in @('PGSERVICE','PGHOSTADDR','PGOPTIONS')) {
    if ([Environment]::GetEnvironmentVariable($name)) { throw "$name darf fuer diesen Lauf nicht gesetzt sein." }
}
if ($Isoliert) {
    if ($DbHost -notin @('127.0.0.1','::1') -or $OnlineProjekt) {
        throw 'Isolierte Tests erfordern einen expliziten Loopback-Host.'
    }
    $ssl = 'disable'
} else {
    if ($OnlineProjekt -cnotmatch '^[a-z0-9]{20}$') { throw 'Supabase-Projektreferenz angeben.' }
    $direkt = $DbHost -ceq "db.$OnlineProjekt.supabase.co" -and $DbUser -ceq 'postgres'
    $pooler = $DbHost -cmatch '^aws-[0-9]+-[a-z0-9-]+\.pooler\.supabase\.com$' -and
        $DbUser -ceq "postgres.$OnlineProjekt" -and $DbPort -eq 5432
    if (-not ($direkt -or $pooler) -or $Datenbank -ne 'postgres') {
        throw 'Erwartet wird die direkte Projektadresse oder der Session-Pooler des angegebenen Projekts.'
    }
    $ssl = 'verify-full'
}
if (-not $readOnly -and -not $WartungsfensterBestaetigt) {
    throw 'Schreibende Phasen erfordern -WartungsfensterBestaetigt.'
}
if ($Phase -eq 'TischFreigeben' -and -not $Freigabe) { throw 'Die Pruefsumme aus TischPruefen ist erforderlich.' }
if ($Phase -ne 'TischFreigeben' -and $Freigabe) { throw 'Eine Pruefsumme ist nur bei TischFreigeben zulaessig.' }

if (($LokalerDbContainer -and -not ($Docker -and $Isoliert)) -or
    ($Docker -and $Isoliert -and -not $LokalerDbContainer)) {
    throw 'Fuer lokale Docker-Verbindungen ist ein expliziter Datenbankcontainer erforderlich.'
}
if ($ErwartetesGuthaben -and $Phase -notin @('Pruefen','Migrieren','Update31')) { throw 'Guthabenabgleich nur in Phase Pruefen oder Migrieren.' }
if (($ErwarteteKonten -or $ErwarteteProfile) -and
    ($Phase -notin @('Migrieren','Update31') -or -not ($ErwarteteKonten -and $ErwarteteProfile))) {
    throw 'Konten- und Profilpruefsumme gemeinsam und nur fuer Migrieren angeben.'
}
if ($Phase -eq 'Migrieren' -and -not $Isoliert -and -not $ErwartetesGuthaben) {
    throw 'Die Guthabenpruefsumme aus der verifizierten Sicherung ist fuer die Online-Migration erforderlich.'
}
if ($Phase -eq 'Update31' -and -not ($ErwartetesGuthaben -and $ErwarteteKonten -and $ErwarteteProfile -and $ErwarteterSpielstand)) {
    throw 'Update erfordert alle vier Pruefsummen.'
}
if (($TlsCa -or $DbPasswort) -and -not $Docker) { throw 'TlsCa und DbPasswort sind nur im Docker-Modus verfuegbar.' }
$backupPath = $null
if (-not $readOnly -and -not $Isoliert -and $Phase -ne 'WorkerStop') {
    if (-not $Backup -or -not (Test-Path -LiteralPath $Backup -PathType Leaf)) {
        throw 'Lesbares pg_dump-Archiv mit -Backup angeben.'
    }
    $backupPath = (Resolve-Path -LiteralPath $Backup).Path
}
if ($Docker) {
    . (Join-Path $PSScriptRoot 'docker-werkzeuge.ps1')
    $script:rolloutDocker = (Get-Command docker -CommandType Application -TotalCount 1).Source
} else {
    $psql = (Get-Command psql -CommandType Application -TotalCount 1).Source
}

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$utf8 = New-Object Text.UTF8Encoding($false, $true)
function Read-Utf8([string]$Path) {
    [IO.File]::ReadAllText($Path, $utf8).Replace("`r`n", "`n")
}
function Read-Sql([string]$Name) {
    Read-Utf8 (Join-Path $PSScriptRoot "$Name.sql")
}

$psqlArgs = @('-X','--no-password','--set=ON_ERROR_STOP=1','-h',$DbHost,'-p',"$DbPort",
    '-U',$DbUser,'-d',$Datenbank,'-f','-')
function Invoke-Db([string]$Sql, [switch]$Quiet) {
    $argumente = $psqlArgs
    if ($Quiet) { $argumente += '-qAt' }
    if ($Docker) {
        Invoke-RolloutDocker -Argumente ($dockerPsql + $argumente) -Eingabe $Sql
    } else {
        $Sql | & $psql @argumente
        if ($LASTEXITCODE -ne 0) { throw "psql beendet mit Code $LASTEXITCODE. Ablauf gestoppt." }
    }
}

$oldOutput = $OutputEncoding
$oldSsl = $env:PGSSLMODE
$oldEncoding = $env:PGCLIENTENCODING
$oldTimeout = $env:PGCONNECT_TIMEOUT
$OutputEncoding = $utf8
$env:PGSSLMODE = $ssl
$env:PGCLIENTENCODING = 'UTF8'
$env:PGCONNECT_TIMEOUT = '10'
$sessionSql = @'
set search_path = pg_catalog, public, pg_temp;
set row_security = off;
set timezone = 'UTC';
set datestyle = 'ISO, YMD';
set lock_timeout = '5s';
'@
$dockerClient = $null
try {
    if ($Docker) {
        $dockerName = 'charwali-pgclient-' + [Guid]::NewGuid().ToString('N')
        $startArgs = @('run','--rm','-d','--name',$dockerName,'--tmpfs','/tmp:mode=0700')
        if ($Isoliert) { $startArgs += @('--network',"container:$LokalerDbContainer") }
        Invoke-RolloutDocker -Argumente ($startArgs + @('--entrypoint','sleep',$DockerImage,'2147483647')) | Out-Null
        $dockerClient = $dockerName
        $dockerPsql = @('exec','-i','-e',"PGSSLMODE=$ssl",'-e','PGCLIENTENCODING=UTF8',
            '-e','PGCONNECT_TIMEOUT=10','-e','PGPASSFILE=/tmp/charwali.pgpass')
        if (-not $Isoliert) {
            . (Join-Path $PSScriptRoot 'docker-tls.ps1')
            $werkzeugPruefung = 'command -v psql >/dev/null'
            if ($backupPath) { $werkzeugPruefung += ' && command -v pg_restore >/dev/null' }
            try {
                Invoke-RolloutDocker -Argumente @('exec',$dockerClient,'sh','-ec',$werkzeugPruefung)
            } catch {
                throw 'Dem Docker-Client fehlen psql oder die fuer diese Phase erforderlichen Backup-Werkzeuge.'
            }
            $ca = Initialize-DockerRolloutTls $dockerClient $TlsCa
            $dockerPsql += @('-e',"PGSSLROOTCERT=$ca",'-e','PGGSSENCMODE=disable')
        }
        if ($DbPasswort -or -not $Isoliert) {
            Set-DockerPgPass $dockerClient $DbHost $DbPort $Datenbank $DbUser $DbPasswort
        }
        $dockerPsql += @($dockerClient,'psql')
    }
    if ($backupPath) {
        if ($Docker) {
            Send-RolloutFile $backupPath $dockerClient /tmp/charwali.dump
            Invoke-RolloutDocker -Argumente @('exec',$dockerClient,'pg_restore','-l','/tmp/charwali.dump') | Out-Null
        } else {
            & pg_restore -l $backupPath | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'pg_restore kann die Sicherung nicht lesen.' }
        }
        Write-Host ('Backup SHA256 ' + (Get-FileHash -LiteralPath $backupPath -Algorithm SHA256).Hash)
    }
    if ($Docker -and -not $Isoliert) {
        try {
            Invoke-Db 'begin read only; select 1; rollback;' -Quiet | Out-Null
        } catch {
            throw 'Die lesende TLS-Verbindungspruefung ist fehlgeschlagen. Die PostgreSQL-Meldung oben nennt den Grund. Bei Zeitlimit oder DNS-Fehler Host und Port des Session-Poolers im Dashboard pruefen.'
        }
    }
    switch ($Phase) {
        { $_ -in @('RolloutVorpruefung','UpdateVorpruefung') } {
            if ($Phase -eq 'UpdateVorpruefung') { Invoke-Db (Read-Sql 'update-vorpruefung') }
            else { Invoke-Db (Read-Sql 'vorpruefung') }
            if ($NeueSicherung) {
                if ($Isoliert -or -not $Docker -or (Test-Path -LiteralPath $NeueSicherung)) {
                    throw 'Neues, freies Sicherungsziel und Online-Docker-Client erforderlich.'
                }
                $dump = $dockerPsql[0..($dockerPsql.Length-2)] + @('pg_dump','-Fc','-w',
                    '-h',$DbHost,'-p',"$DbPort",'-U',$DbUser,'-d',$Datenbank,'-f','/tmp/v2.dump')
                Invoke-RolloutDocker -Argumente $dump
                Invoke-RolloutDocker -Argumente @('exec',$dockerClient,'pg_restore','-f','/dev/null','/tmp/v2.dump')
                $hash = (Invoke-RolloutDocker -Argumente @('exec',$dockerClient,'sha256sum','/tmp/v2.dump')) -split ' '
                Invoke-RolloutDocker -Argumente @('cp',"${dockerClient}:/tmp/v2.dump",$NeueSicherung)
                if ((Get-FileHash -LiteralPath $NeueSicherung -Algorithm SHA256).Hash -ne $hash[0]) {
                    throw 'Sicherung stimmt nach Kopie nicht ueberein.'
                }
                Write-Host "Neue Sicherung: $NeueSicherung SHA256 $($hash[0])"
            }
        }
        'Pruefen' {
            $pruefung = Read-Sql 'bestand-pruefen'
            if ($ErwartetesGuthaben) {
                $abgleich = (Read-Sql 'backup-guthaben').Replace('GUTHABEN_SHA256', $ErwartetesGuthaben)
                $pruefung = $pruefung.Replace('-- OPTIONALER_GUTHABENABGLEICH', $abgleich)
            }
            Invoke-Db $pruefung
        }
        'CronEinrichten' {
            Invoke-Db (@'
begin;
do $$
begin
  if not exists (select from pg_available_extensions where name='pg_cron')
    or current_setting('shared_preload_libraries') !~ '(^|[,[:space:]])pg_cron([,[:space:]]|$)'
  then raise exception 'pg_cron muss von der Plattform bereitgestellt und vorgeladen werden.'; end if;
end $$;
create extension if not exists pg_cron;
do $$
begin
  if current_setting('cron.database_name',true) is distinct from current_database()
    or current_setting('cron.log_run',true) is distinct from 'on'
  then raise exception 'pg_cron-Zieldatenbank oder Ausfuehrungsprotokoll falsch konfiguriert.'; end if;
end $$;
commit;
'@)
        }
        { $_ -in @('Migrieren','Update31') } {
            $update = $Phase -eq 'Update31'
            $directory = Join-Path $root 'supabase/migrations'
            $files = @(Get-ChildItem -LiteralPath $directory -Filter '*.sql' -File | Sort-Object Name)
            $manifest = @(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'migrationen.sha256'))
            if ($files.Count -ne 33 -or $manifest.Count -ne 33) { throw 'Genau 33 bekannte Migrationen erforderlich.' }
            $sql = New-Object 'System.Collections.Generic.List[string]'
            $sql.Add("begin;`n$sessionSql")
            if ($update) {
                $sql.Add(@'
select pg_advisory_xact_lock(1294483284,0);
lock table supabase_migrations.schema_migrations,
  auth.users,
  public.spielstaende,
  public.charwali_profile,
  public.charwali_spiele,
  public.charwali_tische,
  public.charwali_sitzplaetze,
  public.charwali_spieler_karten,
  public.charwali_ersatzwarteliste,
  public.charwali_spielabschluesse,
  public.charwali_gebuehrenbuchungen,
  public.charwali_trainingsraeume,
  public.charwali_trainingssitze,
  public.charwali_trainingsgewinne
  in share row exclusive mode nowait;
'@)
                $sql.Add((Read-Sql 'update-31'))
                $bestand = (Read-Sql 'update-bestand').Replace('SPIEL_SHA256',$ErwarteterSpielstand).Replace('GUTHABEN_SHA256',$ErwartetesGuthaben).Replace('KONTEN_SHA256',$ErwarteteKonten).Replace('PROFILE_SHA256',$ErwarteteProfile)
                $sql.Add($bestand)
            } else {
            $sql.Add((Read-Sql 'altbestand'))
            if ($ErwarteteKonten) {
                $sql.Add(@'
do $$
begin
  if not exists (select from pg_temp.charwali_identitaeten_vorher
    where konten='KONTEN_SHA256' and profile='PROFILE_SHA256')
  then raise exception 'Konten oder Profile weichen von der lesenden Vorpruefung ab.'; end if;
end $$;
'@.Replace('KONTEN_SHA256',$ErwarteteKonten).Replace('PROFILE_SHA256',$ErwarteteProfile))
            }
            if ($ErwartetesGuthaben) {
                $sql.Add((Read-Sql 'backup-guthaben').Replace('GUTHABEN_SHA256', $ErwartetesGuthaben))
            }
            $sql.Add(@'
create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (version text primary key);
lock table supabase_migrations.schema_migrations in share row exclusive mode nowait;
do $$
begin
  if exists (select from supabase_migrations.schema_migrations) then
    raise exception 'Migrationstabelle ist nicht leer. Dieser Ablauf ist fuer einen unversionierten Altbestand.';
  end if;
end $$;
alter table supabase_migrations.schema_migrations
  add column if not exists name text, add column if not exists statements text[];
'@)
            }
            $hasher = [Security.Cryptography.SHA256]::Create()
            try {
                for ($i = 0; $i -lt $files.Count; $i++) {
                    $file = $files[$i]
                    $source = Read-Utf8 $file.FullName
                    $hash = [BitConverter]::ToString($hasher.ComputeHash($utf8.GetBytes($source))).Replace('-','').ToLowerInvariant()
                    if ($manifest[$i] -cne "$hash  $($file.Name)" -or
                        $file.BaseName -cnotmatch '^(\d{12})_([a-z0-9_]+)$') {
                        throw "Migration fehlt, wurde veraendert oder steht in falscher Reihenfolge: $($file.Name)"
                    }
                    $version = $Matches[1]; $name = $Matches[2]
                    if ($update) {
                        if ($i -lt 31) { continue }
                        if ($version -cne (@('202612110001','202612120001')[$i-31])) { throw 'Falsche Updateversion.' }
                    }
                    # The original account migration is already transaction-free.
                    if ($version -eq '202612110001') { $source = "begin;`n$source`ncommit;" }
                    if ($source -cnotmatch '(?s)\Abegin;\n(.*)\ncommit;\s*\z') {
                        throw "Unerwartete Transaktionsgrenzen: $($file.Name)"
                    }
                    $body = $Matches[1]
                    $tag = '$charwali_rollout_' + $version + '$'
                    if ($body.Contains($tag)) { throw 'SQL-Delimiter kollidiert mit Migration.' }
                    $sql.Add("\echo $($file.Name)")
                    $sql.Add($body)
                    $sql.Add("insert into supabase_migrations.schema_migrations(version,name,statements) values ('$version','$name',array[$tag$body$tag]);")
                }
            } finally { $hasher.Dispose() }
            if ($update) {
                $sql.Add($bestand)
                $sql.Add(@'
do $$
begin
  if (select count(*) from supabase_migrations.schema_migrations) <> 33
    or charwali_konto.aktuelle_bedingungen() is distinct from '2026-12-13-v2'
  then raise exception 'Update unvollstaendig'; end if;
end $$;
'@)
            } else {
                $sql.Add((Read-Sql 'nach-migration'))
                $sql.Add((Read-Sql 'checks'))
            }
            $sql.Add('commit;')
            Invoke-Db ($sql -join "`n")
        }
        { $_ -in @('TischPruefen','TischFreigeben') } {
            $maintenance = Read-Utf8 (Join-Path $root 'supabase/wartung/202612070003_charwali_altblockaden_freigeben.sql')
            $marker = 'set local datestyle = ''ISO, YMD'';'
            if (-not $maintenance.Contains($marker)) { throw 'Unerwarteter Aufbau des Wartungsskripts.' }
            $walletLock = if ($Phase -eq 'TischFreigeben') {
                'lock table public.spielstaende, public.charwali_profile in share row exclusive mode nowait;'
            } else { '' }
            $guard = (Read-Sql 'checks') + "`n" + (Read-Sql 'guthaben-check') + @'

do $$
begin
  if exists (select from cron.job where jobname like 'charwali-%' and active) then
    raise exception 'CHARWALI-Worker muessen bis zur Tischfreigabe pausieren.';
  end if;
end $$;
'@
            $maintenance = $maintenance.Replace($marker, "$marker`n$walletLock`n$guard")
            if ($Freigabe) { $maintenance = "\set freigabe $Freigabe`n$maintenance" }
            Invoke-Db $maintenance
        }
        'WorkerStart' {
            Invoke-Db (("begin;`n$sessionSql`nlock table public.spielstaende, public.charwali_profile in share row exclusive mode nowait;`n") +
                (Read-Sql 'checks') + (Read-Sql 'guthaben-check') + (Read-Sql 'worker-start'))
        }
        'WorkerStop' {
            Invoke-Db ("begin;`n$sessionSql`n" + @'

select cron.alter_job(jobid,active=>false) from cron.job
where jobname in ('charwali-fristen','charwali-tischreserve','charwali-kommunikation-loeschen')
  and database=current_database() and username=current_user and active;
update charwali_rollout.guthaben set workerstart=null;
commit;
'@)
        }
        'Abnahme' {
            Invoke-Db ("begin read only;`n$sessionSql`n" + (Read-Sql 'checks') + (Read-Sql 'guthaben-check') + "commit;")
            $abnahme = Read-Sql 'abnahme'
            $ende = [DateTime]::UtcNow.AddSeconds($WarteSekunden)
            do {
                if ((Invoke-Db $abnahme -Quiet) -eq 'ok') {
                    Invoke-Db ("begin read only;`n$sessionSql`n" + (Read-Sql 'guthaben-check') + "commit;") -Quiet | Out-Null
                    Write-Host 'Drei aktive Worker mit protokolliertem Erfolg seit dem Start.'
                    return
                }
                if ([DateTime]::UtcNow -lt $ende) { Start-Sleep -Seconds 2 }
            } while ([DateTime]::UtcNow -lt $ende)
            throw 'Innerhalb der Frist fehlt ein erfolgreicher Lauf oder ein letzter Joblauf war fehlerhaft.'
        }
    }
} finally {
    if ($dockerClient) { Remove-RolloutContainer $dockerClient }
    $OutputEncoding = $oldOutput
    $env:PGSSLMODE = $oldSsl
    $env:PGCLIENTENCODING = $oldEncoding
    $env:PGCONNECT_TIMEOUT = $oldTimeout
}
