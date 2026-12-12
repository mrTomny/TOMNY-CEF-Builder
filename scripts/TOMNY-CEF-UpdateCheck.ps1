
function Get-BuilderUpdateFailure([int]$HttpCode,[string]$Kind) {
    if($HttpCode -eq 404){return 'Сервер обновлений пока недоступен. Возможно, репозиторий закрыт.'}
    if($HttpCode -in @(401,403,429)){return 'Сервер ограничил доступ. Попробуйте позже.'}
    if($HttpCode -ge 500){return 'Сервер обновлений временно недоступен. Попробуйте позже.'}
    if($Kind -eq 'integrity'){return 'Файл обновления не прошёл проверку целостности. Установка отменена.'}
    if($Kind -eq 'timeout'){return 'Сервер не ответил вовремя. Попробуйте позже.'}
    if($Kind -eq 'network'){return 'Не удалось подключиться к серверу обновлений. Проверьте интернет.'}
    return 'Не удалось выполнить операцию. Подробности в журнале обновлений.'
}
function Get-BuilderUpdateLogPath {
    Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TOMNY Labs\CEF Builder\updates.log'
}
function Write-BuilderUpdateDiagnostic([string]$Operation,[string]$Detail) {
    try {
        $path=Get-BuilderUpdateLogPath;$dir=Split-Path -Parent $path
        [void][IO.Directory]::CreateDirectory($dir)
        # Keep local diagnostics bounded; never record request headers or credentials.
        if([IO.File]::Exists($path) -and (Get-Item -LiteralPath $path).Length -gt 1MB){[IO.File]::Delete($path)}
        $line=('{0:o} {1}: {2}' -f [datetime]::Now,$Operation,($Detail -replace '[\r\n]+',' '))
        if($line.Length -gt 3000){$line=$line.Substring(0,3000)}
        [IO.File]::AppendAllText($path,$line+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
    }catch{} # Diagnostics are optional and do not convert failures to success.
}
# Public releases, fixed repository, no credentials. HTTPS + GitHub asset digest.
function Convert-BuilderTag([string]$Tag) {
    if($Tag -notmatch '^v?(\d+)\.(\d+)\.(\d+)(?:\.(\d+))?(?:[- ](alpha|beta|rc)(?:[.-]?(\d+))?)?$'){return $null}
    $parts=@($Matches[1],$Matches[2],$Matches[3],$(if($Matches[4]){$Matches[4]}else{'0'}))
    $channel=if($Matches[5]){$Matches[5].ToLowerInvariant()}else{'stable'}
    $revision=if($Matches[6]){$Matches[6]}else{'0'}
    $rank=@{alpha=0;beta=1;rc=2;stable=3}
    try{[pscustomobject]@{Version=[version]($parts -join '.');Rank=[int]$rank[$channel];Revision=[int]$revision;Tag=$Tag}}catch{return $null}
}
function Test-BuilderNewer($Candidate,$Local){
    return ($Candidate.Version -gt $Local.Version -or ($Candidate.Version -eq $Local.Version -and ($Candidate.Rank -gt $Local.Rank -or ($Candidate.Rank -eq $Local.Rank -and $Candidate.Revision -gt $Local.Revision))))
}
function Get-BuilderReleaseInfo([string]$Installed,$Releases) {
    $local=Convert-BuilderTag $Installed
    if(-not $local){throw 'Некорректная версия приложения.'}
    $valid=@();$unknown=0
    foreach($r in @($Releases)){
        if($null -eq $r -or $r.draft){continue}
        $v=Convert-BuilderTag ([string]$r.tag_name)
        if(-not $v -or ($r.prerelease -and $v.Rank -eq 3)){$unknown++;continue}
        # Stable installations do not silently enter a prerelease channel.
        if($local.Rank -eq 3 -and ($r.prerelease -or $v.Rank -lt 3)){continue}
        $v|Add-Member NoteProperty Release $r;$valid+=$v
    }
    $best=$valid | Sort-Object Version,Rank,Revision -Descending | Select-Object -First 1
    $checked=(Get-Date).ToString('dd.MM.yyyy HH:mm')
    if(-not $best){return [pscustomobject]@{Available='—';Status=if($unknown){'Нет релизов с распознаваемой версией.'}else{'Подходящие опубликованные обновления пока не найдены.'};Checked=$checked;Newer=$false;Asset=$null;Notes=''}}
    $newer=Test-BuilderNewer $best $local
    $asset=$null;$status='Новых версий в проверенном списке нет.'
    if($newer){
        $status='Доступна новая версия, но проверенный пакет пока недоступен. Откройте список релизов.'
        $matchesAssets=@($best.Release.assets|Where-Object {$_.name -ceq 'TOMNY-CEF-Builder-win-x64.zip' -and $_.state -eq 'uploaded'})
        if($matchesAssets.Count -eq 1){
            $a=$matchesAssets[0];$url='https://github.com/mrTomny/TOMNY-CEF-Builder/releases/download/'+[uri]::EscapeDataString($best.Tag)+'/TOMNY-CEF-Builder-win-x64.zip'
            if($a.digest -cmatch '^sha256:([0-9a-fA-F]{64})$' -and [string]$a.browser_download_url -ceq $url -and [long]$a.size -gt 0 -and [long]$a.size -le 32MB){
                $asset=[pscustomobject]@{Url=$url;Sha=$Matches[1].ToLowerInvariant();Size=[long]$a.size;Version=$best.Tag};$status='Доступна новая версия. Можно скачать обновление.'
            }
        }
    }
    if($unknown){Write-BuilderUpdateDiagnostic 'check' 'Some release tags could not be recognized.'}
    $notes=[string]$best.Release.body;if($notes.Length -gt 12000){$notes=$notes.Substring(0,12000)+'…'}
    [pscustomobject]@{Available=$best.Tag;Status=$status;Checked=$checked;Newer=$newer;Asset=$asset;Notes=$notes}
}
function Invoke-BuilderUpdateCheck([string]$Installed) {
    $ErrorActionPreference='Stop'
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    try {
    $response=Invoke-RestMethod -Uri 'https://api.github.com/repos/mrTomny/TOMNY-CEF-Builder/releases?per_page=100' -Headers @{'Accept'='application/vnd.github+json';'User-Agent'='TOMNY-CEF-Builder'} -TimeoutSec 15 -Method Get
    Get-BuilderReleaseInfo $Installed $response
    } catch {
        $e=$_.Exception;$http=0;$kind='other'
        if($e -is [Net.WebException]){ $kind=if($e.Status -eq [Net.WebExceptionStatus]::Timeout){'timeout'}else{'network'};if($e.Response){$http=[int]$e.Response.StatusCode} }
        Write-BuilderUpdateDiagnostic 'check' ("HTTP $http; "+$e.Message)
        [pscustomobject]@{Available='неизвестна';Status=(Get-BuilderUpdateFailure $http $kind);Checked=(Get-Date -Format 'dd.MM.yyyy HH:mm');Newer=$false;Asset=$null;Notes='';Failed=$true}
    }
}
function Save-BuilderUpdate($Asset,[string]$Path){
    $ErrorActionPreference='Stop'
    $expected='https://github.com/mrTomny/TOMNY-CEF-Builder/releases/download/'+[uri]::EscapeDataString([string]$Asset.Version)+'/TOMNY-CEF-Builder-win-x64.zip'
    if(-not (Convert-BuilderTag $Asset.Version) -or $Asset.Url -cne $expected -or $Asset.Sha -notmatch '^[a-f0-9]{64}$' -or $Asset.Size -le 0 -or $Asset.Size -gt 32MB){throw 'Invalid download metadata'}
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $uri=[uri]$Asset.Url;$response=$null;$stream=$null;$file=$null;$ok=$false;$clock=[Diagnostics.Stopwatch]::StartNew()
    try{
        for($i=0;$i -lt 6;$i++){
            if($uri.Scheme -ne 'https' -or $uri.Host -notin @('github.com','release-assets.githubusercontent.com','objects.githubusercontent.com','github-releases.githubusercontent.com') -or -not $uri.IsDefaultPort -or $uri.UserInfo){throw 'Untrusted download redirect'}
            $request=[Net.HttpWebRequest]::Create($uri);$request.AllowAutoRedirect=$false;$request.UserAgent='TOMNY-CEF-Builder';$request.Timeout=15000;$request.ReadWriteTimeout=15000
            $response=$request.GetResponse()
            if([int]$response.StatusCode -in @(301,302,303,307,308)){$next=$response.Headers['Location'];$response.Dispose();$response=$null;$uri=[uri]::new($uri,$next);continue}
            if([int]$response.StatusCode -ne 200){throw 'Unexpected download response'};break
        }
        if(-not $response){throw 'Too many download redirects'}
        $stream=$response.GetResponseStream();$file=[IO.File]::Open($Path,'CreateNew','Write','Read');$buffer=New-Object byte[] 65536;$count=0L
        while(($n=$stream.Read($buffer,0,$buffer.Length)) -gt 0){$count+=$n;if($count -gt $Asset.Size -or $clock.Elapsed.TotalMinutes -gt 10){throw 'Download size/time limit exceeded'};$file.Write($buffer,0,$n);$file.Flush()}
        $file.Dispose();$file=$null
        if($count -ne $Asset.Size -or (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $Asset.Sha){throw 'Download SHA-256 or size mismatch'}
        $ok=$true;[pscustomobject]@{Path=$Path;Sha=$Asset.Sha;Version=$Asset.Version}
    }finally{if($file){$file.Dispose()};if($stream){$stream.Dispose()};if($response){$response.Dispose()};if(-not $ok -and (Test-Path -LiteralPath $Path)){Remove-Item -LiteralPath $Path -Force}}
}
function Get-BuilderAutoCheck([string]$Install){
    $file=Join-Path $Install 'builder-update-settings.json'
    if(-not (Test-Path -LiteralPath $file)){return $true}
    try{$data=Get-Content -LiteralPath $file -Raw|ConvertFrom-Json;return ($data.auto_check -eq $true)}catch{return $false}
}
function Set-BuilderAutoCheck([string]$Install,[bool]$Enabled){
    $file=Join-Path $Install 'builder-update-settings.json';$tmp=$file+'.'+[guid]::NewGuid().ToString('N')
    try{[IO.File]::WriteAllText($tmp,(@{auto_check=$Enabled}|ConvertTo-Json),[Text.UTF8Encoding]::new($false));if([IO.File]::Exists($file)){[IO.File]::Replace($tmp,$file,[NullString]::Value)}else{[IO.File]::Move($tmp,$file)}}finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}}
}
