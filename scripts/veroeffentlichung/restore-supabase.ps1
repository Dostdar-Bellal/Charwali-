function Get-RestoreImageId([string]$Image, [string]$Quellcontainer) {
    if ($Image) {
        return Invoke-RolloutDocker -Argumente @('image','inspect','--format','{{.Id}}','--',$Image)
    }
    try {
        Invoke-RolloutDocker -Argumente @('container','inspect','--format','{{.Image}}','--',$Quellcontainer)
    } catch {
        throw "Supabase-Container '$Quellcontainer' nicht gefunden. -SupabaseContainer oder -RestoreImage angeben."
    }
}

function Initialize-RestoreServer([string]$Container, [string[]]$Erweiterungen) {
    # Use a blank cluster. Supabase entrypoint migrations would collide with schemas from the archive.
    Invoke-RolloutDocker -Argumente @('exec',$Container,'sh','-ec',
        'mkdir -m 700 /tmp/charwali-pg; chown postgres /tmp/charwali-pg')
    Invoke-RolloutDocker -Argumente @('exec','--user','postgres',$Container,'initdb',
        '-D','/tmp/charwali-pg','--username=postgres','--auth=trust','--locale=C','--encoding=UTF8') | Out-Null

    $preload = @($Erweiterungen | Where-Object { $_ -in @('pg_stat_statements','pgaudit','pg_cron',
        'pg_net','pgsodium','supabase_vault','timescaledb','pg_tle','pg_stat_monitor') })
    $konfiguration = @("listen_addresses = '127.0.0.1'", "unix_socket_directories = '/tmp'",
        "shared_preload_libraries = '$($preload -join ',')'", 'wal_level = logical',
        "cron.database_name = 'charwali_backup_test'", 'cron.launch_active_jobs = off',
        "pg_net.database_name = 'postgres'", 'timescaledb.max_background_workers = 0')
    if ('pgsodium' -in $preload -or 'supabase_vault' -in $preload) {
        Invoke-RolloutDocker -Argumente @('exec','--user','postgres',$Container,'sh','-ec',
            'umask 077; od -An -N32 -tx1 /dev/urandom | tr -d '' \n'' > /tmp/charwali-pg/local.key')
        # Docker tmpfs mounts are noexec. Only the key reader goes on the container layer.
        Invoke-RolloutDocker -Argumente @('exec','--user','root',$Container,'sh','-ec',
            'printf ''#!/bin/sh\ncat /tmp/charwali-pg/local.key\n'' > /charwali-restore-getkey; chmod 755 /charwali-restore-getkey')
        $konfiguration += @("pgsodium.getkey_script = '/charwali-restore-getkey'",
            "vault.getkey_script = '/charwali-restore-getkey'")
    }
    Invoke-RolloutDocker -Argumente @('exec','-i','--user','postgres',$Container,'sh','-ec',
        'cat >> /tmp/charwali-pg/postgresql.conf') -Eingabe ($konfiguration -join "`n")
    try {
        Invoke-RolloutDocker -Argumente @('exec','--user','postgres',$Container,'pg_ctl',
            '-D','/tmp/charwali-pg','-l','/tmp/charwali-pg/start.log','-w','-t','45','start') | Out-Null
    } catch {
        Invoke-RolloutDocker -Argumente @('exec',$Container,'tail','-25','/tmp/charwali-pg/start.log') | Write-Host
        throw 'Der isolierte PostgreSQL-Server konnte mit den benoetigten Erweiterungen nicht gestartet werden.'
    }
}

