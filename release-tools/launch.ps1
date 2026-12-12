param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
$r=(Resolve-Path -LiteralPath $Root).Path
$exe=Join-Path $r 'TOMNY CEF Builder.exe';if(-not(Test-Path -LiteralPath $exe -PathType Leaf)){throw 'Builder EXE missing'}
Start-Process -FilePath $exe -WorkingDirectory $r
Write-Host 'Launch requested. Verify Builder window.'
