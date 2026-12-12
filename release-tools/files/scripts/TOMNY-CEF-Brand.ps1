# Shared application identity. Engine version is independent.
function Get-BuilderVersion { '0.1.0' }
function Get-BuilderTitle([string]$Section = '') {
    $title='TOMNY CEF Builder '+(Get-BuilderVersion)
    if($Section){return ($title+' — '+$Section)}
    return $title
}
function Get-BuilderIcon([string]$Directory) {
    return [Drawing.Icon]::new((Join-Path $Directory 'TOMNY-CEF-Builder.ico'))
}

# Display-only conversion; numeric fields and persisted JSON remain unchanged.
function Format-BuilderUnits([string]$Text) {
    return ($Text -creplace 'КиБ|КБ|KiB|(?<![A-Za-z0-9_])KB(?![A-Za-z0-9_])','Кб' -creplace 'МиБ|МБ|MiB|(?<![A-Za-z0-9_])MB(?![A-Za-z0-9_])','Мб' -creplace 'ГиБ|ГБ|GiB|(?<![A-Za-z0-9_])GB(?![A-Za-z0-9_])','Гб' -creplace 'ТиБ|ТБ|TiB|(?<![A-Za-z0-9_])TB(?![A-Za-z0-9_])','Тб')
}

function Get-BuilderGnName([string]$Key) {
    switch($Key){
        'proprietary_codecs' {'Видео H.264 и аудио AAC'}
        'ffmpeg_branding' {'Набор мультимедийных кодеков'}
        'enable_widevine' {'Поддержка защиты видео (DRM)'}
        'is_official_build' {'Режим оптимизированной сборки'}
        'symbol_level' {'Отладочная информация'}
        'generate_about_credits' {'Список авторов и лицензий'}
        'chrome_pgo_phase' {'Оптимизация по профилю (PGO)'}
        default {$Key}
    }
}
function Format-BuilderGnValue([string]$Key,[string]$Value) {
    $v=$Value.Trim('"')
    if($v -eq 'NOT_EXPLICIT' -or -not $v){return 'Не задано явно'}
    if($v -ceq 'true'){return 'Включено'};if($v -ceq 'false'){return 'Выключено'}
    if($Key -eq 'symbol_level'){switch($v){'0'{return 'Без символов (0)'} '1'{return 'Минимальная (1)'} '2'{return 'Полная (2)'}}}
    if($Key -eq 'chrome_pgo_phase'){switch($v){'0'{return 'Без PGO (0)'} '1'{return 'Сбор данных (1)'} '2'{return 'По готовому профилю (2)'}}}
    if($Key -eq 'ffmpeg_branding'){switch($v){'Chromium'{return 'Базовый (Chromium)'} 'Chrome'{return 'Расширенный (Chrome)'} 'ChromeOS'{return 'Для ChromeOS'}}}
    return $Value
}
function Format-BuilderGnStatus([string]$Status) {
    switch($Status){
        'PREVIEW_NOT_APPLIED' {'Просмотр выполнен. Изменения не применены.'}
        'VALIDATED_NOT_APPLIED' {'Настройки проверены. Изменения не применены.'}
        'PROFILE_SAVED' {'Профиль сохранён.'}
        'PROFILE_LOADED' {'Профиль загружен.'}
        'APPLIED_REBUILD_REQUIRED' {'Настройки применены. Требуется сборка.'}
        'RESTORED' {'Предыдущие настройки восстановлены.'}
        default {'Операция завершена. См. технические сведения.'}
    }
}
function Format-BuilderReleaseState([string]$Status) {
    switch($Status){
        'packaged_runtime_accepted' {'Проверка запуска пройдена'}
        'packaged_sdk_not_runtime_tested' {'Комплект упакован; запуск не проверен'}
        'foundation_snapshot_packaged_runtime_not_tested' {'Базовая сборка; запуск не проверен'}
        'media_packaged_playback_not_tested' {'Медиасборка; воспроизведение не проверено'}
        'sdk_packaged_integration_not_tested' {'Комплект разработчика; интеграция не проверена'}
        default {'Статус см. в манифесте дистрибутива'}
    }
}
function Format-BuilderTestState([string]$Status) {
    switch($Status){'PASS' {'Пройдено'} 'FAIL' {'Ошибка'} default {'Не проверено'}}
}

