param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$python=Join-Path $Root 'chromium_git\chromium\src\third_party\cpython3\host\bin\python3.exe'
$tool=Join-Path $PSScriptRoot 'TOMNY-CEF-GnConfig.py'
. (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
$builderIcon=Get-BuilderIcon $PSScriptRoot
$form=New-Object Windows.Forms.Form
$form.Icon=$builderIcon
$form.Text=Get-BuilderTitle 'Настройки сборки (GN)'
$form.ClientSize=New-Object Drawing.Size(800,720);$form.MinimumSize=New-Object Drawing.Size(816,759)
$form.StartPosition='CenterScreen';$form.AutoScaleMode='Dpi';$form.Font=New-Object Drawing.Font('Segoe UI',10)
$bg=[Drawing.Color]::FromArgb(24,26,31);$fg=[Drawing.Color]::FromArgb(231,233,238);$surface=[Drawing.Color]::FromArgb(42,46,54)
$form.BackColor=$bg;$form.ForeColor=$fg
function Label($text,$x,$y,$w,$h){$c=New-Object Windows.Forms.Label;$c.Text=$text;$c.SetBounds($x,$y,$w,$h);$form.Controls.Add($c);$c}
function Button($text,$x,$y,$w,$h){$c=New-Object Windows.Forms.Button;$c.Text=$text;$c.SetBounds($x,$y,$w,$h);$c.FlatStyle='Flat';$c.UseVisualStyleBackColor=$false;$c.BackColor=$surface;$c.ForeColor=$fg;$form.Controls.Add($c);$c}
function Combo($x,$y,$w,$items){$c=New-Object Windows.Forms.ComboBox;$c.SetBounds($x,$y,$w,28);$c.DropDownStyle='DropDownList';$c.BackColor=$surface;$c.ForeColor=$fg;foreach($item in $items){[void]$c.Items.Add([string]$item)};if($c.Items.Count){$c.SelectedIndex=0};$form.Controls.Add($c);$c}
$null=Label 'Настройки текущей сборки Windows x64. Наведите курсор на параметр для пояснения.' 16 12 768 44
$null=Label 'Параметр' 16 58 290 25;$null=Label 'Сохранённое значение' 314 58 234 25;$null=Label 'Новое значение' 556 58 228 25
$fields=[ordered]@{
    proprietary_codecs=@('true','false');ffmpeg_branding=@('Chromium','Chrome','ChromeOS');enable_widevine=@('true','false');is_official_build=@('true','false');symbol_level=@('0','1','2');generate_about_credits=@('true','false');chrome_pgo_phase=@('0','1','2')
}
$tips=New-Object Windows.Forms.ToolTip
$descriptions=@{
    proprietary_codecs='Добавляет поддержку H.264/AAC при совместимом наборе кодеков. Проверьте лицензии перед распространением.'
    ffmpeg_branding='Выбор набора кодеков FFmpeg. Расширенный набор сам по себе не гарантирует воспроизведение.'
    enable_widevine='Включает инфраструктуру DRM. Не устанавливает модуль Widevine и не гарантирует работу защищённых сервисов.'
    is_official_build='Меняет режим оптимизации Chromium; может изменить требования к инструментам и профилям. Не является официальной сертификацией.'
    symbol_level='Больше символов — удобнее диагностика, но больше время сборки и размер файлов.'
    generate_about_credits='Формирует список авторов и лицензий компонентов. Не заменяет юридическую проверку.'
    chrome_pgo_phase='0 — без PGO, 1 — сбор инструментированных данных, 2 — оптимизация по готовому совместимому профилю. Требуются дополнительные ресурсы.'
}
$boxes=@{};$labels=@{};$y=86
foreach($key in $fields.Keys){
    $nameLabel=Label (Get-BuilderGnName $key) 16 ($y+3) 292 30
    $tips.SetToolTip($nameLabel,$descriptions[$key])
    $labels[$key]=Label '—' 314 ($y+3) 234 30
    $choices=@('Без изменения')+@($fields[$key]|ForEach-Object {Format-BuilderGnValue $key $_})
    $boxes[$key]=Combo 556 $y 228 $choices;$tips.SetToolTip($boxes[$key],$descriptions[$key]);$y+=36
}
$null=Label '«Не задано явно» — фактическое значение пока неизвестно. Проверка покажет значения предложенной конфигурации. Кодеки и DRM требуют проверки лицензий.' 16 340 768 44
$null=Label 'Профиль (латиница, цифры, _ и -):' 16 388 330 25
$profileBox=Combo 350 384 434 @();$profileBox.DropDownStyle='DropDown'
$save=Button 'Сохранить профиль' 16 420 248 34;$load=Button 'Загрузить профиль' 276 420 248 34;$refresh=Button 'Обновить значения' 536 420 248 34
$preview=Button 'Предпросмотр' 16 462 248 34;$validate=Button 'Проверить (без сборки)' 276 462 248 34;$apply=Button 'Применить настройки' 536 462 248 34;$apply.Enabled=$false
$restore=Button 'Отменить последнее применение' 16 504 376 34;$legacy=Button 'Расширенная диагностика' 404 504 380 34
$status=Label 'Ожидание…' 16 548 768 32
$bar=New-Object Windows.Forms.ProgressBar;$bar.SetBounds(16,581,768,12);$form.Controls.Add($bar)
$output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.WordWrap=$true;$output.BackColor=$surface;$output.ForeColor=$fg;$output.SetBounds(16,602,768,70);$output.Anchor='Top,Bottom,Left,Right';$form.Controls.Add($output)
$close=Button 'Закрыть' 536 680 248 30;$close.Anchor='Bottom,Right'
$openLogs=Button 'Локальные записи' 16 680 228 30;$openLogs.Anchor='Bottom,Left'
$technical=New-Object Windows.Forms.CheckBox;$technical.Text='Технические сведения';$technical.SetBounds(256,680,268,30);$technical.Anchor='Bottom,Left';$form.Controls.Add($technical)
$script:reportSummary='';$script:reportRaw=''
function Show-GnReport { $output.Text=if($technical.Checked){$script:reportRaw}else{Format-BuilderUnits $script:reportSummary} }
function Set-GnReport([string]$Summary,[string]$Raw){$script:reportSummary=$Summary;$script:reportRaw=$Raw;Show-GnReport}
$technical.Add_CheckedChanged({Show-GnReport})
$script:proc=$null;$script:validId=$null;$script:action='';$script:started=[datetime]::MinValue;$script:outTask=$null;$script:errTask=$null;$script:legacyProcess=$null
$controls=@($save,$load,$refresh,$preview,$validate,$apply,$restore,$legacy,$profileBox,$close)+@($boxes.Values)
function Invalidate-Validation{$script:validId=$null;$apply.Enabled=$false}
foreach($box in $boxes.Values){$box.Add_SelectedIndexChanged({Invalidate-Validation})}
function Selected-Overrides {
    $argsList=@();foreach($k in $fields.Keys){if($boxes[$k].SelectedIndex -gt 0){$argsList+=@('--set',($k+'='+[string]($fields[$k][($boxes[$k].SelectedIndex-1)])))}};return $argsList
}
function Set-ProfileList($items){$previous=$profileBox.Text;$profileBox.Items.Clear();foreach($n in $items){if($n){[void]$profileBox.Items.Add([string]$n)}};$profileBox.Text=$previous}
function Set-Choices($changes){foreach($k in $fields.Keys){$boxes[$k].SelectedIndex=0;$property=$changes.PSObject.Properties[$k];if($property){$idx=[array]::IndexOf([array]($fields[$k]),[string]$property.Value)+1;if($idx -lt 1){throw 'Unknown profile value'};$boxes[$k].SelectedIndex=$idx}}}
function Update-Current($data){foreach($k in $fields.Keys){$labels[$k].Text=Format-BuilderGnValue $k ([string]$data.explicit.PSObject.Properties[$k].Value)};Set-ProfileList $data.profiles}
function Start-Config([string]$Action,[string[]]$Arguments=@()){
    if($script:proc){throw 'Операция уже выполняется.'}
    if($Action -ne 'apply'){Invalidate-Validation}
    foreach($a in $Arguments){if($a -notmatch '^[A-Za-z0-9_=-]+$'){throw 'Недопустимый параметр.'}}
    $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$python
    $psi.Arguments='-B -u -X utf8 "{0}" --root "{1}" {2} {3}' -f $tool,$Root,$Action,($Arguments -join ' ')
    $psi.WorkingDirectory=$Root;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $psi.StandardOutputEncoding=[Text.Encoding]::UTF8;$psi.StandardErrorEncoding=[Text.Encoding]::UTF8
    $script:proc=[Diagnostics.Process]::Start($psi);if(-not $script:proc){throw 'Не удалось запустить GN manager.'}
    $script:outTask=$script:proc.StandardOutput.ReadToEndAsync();$script:errTask=$script:proc.StandardError.ReadToEndAsync()
    $script:action=$Action;$script:started=[datetime]::UtcNow
    foreach($c in $controls){$c.Enabled=$false};$bar.Style='Marquee';$bar.MarqueeAnimationSpeed=25;Set-GnReport 'Выполняется операция. Компиляция не запускается.' $Action;$timer.Start()
}
function Run-Safe([scriptblock]$body){try{& $body}catch{$status.Text='Не удалось выполнить действие.';Set-GnReport 'Проверьте параметры и состояние сборки. Подробности — в технических сведениях.' $_.Exception.Message}}
$timer=New-Object Windows.Forms.Timer;$timer.Interval=250
$timer.Add_Tick({
    if(-not $script:proc){return}
    $status.Text='Выполняется операция | прошло '+([datetime]::UtcNow-$script:started).ToString('hh\:mm\:ss')
    if(-not $script:proc.HasExited -or -not $script:outTask.IsCompleted -or -not $script:errTask.IsCompleted){return}
    $timer.Stop();$p=$script:proc;$script:proc=$null;$action=$script:action;$bar.Style='Blocks';$bar.Value=0
    foreach($c in $controls){$c.Enabled=$true};$apply.Enabled=$false
    try{
        $raw=$script:outTask.GetAwaiter().GetResult();$err=$script:errTask.GetAwaiter().GetResult()
        if($p.ExitCode -ne 0){Invalidate-Validation;$status.Text='Операция не завершена.';Set-GnReport 'Проверьте параметры, свободное место и состояние сборки. Подробности — в технических сведениях.' ($err+"`r`n"+$raw);return}
        $data=$raw|ConvertFrom-Json -ErrorAction Stop;$status.Text=Format-BuilderGnStatus $data.status;$bar.Value=100
        switch($action){
            {$_ -in @('inspect','preview')} {
                Update-Current $data
                $rows=@();if($data.changed -or $data.rebuild_required){$rows+='Для использования изменённых настроек потребуется компиляция.'}else{$rows+='Изменений, требующих новой компиляции, не обнаружено в доступных данных.'}
                foreach($k in $fields.Keys){$old=$data.explicit.PSObject.Properties[$k].Value;$new=$data.candidate.PSObject.Properties[$k].Value;if($old -ne $new){$rows+=((Get-BuilderGnName $k)+': '+(Format-BuilderGnValue $k $old)+' → '+(Format-BuilderGnValue $k $new))}}
                if(-not $data.changed){$rows+='Нет изменений.'};Set-GnReport ($rows -join "`r`n") ($raw+"`r`n"+$err)
            }
            'validate' {
                $script:validId=[string]$data.id;$apply.Enabled=[bool]$data.changed
                $rows=@('Фактические значения предложенных настроек. Текущая сборка не изменена.');foreach($k in $fields.Keys){$pValue=$data.effective.PSObject.Properties[$k];$rows+=((Get-BuilderGnName $k)+': '+(Format-BuilderGnValue $k ([string]$pValue.Value)))};Set-GnReport ($rows -join "`r`n") ($raw+"`r`n"+$err)
            }
            'save-profile' {Set-ProfileList $data.profiles;Set-GnReport 'Профиль сохранён. Активные параметры не изменены.' $raw}
            'load-profile' {Set-ProfileList $data.profiles;Set-Choices $data.changes;Set-GnReport 'Профиль загружен. Нажмите «Предпросмотр» или «Проверить (без сборки)».' $raw}
            'apply' {Invalidate-Validation;Set-GnReport 'Настройки применены и сохранена резервная копия. Перед упаковкой скомпилируйте движок. Нажмите «Обновить значения».' $raw}
            'restore' {Invalidate-Validation;Set-GnReport ('Прежние настройки восстановлены. '+$(if($data.rebuild_required){'Требуется компиляция.'}else{'Повторная компиляция не требуется.'})+' Нажмите «Обновить значения».') $raw}
        }
    }catch{Invalidate-Validation;$status.Text='Не удалось выполнить действие.';Set-GnReport 'Проверьте параметры и состояние сборки. Подробности — в технических сведениях.' $_.Exception.Message}finally{$p.Dispose()}
})
$refresh.Add_Click({Run-Safe {Start-Config 'inspect'}})
$preview.Add_Click({Run-Safe {Start-Config 'preview' @(Selected-Overrides)}})
$validate.Add_Click({Run-Safe {Start-Config 'validate' @(Selected-Overrides)}})
$save.Add_Click({Run-Safe {if($profileBox.Text -notmatch '^[A-Za-z0-9_][A-Za-z0-9_-]{0,47}$'){throw 'Введите имя профиля.'};Start-Config 'save-profile' (@('--name',$profileBox.Text)+@(Selected-Overrides))}})
$load.Add_Click({Run-Safe {if($profileBox.Text -notmatch '^[A-Za-z0-9_][A-Za-z0-9_-]{0,47}$'){throw 'Выберите имя профиля.'};Start-Config 'load-profile' @('--name',$profileBox.Text)}})
$apply.Add_Click({Run-Safe {if(-not $script:validId){throw 'Сначала проверьте GN.'};if([Windows.Forms.MessageBox]::Show($form,'Заменить только args.gn? Сборка не запускается. Прежняя конфигурация сохраняется, для нового релиза потребуется компиляция.','Применение',[Windows.Forms.MessageBoxButtons]::YesNo) -eq 'Yes'){Start-Config 'apply' @('--id',$script:validId)}}})
$restore.Add_Click({Run-Safe {if([Windows.Forms.MessageBox]::Show($form,'Восстановить args.gn до последнего применения? Только если после него не было новой компиляции.','Восстановление',[Windows.Forms.MessageBoxButtons]::YesNo) -eq 'Yes'){Start-Config 'restore'}}})
$legacy.Add_Click({Run-Safe {
    if($script:legacyProcess -and -not $script:legacyProcess.HasExited){throw 'Окно диагностики уже открыто.'};if($script:legacyProcess){$script:legacyProcess.Dispose()}
    $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe';$psi.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Root "{1}"' -f (Join-Path $PSScriptRoot 'TOMNY-CEF-Management.ps1'),$Root;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.WorkingDirectory=$Root;$script:legacyProcess=[Diagnostics.Process]::Start($psi)
}})
$openLogs.Add_Click({Run-Safe {$path=Join-Path $Root 'state\gn-config';if(-not [IO.Directory]::Exists($path)){throw 'Записей пока нет.'};Start-Process -FilePath 'explorer.exe' -ArgumentList ('"'+$path+'"')}})
$close.Add_Click({$form.Close()})
$form.Add_FormClosing({param($sender,$eventArgs)if($script:proc){$eventArgs.Cancel=$true;$status.Text='Дождитесь завершения операции.'}})
$form.Add_Shown({Run-Safe {Start-Config 'inspect'}})
try{[void]$form.ShowDialog()}finally{$timer.Stop();$timer.Dispose();if($script:proc){$script:proc.Dispose()};if($script:legacyProcess){$script:legacyProcess.Dispose()};$tips.Dispose();$form.Dispose();$builderIcon.Dispose()}
