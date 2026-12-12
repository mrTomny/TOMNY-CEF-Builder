[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\')
$statePath=Join-Path $Root 'state\background-test.json'
$controller=Join-Path $Root 'scripts\TOMNY-CEF-Build.ps1'
$exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$hash=[Security.Cryptography.SHA256]::Create()
try { $key=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($Root.ToUpperInvariant()))).Replace('-','') } finally { $hash.Dispose() }
$created=$false
$mutex=[Threading.Mutex]::new($true,"Local\TOMNY-CEF-Notify-$key",[ref]$created)
if(-not $created){$mutex.Dispose();return}
$tray=$null; $timer=$null; $menu=$null; $context=$null
try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $context=[Windows.Forms.ApplicationContext]::new()
    $tray=[Windows.Forms.NotifyIcon]::new()
    $tray.Icon=[Drawing.SystemIcons]::Information
    $tray.Text='TOMNY CEF — монитор сборки'
    $menu=[Windows.Forms.ContextMenuStrip]::new()
    $open=$menu.Items.Add('Открыть управление сборкой')
    $test=$menu.Items.Add('Проверить уведомление')
    $quit=$menu.Items.Add('Выход из мониторинга')
    $open.Add_Click({
        try { Start-Process -FilePath $exe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Root "{1}" -Action UI' -f $controller,$Root) -WindowStyle Hidden }
        catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'TOMNY CEF') }
    })
    $test.Add_Click({$tray.ShowBalloonTip(8000,'TOMNY CEF','Проверка: уведомления включены.',[Windows.Forms.ToolTipIcon]::Info)})
    $quit.Add_Click({$context.ExitThread()})
    $tray.ContextMenuStrip=$menu
    $tray.Visible=$true
    $script:lastNotice=''
    $script:readFailures=0
    $timer=[Windows.Forms.Timer]::new()
    $timer.Interval=5000
    $timer.Add_Tick({
        $stream=$null; $reader=$null
        try {
            if(-not [IO.File]::Exists($statePath)){ $tray.Text='TOMNY CEF — нет состояния'; return }
            $share=[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
            $stream=[IO.File]::Open($statePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,$share)
            $reader=[IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$true)
            $s=$reader.ReadToEnd() | ConvertFrom-Json
            $script:readFailures=0
        } catch {
            $script:readFailures++
            if($script:readFailures -ge 3){$tray.Text='TOMNY CEF — состояние недоступно'}
            return
        } finally {
            if($null -ne $reader){$reader.Dispose()}
            if($null -ne $stream){$stream.Dispose()}
        }
        if($null -eq $s -or $s.run_id -notmatch '^[a-f0-9]{32}$'){return}
        $stage=switch([string]$s.stage){'SourceDownload'{'Загрузка исходников'} 'BuildPreparation'{'Подготовка GN'} 'Compilation'{'Компиляция'} 'SyntheticTest'{'Тест'} default{'Сборка'}}
        $status=switch([string]$s.status){'Failed'{'Ошибка'} 'Completed'{'Завершено'} 'Paused'{'Пауза'} 'Pausing'{'Остановка'} 'Running'{'Выполняется'} default{'Ожидание'}}
        $tray.Text="TOMNY CEF — $status"
        $keyNotice="$($s.run_id):$($s.status)"
        if($keyNotice -eq $script:lastNotice){return}
        if($s.status -eq 'Failed'){
            $message="$stage остановлена. Откройте управление сборкой и журнал."
            if($null -ne $s.exit_code){$message+=" Код: $($s.exit_code)."}
            $tray.Icon=[Drawing.SystemIcons]::Error
            $tray.ShowBalloonTip(10000,'TOMNY CEF — ошибка',$message,[Windows.Forms.ToolTipIcon]::Error)
        }elseif($s.status -eq 'Completed'){
            $tray.Icon=[Drawing.SystemIcons]::Information
            $tray.ShowBalloonTip(8000,'TOMNY CEF — завершено',"${stage}: успешно завершено.",[Windows.Forms.ToolTipIcon]::Info)
        }elseif($s.status -eq 'Paused' -and [string]$s.reason -like 'Resource reserve:*'){
            $tray.Icon=[Drawing.SystemIcons]::Warning
            $tray.ShowBalloonTip(10000,'TOMNY CEF — автоматическая пауза','Сработал резерв ОЗУ или диска. Проверьте управление сборкой.',[Windows.Forms.ToolTipIcon]::Warning)
        }else{$tray.Icon=[Drawing.SystemIcons]::Information}
        $script:lastNotice=$keyNotice
    })
    $timer.Start()
    [Windows.Forms.Application]::Run($context)
} finally {
    if($null -ne $timer){$timer.Stop();$timer.Dispose()}
    if($null -ne $tray){$tray.Visible=$false;$tray.Dispose()}
    if($null -ne $menu){$menu.Dispose()}
    if($null -ne $context){$context.Dispose()}
    $mutex.ReleaseMutex();$mutex.Dispose()
}
