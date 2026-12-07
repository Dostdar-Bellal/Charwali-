param([switch]$NurWiederherstellung, [switch]$MitTls, [switch]$OhneCa, [switch]$Pooler, [switch]$FalscherHostname, [string]$Backup = $env:CHARWALI_TEST_BACKUP, [string]$RestoreImage)
$ErrorActionPreference = 'Stop'
$parameter = @{
    Backup = $Backup
    DockerImage = $env:CHARWALI_TEST_DOCKER_IMAGE
    SupabaseContainer = $env:CHARWALI_TEST_SOURCE
    NurWiederherstellung = $NurWiederherstellung
}
if ($MitTls -or $OhneCa -or $Pooler -or $FalscherHostname) {
    $parameter.OnlineProjekt = $env:CHARWALI_TEST_PROJECT
    $parameter.DbPasswort = ConvertTo-SecureString $env:CHARWALI_TEST_DB_PASSWORD -AsPlainText -Force
}
if ($RestoreImage) { $parameter.RestoreImage = $RestoreImage }
if ($Pooler) { $parameter.DbHost = 'aws-0-eu-central-1.pooler.supabase.com' }
if ($FalscherHostname) { $parameter.DbHost = 'aws-1-eu-central-1.pooler.supabase.com' }
if ($MitTls -or $FalscherHostname) { $parameter.TlsCa = $env:CHARWALI_TEST_CA }
& "$PSScriptRoot/../../scripts/veroeffentlichung/Test-CharwaliWindowsRollout.ps1" @parameter
