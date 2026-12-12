param([Parameter(Mandatory=$true)][string]$Root)
. (Join-Path $PSScriptRoot 'common.ps1')
$p=Get-ReleasePatch $Root;Assert-UpdateIdle $p.Root;Test-LicensePayload $p
Write-Host 'PASS: GPL integration preflight. No live files changed.'
