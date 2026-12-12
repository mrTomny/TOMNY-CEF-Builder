param([Parameter(Mandatory=$true)][string]$Root,[string]$Backup)
. (Join-Path $PSScriptRoot 'common.ps1')
$r=(Resolve-Path -LiteralPath $Root).Path.TrimEnd('\');Assert-UpdateRoot $r;Assert-UpdateIdle $r
$parent=Join-Path $r '.builder-license-backups';Assert-UpdatePath $parent
if(-not $Backup){$candidate=Get-ChildItem -LiteralPath $parent -Directory|Sort-Object Name -Descending|Where-Object {Test-Path -LiteralPath (Join-Path $_.FullName 'journal.json')}|Select-Object -First 1;if(-not $candidate){throw 'No GPL integration backup'};$Backup=$candidate.FullName}
$b=(Resolve-Path -LiteralPath $Backup).Path;Assert-UpdatePath $b
if((Split-Path -Parent $b) -ne $parent){throw 'Backup must be in .builder-license-backups'}
$j=Get-Content -LiteralPath (Join-Path $b 'journal.json') -Raw|ConvertFrom-Json
$m=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'manifest.json') -Raw|ConvertFrom-Json;$f=@($m.files|Where-Object {$_.path -ceq 'scripts/TOMNY-CEF-About.ps1'})[0]
if($j.root -ne $r -or $j.package -cne $m.package -or $j.old -cne $f.original_sha256 -or $j.new -cne $f.sha256 -or $j.state -notin @('installed','prepared')){throw 'Wrong backup journal'}
$target=Join-Path $r 'scripts\TOMNY-CEF-About.ps1';$old=Join-Path $b 'TOMNY-CEF-About.ps1';Assert-UpdatePath $target;Assert-UpdatePath $old
$gate=[IO.File]::Open((Join-Path $r '.builder-update.lock'),'OpenOrCreate','ReadWrite','None')
try{Assert-UpdateIdle $r;if((Get-UpdateSha $old) -ne $j.old -or (Get-UpdateSha $target) -ne $j.new){throw 'Files changed since integration; rollback refused'};Set-LicenseFile $old $target $j.old;$j.state='rolled-back';Write-UpdateJournal (Join-Path $b 'journal.json') $j;Write-Host 'PASS: original About restored.'}finally{$gate.Dispose()}