function Add-RestoreEventTriggerOwners {
    param([string]$Container, [string[]]$DbArgumente, [string[]]$Archivliste)
    $eintraege = @($Archivliste | Where-Object {
        $_ -cmatch '^\s*\d+;\s+\d+\s+\d+\s+EVENT TRIGGER\s+-\s+'
    })
    if ($eintraege.Count -eq 0) { return }

    if ($Container -cnotmatch '^charwali-restore-[0-9a-f]{32}$') {
        throw 'Event-Trigger-Eigentuemer erfordern einen temporaeren Restore-Container.'
    }
    $json = Invoke-RolloutDocker -Argumente @('container','inspect',$Container)
    $isolation = ($json -join "`n") | ConvertFrom-Json
    $portbindungen = $isolation.HostConfig.PortBindings
    if ($isolation.HostConfig.NetworkMode -cne 'none' -or
        $isolation.Config.Labels.'io.charwali.restore' -cne 'isolated' -or
        ($portbindungen -and @($portbindungen.PSObject.Properties).Count -gt 0)) {
        throw 'Der Restore-Container ist nicht als netzloser Testcontainer bestaetigt.'
    }

    # Inspect only event-trigger definitions here. The actual restore still uses the entire archive.
    Invoke-RolloutDocker -Argumente @('exec','-i',$Container,'sh','-ec',
        'cat > /tmp/charwali-event-triggers.list') -Eingabe ($eintraege -join "`n")
    $ddl = Invoke-RolloutDocker -Argumente @('exec',$Container,'pg_restore','--schema-only','--use-list',
        '/tmp/charwali-event-triggers.list','--file=-','/tmp/charwali.dump')
    $identifier = '"(?:[^"]|"")*"|[A-Za-z_][A-Za-z_0-9$]*'
    $ownerPattern = "(?m)^ALTER EVENT TRIGGER (?:$identifier) OWNER TO ($identifier);[ 	]*$"
    $zuordnungen = [regex]::Matches(($ddl -join "`n"), $ownerPattern)
    if ($zuordnungen.Count -ne $eintraege.Count) {
        throw 'Nicht alle archivierten Event-Trigger-Eigentuemer konnten bestimmt werden.'
    }
    $rollen = @(foreach ($zuordnung in $zuordnungen) {
        $name = $zuordnung.Groups[1].Value
        if ($name.StartsWith('"')) { $name.Substring(1, $name.Length - 2).Replace('""', '"') }
        else { $name.ToLowerInvariant() }
    })
    Add-RestoreRoles -DbArgumente $DbArgumente -Rollen @($rollen | Sort-Object -Unique -CaseSensitive) -EventTriggerOwners
    Write-Host "Event-Trigger-Eigentuemer vorbereitet ($($eintraege.Count) archivierte Trigger)."
}

function Add-RestoreRoles {
    param([string[]]$DbArgumente, [string[]]$Rollen, [switch]$EventTriggerOwners)
    if (-not $Rollen) { return }
    $werte = ($Rollen | ForEach-Object { "'" + $_.Replace("'", "''") + "'" }) -join ','
    $privilegiert = if ($EventTriggerOwners) { 'true' } else { 'false' }
    $sql = @'
set standard_conforming_strings = on;
do $$
declare rolle text;
begin
  foreach rolle in array array[__ROLLEN__]
  loop
    if not exists (select from pg_roles where rolname=rolle) then
      execute format('create role %I nologin',rolle);
    end if;
    if __EVENT_TRIGGER_OWNER__ and not exists (select from pg_roles where rolname=rolle and rolsuper) then
      execute format('alter role %I superuser nologin',rolle);
    end if;
  end loop;
end
$$;
'@
    Invoke-RolloutDocker -Argumente ($DbArgumente + @('-d','postgres','-f','-')) -Eingabe ($sql.Replace('__EVENT_TRIGGER_OWNER__',$privilegiert).Replace('__ROLLEN__',$werte))
}

function Test-RestoreSchema([string]$Container, [string[]]$DbArgumente, [string[]]$RestoreArgumente) {
    $schonErgaenzt = @()
    # pg_restore diagnoses all schema errors in a throwaway database. The actual restore stays atomic.
    for ($versuch = 0; $versuch -lt 8; $versuch++) {
        Invoke-RolloutDocker -Argumente ($DbArgumente + @('-d','postgres','-c','create database charwali_backup_test template template0'))
        $ErrorActionPreference = 'Continue'
        $meldung = @(& $script:rolloutDocker exec -e LC_ALL=C $Container pg_restore --schema-only @RestoreArgumente 2>&1)
        $status = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        Invoke-RolloutDocker -Argumente ($DbArgumente + @('-d','postgres','-c','drop database charwali_backup_test'))
        if ($status -eq 0) { return }
        $fehlendeRollen = @(foreach ($zeile in $meldung) {
            if ("$zeile" -cmatch 'ERROR:\s+role "(.+)" does not exist\s*$' -and $Matches[1] -cnotin $schonErgaenzt) {
                $Matches[1]
            }
        })
        if (-not $fehlendeRollen) {
            $meldung | Where-Object { "$_" -match 'ERROR:|^pg_restore: warning:' } |
                ForEach-Object { Write-Host "$_" }
            throw 'Die Schema-Pruefung des vollstaendigen Archivs ist fehlgeschlagen.'
        }
        $fehlendeRollen = @($fehlendeRollen | Sort-Object -Unique -CaseSensitive)
        Add-RestoreRoles $DbArgumente $fehlendeRollen
        $schonErgaenzt += $fehlendeRollen
    }
    throw 'Die archivierten Rollenvoraussetzungen konnten nicht vollstaendig aufgeloest werden.'
}
