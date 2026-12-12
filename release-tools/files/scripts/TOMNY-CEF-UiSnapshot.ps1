# Runs exclusively in the background polling slot; no UI controls or worker writes.
param($Root,$cap,$configJobs,$defaultPriority,$previous,$commandErrorPath,$releaseInfo,$timingScript)
$ErrorActionPreference='Stop'
. $timingScript
$started=[datetime]::UtcNow
$StateDir=Join-Path $Root 'state'
$StateFile=Join-Path $StateDir 'background-test.json'
$LockFile=Join-Path $StateDir 'background-test.lock'
$PolicyFile=Join-Path $StateDir 'build-control-policy.json'
$cfg=[pscustomobject]@{process_priority=$defaultPriority}
function Convert-JobCount($Value) {
    $parsed=0
    if(-not [int]::TryParse([string]$Value,[ref]$parsed) -or $parsed -lt 1){throw 'Parallel jobs must be a positive 32-bit integer.'}
    return $parsed
}
function Read-SharedJson([string]$Path) {
    for($attempt=0;$attempt -lt 5;$attempt++) {
        $stream=$null; $reader=$null
        try {
            $share=[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
            $stream=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,$share)
            $reader=[IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$true)
            $data=$reader.ReadToEnd() | ConvertFrom-Json -ErrorAction Stop
            if($null -eq $data){throw 'Empty JSON document'}
            return $data
        } catch { if($attempt -eq 4){throw} }
        finally { if($reader){$reader.Dispose()}; if($stream){$stream.Dispose()} }
        Start-Sleep -Milliseconds 75
    }
}
function Read-Policy {
    if (Test-Path -LiteralPath $PolicyFile) {
        $p = Read-SharedJson $PolicyFile
    } else { $p = [pscustomobject]@{cpu_limit_percent=$cap; process_priority=[string]$cfg.process_priority} }
    if ([int]$p.cpu_limit_percent -lt 1 -or [int]$p.cpu_limit_percent -gt 100 -or $p.process_priority -notin @('Idle','BelowNormal','Normal')) { throw 'Invalid resource policy' }
    # Old workspaces/policies remain valid. The override is workspace-local.
    if($null -eq $p.PSObject.Properties['parallel_jobs']){$p | Add-Member -NotePropertyName parallel_jobs -NotePropertyValue $configJobs}
    $p.parallel_jobs=Convert-JobCount $p.parallel_jobs
    $p
}
function Read-State {
    if(Test-Path -LiteralPath $StateFile -PathType Leaf -ErrorAction Stop){Read-SharedJson $StateFile}
}
function Assert-Id([string]$id) { if ($id -notmatch '^[a-f0-9]{32}$') { throw 'Invalid internal identifier' } }
    function Read-LogTail([string]$path,[switch]$Head){
        # A bounded read supports Git progress with CR (not only newline).
        $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try {
            $len=$stream.Length; $header=New-Object byte[] 4; $n=$stream.Read($header,0,4)
            $encoding=[Text.Encoding]::UTF8
            if($n -ge 2 -and (($header[0] -eq 255 -and $header[1] -eq 254) -or ($header[1] -eq 0 -and $header[0] -ne 0))){$encoding=[Text.Encoding]::Unicode}
            elseif($n -ge 2 -and $header[0] -eq 254 -and $header[1] -eq 255){$encoding=[Text.Encoding]::BigEndianUnicode}
            $offset=if($Head){0}else{[math]::Max(0,$len-32768)}
            if($encoding.CodePage -in @(1200,1201)){$offset-=$offset%2}
            $stream.Position=$offset; $buffer=New-Object byte[] ([int][math]::Min(32768,$len-$offset)); $read=0
            while($read -lt $buffer.Length){$n=$stream.Read($buffer,$read,$buffer.Length-$read);if($n -eq 0){break};$read+=$n}
            $encoding.GetString($buffer,0,$read)
        } finally {$stream.Dispose()}
    }
    function Read-OperationTail([string]$path){
            $text=Read-LogTail $path
            $lines=$text -split '[\r\n]+'; $line=$null
            for($i=$lines.Count-1;$i -ge 0;$i--){
                if($lines[$i] -match '^\s*\[\d+/\d+\]' -or $lines[$i] -match '(Receiving objects|Resolving deltas|Updating files|Checking out files|Syncing projects|Enumerating objects|Counting objects|Compressing objects|Fetching|Cloning into|TOMNY:|CIPD|Running hooks|Generating CEF|Patching build|Done\. Made|MEDIA_STAGE:|MEDIA_HASH:)'){$line=$lines[$i].Trim();break}
            }
            # Siso's final summary is authoritative for the ended attempt.
            $summary=[regex]::Matches($text,'(?m)Build Failure:\s*(\d+) done,\s*\d+ failed,\s*(\d+) remaining')
            if($summary.Count -gt 0){
                $last=$summary[$summary.Count-1]; $done=[int]$last.Groups[1].Value
                $all=$done+[int]$last.Groups[2].Value
                if($all -gt 0){return [pscustomobject]@{Line=$last.Value;Percent=[int][math]::Floor(100.0*$done/$all);Done=$done;Total=$all}}
            }
            if(-not $line){return $null}
            $percent=$null
            if($line -match '(?:Receiving objects|Resolving deltas|Updating files|Checking out files|Syncing projects|Counting objects|Compressing objects)\s*:\s*(\d{1,3})%'){$percent=[math]::Min(100,[int]$Matches[1])}
            $done=$null; $all=$null
            if($line -match '^\s*\[(\d+)/(\d+)\]'){$done=[int]$Matches[1];$all=[int]$Matches[2];if($all -gt 0){$percent=[math]::Min(100,[int][math]::Floor(100.0*$done/$all))}}
            [pscustomobject]@{Line=$line;Percent=$percent;Done=$done;Total=$all}
    }
    function Read-CompilationHistory([string]$currentLog,$snapshot){
        $stored=Get-StoredCompilationTiming $snapshot
        $baseline=0;$prior=0.0;$partial=$true;$count=0;$first=$currentLog
        if($stored){
            $prior=$stored.Prior;$partial=$stored.Partial
            if($stored.FirstRunId -ne $snapshot.run_id){
                $count=1
                $first=Join-Path (Join-Path $Root 'logs') "background-Compilation-$($stored.FirstRunId).log"
            }
            if($snapshot.status -in @('Starting','Running','Pausing') -and -not $locked){$partial=$true}
        }
        # Only a run ID explicitly carried by this session is a valid baseline.
        if($first -and (Test-Path -LiteralPath $first -PathType Leaf)){
            $head=Read-LogTail $first -Head
            $match=[regex]::Match($head,'(?m)^\s*\[(\d+)/(\d+)\]')
            if($match.Success -and [int]$match.Groups[2].Value -gt 0 -and [int]$match.Groups[1].Value -le [int]$match.Groups[2].Value){$baseline=[int]$match.Groups[2].Value}
            else{$op=Read-OperationTail $first;if($op -and $op.Total -gt 0 -and $op.Done -ge 0 -and $op.Done -le $op.Total){$baseline=[int]$op.Total}}
        }
        [pscustomobject]@{Baseline=$baseline;Seconds=$prior;Count=$count;Partial=$partial}
    }

