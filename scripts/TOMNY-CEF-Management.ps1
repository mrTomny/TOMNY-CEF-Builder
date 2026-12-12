param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$python=Join-Path $Root 'chromium_git\chromium\src\third_party\cpython3\host\bin\python3.exe'
$tool=Join-Path $PSScriptRoot 'TOMNY-CEF-Management.py'
function Invoke-Management([string[]]$Arguments){
    foreach($part in $Arguments){if($part -match '["\r\n]' -or $part.EndsWith('\')){throw 'Недопустимый параметр диагностики.'}}
    $quoted=(@($Arguments | ForEach-Object {'"'+$_+'"'}) -join ' ')
    $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$python
    $psi.Arguments='-B -X utf8 "{0}" --root "{1}" {2}' -f $tool,$Root,$quoted
    $psi.WorkingDirectory=$Root;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
    $psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $psi.StandardOutputEncoding=[Text.Encoding]::UTF8;$psi.StandardErrorEncoding=[Text.Encoding]::UTF8
    $child=[Diagnostics.Process]::Start($psi);if(-not $child){throw 'Не удалось запустить диагностику.'}
    try{$stdout=$child.StandardOutput.ReadToEndAsync();$stderr=$child.StandardError.ReadToEndAsync();$child.WaitForExit();$text=$stdout.GetAwaiter().GetResult().TrimEnd();$err=$stderr.GetAwaiter().GetResult();if($child.ExitCode -ne 0){throw "Management error ($($child.ExitCode)): $text $err"};return $text}finally{$child.Dispose()}
}
function Get-ResourceReport {
    $os=Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 5
    $m=Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -OperationTimeoutSec 5
    $page=@(Get-CimInstance Win32_PageFileUsage -OperationTimeoutSec 5)
    $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Root))
    $cfg=Get-Content -LiteralPath (Join-Path $Root 'configs\build.json') -Raw | ConvertFrom-Json
    $savedJobs=$cfg.parallel_jobs
    $policyPath=Join-Path $Root 'state\build-control-policy.json'
    if(Test-Path -LiteralPath $policyPath){
        $policy=Get-Content -LiteralPath $policyPath -Raw | ConvertFrom-Json
        if($null -ne $policy.PSObject.Properties['parallel_jobs']){$savedJobs=$policy.parallel_jobs}
    }
    $data=[ordered]@{
        physical_total_GiB=[math]::Round($os.TotalVisibleMemorySize/1MB,2)
        physical_free_GiB=[math]::Round($os.FreePhysicalMemory/1MB,2)
        available_memory_GiB=[math]::Round($m.AvailableMBytes/1024,2)
        commit_used_GiB=[math]::Round($m.CommittedBytes/1GB,2)
        commit_limit_GiB=[math]::Round($m.CommitLimit/1GB,2)
        commit_headroom_GiB=[math]::Round(([double]$m.CommitLimit-[double]$m.CommittedBytes)/1GB,2)
        pagefiles=@($page|Select-Object Name,AllocatedBaseSize,CurrentUsage,PeakUsage)
        workspace_free_GiB=[math]::Round($drive.AvailableFreeSpace/1GB,2)
        configured_RAM_reserve_GiB=$cfg.min_free_ram_gb
        configured_disk_reserve_GiB=$cfg.min_free_disk_gb
        parallel_jobs=$savedJobs
        default_parallel_jobs=$cfg.parallel_jobs
        note='Read-only. Pagefile usage fields are MiB. No change to resource guard.'
    }
    $data|ConvertTo-Json -Depth 5
}
$form=New-Object Windows.Forms.Form
. (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
$builderIcon=Get-BuilderIcon $PSScriptRoot
$form.Icon=$builderIcon
$form.Text=Get-BuilderTitle 'Конфигурации и диагностика'
$form.ClientSize=New-Object Drawing.Size(780,710)
$form.MinimumSize=New-Object Drawing.Size(796,749)
$form.StartPosition='CenterScreen';$form.AutoScaleMode='Dpi'
$form.Font=New-Object Drawing.Font('Segoe UI',10)
$bg=[Drawing.Color]::FromArgb(24,26,31);$fg=[Drawing.Color]::FromArgb(231,233,238);$surface=[Drawing.Color]::FromArgb(42,46,54)
$form.BackColor=$bg;$form.ForeColor=$fg
function Label($text,$x,$y,$w,$h){$c=New-Object Windows.Forms.Label;$c.Text=$text;$c.SetBounds($x,$y,$w,$h);$form.Controls.Add($c);$c}
function Button($text,$x,$y,$w,$h){$c=New-Object Windows.Forms.Button;$c.Text=$text;$c.SetBounds($x,$y,$w,$h);$c.UseVisualStyleBackColor=$false;$c.FlatStyle='Flat';$c.BackColor=$surface;$c.ForeColor=$fg;$form.Controls.Add($c);$c}
function Combo($x,$y,$w,$items){$c=New-Object Windows.Forms.ComboBox;$c.SetBounds($x,$y,$w,28);$c.DropDownStyle='DropDownList';$c.BackColor=$surface;$c.ForeColor=$fg;foreach($item in $items){[void]$c.Items.Add([string]$item)};if($c.Items.Count){$c.SelectedIndex=0};$form.Controls.Add($c);$c}
$null=Label 'Расширенная диагностика: проверка ресурсов и подготовка профиля 0.1.2.' 16 12 748 28
$inspect=Button 'Текущая конфигурация' 16 48 238 34
$resources=Button 'Память и диск' 266 48 238 34
$refresh=Button 'Обновить список версий' 516 48 248 34
$null=Label 'Эталон / дистрибутив:' 16 98 210 25
$releaseBox=Combo 230 95 534 @()
$media=Button 'Черновик H.264 / AAC' 16 136 238 34
$baseline=Button 'Черновик без изменений' 266 136 238 34
$check=Button 'Проверить последний план' 516 136 248 34
$null=Label 'Ручное испытание:' 16 186 190 26
$testBox=Combo 210 183 330 @('packaged_client','packaged_simple','https_navigation','h264_playback','aac_playback','vp9_playback','av1_playback','gpu_acceleration','sandbox','sdk_integration')
$resultBox=Combo 552 183 212 @('NOT_TESTED','PASS','FAIL')
$record=Button 'Записать результат' 16 224 238 34
$history=Button 'История испытаний' 266 224 238 34
$open=Button 'Папка локальных записей' 516 224 248 34
$output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Both';$output.WordWrap=$false;$output.SetBounds(16,344,748,254);$output.Anchor='Top, Bottom, Left, Right';$output.BackColor=$surface;$output.ForeColor=$fg;$output.Font=New-Object Drawing.Font('Consolas',10);$form.Controls.Add($output)
$opLabel=Label 'Ожидание операции.' 16 270 748 42
$opBar=New-Object Windows.Forms.ProgressBar;$opBar.SetBounds(16,315,748,17);$opBar.Anchor='Top, Left, Right';$form.Controls.Add($opBar)
$validate=Button 'Проверить GN (H.264 / AAC)' 16 610 360 36;$validate.Anchor='Bottom, Left'
$prepare=Button 'Подготовить сборку 0.1.2' 388 610 376 36;$prepare.Anchor='Bottom, Right'
$technical=Button 'Технический отчёт / краткий итог' 16 658 490 34;$technical.Anchor='Bottom, Left';$technical.Enabled=$false
$close=Button 'Закрыть' 526 658 238 34;$close.Anchor='Bottom, Right'
$script:lastPlan=$null;$script:lastPlanRelease=$null
function Selected-Release {if($releaseBox.SelectedIndex -lt 0){throw 'Выберите дистрибутив.'};[string]$releaseBox.SelectedItem}
function Run-Operation([scriptblock]$body){$technical.Enabled=$false;try{$output.Text=Format-ManagementText ((& $body | Out-String).TrimEnd())}catch{$output.Text='FAIL: '+$_.Exception.Message}}
# Windows PowerShell 5.1 may return an entire JSON array as one pipeline object.
# Assign first, then enumerate the array itself, never a pipeline array wrapper.
function Get-ReleaseNames([string]$Json){
    $entries=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    $seen=@{}
    foreach($entry in $entries){
        $name=$entry.release
        if($name -isnot [string] -or $name -notmatch '^TOMNY CEF [0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?$'){throw 'Invalid release entry.'}
        if($seen.ContainsKey($name)){throw 'Duplicate release entry.'}
        $seen[$name]=$true
        $name
    }
}
function Format-ManagementText([string]$Text){
    return (Format-BuilderUnits ($Text -replace '\r\n|\r|\n', "`r`n"))
}
function Refresh-Releases {
    $previous=[string]$releaseBox.SelectedItem
    $data=Invoke-Management @('releases')
    $names=@(Get-ReleaseNames $data)
    $releaseBox.BeginUpdate()
    try{
        $releaseBox.Items.Clear()
        foreach($name in $names){[void]$releaseBox.Items.Add($name)}
        if($releaseBox.Items.Count){$i=$releaseBox.Items.IndexOf($previous);$releaseBox.SelectedIndex=[math]::Max(0,$i)}
    }finally{$releaseBox.EndUpdate()}
    $data
}
function New-Draft([string]$Profile){
    $data=Invoke-Management @('draft','--profile',$Profile,'--release',(Selected-Release))
    $script:lastPlan=($data|ConvertFrom-Json).id
    $script:lastPlanRelease=Selected-Release
    $data
}
$inspect.Add_Click({Run-Operation {Invoke-Management @('inspect')}})
# CIM is isolated in a job so slow WMI does not freeze the window.
$script:resourceJob=$null
$timer=New-Object Windows.Forms.Timer;$timer.Interval=250
$timer.Add_Tick({
    if($script:resourceJob -and $script:resourceJob.State -in @('Completed','Failed','Stopped')){
        try{$output.Text=Format-ManagementText ((Receive-Job -Job $script:resourceJob -ErrorAction Stop|Out-String).TrimEnd())}catch{$output.Text='FAIL: '+$_.Exception.Message}
        finally{Remove-Job -Job $script:resourceJob -Force;$script:resourceJob=$null;$resources.Enabled=$true;$timer.Stop()}
    }
})
$resources.Add_Click({try{
    $resources.Enabled=$false;$output.Text='Измерение ресурсов…'
    $resourceCode=(Get-Command Get-ResourceReport -CommandType Function).ScriptBlock.ToString()
    $script:resourceJob=Start-Job -ArgumentList $Root,$resourceCode -ScriptBlock {param($Root,$code);$ErrorActionPreference='Stop'; & ([scriptblock]::Create($code))}
    $timer.Start()
}catch{$resources.Enabled=$true;$output.Text='FAIL: '+$_.Exception.Message}})
$refresh.Add_Click({Run-Operation {Refresh-Releases}})
$media.Add_Click({Run-Operation {New-Draft 'media'}})
$baseline.Add_Click({Run-Operation {New-Draft 'baseline'}})
$check.Add_Click({Run-Operation {if(-not $script:lastPlan -or $script:lastPlanRelease -ne (Selected-Release)){throw 'Сначала создайте черновик для выбранной версии.'};Invoke-Management @('check','--id',$script:lastPlan)}})
$record.Add_Click({Run-Operation {
    $name=Selected-Release;$test=[string]$testBox.SelectedItem;$result=[string]$resultBox.SelectedItem
    if([Windows.Forms.MessageBox]::Show($form,"Сохранить ручное наблюдение?`n$name / $test / $result",'Ручная проверка',[Windows.Forms.MessageBoxButtons]::YesNo) -eq 'Yes'){
        Invoke-Management @('record','--release',$name,'--test',$test,'--result',$result)
    }else{'Отменено. Результат не записан.'}
}})
$history.Add_Click({Run-Operation {Invoke-Management @('history','--release',(Selected-Release))}})
$open.Add_Click({try{$folder=Join-Path $Root 'state\management';if(-not [IO.Directory]::Exists($folder)){throw 'Записи ещё не созданы.'};Start-Process explorer.exe -ArgumentList ('"'+$folder+'"')}catch{$output.Text=$_.Exception.Message}})
# Read the progress protocol on the UI timer, without background PowerShell callbacks.
$script:gnProcess=$null;$script:gnLine=$null;$script:gnStderr=$null
$script:opLines=New-Object 'System.Collections.Generic.List[string]'
$script:opMode='';$script:opStep=0;$script:opStarted=[datetime]::UtcNow
$script:opRaw='';$script:opSummary='';$script:showRaw=$false;$script:opProtocolError=''
$gnTimer=New-Object Windows.Forms.Timer;$gnTimer.Interval=250
$gnControls=@($inspect,$resources,$refresh,$releaseBox,$media,$baseline,$check,$testBox,$resultBox,$record,$history,$open,$validate,$prepare,$technical)
$validationStages=@('Проверка выбранной версии и черновика','Проверка инструментов, ревизий и свободного места','Создание изолированных каталогов','GN: исходная конфигурация (генерация и чтение параметров)','GN: профиль H.264 / AAC (генерация и чтение параметров)','Сравнение эффективных параметров и исходных данных','Сохранение отчёта')
$preparationStages=@('Поиск успешной проверки GN','Сверка контрольных сумм и черновика','Проверка инструментов и ревизий','Сохранение исходного и будущего args.gn','Повторная сверка и регистрация подготовки')
function Get-OperationSummary($r,[int]$code){
    if($code -ne 0 -or $r.error -or $r.gn_validation -eq 'FAIL'){
        return "Ошибка операции. Рабочая конфигурация не изменена.`r`nПричина: $($r.error)`r`nОткройте технический отчёт для подробностей."
    }
    if($r.status -eq 'VALIDATED_NOT_APPLIED'){
        return "Проверка GN успешно завершена.`r`nЭталон: $($r.release)`r`nКодеки: $($r.baseline_effective.proprietary_codecs) -> $($r.media_effective.proprietary_codecs)`r`nFFmpeg: $($r.baseline_effective.ffmpeg_branding) -> $($r.media_effective.ffmpeg_branding)`r`nРабочая сборка не изменена. Компиляция и воспроизведение не проверялись.`r`nЛицензионная проверка необходима перед распространением.`r`nСледующий шаг: Подготовить сборку 0.1.2."
    }
    if($r.status -eq 'PREPARED_NOT_APPLIED'){
        return "Подготовка TOMNY CEF 0.1.2 завершена.`r`nИсходный и будущий args.gn сохранены отдельно и проверены.`r`nРабочая конфигурация не изменена. Компиляция не запускалась.`r`nЗапуск новой сборки потребует обновления контроллера.`r`nЛицензионная проверка необходима перед распространением.`r`nЗапись: $($r.local_file)"
    }
    return 'Неожиданный формат результата. Проверьте технический отчёт.'
}
$gnTimer.Add_Tick({
    if(-not $script:gnProcess){return}
    $finished=$false
    try{
        $stages=if($script:opMode -eq 'validate-media'){$validationStages}else{$preparationStages}
        # Drain a bounded number of completed lines each tick; never block waiting for a line.
        for($i=0;$i -lt 100 -and $script:gnLine -and $script:gnLine.IsCompleted;$i++){
            $line=$script:gnLine.GetAwaiter().GetResult()
            if($null -eq $line){$script:gnLine=$null;break}
            if($line.StartsWith('PROGRESS ')){
                try{
                    $progressEvent=ConvertFrom-Json -InputObject $line.Substring(9) -ErrorAction Stop
                    $step=[int]$progressEvent.step
                    if($progressEvent.total -ne $stages.Count -or $step -lt 1 -or $step -gt $stages.Count -or $step -lt $script:opStep){throw 'Некорректное событие прогресса.'}
                    $script:opStep=$step;$opBar.Value=$step-1
                }catch{$script:opProtocolError=$_.Exception.Message}
            }else{$script:opLines.Add($line)}
            $script:gnLine=$script:gnProcess.StandardOutput.ReadLineAsync()
        }
        $elapsed=([datetime]::UtcNow-$script:opStarted).ToString('hh\:mm\:ss')
        $opLabel.Text=if($script:opStep){"Этап $($script:opStep) из $($stages.Count): $($stages[$script:opStep-1]) | $elapsed"}else{"Запуск операции | $elapsed"}
        if(-not $script:gnProcess.HasExited -or $script:gnLine -or -not $script:gnStderr.IsCompleted){return}
        $finished=$true
        $code=$script:gnProcess.ExitCode
        $json=$script:opLines -join "`r`n"
        $script:opRaw="Exit code: $code`r`n$json`r`n"+$script:gnStderr.GetAwaiter().GetResult()
        if($script:opProtocolError){$script:opRaw+="`r`nProgress protocol: "+$script:opProtocolError;throw $script:opProtocolError}
        $r=ConvertFrom-Json -InputObject $json -ErrorAction Stop
        $script:opSummary=Get-OperationSummary $r $code
        $ok=($code -eq 0 -and $r.status -in @('VALIDATED_NOT_APPLIED','PREPARED_NOT_APPLIED'))
        if($ok){$opBar.Value=$opBar.Maximum}
        $opLabel.Text=if($ok){"Успешно завершено | $elapsed"}else{"Ошибка | код $code | $elapsed"}
        $output.Text=Format-ManagementText $script:opSummary
    }catch{
        $script:opRaw=($script:opRaw+"`r`n"+($script:opLines -join "`r`n")+"`r`n"+$_.Exception.Message)
        $script:opSummary='Не удалось прочитать результат операции. Проверьте технический отчёт.'
        $output.Text=$script:opSummary
        # Keep controls disabled until the child actually exits.
        if(-not $script:gnProcess.HasExited){return}
        $finished=$true
        $opLabel.Text='Ошибка обработки результата.'
    }finally{
        if($finished -and $script:gnProcess -and $script:gnProcess.HasExited){
            $gnTimer.Stop();$script:gnProcess.Dispose();$script:gnProcess=$null
            foreach($c in $gnControls){$c.Enabled=$true}
            $script:showRaw=$false
        }
    }
})
function Start-GnOperation([string]$Mode,[string]$Argument){
    if($script:gnProcess -or $script:resourceJob){throw 'Другая операция ещё выполняется.'}
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=$python;$psi.WorkingDirectory=$Root
    $psi.Arguments='-B -u -X utf8 "{0}" --root "{1}" {2} {3} --progress' -f $tool,$Root,$Mode,$Argument
    $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $psi.StandardOutputEncoding=[Text.Encoding]::UTF8;$psi.StandardErrorEncoding=[Text.Encoding]::UTF8
    $script:opMode=$Mode;$script:opStep=0;$script:opStarted=[datetime]::UtcNow;$script:opLines.Clear();$script:opRaw='';$script:opSummary='';$script:showRaw=$false;$script:opProtocolError=''
    $opBar.Maximum=if($Mode -eq 'validate-media'){7}else{5};$opBar.Value=0
    $script:gnProcess=[Diagnostics.Process]::Start($psi)
    if(-not $script:gnProcess){throw 'Не удалось запустить операцию.'}
    $script:gnLine=$script:gnProcess.StandardOutput.ReadLineAsync();$script:gnStderr=$script:gnProcess.StandardError.ReadToEndAsync()
    foreach($c in $gnControls){$c.Enabled=$false}
    $output.Text='Выполняется фоновая операция. Полоса показывает завершённые этапы, а не процент времени. Рабочий args.gn не меняется.'
    $gnTimer.Start()
}
$validate.Add_Click({try{
    if(-not $script:lastPlan -or $script:lastPlan -notmatch '^[a-f0-9]{32}$' -or $script:lastPlanRelease -ne (Selected-Release)){throw 'Выберите последнюю сборку и создайте черновик H.264 / AAC.'}
    if([Windows.Forms.MessageBox]::Show($form,'GN создаст отдельные каталоги. Компиляция не запускается. Продолжить?','Проверка GN',[Windows.Forms.MessageBoxButtons]::YesNo) -ne 'Yes'){return}
    Start-GnOperation 'validate-media' ('--id '+$script:lastPlan)
}catch{$output.Text='FAIL: '+$_.Exception.Message}})
$prepare.Add_Click({try{
    if((Selected-Release) -ne 'TOMNY CEF 0.1.1'){throw 'Выберите TOMNY CEF 0.1.1.'}
    if([Windows.Forms.MessageBox]::Show($form,'Создать локальную подготовку 0.1.2 на основе успешного отчёта GN? Рабочий args.gn и бинарные файлы не меняются.','Подготовка сборки',[Windows.Forms.MessageBoxButtons]::YesNo) -ne 'Yes'){return}
    Start-GnOperation 'prepare-media' '--release "TOMNY CEF 0.1.1"'
}catch{$output.Text='FAIL: '+$_.Exception.Message}})
$technical.Add_Click({$script:showRaw=-not $script:showRaw;$output.Text=Format-ManagementText $(if($script:showRaw){$script:opRaw}else{$script:opSummary})})
$form.Add_FormClosing({param($sender,$eventArgs)
    if($script:gnProcess -and $eventArgs.CloseReason -eq [Windows.Forms.CloseReason]::UserClosing){$eventArgs.Cancel=$true;$opLabel.Text='Операция ещё выполняется. Закрытие доступно после завершения.'}
})
$close.Add_Click({$form.Close()})
try{
    Run-Operation {Refresh-Releases|Out-Null;Invoke-Management @('inspect')}
    [void]$form.ShowDialog()
}finally{
    $gnTimer.Stop();$gnTimer.Dispose()
    if($script:gnProcess){$script:gnProcess.Dispose()}
    $timer.Stop();$timer.Dispose()
    if($script:resourceJob){Remove-Job -Job $script:resourceJob -Force}
    $form.Dispose();$builderIcon.Dispose()
}
