param([Parameter(Mandatory=$true)][string]$Root,[Parameter(Mandatory=$true)][string]$Destination)
. (Join-Path $PSScriptRoot 'common.ps1')
$p=Get-ReleasePatch $Root -Installed;Assert-UpdateIdle $p.Root;Test-LicensePayload $p
$dest=[IO.Path]::GetFullPath($Destination);if(Test-Path -LiteralPath $dest){throw 'Destination directory must not exist'}
$stage=Join-Path ([IO.Path]::GetTempPath()) ('TOMNY-license-export-'+[guid]::NewGuid().ToString('N'));$round=$stage+'-round';$out=$stage+'-out'
try{
    & (Join-Path $PSScriptRoot 'export-portable.ps1') -Root $p.Root -Destination $stage|Out-Host
    [void][IO.Directory]::CreateDirectory($out);$zip=Join-Path $out 'TOMNY-CEF-Builder-win-x64.zip';New-BuilderReleaseZip $stage $zip;$hash=Get-UpdateSha $zip
    $null=Expand-BuilderRelease $zip $hash 'v0.1.0' $round;Test-BuilderExecutable $round;Test-BuilderFirstRun $round
    foreach($n in @('LICENSE','NOTICE')){[IO.File]::Copy((Join-Path $PSScriptRoot $n),(Join-Path $out $n),$false)}
    $source=Join-Path $out 'source-review';[void][IO.Directory]::CreateDirectory((Join-Path $source 'scripts'))
    foreach($f in $p.Manifest.files){$rel=$f.path.Replace('/','\');$target=Join-Path $source $rel;[IO.File]::Copy((Join-Path $p.Root $rel),$target,$false);if((Get-UpdateSha $target) -ne $f.sha256){throw "Source review hash mismatch: $rel"}}
    foreach($n in @('LICENSE','NOTICE','README.md')){[IO.File]::Copy((Join-Path $PSScriptRoot $n),(Join-Path $source $n),$false)}
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'documentation') -Destination (Join-Path $source 'documentation') -Recurse
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'documentation') -Destination (Join-Path $out 'documentation') -Recurse
    $tools=Join-Path $source 'release-tools';[void][IO.Directory]::CreateDirectory($tools)
    foreach($n in @('LICENSE','NOTICE','README.md','manifest.json','common.ps1','verify.ps1','install.ps1','launch.ps1','rollback.ps1','export-release.ps1','export-portable.ps1','files','documentation','tests','LOCAL_TESTS.txt')){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $n) -Destination (Join-Path $tools $n) -Recurse -ErrorAction Stop}
    $sourceZip=Join-Path $out 'TOMNY-CEF-Builder-0.1.0-source.zip';Initialize-BuilderZip;[IO.Compression.ZipFile]::CreateFromDirectory($source,$sourceZip,[IO.Compression.CompressionLevel]::Optimal,$false)
    $rows=foreach($n in @('TOMNY-CEF-Builder-win-x64.zip','TOMNY-CEF-Builder-0.1.0-source.zip','LICENSE','NOTICE')){(Get-UpdateSha (Join-Path $out $n))+'  '+$n}
    [IO.File]::WriteAllLines((Join-Path $out 'SHA256SUMS.txt'),[string[]]$rows)
    # Destination can be on a different volume; copy only after all assets have been built and checked.
    if(Test-Path -LiteralPath $dest){throw 'Destination appeared during export'};Copy-Item -LiteralPath $out -Destination $dest -Recurse -ErrorAction Stop
    foreach($n in @('TOMNY-CEF-Builder-win-x64.zip','TOMNY-CEF-Builder-0.1.0-source.zip','LICENSE','NOTICE','SHA256SUMS.txt')){if((Get-UpdateSha (Join-Path $dest $n)) -ne (Get-UpdateSha (Join-Path $out $n))){throw "Export hash mismatch: $n"}}
    Write-Host "PASS: GPL release assets exported to $dest. Not published."
}finally{foreach($d in @($stage,$round,$out)){if(Test-Path -LiteralPath $d){Remove-Item -LiteralPath $d -Recurse -Force}}}
