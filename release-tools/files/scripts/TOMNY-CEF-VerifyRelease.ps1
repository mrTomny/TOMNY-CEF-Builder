param([Parameter(Mandatory=$true)][string]$Root,[Parameter(Mandatory=$true)][string]$Name)
$ErrorActionPreference='Stop'
$python=Join-Path $Root 'chromium_git\chromium\src\third_party\cpython3\host\bin\python3.exe'
& $python -B (Join-Path $PSScriptRoot 'TOMNY-CEF-VerifyRelease.py') --root $Root --name $Name
if($LASTEXITCODE -ne 0){throw "Release verification failed: $LASTEXITCODE"}
