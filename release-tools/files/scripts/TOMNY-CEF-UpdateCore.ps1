# Shared release format. Only exact application paths may be changed.
$ErrorActionPreference='Stop'
function Initialize-BuilderZip {
    # Windows PowerShell 5.1 does not necessarily load the core ZIP assembly
    # when the FileSystem assembly alone is loaded. Load both explicitly.
    Add-Type -AssemblyName System.IO.Compression -ErrorAction Stop
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
}
function Get-UpdatePaths {
    @('TOMNY CEF Builder.exe',
    'scripts/Start-TOMNY-CEF-Builder.vbs',
    'scripts/TOMNY-CEF-About.ps1',
    'scripts/TOMNY-CEF-AcceptanceProcess.py',
    'scripts/TOMNY-CEF-AttachWorkspace.ps1',
    'scripts/TOMNY-CEF-Brand.ps1',
    'scripts/TOMNY-CEF-Build.ps1',
    'scripts/TOMNY-CEF-BuildLauncher.ps1',
    'scripts/TOMNY-CEF-Builder.ico',
    'scripts/TOMNY-CEF-CompilationTiming.ps1',
    'scripts/TOMNY-CEF-GnConfig.ps1',
    'scripts/TOMNY-CEF-GnConfig.py',
    'scripts/TOMNY-CEF-Launcher.cs',
    'scripts/TOMNY-CEF-Management.ps1',
    'scripts/TOMNY-CEF-Management.py',
    'scripts/TOMNY-CEF-MediaBuild.py',
    'scripts/TOMNY-CEF-Notify.ps1',
    'scripts/TOMNY-CEF-Release.py',
    'scripts/TOMNY-CEF-ReleaseOperation.py',
    'scripts/TOMNY-CEF-RuntimeAcceptance.py',
    'scripts/TOMNY-CEF-SdkRelease.py',
    'scripts/TOMNY-CEF-SourceManager.ps1',
    'scripts/TOMNY-CEF-SourceManager.py',
    'scripts/TOMNY-CEF-UiPoll.ps1',
    'scripts/TOMNY-CEF-UiSnapshot.ps1',
    'scripts/TOMNY-CEF-Universal.py',
    'scripts/TOMNY-CEF-UpdateCheck.ps1',
    'scripts/TOMNY-CEF-UpdateCore.ps1',
    'scripts/TOMNY-CEF-UpdateRunner.ps1',
    'scripts/TOMNY-CEF-VerifyRelease.ps1',
    'scripts/TOMNY-CEF-VerifyRelease.py')
}
function Get-UpdateSha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Assert-UpdatePath([string]$Path){
    if(Test-Path -LiteralPath $Path){if((Get-Item -LiteralPath $Path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Reparse point refused: $Path"}}
}
function Assert-UpdateIdle([string]$Root){
    # Conservative global guard: never update while any TOMNY operation or compiler is running.
    $active=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe' OR Name='python.exe' OR Name='python3.exe' OR Name='pythonw.exe'" -ErrorAction Stop | Where-Object {$_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match 'TOMNY-CEF-(Build\.ps1|ReleaseOperation\.py|Universal\.py|AcceptanceProcess\.py|Management\.ps1|GnConfig\.(ps1|py)|Notify\.ps1|SourceManager\.(ps1|py)|MediaBuild\.py|RuntimeAcceptance\.py|SdkRelease\.py|Release\.py|VerifyRelease\.(ps1|py)|AttachWorkspace\.ps1)'} )
    if($active.Count -or @(Get-Process -Name 'TOMNY CEF Builder',siso,ninja,lld-link,clang-cl,cefclient,cefsimple -ErrorAction SilentlyContinue).Count){throw 'Close all Builder windows and finish compilation / distribution operations first.'}
    $lock=Join-Path $Root 'state\background-test.lock'
    if(Test-Path -LiteralPath $lock){$f=[IO.File]::Open($lock,'Open','ReadWrite','None');$f.Dispose()}
}
function Assert-UpdateParser([string]$Path){
    $tokens=$null;$errors=$null
    $null=[System.Management.Automation.Language.Parser]::ParseFile($Path,[ref]$tokens,[ref]$errors)
    if(@($errors).Count){throw ('PowerShell parser: '+$Path+' '+($errors|Out-String))}
}
function Get-UpdateIdentity([string]$Root){
    $text=[IO.File]::ReadAllText((Join-Path $Root 'scripts\TOMNY-CEF-Brand.ps1'))
    if($text -notmatch "(?m)^function Get-BuilderVersion \{ '([^']+)' \}\r?$"){throw 'Builder version declaration missing'}
    return $Matches[1]
}
function Assert-SameUpdateVersion([string]$Actual,[string]$Expected){
    $a=Convert-BuilderTag $Actual;$b=Convert-BuilderTag $Expected
    if(-not $a -or -not $b -or $a.Version -ne $b.Version -or $a.Rank -ne $b.Rank -or $a.Revision -ne $b.Revision){throw "Version mismatch: $Actual / $Expected"}
}
function Assert-UpdateTree([string]$Stage,[string]$Version){
    $allowed=@(Get-UpdatePaths);$seen=@{}
    $manifest=Get-Content -LiteralPath (Join-Path $Stage 'release-manifest.json') -Raw | ConvertFrom-Json
    if($manifest.schema -ne 1 -or $manifest.version -cne $Version -or @($manifest.files).Count -ne $allowed.Count){throw 'Invalid release manifest or version'}
    foreach($f in $manifest.files){
        if($f.path -cnotin $allowed -or $seen.ContainsKey($f.path) -or $f.sha256 -cnotmatch '^[0-9a-f]{64}$'){throw 'Unexpected manifest entry'}
        $seen[$f.path]=$true;$file=Join-Path $Stage ($f.path.Replace('/','\'))
        Assert-UpdatePath $file
        if((Get-UpdateSha $file) -ne $f.sha256){throw "Release file hash mismatch: $($f.path)"}
        if($file.EndsWith('.ps1')){Assert-UpdateParser $file}
    }
    $exe=Join-Path $Stage 'TOMNY CEF Builder.exe'
    $info=[Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
    if($info.ProductName -ne 'TOMNY CEF Builder'){throw 'Unexpected executable product'}
    Assert-SameUpdateVersion $info.ProductVersion $Version
    Assert-SameUpdateVersion (Get-UpdateIdentity $Stage) $Version
    return $manifest
}
function Expand-BuilderRelease([string]$Zip,[string]$Sha,[string]$Version,[string]$Stage){
    if($Sha -notmatch '^[0-9a-fA-F]{64}$' -or (Get-UpdateSha $Zip) -ne $Sha.ToLowerInvariant()){throw 'ZIP SHA-256 mismatch'}
    if((Get-Item -LiteralPath $Zip).Length -gt 32MB){throw 'Update ZIP too large'}
    if(Test-Path -LiteralPath $Stage){throw 'Stage already exists'}
    $allowed=@(Get-UpdatePaths)+@('release-manifest.json');$seen=@{};$total=0L
    Initialize-BuilderZip
    $archive=[IO.Compression.ZipFile]::OpenRead($Zip)
    try{
        if($archive.Entries.Count -ne $allowed.Count){throw 'Unexpected ZIP entry count'}
        # Reject all unexpected paths (including traversal, ADS, directories and duplicates) before creating files.
        foreach($entry in $archive.Entries){
            $name=$entry.FullName
            if($name -cnotin $allowed -or $seen.ContainsKey($name)){throw "Unexpected ZIP path: $name"}
            $seen[$name]=$true;$total+=$entry.Length
            if($entry.Length -gt 16MB -or $total -gt 64MB){throw 'Update extraction limit exceeded'}
        }
        [void][IO.Directory]::CreateDirectory((Join-Path $Stage 'scripts'))
        foreach($entry in $archive.Entries){
            $dest=Join-Path $Stage ($entry.FullName.Replace('/','\'))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$dest,$false)
        }
        Assert-UpdateTree $Stage $Version
    }finally{$archive.Dispose()}
}
function Test-BuilderExecutable([string]$Directory){
    $proc=Start-Process -FilePath (Join-Path $Directory 'TOMNY CEF Builder.exe') -ArgumentList '--self-test' -WorkingDirectory $Directory -PassThru
    try{if(-not $proc.WaitForExit(15000)){ $proc.Kill(); throw 'EXE self-test timeout' };if($proc.ExitCode -ne 0){throw "EXE self-test: $($proc.ExitCode)"}}finally{$proc.Dispose()}
}
function Write-UpdateJournal([string]$Path,$Data){
    $temp=$Path+'.tmp';[IO.File]::WriteAllText($temp,($Data|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
    if([IO.File]::Exists($Path)){[IO.File]::Replace($temp,$Path,[NullString]::Value)}else{[IO.File]::Move($temp,$Path)}
}
function Assert-UpdateRoot([string]$Root){
    foreach($dir in @($Root,(Join-Path $Root 'scripts'),(Join-Path $Root '.builder-update-backups'),(Join-Path $Root '.builder-update.lock'))){Assert-UpdatePath $dir}
    if(-not(Test-Path -LiteralPath (Join-Path $Root 'TOMNY CEF Builder.exe') -PathType Leaf)){throw 'Builder EXE missing'}
    if(-not(Test-Path -LiteralPath (Join-Path $Root 'scripts\TOMNY-CEF-Brand.ps1') -PathType Leaf)){throw 'Builder identity missing'}
}
function Restore-BuilderFiles([string]$Root,[string]$Backup,$Journal,[switch]$Recovery){
    $allowed=@(Get-UpdatePaths);$seen=@{}
    if(@($Journal.files).Count -ne $allowed.Count){throw 'Backup journal file count mismatch'}
    foreach($f in $Journal.files){
        if($f.path -cnotin $allowed -or $seen.ContainsKey($f.path) -or $f.new -notmatch '^[a-f0-9]{64}$' -or ($f.old -and $f.old -notmatch '^[a-f0-9]{64}$')){throw 'Invalid rollback path or hash'}
        $seen[$f.path]=$true;$rel=$f.path.Replace('/','\');$target=Join-Path $Root $rel;$source=Join-Path $Backup $rel
        Assert-UpdatePath $target;Assert-UpdatePath $source
        if($f.old -and (Get-UpdateSha $source) -ne $f.old){throw "Backup hash mismatch: $rel"}
        if(Test-Path -LiteralPath $target){$actual=Get-UpdateSha $target;if($actual -ne $f.new -and (-not $Recovery -or $actual -ne $f.old)){throw "File changed since update: $rel"}}
        elseif(-not $Recovery){throw "Installed file missing: $rel"}
    }
    foreach($f in $Journal.files){
        $rel=$f.path.Replace('/','\');$target=Join-Path $Root $rel
        if($f.old){$tmp=$target+'.restore-'+[guid]::NewGuid().ToString('N');try{[IO.File]::Copy((Join-Path $Backup $rel),$tmp,$false);if(Test-Path -LiteralPath $target){[IO.File]::Replace($tmp,$target,[NullString]::Value)}else{[IO.File]::Move($tmp,$target)};if((Get-UpdateSha $target) -ne $f.old){throw "Restore mismatch: $rel"}}finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}}}
        elseif(Test-Path -LiteralPath $target){Remove-Item -LiteralPath $target -Force}
    }
}
function Install-BuilderTree([string]$Root,[string]$Stage,[string]$Version,[string]$ExpectedInstalled){
    Assert-UpdateRoot $Root;Assert-UpdateIdle $Root
    $manifest=Assert-UpdateTree $Stage $Version
    Test-BuilderExecutable $Stage
    $gate=[IO.File]::Open((Join-Path $Root '.builder-update.lock'),'OpenOrCreate','ReadWrite','None')
    try{
        Assert-UpdateIdle $Root
        $current=Get-UpdateIdentity $Root
        if($ExpectedInstalled){Assert-SameUpdateVersion $current $ExpectedInstalled}
        if(-not (Test-BuilderNewer (Convert-BuilderTag $Version) (Convert-BuilderTag $current))){throw 'Update is not newer than installed version'}
        $backups=Join-Path $Root '.builder-update-backups';Assert-UpdatePath $backups
        # Refuse new writes while an interrupted transaction needs recovery.
        if(Test-Path -LiteralPath $backups){foreach($d in @(Get-ChildItem -LiteralPath $backups -Directory)){ $j=Join-Path $d.FullName 'journal.json';if(Test-Path -LiteralPath $j){$prev=Get-Content -LiteralPath $j -Raw|ConvertFrom-Json;if($prev.state -eq 'prepared'){throw "Interrupted update; recover first: $($d.FullName)"}} }}
        $backup=Join-Path $backups ((Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory((Join-Path $backup 'scripts'))
        $rows=@()
        foreach($f in $manifest.files){
            $rel=$f.path.Replace('/','\');$target=Join-Path $Root $rel;Assert-UpdatePath $target;$old=$null
            if(Test-Path -LiteralPath $target){$old=Get-UpdateSha $target;$copy=Join-Path $backup $rel;[IO.File]::Copy($target,$copy,$false);if((Get-UpdateSha $copy) -ne $old){throw 'Backup mismatch'}}
            $rows+= [pscustomobject]@{path=$f.path;old=$old;new=$f.sha256}
        }
        $journal=[pscustomobject]@{state='prepared';version=$Version;files=$rows}
        $jp=Join-Path $backup 'journal.json';Write-UpdateJournal $jp $journal
        try{
            foreach($f in $rows){
                $rel=$f.path.Replace('/','\');$target=Join-Path $Root $rel;$source=Join-Path $Stage $rel
                if($f.old -and $f.old -eq $f.new){continue}
                # Atomic per-file replacement: never leave a partially copied live file.
                $tmp=$target+'.update-'+[guid]::NewGuid().ToString('N');try{[IO.File]::Copy($source,$tmp,$false);if((Get-UpdateSha $tmp) -ne $f.new){throw 'Staged copy mismatch'};if($f.old){[IO.File]::Replace($tmp,$target,[NullString]::Value)}else{[IO.File]::Move($tmp,$target)}}finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}}
            }
            foreach($f in $rows){if((Get-UpdateSha (Join-Path $Root ($f.path.Replace('/','\')))) -ne $f.new){throw 'Installed hash mismatch'}}
            Test-BuilderExecutable $Root
            $journal.state='installed';Write-UpdateJournal $jp $journal
        }catch{
            $failure=$_;Restore-BuilderFiles $Root $backup $journal -Recovery;$journal.state='restored_after_failure';Write-UpdateJournal $jp $journal;throw $failure
        }
        return $backup
    }finally{$gate.Dispose()}
}
function Undo-BuilderUpdate([string]$Root,[string]$Backup){
    Assert-UpdateRoot $Root;Assert-UpdateIdle $Root
    $gate=[IO.File]::Open((Join-Path $Root '.builder-update.lock'),'OpenOrCreate','ReadWrite','None')
    try{
        Assert-UpdateIdle $Root
        $parent=[IO.Path]::GetFullPath((Join-Path $Root '.builder-update-backups')).TrimEnd('\')
        $Backup=[IO.Path]::GetFullPath($Backup).TrimEnd('\');if((Split-Path -Parent $Backup) -ne $parent){throw 'Backup outside application update directory'}
        Assert-UpdatePath $Backup;Assert-UpdatePath (Join-Path $Backup 'scripts')
        $jp=Join-Path $Backup 'journal.json';$journal=Get-Content -LiteralPath $jp -Raw|ConvertFrom-Json
        if($journal.state -notin @('installed','prepared')){throw 'Backup is not eligible for rollback'}
        Restore-BuilderFiles $Root $Backup $journal -Recovery:($journal.state -eq 'prepared')
        Test-BuilderExecutable $Root
        $journal.state='rolled_back';Write-UpdateJournal $jp $journal
    }finally{$gate.Dispose()}
}
