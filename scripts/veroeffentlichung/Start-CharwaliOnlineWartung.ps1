[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9]{20}$')][string]$OnlineProjekt = 'usgmhzenfqiytukdoruu',
    [ValidatePattern('^aws-[0-9]+-[a-z0-9-]+\.pooler\.supabase\.com$')][string]$SessionPooler = 'aws-1-eu-central-1.pooler.supabase.com',
    [string]$Backup = (Join-Path $env:USERPROFILE 'Charwali-Backup/charwali-online-vor-veroeffentlichung-neu.dump'),
    [string]$TlsCa = (Join-Path ([Environment]::GetFolderPath('Desktop')) 'prod-ca-2021.crt')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
foreach ($datei in @($Backup,$TlsCa)) {
    if (-not (Test-Path -LiteralPath $datei -PathType Leaf) -or (Get-Item -LiteralPath $datei).Length -eq 0) {
        throw "Erforderliche Datei fehlt oder ist leer: $datei"
    }
}

Write-Host "Wartungsziel $OnlineProjekt ueber $SessionPooler auf Port 5432."
Write-Host 'Im Supabase-Dashboard: Data API und oeffentliche Registrierung aus. Anwendungen und externe Schreiber pausiert.'
Write-Host 'Bestaetige auch die bereits gepruefte Sicherung und den erfolgreichen frueheren Guthabenabgleich.'
if ((Read-Host 'Bestaetigung WARTUNG') -cne 'WARTUNG') { throw 'Wartungsfenster nicht bestaetigt.' }

$ziel = @{
    Docker = $true
    DbHost = $SessionPooler
    DbPort = 5432
    OnlineProjekt = $OnlineProjekt
    DbUser = "postgres.$OnlineProjekt"
    TlsCa = $TlsCa
    Backup = $Backup
    DbPasswort = (Read-Host 'Supabase-Datenbankpasswort' -AsSecureString)
}
$skript = Join-Path $PSScriptRoot 'Start-CharwaliRollout.ps1'
try {
    $neu = Join-Path (Split-Path -Parent (Resolve-Path -LiteralPath $Backup).Path) ('charwali-v2-' + [Guid]::NewGuid().ToString('N') + '.dump')
    $vorpruefung = & $skript @ziel -Phase RolloutVorpruefung -NeueSicherung $neu
    if (-not (Test-Path -LiteralPath $neu -PathType Leaf)) { throw 'Neue Sicherung fehlt.' }
    $ziel.Backup = $neu
    $ausgang = @($vorpruefung | Where-Object { $_ -cmatch '^CHARWALI_AUSGANG [0-9a-f]{64} [0-9a-f]{64} [0-9a-f]{64}$' })
    if ($ausgang.Count -ne 1) { throw 'Eindeutiger Ausgangsbestand konnte nicht ermittelt werden.' }
    $bestand = $ausgang[0] -split ' '
    Write-Host 'Vorpruefung bestanden: 6 Guthaben, 470 Token, 5 Tische und keine installierten Migrationen.'

    & $skript @ziel -WartungsfensterBestaetigt -Phase CronEinrichten
    & $skript @ziel -WartungsfensterBestaetigt -Phase Migrieren `
        -ErwartetesGuthaben $bestand[1] -ErwarteteKonten $bestand[2] -ErwarteteProfile $bestand[3]

    $tischpruefung = & $skript @ziel -Phase TischPruefen
    $tischwert = @($tischpruefung | Where-Object { $_ -cmatch '^CHARWALI_TISCHFREIGABE [0-9a-f]{64}$' })
    if ($tischwert.Count -ne 1) { throw 'Eindeutige Tischfreigabe-Pruefsumme fehlt.' }
    $pruefsumme = ($tischwert[0] -split ' ')[1]
    Write-Host "Erkannte Freigabe-Pruefsumme: $pruefsumme"
    & $skript @ziel -WartungsfensterBestaetigt -Phase TischFreigeben -Freigabe $pruefsumme
    & $skript @ziel -WartungsfensterBestaetigt -Phase WorkerStart
    & $skript @ziel -Phase Abnahme
    & $skript @ziel -Phase Pruefen -ErwartetesGuthaben $bestand[1]
    Write-Host 'Online-Wartung abgeschlossen. Konten, Profile und Guthaben wurden geprueft. Geschuetzte Preview separat abnehmen.'
} finally {
    $ziel.DbPasswort.Dispose()
    $ziel.Remove('DbPasswort')
}
