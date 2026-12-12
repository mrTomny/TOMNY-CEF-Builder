param([Parameter(Mandatory=$true)][string]$Root,[Parameter(Mandatory=$true)][string]$Destination)
. (Join-Path $PSScriptRoot 'common.ps1')
$p=Get-ReleasePatch $Root -Installed;Assert-UpdateIdle $p.Root
$dest=[IO.Path]::GetFullPath($Destination);if(Test-Path -LiteralPath $dest){throw 'Destination must not exist'}
$stage=Join-Path (Split-Path -Parent $dest) ('.tomny-rc-export-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory((Join-Path $stage 'scripts'))
try{foreach($rel in Get-UpdatePaths){[IO.File]::Copy((Join-Path $p.Root ($rel.Replace('/','\'))),(Join-Path $stage ($rel.Replace('/','\'))),$false)};Write-ReleaseManifest $stage 'v0.1.0';$null=Assert-UpdateTree $stage 'v0.1.0';Test-BuilderExecutable $stage;[IO.Directory]::Move($stage,$dest);Write-Host "PASS: portable folder $dest"}finally{if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force}}
