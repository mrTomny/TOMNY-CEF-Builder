param([Parameter(Mandatory=$true)][string]$Root)
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'common.ps1')
$p=Get-ReleasePatch $Root -Installed;Test-LicensePayload $p