function Get-LockSnapshot {
    # Do not create a lock just to observe it. Only sharing/lock violations mean busy.
    try {$f=[IO.File]::Open($LockFile,'Open','Read','ReadWrite');$f.Dispose();return $false}
    catch {
        $e=$_.Exception
        while($e.InnerException){$e=$e.InnerException}
        if($e -is [IO.FileNotFoundException]){return $false}
        if($e -is [IO.IOException] -and ($e.HResult -band 65535) -in @(32,33)){return $true}
        throw
    }
}
function Read-OptionalTail([string]$path){
    if(-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf -ErrorAction Stop)){return ''}
    Read-LogTail $path
}
if(-not (Test-Path -LiteralPath $StateDir -PathType Container -ErrorAction Stop)){throw 'Workspace state directory unavailable'}
$state=Read-State
$locked=Get-LockSnapshot
$phase=if($state){[string]$state.status}else{'None'}
if(-not $locked -and $phase -in @('Starting','Running','Pausing')){$phase='Interrupted'}
if($locked -and $phase -eq 'Running' -and $state.run_id -match '^[a-f0-9]{32}$' -and (Test-Path -LiteralPath (Join-Path $StateDir "$($state.run_id).pause") -ErrorAction Stop)){$phase='Pausing'}
$requested=Read-Policy
$buildDir=Join-Path $Root 'chromium_git\chromium\src\out\Release_GN_x64'
$hasNinja=Test-Path -LiteralPath (Join-Path $buildDir 'build.ninja') -PathType Leaf -ErrorAction Stop
$logPath=if($state){[string]$state.log}else{''}
$logInfo=$null;$operation=$null;$mediaPhase='';$history=$null;$attemptSeconds=$null;$logError='';$historyError=''
if($logPath -and (Test-Path -LiteralPath $logPath -PathType Leaf -ErrorAction Stop)){
    try{
        $logInfo=Get-Item -LiteralPath $logPath -ErrorAction Stop
        if($state.stage -ne 'Compilation'){
            $end=if($locked -and $phase -in @('Starting','Running','Pausing')){[datetime]::UtcNow}else{([datetime]$state.updated_utc).ToUniversalTime()}
            $duration=($end-$logInfo.CreationTimeUtc).TotalSeconds
            if($duration -ge 0){$attemptSeconds=$duration}
        }
        $sameLog=($previous -and $previous.LogPath -eq $logPath -and -not $previous.LogError)
        if($sameLog){$mediaPhase=[string]$previous.MediaPhase}
        if($sameLog -and $previous.LogLength -eq $logInfo.Length -and $previous.LogWrite -eq $logInfo.LastWriteTimeUtc){$operation=$previous.Operation}
        else{
            $operation=Read-OperationTail $logPath
            if($state.build_profile -eq 'media'){
                $stages=[regex]::Matches((Read-LogTail $logPath),'(?m)^MEDIA_STAGE: (CHECK|APPLY|GN|COMPILE|SEAL|SEALED)\b')
                if($stages.Count){$mediaPhase=$stages[$stages.Count-1].Groups[1].Value}
                elseif($operation -and $null -ne $operation.Done){$mediaPhase='COMPILE'}
            }
        }
    }catch{$logError=$_.Exception.Message;if($previous -and $previous.LogPath -eq $logPath){$operation=$previous.Operation;$mediaPhase=$previous.MediaPhase;$attemptSeconds=$previous.AttemptSeconds}}
}
if($state -and $state.stage -eq 'Compilation'){
    $stored=Get-StoredCompilationTiming $state
    if($stored){$attemptSeconds=$stored.Attempt}else{$attemptSeconds=Get-LegacyCompilationSeconds $state $Root}
    if($previous -and $previous.LogPath -eq $logPath -and $previous.Phase -eq $phase -and $previous.History -and $previous.History.Baseline -gt 0){$history=$previous.History}
    else{try{$history=Read-CompilationHistory $logPath $state}catch{$historyError=$_.Exception.Message}}
    if(-not $history){
        $history=[pscustomobject]@{Baseline=0;Seconds=if($stored){$stored.Prior}else{0.0};Count=0;Partial=if($stored){$stored.Partial -or $phase -eq 'Interrupted'}else{$true}}
    }
}
$argsChanged=$false;$argsKey=''
if(-not $locked -and $state -and $state.stage -eq 'Compilation' -and $phase -eq 'Completed' -and $state.args_sha256){
    $argsPath=Join-Path $buildDir 'args.gn'
    if(Test-Path -LiteralPath $argsPath -PathType Leaf -ErrorAction Stop){
        $argsInfo=Get-Item -LiteralPath $argsPath
        if($previous -and $previous.ArgsKey -eq "$($argsInfo.Length):$($argsInfo.LastWriteTimeUtc.Ticks):$($state.args_sha256)"){$argsChanged=$previous.ArgsChanged}
        else{$argsChanged=((Get-FileHash -LiteralPath $argsPath -Algorithm SHA256).Hash -ne $state.args_sha256)}
        $argsKey="$($argsInfo.Length):$($argsInfo.LastWriteTimeUtc.Ticks):$($state.args_sha256)"
    }
}
$commandError='';try{$commandError=Read-OptionalTail $commandErrorPath}catch{$commandError=$_.Exception.Message}
$release=$null
if($releaseInfo){
    try{
        $stdout=Read-OptionalTail $releaseInfo.Log;$stderr=Read-OptionalTail $releaseInfo.Err
        if($stdout -and (Get-Item -LiteralPath $releaseInfo.Log).Length -gt 32768){$stdout=[regex]::Replace($stdout,'^[^\r\n]*(?:\r?\n|$)','')}
        $manifestExists=Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $Root 'releases') $releaseInfo.Name) 'manifest.json') -PathType Leaf -ErrorAction Stop
        $release=[pscustomobject]@{Id=$releaseInfo.Id;Out=$stdout;Err=$stderr;ManifestExists=$manifestExists}
    }catch{$release=$null}
}
$size=$null;try{$sizePath=Join-Path $StateDir 'project-size.json';if(Test-Path -LiteralPath $sizePath -PathType Leaf){$size=Read-SharedJson $sizePath}}catch{}
[pscustomobject]@{Started=$started;At=[datetime]::UtcNow;State=$state;Locked=$locked;Phase=$phase;Policy=$requested;HasNinja=$hasNinja;LogPath=$logPath;LogExists=($null -ne $logInfo);LogLength=if($logInfo){$logInfo.Length}else{-1};LogWrite=if($logInfo){$logInfo.LastWriteTimeUtc}else{[datetime]::MinValue};Operation=$operation;MediaPhase=$mediaPhase;History=$history;HistoryError=$historyError;AttemptSeconds=$attemptSeconds;LogError=$logError;ArgsChanged=$argsChanged;ArgsKey=$argsKey;CommandErrorPath=$commandErrorPath;CommandError=$commandError;Release=$release;ReleaseFolderExists=(Test-Path -LiteralPath (Join-Path $Root 'releases') -PathType Container -ErrorAction Stop);Size=$size}
