param([Parameter(Mandatory=$true)][string]$Root,[switch]$FirstRun,[string]$PythonPath,[string]$GitPath)
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$tool=Join-Path $PSScriptRoot 'TOMNY-CEF-SourceManager.py'
$controller=Join-Path $PSScriptRoot 'TOMNY-CEF-Build.ps1'
 . (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
$python=if($PythonPath){$PythonPath}else{Get-BuilderPythonPath $Root $PSScriptRoot}
if(-not $python -or -not [IO.File]::Exists($python)){throw 'Python 3 x64 не найден. Установите Python с python.org и повторите запуск.'}
$git=if($GitPath){$GitPath}else{Get-BuilderGitPath}
if(-not $git -or -not [IO.File]::Exists($git)){throw 'Git не найден. Установите Git for Windows.'}
$env:PATH=(Split-Path -Parent $git)+';'+$env:PATH
if($FirstRun){
    if([IO.File]::Exists((Join-Path $Root 'configs\build.json'))){throw 'Папка приложения уже является рабочей средой.'}
    $cfg=[pscustomobject]@{cef_branch='8127';cef_commit='89004482e7003e635a6178275ac8c294c1512103';chromium_checkout='refs/tags/158.0.8127.108'}
}else{$cfg=Get-Content -LiteralPath (Join-Path $Root 'configs\build.json') -Raw | ConvertFrom-Json}
$builderIcon=Get-BuilderIcon $PSScriptRoot
$form=New-Object Windows.Forms.Form
$form.Icon=$builderIcon
$form.Text=(Get-BuilderTitle 'Версии и исходники');$form.ClientSize=New-Object Drawing.Size(860,740);$form.StartPosition='CenterScreen';$form.AutoScaleMode='Dpi';$form.FormBorderStyle='FixedDialog';$form.MaximizeBox=$false;$form.Font=New-Object Drawing.Font('Segoe UI',10)
$form.BackColor=[Drawing.Color]::FromArgb(24,26,31);$form.ForeColor=[Drawing.Color]::Gainsboro
$form.AutoScroll=$true;$form.AutoScrollMinSize=New-Object Drawing.Size(860,740)
$area=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.ClientSize=New-Object Drawing.Size([math]::Min(860,($area.Width-40)),[math]::Min(740,($area.Height-70)))
function Control($type,$text,$x,$y,$w,$h){$c=New-Object ('Windows.Forms.'+$type);$c.Text=$text;$c.SetBounds($x,$y,$w,$h);$c.BackColor=[Drawing.Color]::FromArgb(42,46,54);$c.ForeColor=$form.ForeColor;if($type -eq 'Button'){$c.FlatStyle='Flat';$c.UseVisualStyleBackColor=$false};if($type -eq 'Label'){$c.BackColor=$form.BackColor};$form.Controls.Add($c);return $c}
$currentVersion=([string]$cfg.chromium_checkout) -replace '^refs/tags/',''
$currentChoice=if($FirstRun){"Поддерживаемая исходная версия (CEF $($cfg.cef_branch) / Chromium $currentVersion)"}else{"Текущая закреплённая версия (CEF $($cfg.cef_branch) / Chromium $currentVersion)"}
$null=Control Label $(if($FirstRun){'1. Новая рабочая среда'}else{'1. Текущая сборка'}) 16 12 828 25
$null=Control Label $(if($FirstRun){"Подготовка с нуля. Поддерживается Chromium $currentVersion."}else{"Chromium $currentVersion | Ветка CEF $($cfg.cef_branch). Рабочие исходники не изменяются."}) 16 39 828 26
$inspect=Control Button $(if($FirstRun){'Рабочей среды пока нет'}else{'Проверить исходники на компьютере'}) 16 67 828 34;$inspect.Enabled=-not $FirstRun
$null=Control Label '2. Выбор версии для новой сборки' 16 115 828 25
$null=Control Label 'Выберите поколение Chromium. Номер CEF — номер ветки исходников.' 16 142 828 25
$catalog=Control Button 'Загрузить список версий Chromium / CEF' 16 172 828 34
$selector=Control ComboBox '' 16 216 828 28;$selector.DropDownStyle='DropDown';$selector.MaxDropDownItems=14;$selector.IntegralHeight=$false;$selector.DropDownHeight=320;[void]$selector.Items.Add($currentChoice);$selector.SelectedIndex=0
$null=Control Label 'Поколение Chromium — справочно. Точная версия и поддержка сборки — после проверки.' 16 250 828 26
$resolve=Control Button 'Проверить выбранную версию и совместимость' 16 281 828 34
$null=Control Label $(if($FirstRun){'3. Папка для новой сборки'}else{'3. Отдельная папка для новой сборки (необязательно)'}) 16 329 828 25
$null=Control Label 'Локальный путь без пробелов, латиницей. Для полной сборки рекомендуется от 500 Гб.' 16 355 828 28
$defaultTarget=if($FirstRun){Join-Path ([IO.Path]::GetPathRoot($Root)) 'TOMNY-CEF-workspace'}else{$Root+'-next'}
$target=Control TextBox $defaultTarget 16 386 690 28
$browse=Control Button 'Выбрать…' 714 386 130 28
$browse.Add_Click({
    $picker=New-Object Windows.Forms.FolderBrowserDialog;$picker.Description='Выберите существующую родительскую папку для новой среды. Builder создаст внутри TOMNY-CEF-workspace.';$picker.ShowNewFolderButton=$false
    try{if($picker.ShowDialog($form) -eq 'OK'){$target.Text=Join-Path $picker.SelectedPath 'TOMNY-CEF-workspace'}}finally{$picker.Dispose()}
})
$bootstrap=Control Button 'Создать папку и скачать инструменты' 16 426 408 38;$bootstrap.Enabled=$false
$open=Control Button 'Открыть Builder новой среды' 436 426 408 38;$open.Enabled=$false
$status=Control Label 'Готово к работе. Скачивание не начато.' 16 477 828 30
$output=Control TextBox '' 16 513 828 169;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.WordWrap=$true
$technical=Control CheckBox 'Показать технические данные' 16 696 330 28
$copy=Control Button 'Копировать отчёт' 356 690 230 34
$close=Control Button 'Закрыть' 598 690 246 34
$script:summary=if($FirstRun){'Выберите проверенную версию, нажмите «Проверить выбранную версию и совместимость», затем укажите новую папку. Скачивание Chromium начнётся только из главного окна.'}else{'Для проверки текущей сборки нажмите кнопку на шаге 1. Для выбора другой версии используйте шаг 2.'};$script:raw=''
function Show-Report {
    $text=if($technical.Checked){$script:raw}else{$script:summary}
    if(-not $technical.Checked){$text=Format-BuilderUnits ([string]$text)}
    $output.Text=([string]$text -replace '\r?\n',"`r`n")
}
function Get-SelectorValue { $v=$selector.Text.Trim();if($v -ceq $currentChoice){return [string]$cfg.cef_commit};if($v -match '^Chromium .+ — CEF ([0-9]+)$'){return $Matches[1]};if($v -match '^Ветка CEF ([0-9]+)$'){return $Matches[1]};return $v }
function Get-ActionTitle([string]$name){switch($name){'inspect'{'Проверка исходников'} 'catalog'{'Получение списка веток'} 'resolve'{'Проверка совместимости'} 'bootstrap'{'Подготовка новой папки'} default{'Операция'}}}
$technical.Add_CheckedChanged({Show-Report});$copy.Add_Click({try{if($output.Text){[Windows.Forms.Clipboard]::SetText($output.Text)}}catch{$status.Text='Не удалось скопировать отчёт.'}});$close.Add_Click({$form.Close()})
Show-Report
$script:resultRoot=$null;$script:proc=$null;$script:plan=$null;$script:newRoot=$null;$script:action='';$script:outTask=$null;$script:errTask=$null;$script:errDone=$false;$script:errLines=$null;$script:targetExists=$false
$targetTimer=New-Object Windows.Forms.Timer;$targetTimer.Interval=400
$timer=New-Object Windows.Forms.Timer;$timer.Interval=250
function Set-Buttons($busy){foreach($c in @($catalog,$selector,$resolve,$target,$browse,$close)){$c.Enabled=-not $busy};$inspect.Enabled=(-not $busy -and -not $FirstRun);$bootstrap.Enabled=(-not $busy -and -not $script:targetExists -and $null -ne $script:plan -and (-not $FirstRun -or $script:plan.preparation_supported));$open.Enabled=(-not $busy -and $null -ne $script:newRoot)}
function Refresh-SourceTarget {
    if($script:proc){return}
    $path=$target.Text.Trim();$script:newRoot=Get-PreparedSourceWorkspace $path $Root
    $script:targetExists=$false
    try{if($path -match '^[A-Za-z]:\\[^\r\n]+$'){$script:targetExists=Test-Path -LiteralPath $path}}catch{}
    if($script:newRoot){$status.Text='Ранее подготовленная среда найдена. Можно открыть.'}
    elseif($script:targetExists){$status.Text='Папка уже существует. Для создания выберите новую папку.'}
    Set-Buttons $false
}
$targetTimer.Add_Tick({$targetTimer.Stop();Refresh-SourceTarget})
$target.Add_TextChanged({$script:newRoot=$null;$script:targetExists=$true;Set-Buttons ([bool]$script:proc);$targetTimer.Stop();$targetTimer.Start()})
Refresh-SourceTarget
function Start-Source([string]$action,[string[]]$arguments=@()){
    if($script:proc){throw 'Operation running'}
    foreach($a in $arguments){if($a -match '["\r\n]' -or $a.EndsWith('\')){throw 'Invalid argument'}}
    $quoted=(@($arguments | ForEach-Object {'"'+$_+'"'}) -join ' ')
    $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$python;$firstArg=if($FirstRun){'--first-run'}else{''};$psi.Arguments='-I -B -u -X utf8 "{0}" --root "{1}" --ui {2} {3} {4}' -f $tool,$Root,$firstArg,$action,$quoted
    $psi.WorkingDirectory=$Root;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $psi.StandardOutputEncoding=[Text.Encoding]::UTF8;$psi.StandardErrorEncoding=[Text.Encoding]::UTF8
    $script:proc=[Diagnostics.Process]::Start($psi);if(-not $script:proc){throw 'Start failed'}
    $script:outTask=$script:proc.StandardOutput.ReadToEndAsync();$script:errDone=$false;$script:errLines=New-Object System.Text.StringBuilder;$script:errTask=$script:proc.StandardError.ReadLineAsync();$script:action=$action
    Set-Buttons $true;$status.Text='Выполняется: '+(Get-ActionTitle $action);$script:summary='Операция выполняется. Результат ещё не получен.';$script:raw='';$technical.Checked=$false;Show-Report;$timer.Start()
}
function Run-Safe([scriptblock]$body){try{& $body}catch{$status.Text='Не удалось выполнить действие.';$script:summary='Проверьте выбранные параметры. Подробности доступны в техническом отчёте.';$script:raw=$_.Exception.ToString();Show-Report}}
$selector.Add_TextChanged({$script:plan=$null;$bootstrap.Enabled=$false})
$inspect.Add_Click({Run-Safe {Start-Source 'inspect'}})
$catalog.Add_Click({Run-Safe {Start-Source 'catalog'}})
$resolve.Add_Click({Run-Safe {$script:plan=$null;Start-Source 'resolve' @(Get-SelectorValue)}})
$bootstrap.Add_Click({Run-Safe {
    Refresh-SourceTarget
    if($script:targetExists){throw 'Папка уже существует. Выберите новую папку.'}
    if(-not $script:plan){throw 'Сначала проверьте выбранную версию.'}
    if($FirstRun -and -not $script:plan.preparation_supported){throw 'Эта версия пока не поддерживает полный цикл сборки.'}
    if([Windows.Forms.MessageBox]::Show($form,('Создать новую папку и скачать инструменты загрузки? Текущая сборка не изменяется. Для полной загрузки и сборки рекомендуется от 500 Гб свободного места. '+$(if($script:plan.preparation_supported){'Подготовка сборки поддерживается.'}else{'Автоматическая подготовка сборки этой версии пока не поддерживается.'})),'Версии и исходники',[Windows.Forms.MessageBoxButtons]::YesNo) -ne 'Yes'){return}
    $script:newRoot=$null;Start-Source 'bootstrap' @($target.Text.Trim(),$script:plan.cef_commit,$script:plan.chromium_commit,$script:plan.depot_tools_commit)
}})
$open.Add_Click({Run-Safe {
    Refresh-SourceTarget
    if(-not $script:newRoot){throw 'Не найдена подготовленная рабочая среда.'}
    if($FirstRun){$script:resultRoot=$script:newRoot;$form.Close();return}
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$exe
    $psi.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Action UI -Root "{1}"' -f $controller,$script:newRoot
    $psi.WorkingDirectory=$script:newRoot;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
    $child=[Diagnostics.Process]::Start($psi);if(-not $child){throw 'Не удалось открыть Builder.'};$child.Dispose()
}})
$timer.Add_Tick({
    if(-not $script:proc){return}
    # Consume progress without blocking the WinForms thread; stdout remains one JSON document.
    for($i=0;$i -lt 64 -and -not $script:errDone -and $script:errTask.IsCompleted;$i++){
        try{
            $line=$script:errTask.GetAwaiter().GetResult()
            if($null -eq $line){$script:errDone=$true;break}
            if($line.StartsWith('TOMNY_PROGRESS:')){
                $message=$line.Substring(15) | ConvertFrom-Json -ErrorAction Stop
                $step=$message.step
                $status.Text=[string]$step;$script:summary=[string]$step+"`r`nОперация ещё не завершена.";Show-Report
            }else{[void]$script:errLines.AppendLine($line)}
        }catch{[void]$script:errLines.AppendLine($_.Exception.Message);if($script:errTask.IsFaulted -or $script:errTask.IsCanceled){$script:errDone=$true;break}}
        $script:errTask=$script:proc.StandardError.ReadLineAsync()
    }
    if(-not $script:proc.HasExited -or -not $script:outTask.IsCompleted -or -not $script:errDone){return}
    $timer.Stop();$p=$script:proc;$script:proc=$null
    try{
        $raw=$script:outTask.GetAwaiter().GetResult();$err=$script:errLines.ToString();$script:raw=$raw+"`r`n"+$err
        if($p.ExitCode -ne 0){
            $status.Text='Не завершено: '+(Get-ActionTitle $script:action)
            $script:summary='Операция не завершена. Подробности в техническом отчёте.'
            try{$failure=$raw | ConvertFrom-Json -ErrorAction Stop;if($failure.summary){$script:summary=[string]$failure.summary};$script:raw=(ConvertTo-Json -InputObject $failure -Depth 10)+"`r`n"+$err}catch{}
            Show-Report;return
        }
        $envelope=$raw | ConvertFrom-Json -ErrorAction Stop;$data=$envelope.result;$script:summary=[string]$envelope.summary;$script:raw=(ConvertTo-Json -InputObject $data -Depth 10)+"`r`n"+$err
        switch($script:action){
            'catalog' {$previous=$selector.Text;$selector.Items.Clear();[void]$selector.Items.Add($currentChoice);foreach($entry in $data){$major=if($entry.branch -eq [string]$cfg.cef_branch){($currentVersion -split '\.')[0]}elseif($entry.milestone){[string]$entry.milestone}else{'(поколение не определено)'};[void]$selector.Items.Add('Chromium '+$major+' — CEF '+[string]$entry.branch)};$selector.Text=$previous;$status.Text='Список веток получен.'}
            'resolve' {$script:plan=$data;$status.Text=if($data.preparation_supported){'Пара исходников подтверждена. Подготовка поддерживается.'}else{'Пара исходников подтверждена. Автоматическая подготовка сборки недоступна.'}}
            'bootstrap' {$script:newRoot=$data.workspace;$script:targetExists=$true;$status.Text='Новая среда создана. Chromium ещё не скачан.';try{Edit-BuilderWorkspaceRegistry 'add' $script:newRoot}catch{$status.Text='Среда создана, но не сохранена в списке. Подключите её вручную.'}}
            'inspect' {$status.Text='Локальные данные прочитаны. Исходники не изменены.'}
        }
        Show-Report
    }catch{$status.Text='Не удалось обработать результат.';$script:summary='Подробности доступны в техническом отчёте.';$script:raw=$script:raw+"`r`n"+$_.Exception.ToString();Show-Report}finally{$p.Dispose();Set-Buttons $false}
})
$form.Add_FormClosing({param($sender,$e) if($script:proc){$e.Cancel=$true;$status.Text='Операция выполняется. Дождитесь завершения.'}})
try{[void]$form.ShowDialog()}finally{$targetTimer.Stop();$targetTimer.Dispose();$timer.Stop();$timer.Dispose();$form.Dispose();$builderIcon.Dispose()}
if($FirstRun -and $script:resultRoot){return $script:resultRoot}
