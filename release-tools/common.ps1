$ErrorActionPreference='Stop'
$payload=Join-Path $PSScriptRoot 'files\scripts'
. (Join-Path $payload 'TOMNY-CEF-UpdateCore.ps1')
. (Join-Path $payload 'TOMNY-CEF-UpdateCheck.ps1')
function Get-ReleasePatch([string]$Root,[switch]$Installed){
    $root=(Resolve-Path -LiteralPath $Root).Path.TrimEnd('\');Assert-UpdateRoot $root
    $m=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'manifest.json') -Raw|ConvertFrom-Json
    if($m.package -cne 'TOMNY CEF Builder 0.1.0 - GPLv3 Integration' -or $m.release_tag -cne 'v0.1.0'){throw 'Invalid patch identity'}
    $allowed=@(Get-UpdatePaths|Where-Object {$_ -ne 'TOMNY CEF Builder.exe'});$seen=@{}
    if(@($m.files).Count -ne $allowed.Count){throw 'Unexpected patch manifest size'}
    foreach($f in $m.files){
        if($f.path -cnotin $allowed -or $seen.ContainsKey($f.path) -or $f.sha256 -cnotmatch '^[a-f0-9]{64}$'){throw 'Invalid patch manifest entry'};$seen[$f.path]=$true
        $rel=$f.path.Replace('/','\');$src=Join-Path (Join-Path $PSScriptRoot 'files') $rel;$dst=Join-Path $root $rel
        Assert-UpdatePath $src;Assert-UpdatePath $dst
        if((Get-UpdateSha $src) -ne $f.sha256){throw "Patch hash mismatch: $rel"}
        if($src.EndsWith('.ps1')){Assert-UpdateParser $src}
        $expected=if($Installed){$f.sha256}else{$f.original_sha256}
        if($expected){if((Get-UpdateSha $dst) -ne $expected){throw "Base file differs: $rel"}}elseif(Test-Path -LiteralPath $dst){throw "New file exists: $rel"}
    }
    $exe=Join-Path $root 'TOMNY CEF Builder.exe';Assert-UpdatePath $exe
    Assert-SameUpdateVersion (Get-UpdateIdentity $root) '0.1.0'
    $info=[Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
    if($info.ProductName -ne 'TOMNY CEF Builder'){throw 'Unexpected executable product'}
    Assert-SameUpdateVersion $info.ProductVersion '0.1.0'
    if((Get-UpdateSha (Join-Path $PSScriptRoot 'LICENSE')) -ne $m.license_sha256 -or (Get-UpdateSha (Join-Path $PSScriptRoot 'NOTICE')) -ne $m.notice_sha256){throw 'License/notice hash mismatch'}
    Test-BuilderExecutable $root
    foreach($file in @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -File)+@(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'tests') -Filter '*.ps1' -File)){Assert-UpdateParser $file.FullName}
    [pscustomobject]@{Root=$root;Manifest=$m}
}
function Write-ReleaseManifest([string]$Directory,[string]$Version){
    $rows=@(Get-UpdatePaths|ForEach-Object {[pscustomobject]@{path=$_;sha256=Get-UpdateSha (Join-Path $Directory ($_.Replace('/','\')))}})
    [IO.File]::WriteAllText((Join-Path $Directory 'release-manifest.json'),(@{schema=1;version=$Version;files=$rows}|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
}
function New-BuilderReleaseZip([string]$Directory,[string]$Zip){
    Initialize-BuilderZip
    $archive=[IO.Compression.ZipFile]::Open($Zip,[IO.Compression.ZipArchiveMode]::Create)
    try{foreach($rel in @(Get-UpdatePaths)+@('release-manifest.json')){$null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,(Join-Path $Directory ($rel.Replace('/','\'))),$rel,[IO.Compression.CompressionLevel]::Optimal)}}finally{$archive.Dispose()}
}
function Test-BuilderFirstRun([string]$Directory){
    if(Test-Path -LiteralPath (Join-Path $Directory 'configs\build.json')){throw 'First-run test requires no workspace config'}
    $proc=Start-Process -FilePath (Join-Path $Directory 'TOMNY CEF Builder.exe') -ArgumentList '--first-run-self-test' -WorkingDirectory $Directory -PassThru
    try{
        if(-not $proc.WaitForExit(45000)){
            # Only the isolated, test-created launcher tree is stopped on a failed test.
            & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $proc.Id /T /F | Out-Host
            throw 'First-run window self-test timed out'
        }
        if($proc.ExitCode -ne 0){throw "First-run window self-test failed: $($proc.ExitCode)"}
        if(Test-Path -LiteralPath (Join-Path $Directory 'configs\build.json')){throw 'First-run self-test unexpectedly created workspace config'}
        Write-Host 'PASS: EXE first-run window opened and closed without workspace configuration.'
    }finally{$proc.Dispose()}
}

function Test-LicensePayload($p){
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    . (Join-Path $payload 'TOMNY-CEF-Brand.ps1')
    . (Join-Path $payload 'TOMNY-CEF-About.ps1')
    $expected=([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'LICENSE')) -replace "`r`n","`n").TrimEnd("`n")
    $notice=([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'NOTICE')) -replace "`r`n","`n").TrimEnd("`n")
    if(((Get-BuilderLicenseText) -replace "`r`n","`n") -cne $expected -or ((Get-BuilderLicenseNotice) -replace "`r`n","`n") -cne $notice){throw 'Embedded license text differs'}
    $form=New-BuilderLicenseDialog $payload
    try{$box=$form.Controls['LicenseText'];if(-not $box.ReadOnly -or -not $box.Multiline -or (($box.Text -replace "`r`n","`n") -cne ($notice+"`n`n"+$expected))){throw 'License dialog text mismatch'}}finally{$icon=$form.Tag;$form.Dispose();$icon.Dispose()}
    Write-Host 'PASS: full GPL text, notice, WinForms license controls.'
    $stage=Join-Path ([IO.Path]::GetTempPath()) ('TOMNY-license-test-'+[guid]::NewGuid().ToString('N'));$round=$stage+'-round';$zip=$stage+'.zip'
    [void][IO.Directory]::CreateDirectory((Join-Path $stage 'scripts'))
    try{
        foreach($f in $p.Manifest.files){$rel=$f.path.Replace('/','\');[IO.File]::Copy((Join-Path (Join-Path $PSScriptRoot 'files') $rel),(Join-Path $stage $rel),$false)}
        [IO.File]::Copy((Join-Path $p.Root 'TOMNY CEF Builder.exe'),(Join-Path $stage 'TOMNY CEF Builder.exe'),$false)
        Write-ReleaseManifest $stage 'v0.1.0';New-BuilderReleaseZip $stage $zip
        $null=Expand-BuilderRelease $zip (Get-UpdateSha $zip) 'v0.1.0' $round
        Test-BuilderExecutable $round;Test-BuilderFirstRun $round
        $old=Join-Path $stage 'license-fixture-old.txt';$new=Join-Path $stage 'license-fixture-new.txt';$target=Join-Path $stage 'license-fixture-target.txt'
        [IO.File]::WriteAllText($old,'original');[IO.File]::WriteAllText($new,'replacement');[IO.File]::Copy($old,$target,$false)
        $oldHash=Get-UpdateSha $old;$newHash=Get-UpdateSha $new
        Set-LicenseFile $new $target $newHash;Set-LicenseFile $old $target $oldHash
        if((Get-UpdateSha $target) -ne $oldHash){throw 'Isolated license rollback mismatch'}
        $rejected=$false;try{Set-LicenseFile $new $target ('0'*64)}catch{$rejected=$true}
        if(-not $rejected -or (Get-UpdateSha $target) -ne $oldHash){throw 'Bad hash changed fixture'}
        Write-Host 'PASS: isolated atomic replacement, restore and wrong hash refusal.'
        Write-Host 'PASS: unchanged updater ZIP format and first-run self-test.'
    }finally{foreach($item in @($stage,$round,$zip)){if(Test-Path -LiteralPath $item){Remove-Item -LiteralPath $item -Recurse -Force}}}
}
function Set-LicenseFile([string]$Source,[string]$Target,[string]$Hash){
    $tmp=$Target+'.license-'+[guid]::NewGuid().ToString('N')
    try{[IO.File]::Copy($Source,$tmp,$false);if((Get-UpdateSha $tmp) -ne $Hash){throw 'License staged hash mismatch'};[IO.File]::Replace($tmp,$Target,[NullString]::Value);if((Get-UpdateSha $Target) -ne $Hash){throw 'License installed hash mismatch'}}finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}}
}
