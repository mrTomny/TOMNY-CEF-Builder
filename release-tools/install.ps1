param([Parameter(Mandatory=$true)][string]$Root)
. (Join-Path $PSScriptRoot 'common.ps1')
$p=Get-ReleasePatch $Root;Assert-UpdateIdle $p.Root;Test-LicensePayload $p
$gate=[IO.File]::Open((Join-Path $p.Root '.builder-update.lock'),'OpenOrCreate','ReadWrite','None')
try{
    Assert-UpdateIdle $p.Root;$p=Get-ReleasePatch $p.Root
    $f=@($p.Manifest.files|Where-Object {$_.path -ceq 'scripts/TOMNY-CEF-About.ps1'})[0]
    $target=Join-Path $p.Root 'scripts\TOMNY-CEF-About.ps1';$source=Join-Path $payload 'TOMNY-CEF-About.ps1'
    $parent=Join-Path $p.Root '.builder-license-backups';Assert-UpdatePath $parent
    $backup=Join-Path $parent ((Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($backup);$old=Join-Path $backup 'TOMNY-CEF-About.ps1';[IO.File]::Copy($target,$old,$false)
    if((Get-UpdateSha $old) -ne $f.original_sha256){throw 'Backup mismatch'}
    $journal=[pscustomobject]@{package=$p.Manifest.package;root=$p.Root;old=$f.original_sha256;new=$f.sha256;state='prepared'};$jp=Join-Path $backup 'journal.json';Write-UpdateJournal $jp $journal
    try{Set-LicenseFile $source $target $f.sha256;$journal.state='installed';Write-UpdateJournal $jp $journal}
    catch{if((Get-UpdateSha $target) -eq $f.sha256){Set-LicenseFile $old $target $f.original_sha256};throw}
    Write-Host "PASS: GPL integrated. EXE unchanged. Backup: $backup"
}finally{$gate.Dispose()}
