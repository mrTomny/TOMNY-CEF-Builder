# Compilation timing uses the worker's monotonic clock and the authoritative state.
# No time is inferred from unrelated compilation logs.
function Get-StoredCompilationTiming($State){
    if(-not $State -or $State.stage -ne 'Compilation' -or $State.timing_schema -ne 1){return $null}
    if($null -eq $State.timing_attempt_seconds -or $null -eq $State.timing_prior_seconds -or $State.timing_partial -isnot [bool] -or $State.timing_first_run_id -notmatch '^[a-f0-9]{32}$'){return $null}
    try{$attempt=[double]$State.timing_attempt_seconds;$prior=[double]$State.timing_prior_seconds}catch{return $null}
    if([double]::IsNaN($attempt) -or [double]::IsInfinity($attempt) -or [double]::IsNaN($prior) -or [double]::IsInfinity($prior) -or $attempt -lt 0 -or $prior -lt 0 -or ($attempt+$prior) -gt 1e11){return $null}
    [pscustomobject]@{Attempt=$attempt;Prior=$prior;Partial=$State.timing_partial;FirstRunId=[string]$State.timing_first_run_id}
}
function Get-LegacyCompilationSeconds($State,$Root){
    if(-not $State -or $State.run_id -notmatch '^[a-f0-9]{32}$' -or -not $State.updated_utc){return $null}
    try{
        $expected=Join-Path (Join-Path $Root 'logs') "background-Compilation-$($State.run_id).log"
        if([IO.Path]::GetFullPath([string]$State.log) -ne [IO.Path]::GetFullPath($expected)){return $null}
        $info=Get-Item -LiteralPath $expected -ErrorAction Stop
        if($info.PSIsContainer){return $null}
        $end=([datetime]$State.updated_utc).ToUniversalTime()
        $seconds=($end-$info.CreationTimeUtc).TotalSeconds
        if($seconds -ge 0 -and $seconds -le 1e11){return $seconds}
    }catch{return $null}
    return $null
}
function New-CompilationTiming($Previous,[string]$SessionId,[string]$RunId,[string]$Root){
    $prior=0.0;$partial=$false;$first=$RunId
    if($Previous -and $Previous.stage -eq 'Compilation' -and $Previous.session_id -eq $SessionId){
        $stored=Get-StoredCompilationTiming $Previous
        if($stored){
            $prior=$stored.Prior+$stored.Attempt;$first=$stored.FirstRunId
            $partial=($stored.Partial -or $Previous.status -notin @('Paused','Failed','Completed'))
        }else{
            # A legacy universal session has no reliable mapping of earlier logs.
            # Carry only the last known attempt; never guess the missing duration.
            $legacy=Get-LegacyCompilationSeconds $Previous $Root
            if($null -ne $legacy){$prior=$legacy}
            $partial=$true
            if($Previous.run_id -match '^[a-f0-9]{32}$'){$first=[string]$Previous.run_id}
        }
    }
    [pscustomobject]@{Prior=$prior;Partial=$partial;FirstRunId=$first}
}
function Set-CompilationCheckpoint($State,$Clock){
    if($State.stage -eq 'Compilation' -and $Clock){$State.timing_attempt_seconds=[math]::Round($Clock.Elapsed.TotalSeconds,3)}
}
