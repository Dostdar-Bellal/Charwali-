param([switch]$NurWiederherstellung, [switch]$MitTls, [switch]$OhneCa, [string]$Backup = $env:CHARWALI_TEST_BACKUP, [string]$RestoreImage)
$ErrorActionPreference = 'Stop'
$parameter = @{
    Backup = $Backup
    DockerImage = $env:CHARWALI_TEST_DOCKER_IMAGE
    SupabaseContainer = $env:CHARWALI_TEST_SOURCE
    NurWiederherstellung = $NurWiederherstellung
}
if ($MitTls -or $OhneCa) {
    $parameter.OnlineProjekt = $env:CHARWALI_TEST_PROJECT
    $parameter.DbPasswort = ConvertTo-SecureString $env:CHARWALI_TEST_DB_PASSWORD -AsPlainText -Force
}
if ($RestoreImage) { $parameter.RestoreImage = $RestoreImage }
if ($MitTls) { $parameter.TlsCa = $env:CHARWALI_TEST_CA }
& "$PSScriptRoot/../../scripts/veroeffentlichung/Test-CharwaliWindowsRollout.ps1" @parameter
