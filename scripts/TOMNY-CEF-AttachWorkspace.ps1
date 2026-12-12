[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Root,[ValidateRange(1,2147483647)][int]$Jobs=4,[ValidateRange(1,100)][int]$CpuLimit=50,[ValidateRange(1,2147483647)][int]$ReserveRamGB=8,[ValidateRange(1,2147483647)][int]$ReserveDiskGB=32)
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\')
if($Root -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\.-]+$'){throw 'Prepared workspace requires an ASCII local path without spaces for Chromium command shell.'}
$src=Join-Path $Root 'chromium_git\chromium\src';$depot=Join-Path $Root 'depot_tools';$out=Join-Path $src 'out\Release_GN_x64'
foreach($p in @((Join-Path $out 'args.gn'),(Join-Path $out 'build.ninja'),(Join-Path $src 'cef\tools\make_distrib.py'),(Join-Path $src 'chrome\VERSION'),(Join-Path $depot 'autoninja.bat'),(Join-Path $src 'third_party\cpython3\host\bin\python3.exe'))){if(-not [IO.File]::Exists($p)){throw "Missing: $p"}}
$config=Join-Path $Root 'configs\build.json'
if([IO.File]::Exists($config)){throw 'Workspace already configured. No changes made.'}
function Revision($p){$v=& git.exe -C $p rev-parse HEAD;if($LASTEXITCODE -ne 0 -or $v -notmatch '^[a-f0-9]{40}$'){throw "Invalid Git checkout: $p"};return [string]$v}
$chromium=Revision $src;$cef=Revision (Join-Path $src 'cef');$depotCommit=Revision $depot
$v=Get-Content -LiteralPath (Join-Path $src 'chrome\VERSION') -Raw|ConvertFrom-StringData
$cfg=[ordered]@{root=$Root;parallel_jobs=$Jobs;cpu_limit_percent=$CpuLimit;min_free_ram_gb=$ReserveRamGB;min_free_disk_gb=$ReserveDiskGB;process_priority='BelowNormal';auto_clean=$false;cef_commit=$cef;chromium_checkout="refs/tags/$($v.MAJOR).$($v.MINOR).$($v.BUILD).$($v.PATCH)";chromium_commit=$chromium;cef_branch=[string]$v.BUILD;depot_tools_commit=$depotCommit;prepared_external=$true}
foreach($name in @('configs','state','logs','tests','releases')){[void][IO.Directory]::CreateDirectory((Join-Path $Root $name))}
$bytes=[Text.UTF8Encoding]::new($false).GetBytes(($cfg|ConvertTo-Json))
$fs=[IO.File]::Open($config,'CreateNew','Write','None');try{$fs.Write($bytes,0,$bytes.Length)}finally{$fs.Dispose()}
Write-Host "PASS: attached $Root. Existing outputs are not certified; compile before packaging."
