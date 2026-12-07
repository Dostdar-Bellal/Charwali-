function Invoke-RolloutDocker {
    param([Parameter(Mandatory)][string[]]$Argumente, [string]$Eingabe)
    if ($PSBoundParameters.ContainsKey('Eingabe')) {
        $Eingabe | & $script:rolloutDocker @Argumente
    } else {
        & $script:rolloutDocker @Argumente
    }
    if ($LASTEXITCODE -ne 0) { throw "Docker-Schritt '$($Argumente[0])' fehlgeschlagen (Code $LASTEXITCODE)." }
}

function Set-DockerPgPass {
    param([string]$Container, [string]$Server, [int]$Port, [string]$Db, [string]$Benutzer,
          [Security.SecureString]$Passwort)
    if (-not $Passwort) { $Passwort = Read-Host "Datenbankpasswort fuer $Benutzer@$Server" -AsSecureString }
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Passwort)
    try {
        $klartext = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
        if (-not $klartext -or $klartext -match '[\r\n]') { throw 'Ein nichtleeres, einzeiliges Passwort ist erforderlich.' }
        $werte = @($Server, "$Port", $Db, $Benutzer, $klartext) | ForEach-Object {
            $_.Replace('\', '\\').Replace(':', '\:')
        }
        Invoke-RolloutDocker -Argumente @('exec','-i',$Container,'sh','-c','umask 077; tr -d ''\015'' > /tmp/charwali.pgpass') -Eingabe ($werte -join ':')
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    }
}

function Remove-RolloutContainer([string]$Name) {
    & $script:rolloutDocker rm -f -v $Name | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Warning "Temporaeren Container $Name in Docker Desktop kontrollieren." }
}

function Send-RolloutFile {
    param([string]$Quelle, [ValidatePattern('^charwali-(restore|pgclient)-[0-9a-f]{32}$')][string]$Container,
        [ValidateSet('/tmp/charwali.dump','/tmp/charwali-ca.pem')][string]$Ziel)
    # Windows PowerShell verarbeitet native Pipelines als Text. Das Archiv bytegenau streamen.
    $datei = [IO.File]::OpenRead($Quelle)
    $prozess = New-Object Diagnostics.Process
    try {
        $prozess.StartInfo.FileName = $script:rolloutDocker
        $prozess.StartInfo.Arguments = "exec -i $Container sh -c `"umask 077; cat > $Ziel`""
        $prozess.StartInfo.UseShellExecute = $false
        $prozess.StartInfo.RedirectStandardInput = $true
        if (-not $prozess.Start()) { throw 'Dateitransfer in Docker konnte nicht gestartet werden.' }
        try {
            $datei.CopyTo($prozess.StandardInput.BaseStream)
        } finally {
            $prozess.StandardInput.Close()
        }
        $prozess.WaitForExit()
        if ($prozess.ExitCode -ne 0) { throw 'Dateitransfer in Docker fehlgeschlagen.' }
    } finally {
        $datei.Dispose()
        $prozess.Dispose()
    }
}
