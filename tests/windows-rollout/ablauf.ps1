param([switch]$NurWiederherstellung, [switch]$MitTls, [switch]$OhneCa, [string]$Backup = $env:CHARWALI_TEST_BACKUP)
$ErrorActionPreference = 'Stop'
$parameter = @{
    Backup = $Backup
    DockerImage = $env:CHARWALI_TEST_DOCKER_IMAGE
    NurWiederherstellung = $NurWiederherstellung
}
if ($MitTls -or $OhneCa) {
    $parameter.OnlineProjekt = $env:CHARWALI_TEST_PROJECT
    $parameter.DbPasswort = ConvertTo-SecureString $env:CHARWALI_TEST_DB_PASSWORD -AsPlainText -Force
}
if ($MitTls) { $parameter.TlsCa = $env:CHARWALI_TEST_CA }
& "$PSScriptRoot/../../scripts/veroeffentlichung/Test-CharwaliWindowsRollout.ps1" @parameter