# Discovery is local only. No package manager, network access or machine-wide PATH changes.
function Get-BuilderGitPath {
    $candidates=@()
    $cmd=Get-Command git.exe -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if($cmd){$candidates+= $cmd.Source}
    foreach($key in @('HKCU:\SOFTWARE\GitForWindows','HKLM:\SOFTWARE\GitForWindows','HKLM:\SOFTWARE\WOW6432Node\GitForWindows')){
        $entry=Get-ItemProperty -LiteralPath $key -ErrorAction Ignore
        if($entry -and $entry.InstallPath){$candidates+=Join-Path $entry.InstallPath 'cmd\git.exe'}
    }
    foreach($dir in @($env:ProgramFiles,${env:ProgramFiles(x86)},(Join-Path $env:LOCALAPPDATA 'Programs'))){
        if($dir){$candidates+=Join-Path $dir 'Git\cmd\git.exe'}
    }
    foreach($p in $candidates){if($p -and [IO.File]::Exists($p)){return $p}}
    return $null
}
function Invoke-BuilderLocalProbe([string]$File,[string]$Arguments){
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=$File;$psi.Arguments=$Arguments;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
    $psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $p=$null
    try{
        $p=[Diagnostics.Process]::Start($psi)
        if(-not $p){return $null}
        $stdout=$p.StandardOutput.ReadToEndAsync();$stderr=$p.StandardError.ReadToEndAsync()
        if(-not $p.WaitForExit(5000)){$p.Kill();return $null}
        if($p.ExitCode -ne 0 -or -not $stdout.Wait(1000) -or -not $stderr.Wait(1000)){return $null}
        return [pscustomobject]@{Output=$stdout.Result.Trim()}
    }catch{return $null}finally{if($p){$p.Dispose()}}
}
function Get-BuilderPythonPath([string]$Workspace,[string]$Scripts){
    $candidates=@()
    foreach($root in @($Workspace,(Split-Path -Parent $Scripts))){
        if($root){$candidates+=Join-Path $root 'chromium_git\chromium\src\third_party\cpython3\host\bin\python3.exe'}
    }
    foreach($key in @('HKCU:\SOFTWARE\Python\PythonCore','HKLM:\SOFTWARE\Python\PythonCore')){
        foreach($version in @(Get-ChildItem -LiteralPath $key -ErrorAction Ignore | Sort-Object PSChildName -Descending)){
            $entry=Get-Item -LiteralPath (Join-Path $version.PSPath 'InstallPath') -ErrorAction Ignore
            if($entry){$exe=$entry.GetValue('ExecutablePath');$dir=$entry.GetValue('');if($exe){$candidates+=$exe}elseif($dir){$candidates+=Join-Path $dir 'python.exe'}}
        }
    }
    foreach($name in @('python.exe','python3.exe')){
        $cmd=Get-Command $name -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if($cmd -and $cmd.Source -notmatch '\\WindowsApps\\'){$candidates+=$cmd.Source}
    }
    foreach($p in @($candidates | Select-Object -Unique)){
        if($p -and [IO.File]::Exists($p) -and $p -notmatch '\\WindowsApps\\'){
            # Standalone source manager needs Python 3.9+ x64 and HTTPS support.
            if(Invoke-BuilderLocalProbe $p '-I -B -c "import sys,struct,ssl; assert sys.version_info >= (3,9) and struct.calcsize(chr(80)) == 8"'){return $p}
        }
    }
    return $null
}
function Get-BuilderPrerequisites([string]$Workspace,[string]$Scripts){
    $git=Get-BuilderGitPath
    if($git -and -not (Invoke-BuilderLocalProbe $git '--version')){$git=$null}
    $python=Get-BuilderPythonPath $Workspace $Scripts
    $vs=$null;$sdk=$null;$ram=$null
    $pf=${env:ProgramFiles(x86)}
    if($pf){
        $vswhere=Join-Path $pf 'Microsoft Visual Studio\Installer\vswhere.exe'
        if([IO.File]::Exists($vswhere)){
            $result=Invoke-BuilderLocalProbe $vswhere '-latest -products * -version "[18.0,19.0)" -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath'
            if($result -and $result.Output -and [IO.File]::Exists((Join-Path $result.Output 'VC\Auxiliary\Build\vcvarsall.bat'))){$vs=$result.Output}
        }
        $kits=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -ErrorAction Ignore
        $kitRoot=if($kits -and $kits.KitsRoot10){$kits.KitsRoot10}else{Join-Path $pf 'Windows Kits\10'}
        foreach($v in @(Get-ChildItem -LiteralPath (Join-Path $kitRoot 'Include') -Directory -ErrorAction Ignore | Sort-Object Name -Descending)){
            if([IO.File]::Exists((Join-Path $v.FullName 'um\Windows.h')) -and [IO.File]::Exists((Join-Path $v.FullName 'ucrt\stdio.h')) -and [IO.File]::Exists((Join-Path $kitRoot ('Lib\'+$v.Name+'\um\x64\kernel32.lib'))) -and [IO.File]::Exists((Join-Path $kitRoot ('Lib\'+$v.Name+'\ucrt\x64\ucrt.lib'))) -and [IO.File]::Exists((Join-Path $kitRoot ('bin\'+$v.Name+'\x64\rc.exe')))){$sdk=$v.Name;break}
        }
    }
    try{$os=Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 5 -ErrorAction Stop;$ram=[math]::Round($os.TotalVisibleMemorySize/1MB,1)}catch{}
    $disks=@(foreach($drive in [IO.DriveInfo]::GetDrives()){
        try{if($drive.DriveType -eq [IO.DriveType]::Fixed -and $drive.IsReady){$drive.Name+' '+[math]::Round($drive.AvailableFreeSpace/1GB,1)+' Гб'}}catch{continue}
    })
    [pscustomobject]@{Git=$git;Python=$python;VS=$vs;SDK=$sdk;Ram=$ram;Disks=($disks -join '; ')}
}

function Get-PreparedSourceWorkspace([string]$Path,[string]$ActiveRoot) {
    try {
        if($Path -notmatch '^[A-Za-z]:\\[^\r\n]+$'){return $null}
        $candidate=[IO.Path]::GetFullPath($Path).TrimEnd('\')
        $active=[IO.Path]::GetFullPath($ActiveRoot).TrimEnd('\')
        if($candidate -eq $active -or $candidate.StartsWith($active+'\',[StringComparison]::OrdinalIgnoreCase) -or $active.StartsWith($candidate+'\',[StringComparison]::OrdinalIgnoreCase)){return $null}
        if(-not [IO.Directory]::Exists($candidate)){return $null}
        $config=Join-Path $candidate 'configs\build.json';$marker=Join-Path $candidate 'state\source-bootstrap.json'
        foreach($file in @($config,$marker,(Join-Path $candidate 'depot_tools\gclient.bat'),(Join-Path $candidate 'automate\automate-git.py'),(Join-Path $candidate 'configs\CHROMIUM_BUILD_COMPATIBILITY.txt'))){if(-not [IO.File]::Exists($file) -or (Get-Item -LiteralPath $file).Length -gt 2MB){return $null}}
        $cfg=[IO.File]::ReadAllText($config)|ConvertFrom-Json -ErrorAction Stop
        $state=[IO.File]::ReadAllText($marker)|ConvertFrom-Json -ErrorAction Stop
        if($state.status -cne 'READY_FOR_FETCH' -or [IO.Path]::GetFullPath([string]$cfg.root).TrimEnd('\') -ne $candidate){return $null}
        foreach($key in @('cef_commit','chromium_commit','depot_tools_commit','automate_sha256','compatibility_sha256')){
            $value=[string]$cfg.$key;$length=if($key.EndsWith('sha256')){64}else{40}
            if($value.Length -ne $length -or $value -cnotmatch '^[0-9a-f]+$' -or $value -cne [string]$state.plan.$key){return $null}
        }
        foreach($key in @('cef_branch','chromium_checkout')){if(-not $cfg.$key -or [string]$cfg.$key -cne [string]$state.plan.$key){return $null}}
        if((Get-FileHash -LiteralPath (Join-Path $candidate 'automate\automate-git.py') -Algorithm SHA256).Hash.ToLowerInvariant() -cne $cfg.automate_sha256){return $null}
        if((Get-FileHash -LiteralPath (Join-Path $candidate 'configs\CHROMIUM_BUILD_COMPATIBILITY.txt') -Algorithm SHA256).Hash.ToLowerInvariant() -cne $cfg.compatibility_sha256){return $null}
        return $candidate
    }catch{return $null}
}

# Per-user workspace catalogue. Never write into a workspace from the catalogue.
function Get-BuilderWorkspaceRegistryPath {
    Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TOMNY Labs\CEF Builder\workspaces.json'
}
function Normalize-BuilderWorkspacePath([string]$Path) {
    if($Path -notmatch '^[A-Za-z]:\\[^"\r\n]+$'){throw 'Выберите папку на локальном диске.'}
    $full=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    if($full -eq [IO.Path]::GetPathRoot($full+'\').TrimEnd('\')){throw 'Выберите папку, а не корень диска.'}
    return $full
}
function Read-BuilderWorkspaceConfig([string]$Path) {
    $full=Normalize-BuilderWorkspacePath $Path
    $file=Join-Path $full 'configs\build.json'
    if(-not [IO.File]::Exists($file)){throw 'В папке нет конфигурации рабочей среды.'}
    if((Get-Item -LiteralPath $file).Length -gt 2MB){throw 'Некорректный размер конфигурации.'}
    $cfg=[IO.File]::ReadAllText($file)|ConvertFrom-Json -ErrorAction Stop
    if(-not $cfg.root -or (Normalize-BuilderWorkspacePath ([string]$cfg.root)) -ne $full){throw 'Путь в конфигурации не совпадает. Перенос готовой сборки не поддерживается.'}
    if(-not $cfg.cef_branch -or -not $cfg.chromium_checkout){throw 'В конфигурации отсутствует версия исходников.'}
    return $cfg
}
function Read-BuilderWorkspaceRegistry([string]$Registry=(Get-BuilderWorkspaceRegistryPath)) {
    if(-not [IO.File]::Exists($Registry)){return [pscustomobject]@{schema=1;default_path='';entries=@()}}
    if((Get-Item -LiteralPath $Registry).Length -gt 4MB){throw 'Список рабочих сред слишком большой.'}
    $r=[IO.File]::ReadAllText($Registry)|ConvertFrom-Json -ErrorAction Stop
    if($null -eq $r -or $r.schema -ne 1 -or $null -eq $r.PSObject.Properties['entries'] -or $null -eq $r.PSObject.Properties['default_path']){throw 'Некорректный список рабочих сред. Файл сохранён без изменений.'}
    $seen=@{};foreach($e in @($r.entries)){
        if($null -eq $e -or -not $e.name -or (Normalize-BuilderWorkspacePath ([string]$e.path)) -cne [string]$e.path -or $seen.ContainsKey([string]$e.path)){throw 'Некорректная запись рабочей среды.'}
        $seen[[string]$e.path]=$true
    }
    if($r.default_path -and -not $seen.ContainsKey([string]$r.default_path)){throw 'Среда по умолчанию отсутствует в списке.'}
    return $r
}
function Edit-BuilderWorkspaceRegistry([string]$Operation,[string]$Path,[string]$Name='', [string]$Registry=(Get-BuilderWorkspaceRegistryPath)) {
    $full=Normalize-BuilderWorkspacePath $Path
    if($Operation -eq 'add'){$null=Read-BuilderWorkspaceConfig $full}
    if($Operation -eq 'rename' -and ([string]::IsNullOrWhiteSpace($Name) -or $Name.Length -gt 120 -or $Name -match '[\r\n]')){throw 'Введите имя от 1 до 120 символов.'}
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Registry))
    $gate=$null;$tmp=$null;$backup=$null
    try{
        for($i=0;$i -lt 20 -and -not $gate;$i++){
            try{$gate=[IO.File]::Open($Registry+'.lock',[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}catch [IO.IOException]{Start-Sleep -Milliseconds 100}
        }
        if(-not $gate){throw 'Список занят другим окном. Повторите действие.'}
        $r=Read-BuilderWorkspaceRegistry $Registry
        $entry=@($r.entries|Where-Object {$_.path -eq $full})|Select-Object -First 1
        switch($Operation){
            'add' {if($entry){return};$r.entries=@($r.entries)+@([pscustomobject]@{path=$full;name=[IO.Path]::GetFileName($full)})}
            'rename' {if(-not $entry){throw 'Среда не найдена в списке.'};$entry.name=$Name.Trim()}
            'remove' {if(-not $entry){return};$r.entries=@($r.entries|Where-Object {$_.path -ne $full});if($r.default_path -eq $full){$r.default_path=''}}
            'default' {if(-not $entry){throw 'Среда не найдена в списке.'};$r.default_path=$entry.path}
            'clear-default' {if($r.default_path -eq $full){$r.default_path=''}else{return}}
            default {throw 'Неизвестная операция со списком сред.'}
        }
        $tmp=$Registry+'.'+[guid]::NewGuid().ToString('N')+'.tmp';$backup=$tmp+'.previous'
        [IO.File]::WriteAllText($tmp,($r|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
        if([IO.File]::Exists($Registry)){[IO.File]::Replace($tmp,$Registry,$backup)}else{[IO.File]::Move($tmp,$Registry)}
        if([IO.File]::Exists($backup)){try{[IO.File]::Delete($backup)}catch{}}
    }finally{if($tmp -and [IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)};if($gate){$gate.Dispose()}}
}
function Get-BuilderWorkspaceDetails($Entry) {
    $status='Папка недоступна';$version='—';$valid=$false
    try{
        $cfg=Read-BuilderWorkspaceConfig $Entry.path;$valid=$true
        $version=(([string]$cfg.chromium_checkout -replace '^refs/tags/','')+' / '+[string]$cfg.cef_branch)
        $status='Готова к загрузке исходников'
        $stateFile=Join-Path $Entry.path 'state\background-test.json'
        if([IO.File]::Exists($stateFile)){
            try{
                $stream=[IO.File]::Open($stateFile,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
                try{$reader=[IO.StreamReader]::new($stream);try{$s=$reader.ReadToEnd()|ConvertFrom-Json -ErrorAction Stop}finally{$reader.Dispose()}}finally{$stream.Dispose()}
                switch([string]$s.status){
                    'Completed' {$status=switch([string]$s.stage){'Compilation'{'Сборка завершена'} 'SourceDownload'{'Исходники загружены'} 'BuildPreparation'{'Сборка подготовлена'} default{'Последняя операция завершена'}}}
                    'Running' {$status='Последнее состояние: выполняется'}
                    'Starting' {$status='Последнее состояние: запуск'}
                    'Pausing' {$status='Последнее состояние: остановка'}
                    'Paused' {$status='На паузе'}
                    'Failed' {$status='Последняя операция завершилась ошибкой'}
                    'Interrupted' {$status='Операция прервана'}
                    default {$status='Состояние см. в окне среды'}
                }
            }catch{$status='Состояние временно недоступно'}
        }elseif([IO.Directory]::Exists((Join-Path $Entry.path 'chromium_git\chromium\src'))){$status='Исходники обнаружены; состояние не определено'}
    }catch{if([IO.Directory]::Exists($Entry.path)){$status='Конфигурация недоступна или путь изменён'}}
    [pscustomobject]@{Path=$Entry.path;Name=$Entry.name;Version=$version;Status=$status;Available=$valid}
}
function Get-BuilderAutomaticWorkspace($Registry) {
    $candidate=$null
    if($Registry.default_path){$candidate=@($Registry.entries|Where-Object {$_.path -eq $Registry.default_path})|Select-Object -First 1}
    elseif(@($Registry.entries).Count -eq 1){$candidate=@($Registry.entries)[0]}
    if($candidate){$detail=Get-BuilderWorkspaceDetails $candidate;if($detail.Available){return $detail.Path}}
    return $null
}
