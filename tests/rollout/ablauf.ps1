$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot '../..'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('charwali-online-sequence-' + [Guid]::NewGuid().ToString('N'))
New-Item $tmp -ItemType Directory | Out-Null
try {
    Copy-Item (Join-Path $root 'scripts/veroeffentlichung/Start-CharwaliOnlineWartung.ps1') $tmp
    $backup = Join-Path $tmp 'backup.dump'
    $ca = Join-Path $tmp 'ca.crt'
    Set-Content $backup 'archive fixture'
    Set-Content $ca 'certificate fixture'
    Set-Content (Join-Path $tmp 'Start-CharwaliRollout.ps1') @'
param($Phase,$Docker,$DbHost,$DbPort,$OnlineProjekt,$DbUser,$TlsCa,$Backup,$DbPasswort,
    [switch]$WartungsfensterBestaetigt,$ErwartetesGuthaben,$ErwarteteKonten,$ErwarteteProfile,$Freigabe)
$global:sequence.Add($Phase)
if ($DbPasswort -isnot [Security.SecureString]) { throw 'Expected a securely acquired password.' }
if ($Phase -in @('CronEinrichten','Migrieren','TischFreigeben','WorkerStart') -and -not $WartungsfensterBestaetigt) {
    throw 'Missing maintenance approval.'
}
if ($Phase -eq $global:failureAt) { throw 'Injected phase error.' }
if ($Phase -eq 'RolloutVorpruefung') { "CHARWALI_AUSGANG $('a'*64) $('b'*64) $('c'*64)" }
if ($Phase -eq 'Migrieren' -and ($ErwartetesGuthaben -ne ('a'*64) -or $ErwarteteKonten -ne ('b'*64) -or $ErwarteteProfile -ne ('c'*64))) {
    throw 'Missing preflight checksums.'
}
if ($Phase -eq 'TischPruefen') { "CHARWALI_TISCHFREIGABE $('d'*64)" }
if ($Phase -eq 'TischFreigeben' -and $Freigabe -ne ('d'*64)) { throw 'Missing table checksum.' }
'@
    function Read-Host([string]$Prompt,[switch]$AsSecureString) {
        if ($AsSecureString) {
            $global:passwordPrompts++
            return ConvertTo-SecureString 'isolated-test-fixture' -AsPlainText -Force
        }
        if ($Prompt -like '*WARTUNG*') { return $global:wartung }
        throw 'Unexpected extra prompt.'
    }
    function Test-Sequence($erwartet, $fehler = '', $wartung = 'WARTUNG', [switch]$Abbruch) {
        $global:sequence = New-Object 'System.Collections.Generic.List[string]'
        $global:passwordPrompts = 0
        $global:failureAt = $fehler
        $global:wartung = $wartung
        $stopped = $false
        try { & (Join-Path $tmp 'Start-CharwaliOnlineWartung.ps1') -Backup $backup -TlsCa $ca }
        catch { $stopped = $true }
        if ($stopped -ne [bool]$Abbruch -or ($global:sequence -join ',') -cne $erwartet) {
            throw "Unexpected phase sequence: $($global:sequence -join ','); stopped: $stopped"
        }
        $promptCount = if ($wartung -eq 'WARTUNG') { 1 } else { 0 }
        if ($global:passwordPrompts -ne $promptCount) { throw 'Unexpected password prompt count.' }
    }
    Test-Sequence 'RolloutVorpruefung,CronEinrichten,Migrieren,TischPruefen,TischFreigeben,WorkerStart,Abnahme,Pruefen'
    Test-Sequence 'RolloutVorpruefung,CronEinrichten,Migrieren' -fehler Migrieren -Abbruch
    Test-Sequence 'RolloutVorpruefung,CronEinrichten,Migrieren,TischPruefen' -fehler TischPruefen -Abbruch
    Test-Sequence '' -wartung 'nein' -Abbruch
    Write-Host 'PASS Reihenfolge, einmalige verdeckte Passwortabfrage und Abbruch ohne Folgephase'
} finally {
    Remove-Item -Recurse -Force -LiteralPath $tmp
}
