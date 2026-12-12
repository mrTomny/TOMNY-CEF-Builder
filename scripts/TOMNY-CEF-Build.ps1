# TOMNY CEF - background controller and source download (Windows PowerShell 5.1 x64)
[CmdletBinding()]
param(
    [ValidateSet('UI','Test','Fetch','Prepare','Compile','RebuildSdk','RebuildMedia','Pause','Resume','Status','Configure','Worker','Payload','Task','FetchPayload','PreparePayload')]
    [string]$Action = 'UI',
    [string]$Root,
    [switch]$ChooseWorkspace,
    [switch]$ManageWorkspaces,
    [switch]$ForceWorkspaceManager,
    [switch]$WorkspaceManagerSelfTest,
    [string]$TestRegistry,
    [switch]$FirstRunSelfTest,
    [string]$RunId,
    [string]$SessionId,
    [int]$TaskNumber = 0,
    [ValidateSet('SyntheticTest','SourceDownload','BuildPreparation','Compilation')][string]$Mode = 'SyntheticTest',
    [ValidateRange(1,100)][int]$CpuLimit = 25,
    [ValidateRange(1,2147483647)][int]$ParallelJobs,
    [ValidateSet('Idle','BelowNormal','Normal')][string]$Priority = 'Idle'
)
$ErrorActionPreference = 'Stop'
$Script = $PSCommandPath
# All controller processes share the installation update gate, independently of workspace.
$builderInstall = Split-Path -Parent $PSScriptRoot
$script:builderUpdateGate = [IO.File]::Open((Join-Path $builderInstall '.builder-update.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::ReadWrite)
if(-not $Root){$Root=Split-Path -Parent $PSScriptRoot}
$Root = [IO.Path]::GetFullPath($Root).TrimEnd('\')
function Get-WorkspaceRoot([string]$Candidate) {
    if($Candidate -notmatch '^[A-Za-z]:\\'){throw 'Choose an absolute local drive directory.'}
    $full=[IO.Path]::GetFullPath($Candidate).TrimEnd('\')
    if($full -eq [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Candidate)).TrimEnd('\')){throw 'Choose a workspace directory, not the drive root.'}
    $config=Join-Path $full 'configs\build.json'
    if(-not [IO.File]::Exists($config)){throw 'Missing workspace configuration. Attach the prepared workspace first.'}
    $data=Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    if(-not $data.root -or [IO.Path]::GetFullPath([string]$data.root).TrimEnd('\') -ne $full){throw 'Workspace config root mismatch. Moving an existing Chromium build is not supported.'}
    return $full
}
function Get-WorkspaceKey([string]$Path) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($Path).TrimEnd('\').ToUpperInvariant()))).Replace('-','')}
    finally{$sha.Dispose()}
}
function Select-BuilderWorkspace([string]$Initial,$Owner=$null) {
    Add-Type -AssemblyName System.Windows.Forms
    $picker=New-Object Windows.Forms.FolderBrowserDialog
    $picker.Description='Выберите подготовленную рабочую папку CEF (с configs/build.json).'
    $picker.ShowNewFolderButton=$false
    $picker.SelectedPath=$Initial
    try{
        $answer=if($Owner){$picker.ShowDialog($Owner)}else{$picker.ShowDialog()}
        if($answer -eq [Windows.Forms.DialogResult]::OK){return (Get-WorkspaceRoot $picker.SelectedPath)}
    }finally{$picker.Dispose()}
}
function Start-WorkspaceUI([string]$Candidate) {
    $target=Get-WorkspaceRoot $Candidate
    $controller=$Script
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Action UI -Root "{1}"' -f $controller,$target
    $psi.WorkingDirectory=$target;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
    $child=[Diagnostics.Process]::Start($psi)
    if(-not $child){throw 'Could not start Builder.'};$child.Dispose()
}
function Show-BuilderFirstRun([string]$Initial,[switch]$SmokeTest) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-UiPoll.ps1')
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-About.ps1')
    $icon=Get-BuilderIcon $PSScriptRoot
    $form=New-Object Windows.Forms.Form
    $form.Icon=$icon;$form.Text=Get-BuilderTitle 'Первый запуск';$form.StartPosition='CenterScreen'
    $form.AutoScaleMode='Dpi';$form.ClientSize=New-Object Drawing.Size(620,550)
    $form.AutoScroll=$true;$form.AutoScrollMinSize=New-Object Drawing.Size(620,550)
    $area=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.ClientSize=New-Object Drawing.Size([math]::Min(620,$area.Width-40),[math]::Min(550,$area.Height-70))
    $form.Font=New-Object Drawing.Font('Segoe UI',10);$form.BackColor=[Drawing.Color]::FromArgb(24,26,31);$form.ForeColor=[Drawing.Color]::Gainsboro
    function Welcome-Control($kind,$text,$x,$y,$w,$h){
        $c=New-Object ('Windows.Forms.'+$kind);$c.Text=$text;$c.SetBounds($x,$y,$w,$h);$c.ForeColor=$form.ForeColor
        $c.BackColor=if($kind -eq 'Button'){[Drawing.Color]::FromArgb(42,46,54)}else{$form.BackColor}
        if($kind -eq 'Button'){$c.FlatStyle='Flat';$c.UseVisualStyleBackColor=$false}
        $form.Controls.Add($c);return $c
    }
    $title=Welcome-Control Label 'Добро пожаловать в TOMNY CEF Builder' 16 14 588 32
    $title.Font=New-Object Drawing.Font('Segoe UI',14,[Drawing.FontStyle]::Bold)
    $null=Welcome-Control Label 'Создайте новую рабочую среду для сборки CEF или подключите уже существующую. Исходники пока не скачиваются.' 16 52 588 48
    $attach=Welcome-Control Button 'Подключить существующую среду…' 16 106 588 38
    $null=Welcome-Control Label 'Инструменты для новой рабочей среды' 16 160 588 25
    $gitLabel=Welcome-Control Label 'Git — проверка…' 16 194 392 30
    $gitLink=Welcome-Control Button 'Скачать Git' 420 188 184 34
    $pyLabel=Welcome-Control Label 'Python — проверка…' 16 234 392 30
    $pyLink=Welcome-Control Button 'Скачать Python' 420 228 184 34
    $vsLabel=Welcome-Control Label 'Visual Studio 2026 / C++ — проверка…' 16 274 392 30
    $vsLink=Welcome-Control Button 'Скачать Build Tools' 420 268 184 34
    $sdkLabel=Welcome-Control Label 'Windows SDK — проверка…' 16 314 392 30
    $sdkLink=Welcome-Control Button 'Как установить SDK' 420 308 184 34
    $resources=Welcome-Control Label 'Проверка памяти и дисков…' 16 350 588 48
    $status=Welcome-Control Label 'Проверяем компьютер. Установщики открываются в браузере.' 16 401 588 52
    $refresh=Welcome-Control Button 'Повторить проверку' 16 456 220 38
    $create=Welcome-Control Button 'Создать рабочую среду…' 248 456 356 38;$create.Enabled=$false
    $about=Welcome-Control Button 'О программе' 16 508 180 34
    $exitButton=Welcome-Control Button 'Выход' 424 508 180 34
    $slot=New-Object TomnyUiPoll;$timer=New-Object Windows.Forms.Timer;$timer.Interval=250
    $state=@{Tools=$null;SmokePassed=$false}
    $probeCode='param($workspace,$scripts)'+[Environment]::NewLine+'$ErrorActionPreference="Stop"'+[Environment]::NewLine+[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1'))+[Environment]::NewLine+'Get-BuilderPrerequisites $workspace $scripts'
    function Refresh-Welcome {
        $create.Enabled=$false;$refresh.Enabled=$false;$status.Text='Проверяем инструменты и ресурсы компьютера…'
        $null=$slot.Start($probeCode,@($Initial,$PSScriptRoot));$timer.Start()
    }
    $timer.Add_Tick({
        if(-not $slot.Ready){return};$timer.Stop();$tools=$slot.Take();$refresh.Enabled=$true
        if($slot.Error -or -not $tools){$status.Text='Не удалось проверить компьютер. Повторите проверку.';return}
        $state.Tools=$tools
        $gitLabel.Text=if($tools.Git){'Git — найден'}else{'Git — не найден'}
        $pyLabel.Text=if($tools.Python){'Python 3 x64 — найден'}else{'Python 3 x64 — не найден'}
        $vsLabel.Text=if($tools.VS){'Visual Studio 2026 C++ — найден'}else{'Visual Studio 2026 C++ — не найден'}
        $sdkLabel.Text=if($tools.SDK){'Windows SDK — найден ('+$tools.SDK+')'}else{'Windows SDK — не найден'}
        $resources.Text='ОЗУ: '+$(if($null -ne $tools.Ram){[string]$tools.Ram+' Гб'}else{'не определено'})+"`r`nСвободно: "+$tools.Disks
        $create.Enabled=([bool]$tools.Git -and [bool]$tools.Python)
        $status.Text=if(-not $create.Enabled){'Для выбора и загрузки исходников установите Git и Python 3 x64, затем повторите проверку.'}elseif(-not $tools.VS -or -not $tools.SDK){'Можно подготовить папку и скачать исходники. До подготовки сборки установите C++ Build Tools 2026 и Windows SDK.'}else{'Основные инструменты найдены. Совместимость SDK и сборки проверяется при подготовке исходников.'}
    })
    function Open-InstallerPage([string]$Url){try{Start-Process $Url}catch{$status.Text='Не удалось открыть страницу. Проверьте браузер.'}}
    $gitLink.Add_Click({$status.Text='Выберите установщик Git for Windows x64. После установки нажмите «Повторить проверку».';Open-InstallerPage 'https://git-scm.com/install/win'})
    $pyLink.Add_Click({$status.Text='Выберите Windows installer (64-bit) для Python 3. После установки повторите проверку.';Open-InstallerPage 'https://www.python.org/downloads/windows/'})
    $vsLink.Add_Click({$status.Text='Установите Build Tools 2026 с компонентами разработки на C++ и Windows SDK.';Open-InstallerPage 'https://visualstudio.microsoft.com/downloads/'})
    $sdkLink.Add_Click({[void][Windows.Forms.MessageBox]::Show($form,'В установщике Visual Studio 2026 выберите «Разработка классических приложений на C++», инструменты MSVC x64/x86 и Windows SDK. Затем повторите проверку. Точная совместимость SDK проверяется при подготовке CEF.','Windows SDK')})
    $refresh.Add_Click({Refresh-Welcome})
    $attach.Add_Click({
        try{$selected=Select-BuilderWorkspace $Initial $form;if($selected){Start-WorkspaceUI $selected;$form.Close()}}
        catch{[void][Windows.Forms.MessageBox]::Show($form,'Эта папка не является подготовленной рабочей средой Builder. Выберите другую или создайте новую.','Подключение среды')}
    })
    $create.Add_Click({
        if(-not $state.Tools -or -not $state.Tools.Git -or -not $state.Tools.Python){return}
        try{
            # The source manager operates on the application folder as a read-only anchor, not a fake workspace.
            if([IO.File]::Exists((Join-Path $builderInstall 'configs\build.json'))){
                & (Join-Path $PSScriptRoot 'TOMNY-CEF-SourceManager.ps1') -Root $builderInstall -PythonPath $state.Tools.Python -GitPath $state.Tools.Git
            }else{
                $selected=& (Join-Path $PSScriptRoot 'TOMNY-CEF-SourceManager.ps1') -Root $builderInstall -FirstRun -PythonPath $state.Tools.Python -GitPath $state.Tools.Git
                if($selected){Start-WorkspaceUI ([string]$selected);$form.Close()}
            }
        }catch{$status.Text='Не удалось открыть подготовку среды. Повторите проверку инструментов.';[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Подготовка среды')}
    })
    $about.Add_Click({try{if(Show-BuilderAbout $form $PSScriptRoot $Initial){$form.Close()}}catch{$status.Text='Не удалось открыть сведения о программе.'}})
    $exitButton.Add_Click({$form.Close()})
    if($SmokeTest){
        $form.Add_Shown({$state.SmokePassed=($form.Visible -and $attach.Enabled -and -not $create.Enabled -and $form.Controls.Count -ge 15);$form.Close()})
    }else{$form.Add_Shown({Refresh-Welcome})}
    try{[void]$form.ShowDialog();if($SmokeTest -and -not $state.SmokePassed){throw 'First-run window smoke test failed'}}finally{$timer.Stop();$timer.Dispose();$slot.Close();$form.Dispose();$icon.Dispose()}
}


function Show-BuilderWorkspaceManager([string]$Initial,$Owner=$null,[string]$RegistryPath=(Get-BuilderWorkspaceRegistryPath),[switch]$SmokeTest) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $icon=Get-BuilderIcon $PSScriptRoot
    $wm=New-Object Windows.Forms.Form
    $wm.Icon=$icon;$wm.Text=Get-BuilderTitle 'Рабочие среды';$wm.StartPosition='CenterScreen';$wm.AutoScaleMode='Dpi'
    $wm.ClientSize=New-Object Drawing.Size(820,525);$wm.AutoScroll=$true;$wm.AutoScrollMinSize=New-Object Drawing.Size(820,525)
    $area=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea;$wm.ClientSize=New-Object Drawing.Size([math]::Min(820,$area.Width-40),[math]::Min(525,$area.Height-70))
    $wm.Font=New-Object Drawing.Font('Segoe UI',10);$wm.BackColor=[Drawing.Color]::FromArgb(24,26,31);$wm.ForeColor=[Drawing.Color]::Gainsboro
    function Wm-Control($kind,$text,$x,$y,$w,$h){
        $c=New-Object ('Windows.Forms.'+$kind);$c.Text=$text;$c.SetBounds($x,$y,$w,$h);$c.ForeColor=$wm.ForeColor
        $c.BackColor=if($kind -in @('Button','TextBox','ListView')){[Drawing.Color]::FromArgb(42,46,54)}else{$wm.BackColor}
        if($kind -eq 'Button'){$c.FlatStyle='Flat';$c.UseVisualStyleBackColor=$false};$wm.Controls.Add($c);return $c
    }
    $heading=Wm-Control Label 'Рабочие среды' 16 12 788 30;$heading.Font=New-Object Drawing.Font('Segoe UI',14,[Drawing.FontStyle]::Bold)
    $null=Wm-Control Label 'Выберите сборку или подключите другую папку. Файлы движка при этом не изменяются.' 16 48 788 32
    $list=Wm-Control ListView '' 16 82 788 222;$list.View='Details';$list.FullRowSelect=$true;$list.MultiSelect=$false;$list.HideSelection=$false
    foreach($col in @(@('Имя',180),@('Chromium / CEF',200),@('Последнее состояние',375))){[void]$list.Columns.Add([string]$col[0],[int]$col[1])}
    $pathLabel=Wm-Control Label 'Папка: —' 16 312 788 28;$pathLabel.AutoEllipsis=$true
    $null=Wm-Control Label 'Имя:' 16 349 55 27
    $nameBox=Wm-Control TextBox '' 72 345 400 29;$nameBox.MaxLength=120
    $rename=Wm-Control Button 'Переименовать' 480 343 154 33
    $forget=Wm-Control Button 'Убрать из списка' 642 343 162 33
    $auto=Wm-Control CheckBox 'Открывать эту среду автоматически при запуске' 16 383 788 28
    $create=Wm-Control Button 'Создать среду…' 16 419 185 36
    $attach=Wm-Control Button 'Подключить…' 209 419 185 36
    $refresh=Wm-Control Button 'Обновить список' 402 419 185 36
    $open=Wm-Control Button 'Открыть среду' 595 419 209 36
    $note=Wm-Control Label '' 16 465 615 48
    $close=Wm-Control Button 'Закрыть' 642 469 162 35
    $model=@{Registry=$null;Changing=$false;Selected=$null;Result=$null;SmokePassed=$false}
    function Wm-Selection {
        $model.Changing=$true
        try{
            $d=if($list.SelectedItems.Count -eq 1){$list.SelectedItems[0].Tag}else{$null};$model.Selected=$d
            $pathLabel.Text=if($d){'Папка: '+$d.Path}else{'Папка: —'};$nameBox.Text=if($d){$d.Name}else{''}
            $nameBox.Enabled=[bool]$d;$rename.Enabled=[bool]$d;$forget.Enabled=[bool]$d;$auto.Enabled=[bool]$d
            $open.Enabled=($null -ne $d -and $d.Available)
            $auto.Checked=($null -ne $d -and $model.Registry.default_path -eq $d.Path)
        }finally{$model.Changing=$false}
    }
    function Wm-Refresh([string]$Preferred=''){
        $model.Changing=$true
        try{
            $r=Read-BuilderWorkspaceRegistry $RegistryPath;$model.Registry=$r;$list.BeginUpdate()
            try{
                $list.Items.Clear();$select=$null
                foreach($e in @($r.entries)){
                    $d=Get-BuilderWorkspaceDetails $e
                    $label=$d.Name;if($r.default_path -eq $d.Path){$label+=' (авто)'}
                    $item=New-Object Windows.Forms.ListViewItem($label);[void]$item.SubItems.Add($d.Version);[void]$item.SubItems.Add($d.Status);$item.Tag=$d
                    [void]$list.Items.Add($item);if($d.Path -eq $Preferred){$select=$item}
                }
                if(-not $select -and $list.Items.Count -gt 0){$select=$list.Items[0]};if($select){$select.Selected=$true;$select.Focused=$true}
            }finally{$list.EndUpdate()}
            $note.Text=if($list.Items.Count){'Среды: '+$list.Items.Count+' • Состояние по последней записи.'}else{'Список пуст. Создайте или подключите рабочую среду.'}
        }finally{$model.Changing=$false};Wm-Selection
    }
    function Wm-Safe([scriptblock]$Body){try{& $Body}catch{$note.Text='Не удалось выполнить действие.';[void][Windows.Forms.MessageBox]::Show($wm,$_.Exception.Message,'Рабочие среды')}}
    function Wm-Open {if($model.Selected -and $model.Selected.Available){$model.Result=Get-WorkspaceRoot $model.Selected.Path;$wm.Close()}}
    $list.Add_SelectedIndexChanged({if(-not $model.Changing){Wm-Selection}})
    $list.Add_DoubleClick({Wm-Safe {Wm-Open}});$open.Add_Click({Wm-Safe {Wm-Open}})
    $close.Add_Click({$wm.Close()})
    $refresh.Add_Click({Wm-Safe {Wm-Refresh $(if($model.Selected){$model.Selected.Path}else{''})}})
    $attach.Add_Click({Wm-Safe {$picked=Select-BuilderWorkspace $Initial $wm;if($picked){Edit-BuilderWorkspaceRegistry 'add' $picked -Registry $RegistryPath;Wm-Refresh $picked}}})
    $rename.Add_Click({Wm-Safe {if($model.Selected){$p=$model.Selected.Path;Edit-BuilderWorkspaceRegistry 'rename' $p $nameBox.Text -Registry $RegistryPath;Wm-Refresh $p}}})
    $forget.Add_Click({Wm-Safe {if($model.Selected -and [Windows.Forms.MessageBox]::Show($wm,'Убрать среду из списка? Исходники и готовые файлы останутся на диске.','Рабочие среды',[Windows.Forms.MessageBoxButtons]::YesNo) -eq 'Yes'){Edit-BuilderWorkspaceRegistry 'remove' $model.Selected.Path -Registry $RegistryPath;Wm-Refresh}}})
    $auto.Add_CheckedChanged({if(-not $model.Changing -and $model.Selected){Wm-Safe {$p=$model.Selected.Path;Edit-BuilderWorkspaceRegistry $(if($auto.Checked){'default'}else{'clear-default'}) $p -Registry $RegistryPath;Wm-Refresh $p}}})
    $create.Add_Click({Wm-Safe {Show-BuilderFirstRun $Initial;Wm-Refresh}})
    if($SmokeTest){
        $wm.Add_Shown({try{Wm-Refresh $Initial;$model.SmokePassed=($wm.Visible -and $list.Items.Count -eq 2 -and $open.Enabled -and $model.Selected.Available)}finally{$wm.Close()}})
    }else{$wm.Add_Shown({Wm-Safe {Wm-Refresh $Initial}})}
    try{if($Owner){[void]$wm.ShowDialog($Owner)}else{[void]$wm.ShowDialog()};if($SmokeTest -and -not $model.SmokePassed){throw 'Workspace manager window self-test failed'};return $model.Result}finally{$wm.Dispose();$icon.Dispose()}
}

if($WorkspaceManagerSelfTest){
    if($Action -ne 'UI' -or -not $TestRegistry -or -not [IO.File]::Exists($TestRegistry)){throw 'Workspace manager self-test requires a fixture registry'}
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
    $null=Show-BuilderWorkspaceManager $Root -RegistryPath $TestRegistry -SmokeTest
    return
}
if($FirstRunSelfTest){
    if($Action -ne 'UI' -or [IO.File]::Exists((Join-Path $Root 'configs\build.json'))){throw 'First-run self-test requires an empty workspace and UI action'}
    Show-BuilderFirstRun $Root -SmokeTest
    return
}
# Default EXE startup uses the global catalogue; explicit workspace launches stay explicit.
if($Action -eq 'UI'){
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
    if($ManageWorkspaces){
        try{
            $registryPath=Get-BuilderWorkspaceRegistryPath
            if(-not [IO.File]::Exists($registryPath) -and [IO.File]::Exists((Join-Path $Root 'configs\build.json'))){Edit-BuilderWorkspaceRegistry 'add' $Root}
            $registry=Read-BuilderWorkspaceRegistry
            if(@($registry.entries).Count -gt 0){
                $chosen=if(-not $ForceWorkspaceManager){Get-BuilderAutomaticWorkspace $registry}else{$null}
                if(-not $chosen){$chosen=Show-BuilderWorkspaceManager $Root}
                if(-not $chosen){return}
                $Root=Get-WorkspaceRoot $chosen
            }else{Show-BuilderFirstRun $Root;return}
        }catch{
            Add-Type -AssemblyName System.Windows.Forms
            [void][Windows.Forms.MessageBox]::Show(('Не удалось открыть список рабочих сред. '+$_.Exception.Message),'Рабочие среды')
            # Keep damaged registry intact; an existing explicitly located workspace can still open.
            if(-not [IO.File]::Exists((Join-Path $Root 'configs\build.json'))){Show-BuilderFirstRun $Root;return}
        }
    }elseif(-not $ChooseWorkspace -and [IO.File]::Exists((Join-Path $Root 'configs\build.json'))){
        try{Edit-BuilderWorkspaceRegistry 'add' $Root}catch{Add-Type -AssemblyName System.Windows.Forms;[void][Windows.Forms.MessageBox]::Show(('Среда открывается, но не удалось сохранить её в списке. '+$_.Exception.Message),'Рабочие среды')}
    }
}
if($Action -eq 'UI' -and ($ChooseWorkspace -or -not [IO.File]::Exists((Join-Path $Root 'configs\build.json')))){
    Show-BuilderFirstRun $Root
    return
}
# Git may have been installed while the launcher was open. Recover its installed path locally.
. (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
$gitPath=Get-BuilderGitPath
if($gitPath){$env:PATH=(Split-Path -Parent $gitPath)+';'+$env:PATH}
$StateDir = Join-Path $Root 'state'
$StateFile = Join-Path $StateDir 'background-test.json'
$LockFile = Join-Path $StateDir 'background-test.lock'
$ConfigFile = Join-Path $Root 'configs\build.json'
$PolicyFile = Join-Path $StateDir 'build-control-policy.json'
$PowerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $ConfigFile -PathType Leaf)) { throw "Missing $ConfigFile" }
$cfg = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
if ([IO.Path]::GetFullPath([string]$cfg.root).TrimEnd('\') -ne $Root.TrimEnd('\')) { throw 'Config root mismatch' }
if (-not [Environment]::Is64BitProcess) { throw 'Use 64-bit Windows PowerShell' }
function Convert-JobCount($Value) {
    $parsed=0
    if(-not [int]::TryParse([string]$Value,[ref]$parsed) -or $parsed -lt 1){throw 'Parallel jobs must be a positive 32-bit integer.'}
    return $parsed
}
$configJobs = Convert-JobCount $cfg.parallel_jobs
$jobs = $configJobs
# A Worker fixes the number for this attempt and passes it to non-compile payloads.
if($Action -in @('Payload','FetchPayload','PreparePayload') -and $PSBoundParameters.ContainsKey('ParallelJobs')){$jobs=$ParallelJobs}
$cap = [int]$cfg.cpu_limit_percent
if ($cap -lt 1 -or $cap -gt 100) { throw 'Invalid CPU limit' }
if ([double]$cfg.min_free_ram_gb -lt 1 -or [double]$cfg.min_free_disk_gb -lt 1) { throw 'Invalid reserve settings' }
if ($cfg.process_priority -notin @('Idle','BelowNormal','Normal') -or $cfg.auto_clean -ne $false) { throw 'Unexpected priority or auto_clean setting' }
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
# The UI owns the same root-specific mutex as the retired standalone Notify.
# Old Notify is not killed; its tray Exit command must be used before migration.
function Invoke-BuilderUI {
    Add-Type -AssemblyName System.Windows.Forms
    $key=Get-WorkspaceKey $Root
    $created=$false;$legacyCreated=$false;$activation=$null;$legacy=$null
    $eventName="Local\TOMNY-CEF-Builder-Activate-$key"
    $owner=[Threading.Mutex]::new($true,"Local\TOMNY-CEF-Builder-UI-$key",[ref]$created)
    try{
        if(-not $created){
            # The first instance might still be constructing its activation event.
            for($i=0;$i -lt 20;$i++){
                try{$signal=[Threading.EventWaitHandle]::OpenExisting($eventName);try{[void]$signal.Set()}finally{$signal.Dispose()};return}
                catch [Threading.WaitHandleCannotBeOpenedException]{Start-Sleep -Milliseconds 100}
            }
            [void][Windows.Forms.MessageBox]::Show('Builder уже запускается или завершается. Повторите запуск.','TOMNY CEF Builder');return
        }
        $legacy=[Threading.Mutex]::new($true,"Local\TOMNY-CEF-Notify-$key",[ref]$legacyCreated)
        if(-not $legacyCreated){[void][Windows.Forms.MessageBox]::Show('Закройте старый монитор через его меню в трее и снова запустите Builder.','TOMNY CEF Builder');return}
        $activation=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,$eventName)
        Show-ControlPanel $activation
    }finally{
        if($activation){$activation.Dispose()}
        if($legacy){if($legacyCreated){$legacy.ReleaseMutex()};$legacy.Dispose()}
        if($created){$owner.ReleaseMutex()};$owner.Dispose()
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
function Set-Policy([int]$Limit,[string]$Class,[int]$JobCount=0) {
    if ($Limit -lt 1 -or $Limit -gt 100 -or $Class -notin @('Idle','BelowNormal','Normal')) { throw 'Invalid resource policy' }
    if($JobCount -eq 0){$JobCount=(Read-Policy).parallel_jobs}
    $JobCount=Convert-JobCount $JobCount
    $tmp = "$PolicyFile.$([guid]::NewGuid().ToString('N')).tmp"
    $backup = "$tmp.previous"
    $published=$false
    try {
        [IO.File]::WriteAllText($tmp, (@{cpu_limit_percent=$Limit;process_priority=$Class;parallel_jobs=$JobCount} | ConvertTo-Json), ([Text.UTF8Encoding]::new($false)))
        if ([IO.File]::Exists($PolicyFile)) { [IO.File]::Replace($tmp,$PolicyFile,$backup) } else { [IO.File]::Move($tmp,$PolicyFile) }
        $published=$true
    } finally {
        # On replacement failure keep any previous policy backup for recovery.
        if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}
        if($published -and [IO.File]::Exists($backup)){try{[IO.File]::Delete($backup)}catch{}}
    }
}

function Read-State {
    if([IO.File]::Exists($StateFile)){Read-SharedJson $StateFile}
}
# Only the Worker writes the authoritative state, under its existing lock.
# Progress publication is best-effort; startup and terminal publication are strict.
function Write-MonitorEvent([string]$Message) {
    $line='[{0}] {1}' -f [datetime]::UtcNow.ToString('o'),$Message
    try {
        $path=Join-Path (Join-Path $Root 'logs') "controller-$RunId.monitor.log"
        [IO.File]::AppendAllText($path,$line+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
    } catch { Write-Warning -WarningAction Continue ($line+'; monitor log unavailable: '+$_.Exception.Message) }
}
function Write-State($Data,[int]$Attempts=10,[int]$DelayMs=100) {
    $json=$Data | ConvertTo-Json -Depth 5 -ErrorAction Stop
    for ($attempt=0; $attempt -lt $Attempts; $attempt++) {
        # Unique names on every attempt: ReplaceFile can partially change names on error.
        $tmp="$StateFile.$RunId.$([guid]::NewGuid().ToString('N')).tmp"
        $backup="$tmp.previous"
        $published=$false
        try {
            [IO.File]::WriteAllText($tmp,$json,[Text.UTF8Encoding]::new($false))
            if ([IO.File]::Exists($StateFile)) { [IO.File]::Replace($tmp,$StateFile,$backup) }
            else { [IO.File]::Move($tmp,$StateFile) }
            $published=$true
        } catch {
            if ($attempt -eq $Attempts-1) { throw }
        } finally {
            # Never delete a backup from a failed replacement. It may be the previous state.
            if($published -and [IO.File]::Exists($backup)){
                try{[IO.File]::Delete($backup)}catch{Write-MonitorEvent ('Backup cleanup deferred: '+$_.Exception.Message)}
            }
            if([IO.File]::Exists($tmp)){
                try{[IO.File]::Delete($tmp)}catch{Write-MonitorEvent ('Temporary state cleanup deferred: '+$_.Exception.Message)}
            }
        }
        if($published){return}
        Start-Sleep -Milliseconds $DelayMs
    }
}
function Update-StateTelemetry($Data) {
    try {
        Write-State $Data -Attempts 3 -DelayMs 100
        if($script:statePublishFailures -gt 0){
            Write-MonitorEvent ('STATE_RECOVERED after '+$script:statePublishFailures+' failed updates')
            $script:statePublishFailures=0
        }
    } catch {
        $script:statePublishFailures=[int]$script:statePublishFailures+1
        # Rate-limit diagnostics: the polling loop and resource guards must keep running.
        if($script:statePublishFailures -eq 1 -or $script:statePublishFailures % 30 -eq 0){
            Write-MonitorEvent ('STATE_TELEMETRY_ERROR; build continues: '+$_.Exception.ToString())
        }
    }
}
function Publish-TerminalState($Data,[int]$Attempts=20,[int]$DelayMs=250) {
    # The caller has already checked the payload exit code and required artifacts.
    # If publication remains blocked, preserve a separate recovery record, but do
    # not let consumers package a stale or unconfirmed canonical state.
    try { Write-State $Data -Attempts $Attempts -DelayMs $DelayMs }
    catch {
        $message=$_.Exception.ToString()
        $recovery="$StateFile.$RunId.terminal.json"
        $tmp="$recovery.$([guid]::NewGuid().ToString('N')).tmp"
        try {
            [IO.File]::WriteAllText($tmp,($Data|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
            [IO.File]::Move($tmp,$recovery)
            Write-MonitorEvent ('TERMINAL_STATE_UNPUBLISHED; recovery: '+$recovery+'; '+$message)
        } catch { Write-MonitorEvent ('TERMINAL_RECOVERY_FAILED: '+$_.Exception.ToString()+'; original: '+$message) }
        throw ('Terminal state not published. Do not package or start a new session. See controller monitor log; '+$message)
    }
}
function Test-Locked {
    try { $f = [IO.File]::Open($LockFile,'OpenOrCreate','ReadWrite','None'); $f.Dispose(); return $false }
    catch [IO.IOException] { return $true }
}
function Get-FreeResources {
    $os = Get-CimInstance Win32_OperatingSystem
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Root))
    [pscustomobject]@{ RamGB = [math]::Round($os.FreePhysicalMemory / 1MB,2); DiskGB = [math]::Round($drive.AvailableFreeSpace / 1GB,2) }
}
function Test-Reserve($r) { ($r.RamGB -ge [double]$cfg.min_free_ram_gb) -and ($r.DiskGB -ge [double]$cfg.min_free_disk_gb) }
function Get-TestDir([string]$id) { Join-Path (Join-Path $Root 'tests') "background-$id" }
function Get-Count([string]$id) { @(Get-ChildItem -LiteralPath (Get-TestDir $id) -Filter '*.done' -File -ErrorAction SilentlyContinue).Count }
function Assert-Id([string]$id) { if ($id -notmatch '^[a-f0-9]{32}$') { throw 'Invalid internal identifier' } }
function New-Args([string]$kind,[string]$rid,[string]$sid,[int]$n=0,[string]$stage='SyntheticTest') {
    # Windows paths cannot contain double quotes. Root is not a drive root in this project.
    $arguments='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Action {1} -Root "{2}" -RunId {3} -SessionId {4} -TaskNumber {5} -Mode {6}' -f $Script,$kind,$Root.TrimEnd('\'),$rid,$sid,$n,$stage
    if($kind -in @('Payload','FetchPayload','PreparePayload')){$arguments+=' -ParallelJobs '+$jobs}
    return $arguments
}
function Assert-CompileTree {
    $src=Join-Path $Root 'chromium_git\chromium\src'
    $out=Join-Path $src 'out\Release_GN_x64'
    $depot=Join-Path $Root 'depot_tools'
    if($Root -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\.-]+$'){throw 'Unsupported build root for command shell'}
    foreach($repo in @($src,(Join-Path $src 'cef'),$depot)){
        $actual=& git.exe -C $repo rev-parse HEAD
        if($LASTEXITCODE -ne 0 -or $actual -notmatch '^[a-f0-9]{40}$'){throw "Invalid Git checkout: $repo"}
    }
    foreach($path in @((Join-Path $out 'args.gn'),(Join-Path $out 'build.ninja'),(Join-Path $depot 'autoninja.bat'))){if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing $path"}}
    $argsText=Get-Content -LiteralPath (Join-Path $out 'args.gn') -Raw
    if($argsText -notmatch '(?m)^\s*target_cpu\s*=\s*"x64"\s*$' -or $argsText -notmatch '(?m)^\s*is_debug\s*=\s*false\s*$'){throw 'Expected Release x64 GN arguments not found'}
    if($argsText -match '(?m)^\s*use_remoteexec\s*=\s*true'){throw 'Remote execution is not supported by this controller'}
}
function Get-SdkIntent([string]$sid) {
    Assert-Id $sid
    $path=Join-Path $StateDir "sdk-$sid.json"
    if(-not [IO.File]::Exists($path)){return $null}
    $i=Read-SharedJson $path
    if($i.profile -ne 'sdk' -or $i.session_id -ne $sid -or $i.args_sha256 -notmatch '^[a-fA-F0-9]{64}$' -or $i.base_run_id -notmatch '^[a-f0-9]{32}$'){throw 'Invalid SDK build intent'}
    $argsPath=Join-Path $Root 'chromium_git\chromium\src\out\Release_GN_x64\args.gn'
    if((Get-FileHash -LiteralPath $argsPath -Algorithm SHA256).Hash -ne $i.args_sha256){throw 'GN args changed since SDK build was planned'}
    return $i
}
function Get-MediaIntent([string]$sid) {
    Assert-Id $sid
    $path=Join-Path $StateDir "media-$sid.json"
    if(-not [IO.File]::Exists($path)){return $null}
    $i=Read-SharedJson $path
    if($i.profile -ne 'media' -or $i.session_id -ne $sid -or $i.target_release -ne 'TOMNY CEF 0.1.2' -or $i.args_sha256 -notmatch '^[a-f0-9]{64}$' -or $i.base_args_sha256 -notmatch '^[a-f0-9]{64}$' -or $i.base_run_id -notmatch '^[a-f0-9]{32}$' -or $i.preparation_id -notmatch '^[a-f0-9]{32}$'){throw 'Invalid media build intent'}
    $argsPath=Join-Path $Root 'chromium_git\chromium\src\out\Release_GN_x64\args.gn'
    if((Get-FileHash -LiteralPath $argsPath -Algorithm SHA256).Hash -notin @($i.args_sha256,$i.base_args_sha256)){throw 'Active GN differs from the prepared configuration'}
    return $i
}
function New-MediaIntent {
    if(Test-Locked){throw 'Worker is active'}
    if(Get-Process siso,ninja,clang-cl,lld-link,midl,gn -ErrorAction SilentlyContinue){throw 'External build tools are active'}
    Assert-CompileTree
    $r=Get-FreeResources
    if(-not (Test-Reserve $r)){throw 'Insufficient resource reserve'}
    $python=Join-Path $Root 'chromium_git\chromium\src\third_party\cpython3\host\bin\python3.exe'
    $tool=Join-Path $PSScriptRoot 'TOMNY-CEF-MediaBuild.py'
    $sid=& $python -B -u $tool --root $Root --mode plan
    if($LASTEXITCODE -ne 0){throw 'Media preparation rejected; see command error log'}
    $sid=[string]$sid;Assert-Id $sid
    $null=Get-MediaIntent $sid
    return $sid
}
function New-SdkIntent {
    if(Test-Locked){throw 'Worker is active'}
    if(Get-Process siso,ninja,clang-cl,lld-link,midl -ErrorAction SilentlyContinue){throw 'External build tools are active'}
    $s=Read-State
    if(-not $s -or $s.stage -ne 'Compilation' -or $s.status -ne 'Completed' -or $s.exit_code -ne 0 -or $s.active_processes -ne 0){throw 'A successful idle compilation is required'}
    Assert-CompileTree
    $baseline=Join-Path $Root 'releases\TOMNY CEF 0.1.0'
    $manifestPath=Join-Path $baseline 'manifest.json'
    $m=Read-SharedJson $manifestPath
    if($m.name -ne 'TOMNY CEF 0.1.0' -or $m.build_run_id -ne $s.run_id){throw 'Expected original Foundation build. For interrupted SDK work use Resume.'}
    if(Test-Path -LiteralPath (Join-Path $Root 'releases\TOMNY CEF 0.1.1')){throw 'SDK release already exists'}
    $argsPath=Join-Path $Root 'chromium_git\chromium\src\out\Release_GN_x64\args.gn'
    $baselineArgs=Join-Path $baseline 'Local-build-metadata\args.gn'
    $hash=(Get-FileHash -LiteralPath $argsPath -Algorithm SHA256).Hash
    $baseHash=(Get-FileHash -LiteralPath $baselineArgs -Algorithm SHA256).Hash
    if($hash -ne $baseHash -or $hash -ne $m.files.'Local-build-metadata/args.gn'.sha256){throw 'Foundation GN configuration mismatch'}
    $r=Get-FreeResources
    if(-not (Test-Reserve $r)){throw 'Insufficient resource reserve'}
    $sid=[guid]::NewGuid().ToString('N')
    $intent=[ordered]@{profile='sdk';session_id=$sid;base_run_id=[string]$s.run_id;args_sha256=$hash;created_utc=[datetime]::UtcNow.ToString('o')}
    $path=Join-Path $StateDir "sdk-$sid.json"
    $tmp="$path.tmp"
    [IO.File]::WriteAllText($tmp,($intent|ConvertTo-Json),([Text.UTF8Encoding]::new($false)))
    [IO.File]::Move($tmp,$path)
    $saved=Join-Path $StateDir "compilation-$($s.run_id).json"
    if(-not [IO.File]::Exists($saved)){[IO.File]::Copy($StateFile,$saved)}
    return $sid
}
function Show-Status {
    $recovery=@(Get-ChildItem -LiteralPath $StateDir -Filter 'background-test.json.*.terminal.json' -File -ErrorAction Stop)
    if($recovery.Count){Write-Warning -WarningAction Continue ('Unpublished terminal state: '+($recovery.FullName -join '; ')+'; do not resume or package until recovered.')}
    $s = Read-State
    if (-not $s) { Write-Host 'No test has been started.'; return }
    $s | Add-Member -NotePropertyName worker_lock_active -NotePropertyValue (Test-Locked) -Force
    if (-not $s.worker_lock_active -and $s.status -in @('Starting','Running','Pausing')) { $s.status = 'Interrupted' }
    if(-not $s.worker_lock_active){$s.cpu_percent=$null;$s.active_processes=0}
    $s | Format-List
    if ($s.log -and (Test-Path -LiteralPath $s.log)) { Write-Host '--- Log tail ---'; Get-Content -LiteralPath $s.log -Tail 8 }
}
function Start-Worker([string]$sid,[int]$pauses,[string]$stage='SyntheticTest') {
    if (Test-Locked) { throw 'A worker is already running' }
    if(@(Get-ChildItem -LiteralPath $StateDir -Filter 'background-test.json.*.terminal.json' -File -ErrorAction Stop).Count){throw 'Unpublished terminal state exists. Recover it before starting a new attempt; see controller monitor log.'}
    $r = Get-FreeResources
    if (-not (Test-Reserve $r)) { throw "Insufficient reserve: RAM $($r.RamGB) GB; disk $($r.DiskGB) GB" }
    $id = [guid]::NewGuid().ToString('N')
    $p = Start-Process -FilePath $PowerShellExe -ArgumentList (New-Args 'Worker' $id $sid $pauses $stage) -WindowStyle Hidden -PassThru
    $deadline = [datetime]::UtcNow.AddSeconds(25)
    do {
        Start-Sleep -Milliseconds 400
        $s=$null
        try{$s=Read-State}catch{Write-Warning -WarningAction Continue "Worker state temporarily unavailable; checking again."}
        if ($s -and $s.run_id -eq $id -and $s.status -ne 'Starting') { Show-Status; return }
        if ($p.HasExited) { throw "Worker exited before initialization: $($p.ExitCode)" }
    } while ([datetime]::UtcNow -lt $deadline)
    throw 'Worker startup not confirmed. Run Status before trying again.'
}
function Get-CompilationEstimate([int]$Baseline,[int]$Done,[int]$Total,[bool]$Completed) {
    if($Completed){return [pscustomobject]@{Percent=100.0;Remaining=0}}
    if($Total -le 0 -or $Done -lt 0 -or $Done -gt $Total){return $null}
    $remaining=$Total-$Done
    if($Baseline -le 0){$Baseline=$Total}
    $percent=[math]::Min(99.9,[math]::Max(0.0,100.0*($Baseline-$remaining)/$Baseline))
    [pscustomobject]@{Percent=$percent;Remaining=$remaining}
}
function New-FutureBuildPlan([string]$Selector,[string]$Workspace,[string]$ReleaseDirectory,[string]$ActiveRoot) {
    $Selector=$Selector.Trim()
    if($Selector -notmatch '^[A-Za-z0-9][A-Za-z0-9._/-]{0,127}$' -or $Selector.Contains('..')){throw 'Укажите номер ветки, тег или commit CEF.'}
    $paths=@()
    foreach($path in @($Workspace,$ReleaseDirectory,$ActiveRoot)){
        if($path -notmatch '^[A-Za-z]:\\[^<>:"|?*\x00-\x1f]+$'){throw 'Укажите абсолютный локальный путь с буквой диска.'}
        $full=[IO.Path]::GetFullPath($path).TrimEnd('\')
        if($full.Length -le 3){throw 'Выберите отдельную папку, а не корень диска.'}
        $paths+=$full
    }
    $work=$paths[0]; $release=$paths[1]; $active=$paths[2]
    foreach($candidate in @($work,$release)){
        if($candidate.Equals($active,[StringComparison]::OrdinalIgnoreCase) -or
            $candidate.StartsWith($active+'\',[StringComparison]::OrdinalIgnoreCase) -or
            $active.StartsWith($candidate+'\',[StringComparison]::OrdinalIgnoreCase)){
            throw 'Путь будущей сборки должен быть отделён от текущего рабочего пространства.'
        }
    }
    if($work.Equals($release,[StringComparison]::OrdinalIgnoreCase) -or $work.StartsWith($release+'\',[StringComparison]::OrdinalIgnoreCase)){
        throw 'Каталог дистрибутивов должен быть отдельным от исходников.'
    }
    [ordered]@{schema=1; status='draft'; cef_selector=$Selector; architecture='x64'; configuration='Release'; workspace=$work; release_directory=$release; created_utc=[datetime]::UtcNow.ToString('o')}
}
# No console is allocated by the controller for release operations. The Python
# runner owns file redirection, so closing the dialog cannot break its pipes.
function Start-HiddenReleaseProcess([string]$Python,[string]$Runner,[string]$WorkRoot,[string]$Kind,[string]$Id,[string]$ReleaseName,[string]$Components="",[string]$Stage="",[string]$ToolDir="",[string]$Destination="") {
    if($Kind -notin @('verify','sdk','foundation','media','media-repack','package','accept','zip') -or $Id -notmatch '^[a-f0-9]{32}$'){throw 'Invalid release operation'}
    foreach($part in @($Runner,$WorkRoot,$ReleaseName,$Components,$Stage,$ToolDir,$Destination)){if($part -match '["\r\n]'){throw 'Invalid argument'}}
    $argsText='-B -u -X utf8 "{0}" --root "{1}" --mode {2} --id {3}' -f $Runner,$WorkRoot.TrimEnd('\'),$Kind,$Id
    if($Kind -in @('verify','package','accept','zip')){$argsText+=' --name "'+$ReleaseName+'"'}
    if($Kind -eq 'package' -or ($Kind -eq 'zip' -and $Components)){$argsText+=' --components "'+$Components+'"'}
    if($Kind -eq 'zip' -and $Destination){$destArg=$Destination;if($destArg.EndsWith('\')){$destArg+='.'};$argsText+=' --destination "'+$destArg+'"'}
    if($Kind -eq 'accept'){$argsText+=' --stage "'+$Stage+'"'}
    if($ToolDir){$argsText+=' --tool-dir "'+$ToolDir.TrimEnd('\')+'"'}
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=$Python; $psi.Arguments=$argsText; $psi.WorkingDirectory=$WorkRoot
    $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
    $process=[Diagnostics.Process]::Start($psi)
    if($null -eq $process){throw 'Release process did not start'}
    $null=$process.Handle
    return $process
}

function Show-ControlPanel($ActivationEvent) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-UiPoll.ps1')
    $snapshotCode=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'TOMNY-CEF-UiSnapshot.ps1'))
    $timingScript=Join-Path $PSScriptRoot 'TOMNY-CEF-CompilationTiming.ps1'
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-Brand.ps1')
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-About.ps1')
    $builderIcon=Get-BuilderIcon $PSScriptRoot
    $form = New-Object Windows.Forms.Form
    $form.Icon=$builderIcon
    $form.Text = (Get-BuilderTitle 'Управление сборкой')
    $form.ClientSize = New-Object Drawing.Size(620,801)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.Font = New-Object Drawing.Font('Segoe UI',10)
    $form.AutoScaleMode = 'Dpi'
    $bg=[Drawing.Color]::FromArgb(24,26,31)
    $fg=[Drawing.Color]::FromArgb(231,233,238)
    $surface=[Drawing.Color]::FromArgb(42,46,54)
    $muted=[Drawing.Color]::FromArgb(166,174,187)
    $accent=[Drawing.Color]::FromArgb(69,160,116)
    $border=[Drawing.Color]::FromArgb(87,96,112)
    function Set-DarkControl($control) {
        if($control -is [Windows.Forms.Panel]){return}
        $control.ForeColor=$fg
        if($control -is [Windows.Forms.Button]){
            $control.UseVisualStyleBackColor=$false; $control.FlatStyle='Flat'
            $control.BackColor=$surface; $control.FlatAppearance.BorderColor=$border
            $control.FlatAppearance.MouseOverBackColor=[Drawing.Color]::FromArgb(55,61,72)
        }elseif($control -is [Windows.Forms.ComboBox] -or $control -is [Windows.Forms.TextBox] -or $control -is [Windows.Forms.NumericUpDown]){
            $control.BackColor=$surface
            if($control -is [Windows.Forms.ComboBox]){$control.FlatStyle='Flat'}
            if($control -is [Windows.Forms.NumericUpDown]){foreach($child in $control.Controls){if($child -is [Windows.Forms.TextBox]){$child.BackColor=$surface;$child.ForeColor=$fg}}}
        }else{$control.BackColor=$bg}
    }
    $form.BackColor=$bg; $form.ForeColor=$fg
    function Add-Label($text,$x,$y,$w,$h) {
        $c=New-Object Windows.Forms.Label
        $c.Text=$text; $c.SetBounds($x,$y,$w,$h); $form.Controls.Add($c); $c
    }
    function Add-Button($text,$x,$y,$w,$h) {
        $c=New-Object Windows.Forms.Button
        $c.Text=$text; $c.SetBounds($x,$y,$w,$h); $form.Controls.Add($c); $c
    }
    # Plain panels avoid both Marquee and visual-style progress animations.
    function Add-StaticProgress($x,$y,$w,$h) {
        $track=New-Object Windows.Forms.Panel
        $track.SetBounds($x,$y,$w,$h)
        $track.BackColor=$surface
        $track.BorderStyle='FixedSingle'
        $fill=New-Object Windows.Forms.Panel
        $fill.BackColor=$accent
        $fill.Dock='Left'; $fill.Width=0; $fill.Visible=$false
        $track.Controls.Add($fill); $track.Tag=$fill
        $form.Controls.Add($track)
        $track
    }
    function Set-StaticProgress($track,[int]$done,[int]$total) {
        $ratio=if($total -gt 0){[math]::Min(1.0,[math]::Max(0.0,([double]$done/$total)))}else{0.0}
        $width=[int][math]::Floor($track.ClientSize.Width*$ratio)
        $fill=$track.Tag
        if($fill.Width -ne $width){$fill.Width=$width}
        if($width -gt 0){if(-not $fill.Visible){$fill.Visible=$true}}
        elseif($fill.Visible){$fill.Visible=$false}
    }
    $title=Add-Label 'Загрузка исходников CEF' 16 14 588 30
    $title.Font=New-Object Drawing.Font('Segoe UI',15,[Drawing.FontStyle]::Bold)
    $statusLabel=Add-Label 'Состояние: нет данных' 16 53 588 26
    $statusLabel.Font=New-Object Drawing.Font('Segoe UI',11,[Drawing.FontStyle]::Bold)
    $progress=Add-StaticProgress 16 84 588 24
    $progressLabel=Add-Label 'Этап —' 16 114 588 23
    $cpuLabel=Add-Label 'ЦП сборки: —' 16 140 588 23
    $operationLabel=New-Object Windows.Forms.TextBox
    $operationLabel.Multiline=$true;$operationLabel.ReadOnly=$true
    $operationLabel.WordWrap=$true;$operationLabel.ScrollBars='Vertical'
    $operationLabel.SetBounds(16,168,588,43);$operationLabel.Text='Последняя операция: —'
    $form.Controls.Add($operationLabel)
    $operationBar=Add-StaticProgress 16 212 588 12
    $operationBar.Visible=$false
    $elapsedLabel=Add-Label 'Время текущей попытки: —' 16 232 588 23
    $null=Add-Label 'Сетевой адаптер:' 16 259 145 24
    $adapterBox=New-Object Windows.Forms.ComboBox
    $adapterBox.SetBounds(166,255,438,28); $adapterBox.DropDownStyle='DropDownList'; $form.Controls.Add($adapterBox)
    $adapters=@([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.NetworkInterfaceType -notin @('Loopback','Tunnel') } | Sort-Object @{Expression={if($_.OperationalStatus -eq 'Up'){0}else{1}}},Name)
    $defaultAdapter=-1
    for($i=0;$i -lt $adapters.Count;$i++){
        $nic=$adapters[$i]
        [void]$adapterBox.Items.Add(('{0} ({1})' -f $nic.Name,$nic.OperationalStatus))
        if($defaultAdapter -lt 0 -and $nic.OperationalStatus -eq 'Up'){
            try { if($nic.GetIPProperties().GatewayAddresses.Count -gt 0){$defaultAdapter=$i} } catch {}
        }
    }
    $adapterPref=Join-Path $StateDir 'builder-ui-network.json'
    try {
        if([IO.File]::Exists($adapterPref)){
            $savedAdapter=Read-SharedJson $adapterPref
            for($i=0;$i -lt $adapters.Count;$i++){if($adapters[$i].Id -eq $savedAdapter.adapter_id){$defaultAdapter=$i;break}}
        }
    } catch {}
    if($adapters.Count -gt 0){$adapterBox.SelectedIndex=if($defaultAdapter -ge 0){$defaultAdapter}else{0}}
    $networkLabel=Add-Label 'Сеть: ожидаем измерение' 16 289 588 24
    $trafficLabel=Add-Label 'Трафик адаптера с момента выбора (все приложения)' 16 315 588 23
    $diskLabel=Add-Label ('Диск '+[IO.Path]::GetPathRoot($Root).TrimEnd('\')+' —') 16 341 588 24
    $sizeLabel=Add-Label 'Размер проекта: не измерен' 16 369 430 34
    $sizeButton=Add-Button 'Измерить размер' 452 365 152 32
    $hintLabel=Add-Label 'Сеть и диск: общая активность, не только CEF.' 16 402 588 22
    $hintLabel.ForeColor=$muted
    $null=Add-Label 'ЦП:' 16 433 36 24
    $limit=New-Object Windows.Forms.NumericUpDown
    $limit.SetBounds(54,430,64,28); $limit.Minimum=1; $limit.Maximum=100; $limit.Increment=5; $form.Controls.Add($limit)
    $null=Add-Label '%' 120 433 20 24
    $null=Add-Label 'Задач:' 148 433 61 24
    $jobsBox=New-Object Windows.Forms.NumericUpDown
    $jobsBox.SetBounds(211,430,81,28); $jobsBox.Minimum=1; $jobsBox.Maximum=[decimal][int]::MaxValue; $jobsBox.Increment=1; $form.Controls.Add($jobsBox)
    $logicalCpu=[math]::Max(1,[Environment]::ProcessorCount)
    $resourceTips=New-Object Windows.Forms.ToolTip
    $resourceTips.SetToolTip($jobsBox,('Логических потоков: {0}. Число задач применяется при следующем запуске или продолжении сборки.' -f $logicalCpu))
    $resourceTips.SetToolTip($limit,'Лимит ЦП и приоритет можно менять во время сборки.')
    $null=Add-Label 'Приоритет:' 302 433 93 24
    $priorityBox=New-Object Windows.Forms.ComboBox
    $priorityBox.SetBounds(395,430,209,28); $priorityBox.DropDownStyle='DropDownList'
    [void]$priorityBox.Items.AddRange([object[]]@('Низкий','Ниже обычного','Обычный'))
    $form.Controls.Add($priorityBox)
    $apply=Add-Button 'Применить' 16 465 142 32
    $quiet=Add-Button 'Тихий 25%' 166 465 140 32
    $balanced=Add-Button 'Баланс 50%' 314 465 140 32
    $fast=Add-Button 'Быстро 100%' 462 465 142 32
    $start=Add-Button 'Загрузить' 16 507 142 36
    $pause=Add-Button 'Пауза' 166 507 140 36
    $resume=Add-Button 'Продолжить' 314 507 140 36
    $logButton=Add-Button 'Журнал' 462 507 142 36
    $note=Add-Label 'Закрытие окна не останавливает сборку.' 16 553 588 54
    # Keep all existing controls; insert the new overall indicator above the attempt bar.
    foreach($control in $form.Controls){if($control.Top -ge 84){$control.Top+=52}}
    $overallBar=Add-StaticProgress 16 84 588 24
    $overallLabel=Add-Label 'Общий прогресс (оценка): —' 16 111 588 23
    $overallBar.Visible=$false; $overallLabel.Visible=$false
    $planButton=Add-Button 'Версии / исходники…' 16 665 286 32
    $releaseButton=Add-Button 'Дистрибутивы и проверка…' 314 665 290 32
    $configButton=Add-Button 'Настройки сборки / диагностика…' 16 709 588 32
    $workspaceLabel=Add-Label ('Папка: '+$Root) 16 757 292 32
    $workspaceLabel.AutoEllipsis=$true
    $workspaceButton=Add-Button 'Рабочие среды…' 316 753 140 32
    $aboutButton=Add-Button 'ⓘ' 464 753 32 32
    $aboutButton.AccessibleName='О программе'
    $resourceTips.SetToolTip($aboutButton,'О программе, обновления и поддержка проекта')
    $aboutButton.Add_Click({try{if(Show-BuilderAbout $form $PSScriptRoot $Root){Request-BuilderExit}}catch{[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'О программе')}})
    $exitButton=Add-Button 'Выход' 504 753 100 32
    $workspaceButton.Add_Click({
        try{
            $selected=Show-BuilderWorkspaceManager $Root $form
            if($selected -and $selected -ne $Root){Start-WorkspaceUI $selected}
        }catch{[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Рабочая папка')}
    })
    foreach($control in $form.Controls){Set-DarkControl $control}
    $hintLabel.ForeColor=$muted
    function Show-FutureBuildDialog {
        $dialog=New-Object Windows.Forms.Form
        $dialog.Icon=$builderIcon
        $dialog.Text=(Get-BuilderTitle 'План будущей сборки')
        $dialog.ClientSize=New-Object Drawing.Size(660,400)
        $dialog.StartPosition='CenterParent';$dialog.FormBorderStyle='FixedDialog'
        $dialog.MaximizeBox=$false;$dialog.MinimizeBox=$false;$dialog.AutoScaleMode='Dpi'
        $dialog.Font=$form.Font;$dialog.BackColor=$bg;$dialog.ForeColor=$fg
        function Add-PlanControl($kind,$text,$x,$y,$w,$h){
            $control=New-Object ("Windows.Forms."+$kind)
            $control.Text=$text;$control.SetBounds($x,$y,$w,$h)
            $dialog.Controls.Add($control);Set-DarkControl $control
            $control
        }
        $null=Add-PlanControl 'Label' 'Текущая сборка (только чтение):' 16 12 628 22
        $current=Add-PlanControl 'TextBox' ("$($cfg.chromium_checkout) | CEF $($cfg.cef_branch) | $Root") 16 36 628 28
        $current.ReadOnly=$true
        $warning=Add-PlanControl 'Label' 'План не меняет текущую сборку и ничего не скачивает. Смена версии и автоматическая подготовка будут реализованы отдельно.' 16 71 628 48
        $warning.ForeColor=$muted
        $null=Add-PlanControl 'Label' 'Версия CEF для будущей сборки' 16 120 628 22
        $choice=Add-PlanControl 'ComboBox' '' 16 144 628 28
        $choice.DropDownStyle='DropDownList'
        [void]$choice.Items.Add("Текущая закреплённая ревизия (ветка $($cfg.cef_branch))")
        [void]$choice.Items.Add('Другая ветка, тег или commit (вручную)')
        $selector=Add-PlanControl 'TextBox' ([string]$cfg.cef_commit) 16 179 628 28
        $selector.ReadOnly=$true;$choice.SelectedIndex=0
        $choice.Add_SelectedIndexChanged({
            if($choice.SelectedIndex -eq 0){$selector.Text=[string]$cfg.cef_commit;$selector.ReadOnly=$true}
            else{$selector.ReadOnly=$false;$selector.Text='';[void]$selector.Focus()}
        })
        $null=Add-PlanControl 'Label' 'Рабочая папка (исходники и компиляция)' 16 216 628 22
        $work=Add-PlanControl 'TextBox' ($Root.TrimEnd('\')+'-next') 16 240 534 28
        $browseWork=Add-PlanControl 'Button' 'Обзор…' 558 237 86 32
        $null=Add-PlanControl 'Label' 'Папка готовых дистрибутивов' 16 276 628 22
        $release=Add-PlanControl 'TextBox' (Join-Path $work.Text 'releases') 16 300 534 28
        $browseRelease=Add-PlanControl 'Button' 'Обзор…' 558 297 86 32
        function Select-PlanFolder($box){
            $picker=New-Object Windows.Forms.FolderBrowserDialog
            $picker.ShowNewFolderButton=$false
            try{
                if([IO.Directory]::Exists($box.Text)){$picker.SelectedPath=$box.Text}
                if($picker.ShowDialog($dialog) -eq [Windows.Forms.DialogResult]::OK){$box.Text=$picker.SelectedPath}
            }finally{$picker.Dispose()}
        }
        $browseWork.Add_Click({Select-PlanFolder $work})
        $browseRelease.Add_Click({Select-PlanFolder $release})
        $save=Add-PlanControl 'Button' 'Сохранить план (JSON)' 16 350 306 34
        $close=Add-PlanControl 'Button' 'Закрыть' 338 350 306 34
        $close.Add_Click({$dialog.Close()})
        $save.Add_Click({
            try{
                $plan=New-FutureBuildPlan $selector.Text $work.Text $release.Text $Root
                $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
                if([string]::IsNullOrWhiteSpace($local)){throw 'Не найден LocalAppData.'}
                $folder=Join-Path $local 'TOMNY LABS\CEF Builder\plans'
                [void][IO.Directory]::CreateDirectory($folder)
                $path=Join-Path $folder ('plan-'+[guid]::NewGuid().ToString('N')+'.json')
                $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($plan | ConvertTo-Json -Depth 4))
                $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
                try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
                [void][Windows.Forms.MessageBox]::Show($dialog,"План сохранён (не применён):`n$path",'TOMNY CEF Builder')
            }catch{[void][Windows.Forms.MessageBox]::Show($dialog,$_.Exception.Message,'План не сохранён')}
        })
        try{[void]$dialog.ShowDialog($form)}finally{$dialog.Dispose()}
    }
    $planButton.Add_Click({try{
        $tool=Join-Path $PSScriptRoot 'TOMNY-CEF-SourceManager.ps1'
        if(-not [IO.File]::Exists($tool)){throw 'Source Manager missing'}
        if($script:sourceManagerProcess){if(-not $script:sourceManagerProcess.HasExited){return};$script:sourceManagerProcess.Dispose()}
        $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$PowerShellExe
        $psi.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Root "{1}"' -f $tool,$Root
        $psi.WorkingDirectory=$Root;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
        $script:sourceManagerProcess=[Diagnostics.Process]::Start($psi)
        if(-not $script:sourceManagerProcess){throw 'Не удалось открыть окно версий.'}
    }catch{$note.Text=$_.Exception.Message}})
    function Show-ReleaseManager {
        $folder=Join-Path $Root 'releases'
        $dialog=New-Object Windows.Forms.Form
        $dialog.Icon=$builderIcon
        $dialog.Text=(Get-BuilderTitle 'Дистрибутивы');$dialog.ClientSize=New-Object Drawing.Size(720,738)
        $dialog.StartPosition='CenterParent';$dialog.AutoScaleMode='Dpi';$dialog.Font=$form.Font
        $dialog.BackColor=$bg;$dialog.ForeColor=$fg
        $list=New-Object Windows.Forms.ListBox;$list.SetBounds(16,16,688,112);$list.BackColor=$surface;$list.ForeColor=$fg;$dialog.Controls.Add($list)
        $details=New-Object Windows.Forms.Label;$details.SetBounds(16,136,688,63);$details.ForeColor=$fg;$dialog.Controls.Add($details)
        $open=New-Object Windows.Forms.Button;$open.Text='Открыть папку';$open.SetBounds(16,204,220,34);$dialog.Controls.Add($open);Set-DarkControl $open
        $verify=New-Object Windows.Forms.Button;$verify.Text='Проверить целостность';$verify.SetBounds(248,204,220,34);$dialog.Controls.Add($verify);Set-DarkControl $verify
        $catalog=New-Object Windows.Forms.Button;$catalog.Text='Весь каталог';$catalog.SetBounds(480,204,224,34);$dialog.Controls.Add($catalog);Set-DarkControl $catalog
        $nameLabel=New-Object Windows.Forms.Label;$nameLabel.Text='Имя дистрибутива:';$nameLabel.SetBounds(16,246,170,24);$dialog.Controls.Add($nameLabel)
        $nameBox=New-Object Windows.Forms.TextBox;$nameBox.SetBounds(188,244,516,28);$dialog.Controls.Add($nameBox);Set-DarkControl $nameBox
        $sdkBox=New-Object Windows.Forms.CheckBox;$sdkBox.Text='SDK (API)';$sdkBox.Checked=$true;$sdkBox.SetBounds(16,278,100,24);$dialog.Controls.Add($sdkBox)
        $runtimeBox=New-Object Windows.Forms.CheckBox;$runtimeBox.Text='Движок (Runtime)';$runtimeBox.Checked=$true;$runtimeBox.SetBounds(120,278,160,24);$dialog.Controls.Add($runtimeBox)
        $symbolsBox=New-Object Windows.Forms.CheckBox;$symbolsBox.Text='Отладка (PDB)';$symbolsBox.SetBounds(290,278,180,24);$dialog.Controls.Add($symbolsBox)
        $export=New-Object Windows.Forms.Button;$export.Text='Упаковать текущую сборку';$export.SetBounds(16,310,688,34);$dialog.Controls.Add($export);Set-DarkControl $export
        $stageBox=New-Object Windows.Forms.ComboBox;$stageBox.DropDownStyle='DropDownList';$stageBox.SetBounds(16,352,688,28);$dialog.Controls.Add($stageBox);Set-DarkControl $stageBox
        $accept=New-Object Windows.Forms.Button;$accept.Text='Проверить подготовленный комплект';$accept.SetBounds(16,386,338,34);$dialog.Controls.Add($accept);Set-DarkControl $accept
        $zipButton=New-Object Windows.Forms.Button;$zipButton.Text='ZIP выбранного релиза';$zipButton.SetBounds(366,386,338,34);$dialog.Controls.Add($zipButton);Set-DarkControl $zipButton
        $status=New-Object Windows.Forms.Label;$status.SetBounds(16,428,688,88);$status.ForeColor=$fg;$dialog.Controls.Add($status)
        $bar=New-Object Windows.Forms.ProgressBar;$bar.SetBounds(16,520,688,14);$bar.Style='Blocks';$dialog.Controls.Add($bar)
        $tail=New-Object Windows.Forms.TextBox;$tail.Multiline=$true;$tail.ReadOnly=$true;$tail.ScrollBars='Both';$tail.WordWrap=$false;$tail.SetBounds(16,542,688,124);$dialog.Controls.Add($tail);Set-DarkControl $tail
        $info=New-Object Windows.Forms.Label;$info.Text='Упаковка и проверка запуска — отдельные этапы. Перед публикацией проверьте лицензии. Время до конца — оценка этапа.';$info.SetBounds(16,698,688,39);$dialog.Controls.Add($info)
        $openExports=New-Object Windows.Forms.Button;$openExports.Text='Открыть каталог экспорта';$openExports.SetBounds(16,670,688,26);$dialog.Controls.Add($openExports);Set-DarkControl $openExports
        $view=@{Entries=@(); Refreshing=$false; ShownResult=''; ExportPath=(Join-Path $Root 'exports')}
        $openExports.Add_Click({try{if(-not [IO.Directory]::Exists($view.ExportPath)){throw 'Каталог экспорта пока не создан.'};Start-Process explorer.exe -ArgumentList ('"'+$view.ExportPath+'"')}catch{$status.Text=$_.Exception.Message}})
        function Refresh-Stages([string]$Prefer='') {
            $previous=if($Prefer){$Prefer}else{[string]$stageBox.SelectedItem};$stageBox.Items.Clear()
            if([IO.Directory]::Exists($folder)){
                foreach($d in @(Get-ChildItem -LiteralPath $folder -Directory | Where-Object {$_.Name -like '_incomplete*' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and ([IO.File]::Exists((Join-Path $_.FullName 'builder-package.json')) -or [IO.File]::Exists((Join-Path $_.FullName 'Runtime_client\Release\cefclient.exe')))} | Sort-Object LastWriteTime -Descending)){[void]$stageBox.Items.Add($d.Name)}
            }
            if($stageBox.Items.Count){$i=$stageBox.Items.IndexOf($previous);if($i -lt 0){$i=0};$stageBox.SelectedIndex=$i}
        }
        function Update-ReleaseButtons {
            $op=$script:releaseOperation
            $busy=($null -ne $op -and ($null -eq $op.ExitCode -or $view.ShownResult -ne $op.Id))
            $selected=($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $view.Entries.Count)
            $open.Enabled=$selected
            $fresh=Test-FreshSnapshot;$verify.Enabled=($fresh -and $selected -and -not $busy)
            $catalog.Enabled=($fresh -and $script:uiSnapshot.ReleaseFolderExists)
            $snapshot=if($fresh){$script:uiSnapshot.State}else{$null}
            $idle=($fresh -and -not $busy -and -not $script:uiSnapshot.Locked)
            $export.Enabled=($idle -and $snapshot.stage -eq 'Compilation' -and $snapshot.status -eq 'Completed' -and $snapshot.exit_code -eq 0)
            $accept.Enabled=($idle -and $stageBox.SelectedIndex -ge 0)
            $zipButton.Enabled=($idle -and $selected)
            $nameBox.Enabled=(-not $busy);$stageBox.Enabled=(-not $busy)

        }
        function Show-SelectedRelease {
            if($view.Refreshing){return}
            if($list.SelectedIndex -lt 0){$details.Text='Нет готовых версий с манифестом.';Update-ReleaseButtons;return}
            try {
                $entry=$view.Entries[$list.SelectedIndex];$m=Read-SharedJson (Join-Path $entry.FullName 'manifest.json')
                $details.Text="Chromium: $($m.chromium_version) | SDK: $(if($m.sdk_variant -eq 'release_only_minimal'){'минимальный, Release'}elseif($m.sdk_complete){'полный'}else{'неполный'})`r`n$(Format-BuilderReleaseState $m.status) | Запуск: $(Format-BuilderTestState $m.runtime_smoke)"
                Update-ReleaseButtons
            }catch{$details.Text='Манифест недоступен: '+$_.Exception.Message;$open.Enabled=$false;$verify.Enabled=$false}
        }
        function Refresh-Releases([string]$Prefer='') {
            if(-not $Prefer -and $list.SelectedIndex -ge 0){$Prefer=[string]$list.SelectedItem}
            $view.Refreshing=$true;$list.BeginUpdate()
            try{
                $view.Entries=@(if([IO.Directory]::Exists($folder)){Get-ChildItem -LiteralPath $folder -Directory | Where-Object { $_.Name -notlike '_incomplete*' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and [IO.File]::Exists((Join-Path $_.FullName 'manifest.json')) } | Sort-Object Name})
                $list.Items.Clear();foreach($entry in $view.Entries){[void]$list.Items.Add($entry.Name)}
                if($view.Entries.Count -gt 0){$index=$list.Items.IndexOf($Prefer);if($index -lt 0){$index=0};$list.SelectedIndex=$index}
            }finally{$list.EndUpdate();$view.Refreshing=$false}
            Show-SelectedRelease
        }
        function Start-ReleaseTask([string]$Kind,[string]$Name,[string]$Components="",[string]$Stage="",[string]$Destination="") {
            if(-not (Test-FreshSnapshot)){throw 'Ожидаем актуальное состояние сборки.'}
            if($script:uiSnapshot.Locked -and $Kind -ne 'verify'){throw 'Фоновая задача ещё выполняется.'}
            if($script:releaseOperation -and $null -eq $script:releaseOperation.ExitCode){throw 'Операция уже выполняется.'}
            $python=Join-Path $Root 'chromium_git\chromium\src\third_party\cpython3\host\bin\python3.exe'
            $runner=Join-Path $PSScriptRoot 'TOMNY-CEF-ReleaseOperation.py'
            $id=[guid]::NewGuid().ToString('N');$prefix=if($Kind -eq 'verify'){'verify'}else{'export'}
            $log=Join-Path $Root "logs\$prefix-$id.log";$err=Join-Path $Root "logs\$prefix-$id.err.log"
            $process=Start-HiddenReleaseProcess $python $runner $Root $Kind $id $Name $Components $Stage $PSScriptRoot $Destination
            $script:releaseOperation=[pscustomobject]@{Id=$id;Kind=$Kind;Name=$Name;Process=$process;ExitCode=$null;Started=[datetime]::Now;Finished=$null;Log=$log;Err=$err;Destination=$Destination}
            Invalidate-UiSnapshot
            $status.Text='Запуск: '+$Name;$tail.Text='Журнал будет показан здесь.';$bar.Style='Marquee';$bar.MarqueeAnimationSpeed=30
            Update-ReleaseButtons
        }
        function Update-ReleaseTask {
            $op=$script:releaseOperation
            if(-not $op){$status.Text='Выберите дистрибутив или запустите упаковку.';Update-ReleaseButtons;return}
            Update-ReleaseCompletion
            $snap=$script:uiSnapshot
            if(-not (Test-FreshSnapshot) -or -not $snap.Release -or $snap.Release.Id -ne $op.Id -or ($op.Finished -and $snap.Started -lt $op.Finished.ToUniversalTime())){
                $status.Text='Ожидаем актуальный журнал операции; последние данные сохранены.';Update-ReleaseButtons;return
            }
            $out=[string]$snap.Release.Out;$errText=[string]$snap.Release.Err
            $displayText=([regex]::Replace($out,'(?m)^(PACK_PROGRESS|SMOKE_WAIT) [^\r\n]*(?:\r?\n|$)','')).TrimEnd();if($errText.Trim()){$displayText+="`r`n--- STDERR ---`r`n"+$errText.TrimEnd()}
            $displayText=Format-BuilderUnits $displayText
            if($tail.Text -ne $displayText){$tail.Text=$displayText;$tail.SelectionStart=$tail.TextLength;$tail.ScrollToCaret()}
            $label=switch($op.Kind){'verify'{'SHA-256'} 'accept'{'Приёмка'} 'zip'{'ZIP'} default{'Упаковка'}}
            $elapsed=($(if($op.Finished){$op.Finished}else{[datetime]::Now})-$op.Started).ToString('hh\:mm\:ss')
            if($null -eq $op.ExitCode){
                $status.ForeColor=$fg;$status.Text="$label — $($op.Name) | выполняется | $elapsed"
                $events=[regex]::Matches($out,'(?m)^(PACK_PROGRESS .+|PACKAGING_STAGE: .+|SMOKE_WAIT .+)')
                $handled=$false
                if($events.Count){
                    $event=$events[$events.Count-1].Value.Trim()
                    if($event.StartsWith('PACK_PROGRESS ')){
                        try{$j=$event.Substring(14)|ConvertFrom-Json -ErrorAction Stop}catch{return}
                        $pct=if($j.total -gt 0){[int][math]::Min(100,[math]::Floor(100.0*$j.done/$j.total))}else{0}
                        if($j.total -gt 0){$bar.Style='Blocks';$bar.Maximum=100;$bar.Value=$pct;$handled=$true}
                        $eta=if($j.eta -ge 0){[timespan]::FromSeconds($j.eta).ToString('hh\:mm\:ss')}else{'—'}
                        $phaseName=switch($j.phase){'symbols'{'Копирование PDB'} 'hash'{'SHA-256'} 'verify_payload'{'Сверка с выходом сборки'} 'zip'{'Сжатие ZIP'} 'sdk'{'SDK (штатный упаковщик)'} 'runtime'{'Runtime (штатный упаковщик)'} default{$j.phase}}
                        if($j.total -gt 0){$status.Text+=('`r`n{0}: {1}% | {2:N1}/{3:N1} Мб | {4:N1} Мб/с | ETA этапа: {5}' -f $phaseName,$pct,($j.done/1MB),($j.total/1MB),($j.rate/1MB),$eta).Replace('`r`n',"`r`n")
                        $status.Text+="`r`nФайлы: $($j.files)/$($j.file_total) | $($j.file)"}else{$status.Text+="`r`n$phaseName | Записано: $([math]::Round($j.done/1MB,1)) Мб | $([math]::Round($j.rate/1MB,1)) Мб/с`r`nФайлы: $($j.files) | ETA неизвестно"}
                    }elseif($event -match '^SMOKE_WAIT (\d+) (\d+)$'){$status.Text+="`r`nЗапуск $($Matches[1])/2: до тайм-аута $($Matches[2]) сек."}
                    else{$status.Text+="`r`n"+$event.Substring(17)}
                }
                $matchesFound=[regex]::Matches($out,'(?m)^PROGRESS (\d+)/(\d+) ')
                if($op.Kind -eq 'verify' -and $matchesFound.Count){
                    $m=$matchesFound[$matchesFound.Count-1];$total=[int]$m.Groups[2].Value;$done=[int]$m.Groups[1].Value
                    if($total -gt 0 -and $done -ge 0 -and $done -le $total){$bar.Style='Blocks';$bar.Maximum=$total;$bar.Value=$done;$handled=$true;$status.Text+="`r`nПроверено файлов: $done / $total"}
                }
                if(-not $handled){$bar.Style='Marquee';$bar.MarqueeAnimationSpeed=30}
            }else{
                $success=($op.ExitCode -eq 0 -and ($op.Kind -in @('verify','package','zip') -or $snap.Release.ManifestExists))
                $bar.Style='Blocks';$bar.Maximum=100;$bar.Value=if($success){100}else{0}
                $status.ForeColor=if($success){$accent}else{[Drawing.Color]::FromArgb(255,142,142)}
                $status.Text="$label — $($op.Name) | $(if($success){'PASS'}else{'FAIL'}) | код $($op.ExitCode) | $elapsed"
                if($view.ShownResult -ne $op.Id){
                    $view.ShownResult=$op.Id
                    if($op.Kind -eq 'package' -and $success){
                        $match=[regex]::Match($out,'(?m)^PASS: packaged, awaiting acceptance: (_incomplete_universal_[a-f0-9]+)\s*$')
                        if($match.Success){Refresh-Stages $match.Groups[1].Value;$nameBox.Text=$op.Name}else{Refresh-Stages}
                    }elseif($op.Kind -eq 'accept'){Refresh-Releases $op.Name;Refresh-Stages}
                    if($op.Kind -eq 'zip' -and $success -and $op.Destination){$view.ExportPath=$op.Destination}
                }
                if($op.Kind -eq 'zip' -and $success){$match=[regex]::Match($out,'(?m)^PASS: local ZIP, license review REQUIRED: (.+)');if($match.Success){$status.Text+="`r`nАрхив: "+$match.Groups[1].Value.Trim()}}
            }
            Update-ReleaseButtons
        }
        $list.Add_SelectedIndexChanged({Show-SelectedRelease})
        $open.Add_Click({try{if($list.SelectedIndex -ge 0){Start-Process explorer.exe -ArgumentList ('"'+$view.Entries[$list.SelectedIndex].FullName+'"')}}catch{$details.Text=$_.Exception.Message}})
        $catalog.Add_Click({try{Start-Process explorer.exe -ArgumentList ('"'+$folder+'"')}catch{$details.Text=$_.Exception.Message}})
        $verify.Add_Click({try{
            if($list.SelectedIndex -lt 0){return}
            Start-ReleaseTask 'verify' $view.Entries[$list.SelectedIndex].Name
        }catch{$status.Text=$_.Exception.Message}})
        $export.Add_Click({try{
            $name=$nameBox.Text.Trim();if(-not $name){throw 'Введите имя новой версии.'}
            $parts=@();if($sdkBox.Checked){$parts+='sdk'};if($runtimeBox.Checked){$parts+='runtime'};if($symbolsBox.Checked){$parts+='symbols'}
            if(-not ($sdkBox.Checked -or $runtimeBox.Checked)){throw 'Выберите SDK или Runtime.'}
            Start-ReleaseTask 'package' $name ($parts -join ',')
        }catch{$status.Text=$_.Exception.Message}})
        $accept.Add_Click({try{
            if($stageBox.SelectedIndex -lt 0){return}
            $name=$nameBox.Text.Trim();if(-not $name){throw 'Введите имя готового дистрибутива.'}
            Start-ReleaseTask 'accept' $name '' ([string]$stageBox.SelectedItem)
        }catch{$status.Text=$_.Exception.Message}})
        $zipButton.Add_Click({try{
            if($list.SelectedIndex -lt 0){return}
            $entry=$view.Entries[$list.SelectedIndex]
            $zd=New-Object Windows.Forms.Form;$zd.Icon=$builderIcon;$zd.Text=Get-BuilderTitle ('Экспорт ZIP — '+$entry.Name);$zd.ClientSize=New-Object Drawing.Size(620,284);$zd.StartPosition='CenterParent';$zd.AutoScaleMode='Dpi';$zd.Font=$dialog.Font;$zd.BackColor=$bg;$zd.ForeColor=$fg
            $boxes=@{};$y=16
            foreach($item in @(@('sdk','SDK для разработчиков','SDK_minimal'),@('runtime','Тестовый Runtime Client','Runtime_client'),@('symbols','Отладочные символы PDB','Symbols'))){
                $cb=New-Object Windows.Forms.CheckBox;$cb.Text=$item[1];$cb.SetBounds(16,$y,580,26);$cb.Enabled=[IO.Directory]::Exists((Join-Path $entry.FullName $item[2]));$cb.Checked=($cb.Enabled -and $item[0] -eq 'sdk');$zd.Controls.Add($cb);$boxes[$item[0]]=$cb;$y+=32
            }
            if(-not $boxes.sdk.Enabled){if($boxes.runtime.Enabled){$boxes.runtime.Checked=$true}elseif($boxes.symbols.Enabled){$boxes.symbols.Checked=$true}}
            $hint=New-Object Windows.Forms.Label;$hint.SetBounds(16,116,584,42);$zd.Controls.Add($hint)
            $inventory=Read-SharedJson (Join-Path $entry.FullName 'manifest.json')
            $sizes=@{sdk=[long]0;runtime=[long]0;symbols=[long]0}
            foreach($record in $inventory.files.PSObject.Properties){
                if($record.Name -like 'SDK_minimal/*'){$sizes.sdk+=[long]$record.Value.bytes}
                elseif($record.Name -like 'Runtime_client/*'){$sizes.runtime+=[long]$record.Value.bytes}
                elseif($record.Name -like 'Symbols/*'){$sizes.symbols+=[long]$record.Value.bytes}
            }
            $updatePreview={
                $bytes=[long]0;foreach($k in @('sdk','runtime','symbols')){if($boxes[$k].Checked){$bytes+=$sizes[$k]}}
                $hint.Text=('Выбрано до сжатия: {0:N1} Мб. Итоговый размер зависит от сжатия.' -f ($bytes/1MB))+"`r`nКаталог сохранения (вне releases):"
            }
            foreach($cb in $boxes.Values){$cb.Add_CheckedChanged($updatePreview)}
            & $updatePreview
            $pathBox=New-Object Windows.Forms.TextBox;$pathBox.SetBounds(16,162,480,28);$pathBox.Text=$view.ExportPath;$zd.Controls.Add($pathBox);Set-DarkControl $pathBox
            $browse=New-Object Windows.Forms.Button;$browse.Text='Выбрать...';$browse.SetBounds(502,160,102,32);$zd.Controls.Add($browse);Set-DarkControl $browse
            $browse.Add_Click({$fd=New-Object Windows.Forms.FolderBrowserDialog;try{if([IO.Directory]::Exists($pathBox.Text)){$fd.SelectedPath=$pathBox.Text};if($fd.ShowDialog($zd) -eq 'OK'){$pathBox.Text=$fd.SelectedPath}}finally{$fd.Dispose()}})
            $ok=New-Object Windows.Forms.Button;$ok.Text='Создать ZIP';$ok.SetBounds(16,218,285,38);$zd.Controls.Add($ok);Set-DarkControl $ok
            $cancel=New-Object Windows.Forms.Button;$cancel.Text='Отмена';$cancel.DialogResult='Cancel';$cancel.SetBounds(315,218,289,38);$zd.Controls.Add($cancel);Set-DarkControl $cancel;$zd.CancelButton=$cancel
            $ok.Add_Click({if(-not ($boxes.sdk.Checked -or $boxes.runtime.Checked -or $boxes.symbols.Checked)){[void][Windows.Forms.MessageBox]::Show($zd,'Выберите хотя бы один компонент.');return};if(-not [IO.Path]::IsPathRooted($pathBox.Text.Trim())){[void][Windows.Forms.MessageBox]::Show($zd,'Укажите абсолютный путь.');return};$zd.DialogResult='OK';$zd.Close()})
            try{if($zd.ShowDialog($dialog) -eq 'OK'){
                $parts=@(foreach($k in @('sdk','runtime','symbols')){if($boxes[$k].Checked){$k}})
                $destination=[IO.Path]::GetFullPath($pathBox.Text.Trim())
                Start-ReleaseTask 'zip' $entry.Name ($parts -join ',') '' $destination
            }}finally{$zd.Dispose()}
        }catch{$status.Text=$_.Exception.Message}})
        $stageBox.Add_SelectedIndexChanged({
            try{if($stageBox.SelectedIndex -ge 0){$journal=Join-Path (Join-Path $folder ([string]$stageBox.SelectedItem)) 'builder-package.json';if([IO.File]::Exists($journal)){$nameBox.Text=(Read-SharedJson $journal).name}};Update-ReleaseButtons}catch{$status.Text=$_.Exception.Message}
        })
        $releaseTimer=New-Object Windows.Forms.Timer;$releaseTimer.Interval=1000
        $releaseTimer.Add_Tick({try{Update-ReleaseTask}catch{$status.Text='Ошибка мониторинга: '+$_.Exception.Message}})
        try{Refresh-Stages;Refresh-Releases;Update-ReleaseTask;$releaseTimer.Start();[void]$dialog.ShowDialog($form)}finally{$releaseTimer.Stop();$releaseTimer.Dispose();$dialog.Dispose()}
    }
    $releaseButton.Add_Click({try{Show-ReleaseManager}catch{$note.Text=$_.Exception.Message}})
    $configButton.Add_Click({try{
        $tool=Join-Path $PSScriptRoot 'TOMNY-CEF-GnConfig.ps1'
        if(-not [IO.File]::Exists($tool)){throw 'Management script missing'}
        if($script:managementProcess){
            if(-not $script:managementProcess.HasExited){[void][Windows.Forms.MessageBox]::Show($form,'Окно конфигураций уже открыто.','TOMNY CEF Builder');return}
            $script:managementProcess.Dispose();$script:managementProcess=$null
        }
        $psi=New-Object Diagnostics.ProcessStartInfo
        $psi.FileName=$PowerShellExe
        $psi.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Root "{1}"' -f $tool,$Root.TrimEnd('\')
        $psi.WorkingDirectory=$Root;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
        $script:managementProcess=[Diagnostics.Process]::Start($psi)
        if(-not $script:managementProcess){throw 'Could not open configurations.'}
    }catch{$note.Text=$_.Exception.Message}})
    $script:historyKey=''; $script:historyBaseline=0; $script:historySeconds=0.0
    $script:historyCount=0
    $policy=Read-Policy; $limit.Value=[int]$policy.cpu_limit_percent; $jobsBox.Value=[decimal]$policy.parallel_jobs
    $priorityBox.SelectedIndex=[array]::IndexOf(@('Idle','BelowNormal','Normal'),[string]$policy.process_priority)
    $script:uiCommand=$null; $script:uiMessage=''; $script:uiLastLog=$null; $script:releaseOperation=$null;$script:managementProcess=$null
    $script:uiCommandLog=$null; $script:uiCommandErr=$null
    # Read-only telemetry; no worker changes and no repeated tree scans.
    $script:monitorSlot=New-Object TomnyUiPoll; $script:monitorNext=[datetime]::MinValue
    $script:snapshotSlot=New-Object TomnyUiPoll; $script:snapshotNext=[datetime]::MinValue
    $script:uiSnapshot=$null;$script:snapshotError='';$script:snapshotInvalidated=[datetime]::MinValue
    $script:sizeSaveSlot=New-Object TomnyUiPoll;$script:sizeInitialShown=$false;$script:lastMeasuredSize=$null
    $script:mediaPhase=''
    $start.Enabled=$false;$pause.Enabled=$false;$resume.Enabled=$false;$logButton.Enabled=$false
    $script:networkId=''; $script:networkLast=$null; $script:networkLastAt=$null
    $script:networkBytes=[double]0; $script:networkSeconds=[double]0
    $script:compileDone=$null; $script:compileTotal=$null; $script:operationLog=''
    $monitorCode={param($id,$driveName)
        $result=[ordered]@{Id=$id;At=[datetime]::UtcNow;Rx=$null;Read=$null;Write=$null;Queue=$null;Free=$null}
        try {
            $nic=[Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.Id -eq $id -and $_.OperationalStatus -eq 'Up' } | Select-Object -First 1
            if($nic){$result.Rx=[double]$nic.GetIPStatistics().BytesReceived}
        } catch {}
        $result.At=[datetime]::UtcNow
        try {$result.Free=[double]([IO.DriveInfo]::new($driveName+'\').AvailableFreeSpace)} catch {}
        try {
            $d=Get-CimInstance Win32_PerfFormattedData_PerfDisk_LogicalDisk -Filter ("Name='"+$driveName+"'") -OperationTimeoutSec 3 -ErrorAction Stop
            if($d){$result.Read=[double]$d.DiskReadBytesPersec;$result.Write=[double]$d.DiskWriteBytesPersec;$result.Queue=[double]$d.CurrentDiskQueueLength}
        } catch {}
        [pscustomobject]$result
    }
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Collections.Generic;
using System.Threading;
public sealed class TomnySizeScan {
    long bytes, files, skipped;
    volatile bool cancel, done;
    public long Bytes { get { return Interlocked.Read(ref bytes); } }
    public long Files { get { return Interlocked.Read(ref files); } }
    public long Skipped { get { return Interlocked.Read(ref skipped); } }
    public bool Done { get { return done; } }
    public bool Cancelled { get { return cancel; } }
    public void Cancel() { cancel=true; }
    public void Start(string path) {
        Thread t=new Thread(delegate() { Scan(path); });
        t.IsBackground=true; t.Priority=ThreadPriority.BelowNormal; t.Start();
    }
    void Scan(string path) {
        try {
            Stack<DirectoryInfo> stack=new Stack<DirectoryInfo>(); stack.Push(new DirectoryInfo(path));
            while(stack.Count>0 && !cancel) {
                try {
                    foreach(FileSystemInfo e in stack.Pop().EnumerateFileSystemInfos()) {
                        if(cancel) break;
                        try {
                            FileAttributes a=e.Attributes;
                            if((a & FileAttributes.ReparsePoint)!=0) { Interlocked.Increment(ref skipped); continue; }
                            DirectoryInfo d=e as DirectoryInfo;
                            if(d!=null) stack.Push(d);
                            else { Interlocked.Add(ref bytes,((FileInfo)e).Length); Interlocked.Increment(ref files); }
                        } catch { Interlocked.Increment(ref skipped); }
                    }
                } catch { Interlocked.Increment(ref skipped); }
            }
        } finally { done=true; }
    }
}
'@
    $script:sizeScan=$null
    $sizeCache=Join-Path $StateDir 'project-size.json'
    function Show-CachedSize {
        $z=if($script:lastMeasuredSize){$script:lastMeasuredSize}elseif($script:uiSnapshot){$script:uiSnapshot.Size}else{$null}
        if($z){$sizeLabel.Text=('Последний размер: {0:N2} Гб ({1:dd.MM HH:mm}); пропусков: {2}' -f ($z.Bytes/1GB),([datetime]$z.At),$z.Skipped)}
        else{$sizeLabel.Text='Размер проекта: не измерен'}
    }
    function Test-FreshSnapshot {
        $snap=$script:uiSnapshot
        return ($null -ne $snap -and -not $script:snapshotError -and $snap.Started -ge $script:snapshotInvalidated -and ([datetime]::UtcNow-$snap.Started).TotalSeconds -le 12)
    }
    function Invalidate-UiSnapshot {
        $script:snapshotInvalidated=[datetime]::UtcNow;$script:snapshotNext=[datetime]::MinValue
    }
    function Update-UiSnapshot {
        $slot=$script:snapshotSlot
        if($slot.Ready){
            $errorText=$slot.Error;$next=$slot.Take()
            if($next -and -not $errorText){$script:uiSnapshot=$next;$script:snapshotError=''}
            else{$script:snapshotError=if($errorText){$errorText}else{'Empty snapshot'}}
        }
        if(-not $slot.Busy -and -not $slot.Ready -and [datetime]::UtcNow -ge $script:snapshotNext){
            $script:snapshotNext=[datetime]::UtcNow.AddSeconds(2)
            $op=$script:releaseOperation
            $releaseInfo=if($op){[pscustomobject]@{Id=$op.Id;Name=$op.Name;Log=$op.Log;Err=$op.Err}}else{$null}
            [void]$slot.Start($snapshotCode,[object[]]@($Root,$cap,$configJobs,[string]$cfg.process_priority,$script:uiSnapshot,$script:uiCommandErr,$releaseInfo,$timingScript))
        }
        if(-not $script:sizeInitialShown -and $script:uiSnapshot){$script:sizeInitialShown=$true;if(-not $script:sizeScan){Show-CachedSize}}
    }
    function Update-Monitor {
        # Each CIM poll runs asynchronously; the UI keeps responding.
        if($script:monitorSlot.Ready){
            try {
                $errorText=$script:monitorSlot.Error;$m=$script:monitorSlot.Take()
                if($errorText -or -not $m){throw "Telemetry unavailable: $errorText"}
                $selected=if($adapterBox.SelectedIndex -ge 0){[string]$adapters[$adapterBox.SelectedIndex].Id}else{''}
                if($m.Id -eq $selected -and $m.Id -eq $script:networkId){
                    if($null -ne $m.Rx){
                        $rate=$null
                        if($null -ne $script:networkLast -and $null -ne $script:networkLastAt){
                            $dt=($m.At-$script:networkLastAt).TotalSeconds; $delta=$m.Rx-$script:networkLast
                            if($dt -gt 0 -and $delta -ge 0){$script:networkBytes+=$delta;$script:networkSeconds+=$dt;$rate=$delta/$dt/1MB}
                        }
                        $script:networkLast=$m.Rx;$script:networkLastAt=$m.At
                        $nowText=if($null -ne $rate){'{0:N2} Мб/с' -f $rate}else{'—'}
                        $avgText=if($script:networkSeconds -gt 0){'{0:N2} Мб/с' -f ($script:networkBytes/$script:networkSeconds/1MB)}else{'—'}
                        $networkLabel.Text="Сеть: $nowText   |   средняя: $avgText"
                        $trafficLabel.Text=('Получено адаптером: {0:N3} Гб (с момента выбора)' -f ($script:networkBytes/1GB))
                    }else{$networkLabel.Text='Сеть: адаптер отключён или счётчик недоступен';$script:networkLast=$null;$script:networkLastAt=$null}
                }
                $freeText=if($null -ne $m.Free){'{0:N1} Гб' -f ($m.Free/1GB)}else{'—'}
                $driveName=[IO.Path]::GetPathRoot($Root).TrimEnd('\')
                if($null -ne $m.Read -and $null -ne $m.Write){$diskLabel.Text=('Диск {0} чтение {1:N1} / запись {2:N1} Мб/с | свободно {3}' -f $driveName,($m.Read/1MB),($m.Write/1MB),$freeText)}
                else{$diskLabel.Text="Диск $driveName свободно: $freeText | скорость недоступна"}
            }catch{$diskLabel.Text='Мониторинг: '+$_.Exception.Message;$networkLabel.Text='Сеть: измерение недоступно';$script:networkLast=$null;$script:networkLastAt=$null}
        }
        if(-not $script:monitorSlot.Busy -and -not $script:monitorSlot.Ready -and [datetime]::UtcNow -ge $script:monitorNext){
            $selected=if($adapterBox.SelectedIndex -ge 0){[string]$adapters[$adapterBox.SelectedIndex].Id}else{''}
            $script:monitorNext=[datetime]::UtcNow.AddSeconds(3)
            [void]$script:monitorSlot.Start($monitorCode.ToString(),[object[]]@($selected,[IO.Path]::GetPathRoot($Root).TrimEnd('\')))
        }
        if($script:monitorSlot.Busy -and ([datetime]::UtcNow-$script:monitorSlot.Started).TotalSeconds -gt 12){
            if($diskLabel.Text -notlike '*[[]данные устарели[]]'){$diskLabel.Text+=' [данные устарели]'}
            if($networkLabel.Text -notlike '*[[]данные устарели[]]'){$networkLabel.Text+=' [данные устарели]'}
        }
        if($script:sizeSaveSlot.Ready){$saveError=$script:sizeSaveSlot.Error;$null=$script:sizeSaveSlot.Take();if($saveError){$script:uiMessage='Не удалось сохранить размер: '+$saveError}}
        if($script:sizeScan){
            $z=$script:sizeScan
            if($z.Done){
                if(-not $z.Cancelled){
                    $sizeData=@{Bytes=$z.Bytes;Files=$z.Files;Skipped=$z.Skipped;At=[datetime]::Now.ToString('o')};$script:lastMeasuredSize=[pscustomobject]$sizeData
                    $saveCode={param($path,$data) $ErrorActionPreference='Stop';$tmp="$path.$([guid]::NewGuid().ToString('N')).tmp";$previous="$tmp.previous";try{[IO.File]::WriteAllText($tmp,($data|ConvertTo-Json),[Text.Encoding]::UTF8);if([IO.File]::Exists($path)){[IO.File]::Replace($tmp,$path,$previous);[IO.File]::Delete($previous)}else{[IO.File]::Move($tmp,$path)};$true}finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}}
                    if(-not $script:sizeSaveSlot.Start($saveCode.ToString(),[object[]]@($sizeCache,$sizeData))){$script:uiMessage='Предыдущее сохранение размера ещё выполняется.'}
                    $sizeLabel.Text=('Размер: {0:N2} Гб; файлов: {1:N0}; пропусков: {2}' -f ($z.Bytes/1GB),$z.Files,$z.Skipped)
                }else{Show-CachedSize}
                $script:sizeScan=$null;$sizeButton.Text='Измерить размер';$sizeButton.Enabled=$true
            }else{$sizeLabel.Text=('Измерение: {0:N0} файлов; {1:N2} Гб' -f $z.Files,($z.Bytes/1GB))}
        }
    }
    function Reset-Network {
        $script:networkId=if($adapterBox.SelectedIndex -ge 0){[string]$adapters[$adapterBox.SelectedIndex].Id}else{''}
        $script:networkLast=$null;$script:networkLastAt=$null;$script:networkBytes=[double]0;$script:networkSeconds=[double]0
        $script:monitorNext=[datetime]::MinValue
        $networkLabel.Text='Сеть: ожидаем измерение';$trafficLabel.Text='Трафик адаптера с момента выбора (все приложения)'
    }
    Reset-Network
    $adapterBox.Add_SelectedIndexChanged({
        Reset-Network
        if($adapterBox.SelectedIndex -ge 0){
            $tmp="$adapterPref.$([guid]::NewGuid().ToString('N')).tmp"
            try {
                [IO.File]::WriteAllText($tmp,(@{adapter_id=[string]$adapters[$adapterBox.SelectedIndex].Id}|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
                $previous="$tmp.previous"
                if([IO.File]::Exists($adapterPref)){[IO.File]::Replace($tmp,$adapterPref,$previous)}else{[IO.File]::Move($tmp,$adapterPref)}
                if([IO.File]::Exists($previous)){[IO.File]::Delete($previous)}
            }catch{$script:uiMessage='Не удалось сохранить выбор адаптера: '+$_.Exception.Message}
            finally{try{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}catch{}}
        }
    })
    $sizeButton.Add_Click({
        if($script:sizeScan){$script:sizeScan.Cancel();$sizeButton.Enabled=$false;return}
        try{$script:sizeScan=New-Object TomnySizeScan;$script:sizeScan.Start($Root);$sizeButton.Text='Отменить';$sizeLabel.Text='Измерение...'}
        catch{$script:sizeScan=$null;$sizeButton.Text='Измерить размер';$sizeLabel.Text='Не удалось начать измерение'}
    })
    function Invoke-UICommand([string]$kind) {
        try {
            if ($script:uiCommand -or -not (Test-FreshSnapshot)) { return }
            $id=[guid]::NewGuid().ToString('N')
            $script:uiCommandLog=Join-Path $Root "logs\control-$id.log"
            $script:uiCommandErr=Join-Path $Root "logs\control-$id.err.log"
            $arguments='-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -Action {2}' -f $Script,$Root.TrimEnd('\'),$kind
            $script:uiCommand=Start-Process -FilePath $PowerShellExe -ArgumentList $arguments -WindowStyle Hidden -RedirectStandardOutput $script:uiCommandLog -RedirectStandardError $script:uiCommandErr -PassThru
            # Retain the process handle for reliable exit code retrieval.
            $null=$script:uiCommand.Handle
            $script:uiMessage='Команда отправлена...';Invalidate-UiSnapshot
        } catch { $script:uiMessage=$_.Exception.Message }
        Update-Panel
    }
    function Apply-UISettings {
        try {
            $requestedJobs=[int]$jobsBox.Value
            if($requestedJobs -gt $logicalCpu){
                $answer=[Windows.Forms.MessageBox]::Show($form,('Задач ({0}) больше, чем логических потоков ({1}). Это может увеличить нагрузку на память и диск. Сохранить?' -f $requestedJobs,$logicalCpu),'Управление ресурсами',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
                if($answer -ne 'Yes'){return}
            }
            Set-Policy ([int]$limit.Value) (@('Idle','BelowNormal','Normal')[$priorityBox.SelectedIndex]) $requestedJobs
            $script:uiMessage='Настройки сохранены. ЦП и приоритет — при следующем опросе; задачи — при запуске или продолжении.';Invalidate-UiSnapshot
        } catch { $script:uiMessage=$_.Exception.Message }
        Update-Panel
    }
    function Update-Panel {
        try {
            if ($script:uiCommand -and $script:uiCommand.HasExited) {
                $result=$script:uiCommand.ExitCode
                if ($result -eq 0) { $script:uiMessage='' }
                else {
                    $errorText=if($script:uiSnapshot -and $script:uiSnapshot.CommandErrorPath -eq $script:uiCommandErr){$script:uiSnapshot.CommandError}else{''}
                    $script:uiMessage="Ошибка команды (код $result): $errorText Журнал: $script:uiCommandErr"
                }
                $script:uiCommand.Dispose(); $script:uiCommand=$null;Invalidate-UiSnapshot
            }
            if(-not (Test-FreshSnapshot)){
                $start.Enabled=$false;$pause.Enabled=$false;$resume.Enabled=$false;$logButton.Enabled=$false
                $note.Text=if($script:snapshotError -or ($script:uiSnapshot -and ([datetime]::UtcNow-$script:uiSnapshot.Started).TotalSeconds -gt 12)){'Мониторинг временно недоступен. Последние данные сохранены (устарели).'}else{'Ожидаем актуальный снимок состояния; показаны последние данные.'}
                return
            }
            $snap=$script:uiSnapshot;$s=$snap.State;$locked=$snap.Locked;$phase=$snap.Phase
            $display=@{None='Готов к запуску';Starting='Запуск';Running='Выполняется';Pausing='Приостановка...';Paused='На паузе';Completed='Успешно завершено';Failed='Ошибка — см. журнал';Interrupted='Прервано'}
            $statusLabel.Text='Состояние: '+$display[$phase]
            $statusLabel.ForeColor=if($phase -eq 'Failed'){[Drawing.Color]::FromArgb(255,142,142)}elseif($phase -in @('Running','Completed')){[Drawing.Color]::FromArgb(119,211,164)}elseif($phase -in @('Paused','Interrupted','Pausing')){[Drawing.Color]::FromArgb(239,200,122)}else{$fg}
            $count=0; $total=3; $script:uiLastLog=$null; $isFetch=$true; $isPrep=$false; $isBuild=$false
            if ($s) {
                $isFetch=($s.stage -eq 'SourceDownload'); $isPrep=($s.stage -eq 'BuildPreparation'); $isBuild=($s.stage -eq 'Compilation'); $total=if($isFetch){3}elseif($isPrep){4}elseif($isBuild){1}else{8}
                $count=[math]::Min($total,[math]::Max(0,[int]$s.completed_tasks)); $script:uiLastLog=$s.log
            }
            $title.Text=if($isBuild){'Компиляция CEF — Release x64'}elseif($isPrep){'Подготовка сборки CEF'}elseif($isFetch){'Загрузка исходников CEF'}else{'Проверка фоновой сборки'}
            if(-not $isBuild -or $phase -eq 'Completed'){Set-StaticProgress $progress $count $total}
            # Duration of the current run, including its final update when stopped.
            $elapsedLabel.Text='Время текущей попытки: —'
            $attemptSeconds=$null
            if($isBuild -and $script:operationLog -ne [string]$s.log){$script:mediaPhase='';$script:compileDone=$null;$script:compileTotal=$null;if($phase -ne 'Completed'){Set-StaticProgress $progress 0 1}}
            if($s){
                $attemptSeconds=$snap.AttemptSeconds
                if($null -ne $attemptSeconds){$duration=[timespan]::FromSeconds($attemptSeconds);$elapsedLabel.Text=('Время текущей попытки: {0:00}:{1:00}:{2:00}' -f [math]::Floor($duration.TotalHours),$duration.Minutes,$duration.Seconds)}
            }
            if($s -and $s.log -and ($snap.LogExists -or $snap.LogError)){
                if($script:operationLog -ne $s.log){$script:compileDone=$null;$script:compileTotal=$null;if($isBuild -and $phase -ne 'Completed'){Set-StaticProgress $progress 0 1}}
                $script:operationLog=$s.log;$script:mediaPhase=$snap.MediaPhase;$op=$snap.Operation
                        if($op){
                            $line=[string]$op.Line
                            if($isBuild -and $null -ne $op.Done){$script:compileDone=$op.Done;$script:compileTotal=$op.Total}
                            $operationLabel.Text='Последняя запись: '+$line
                            if($s.build_profile -eq 'media'){
                                switch -Regex ($line){
                                    '^MEDIA_STAGE: CHECK' {$operationLabel.Text='Проверка конфигурации и исходных ревизий'}
                                    '^MEDIA_STAGE: APPLY' {$operationLabel.Text='Этап 1: применение проверенного профиля GN'}
                                    '^MEDIA_STAGE: GN' {$operationLabel.Text='Этап 2: генерация графа GN; процент неизвестен'}
                                    '^MEDIA_STAGE: COMPILE' {$operationLabel.Text='Этап 3: инкрементальная компиляция'}
                                    '^MEDIA_STAGE: SEAL$' {$operationLabel.Text='Этап 4: проверка новых файлов и SHA-256'}
                                    '^MEDIA_STAGE: SEALED' {$operationLabel.Text='Новые файлы проверены; завершение Worker'}
                                    '^MEDIA_HASH: (\d+)/(\d+) (.+)' {$operationLabel.Text='Проверено файлов: '+$Matches[1]+'/'+$Matches[2]+' — '+$Matches[3];Set-StaticProgress $progress ([int]$Matches[1]) ([int]$Matches[2]);$script:mediaPhase='SEAL'}
                                }
                            }
                            if($null -ne $op.Percent){
                                if(-not $operationBar.Visible){$operationBar.Visible=$true}
                                Set-StaticProgress $operationBar ([int]$op.Percent) 100
                            }else{$operationBar.Visible=$false}
                        }else{$operationBar.Visible=$false;$operationLabel.Text='Последняя операция: —'}
                if($snap.LogError -and $operationLabel.Text -notlike '*[[]данные устарели[]]'){$operationLabel.Text+=' [данные устарели]'}
            }else{$operationLabel.Text='Последняя операция: —';$operationBar.Visible=$false;$script:operationLog='';$script:compileDone=$null;$script:compileTotal=$null}
            $progressLabel.Text=if($isBuild){
                if($phase -eq 'Completed'){ 'Компиляция завершена; файлы получены' }
                elseif($s.build_profile -eq 'media' -and $script:mediaPhase -in @('CHECK','APPLY','GN','SEAL','SEALED')){
                    switch($script:mediaPhase){
                        'CHECK' {'Проверка исходных данных; процент неизвестен'}
                        'APPLY' {'Применение проверенной конфигурации GN'}
                        'GN' {'Генерация графа GN; процент неизвестен'}
                        'SEAL' {'Проверка эффективных параметров и хеширование файлов'}
                        'SEALED' {'Проверка файлов завершена; сохранение состояния'}
                    }
                }
                elseif($script:compileTotal -gt 0 -and $script:compileDone -ge 0 -and $script:compileDone -le $script:compileTotal){
                    Set-StaticProgress $progress $script:compileDone $script:compileTotal
                    "Текущая попытка: $($script:compileDone) / $($script:compileTotal) задач ({0:N2}%)" -f (100.0*$script:compileDone/$script:compileTotal)
                }else{if($s.build_profile -eq 'media'){'Подготовка GN / анализ графа; число задач ещё неизвестно'}else{'Подсчёт задач компиляции…'}}
            }elseif($isPrep){
                if($phase -eq 'Completed'){'Конфигурация GN подготовлена (4/4)'}
                else {"Готово $count/4. Этап $([math]::Min(4,$count+1)): " + @('Проверка и история CEF','Патч runhooks и инструменты','Размещение CEF в Chromium','Патчи CEF и генерация GN')[[math]::Min(3,$count)]}
            }elseif($isFetch){
                if($phase -eq 'Completed'){'Исходники и зависимости получены (3/3)'}
                else {"Готово $count/3. Этап $([math]::Min(3,$count+1)): " + @('CEF','Chromium и зависимости','Проверка версий')[[math]::Min(2,$count)]}
            }else{"$count из 8 задач ($([math]::Round($count*100/8))%)"}
            $overallBar.Visible=$isBuild; $overallLabel.Visible=$isBuild
            if($isBuild){
                # Existing operation bar duplicated the attempt bar; keep exactly two bars in compilation.
                $operationBar.Visible=$false
                if($snap.History){$script:historyKey=[string]$s.log;$script:historyBaseline=$snap.History.Baseline;$script:historySeconds=$snap.History.Seconds;$script:historyCount=$snap.History.Count}
                else{$script:historyKey='';$script:historyBaseline=0;$script:historySeconds=0.0;$script:historyCount=0}
                $estimate=$null
                if($phase -eq 'Completed'){$estimate=Get-CompilationEstimate 0 0 0 $true}
                elseif($script:historyKey -eq [string]$s.log -and $script:compileTotal -gt 0){
                    # No trustworthy historical baseline: only current attempt estimate if there were no prior logs.
                    if($script:historyBaseline -gt 0 -or $script:historyCount -eq 0){
                        $estimate=Get-CompilationEstimate $script:historyBaseline $script:compileDone $script:compileTotal $false
                    }
                }
                if($estimate){
                    Set-StaticProgress $overallBar ([int][math]::Floor($estimate.Percent*10)) 1000
                    $overallLabel.Text=if($phase -eq 'Completed'){'Общий прогресс: 100% — сборка завершена'}else{if($snap.History.Partial){'Прогресс (неполная история): {0:N1}% | осталось {1:N0} задач' -f $estimate.Percent,$estimate.Remaining}else{'Общий прогресс (оценка): {0:N1}% | осталось {1:N0} задач' -f $estimate.Percent,$estimate.Remaining}}
                }else{
                    Set-StaticProgress $overallBar 0 1
                    $overallLabel.Text='Общий прогресс: ожидаем данные журнала'
                }
                if($s.build_profile -eq 'media' -and $phase -ne 'Completed' -and $script:mediaPhase -in @('CHECK','APPLY','GN','SEAL','SEALED')){
                    Set-StaticProgress $overallBar 0 1
                    $overallLabel.Text='Этап операции: '+$progressLabel.Text
                    if($script:mediaPhase -notin @('SEAL','SEALED')){Set-StaticProgress $progress 0 1}
                }
                if($null -ne $attemptSeconds -and $script:historyKey -eq [string]$s.log){
                    $combined=[timespan]::FromSeconds($script:historySeconds+$attemptSeconds)
                    $totalLabel=if($snap.History.Partial){'учтено ≈'}else{'всего'}
                    $elapsedLabel.Text+=(' | {0} {1:00}:{2:00}:{3:00}' -f $totalLabel,[math]::Floor($combined.TotalHours),$combined.Minutes,$combined.Seconds)
                }
            }
            $requested=$snap.Policy
            $actual='—'; $used='—'
            if ($locked -and $s -and $s.cpu_cap_applied) {
                $actual="$($s.cpu_cap_percent)% / $(@{Idle='низкий';BelowNormal='ниже обычного';Normal='обычный'}[[string]$s.process_priority])"
                if ($null -ne $s.cpu_percent) { $used="$($s.cpu_percent)%" }
            }
            $jobText=if($locked -and $s -and $s.parallel_jobs){[string]$s.parallel_jobs}else{[string]$requested.parallel_jobs}
            if($locked -and $s -and $s.parallel_jobs -and [int]$s.parallel_jobs -ne [int]$requested.parallel_jobs){$jobText+=' → '+$requested.parallel_jobs}
            $cpuLabel.Text="ЦП: $used | лимит / приоритет: $actual | задач: $jobText"
            $busy=($null -ne $script:uiCommand)
            $start.Text=if($isBuild -or $isPrep){'Компилировать'}elseif( ($isFetch -and $phase -eq 'Completed')){'Подготовить'}else{'Загрузить'}
            $start.Enabled=(-not $locked -and -not $busy -and -not $isBuild -and ((($isPrep -or $isFetch) -and $phase -eq 'Completed') -or (-not $isPrep -and -not $isFetch) -or $phase -eq 'None'))
            if($snap.HasNinja -and ($phase -in @('Completed','None'))){
                $start.Text='Компилировать';$start.Enabled=(-not $locked -and -not $busy)
            }
            $pause.Enabled=($locked -and $phase -in @('Starting','Running') -and -not $busy)
            $resume.Enabled=(-not $locked -and $phase -in @('Paused','Interrupted','Failed') -and -not $busy)
            $logButton.Enabled=([bool]$script:uiLastLog -and $snap.LogExists)
            $staleState=($locked -and $s -and $s.updated_utc -and (([datetime]::UtcNow - ([datetime]$s.updated_utc).ToUniversalTime()).TotalSeconds -gt 15))
            $note.Text=if ($staleState) { 'Состояние давно не обновлялось. Worker активен; см. журнал сборки и журнал controller-*.monitor.log.' } elseif ($script:uiMessage) { $script:uiMessage } elseif ($phase -eq 'Pausing') { 'Останавливаем задачи. Продолжение станет доступно после паузы.' } elseif ($phase -eq 'Failed' -and $s.reason) { [string]$s.reason } elseif ($phase -eq 'Paused' -and $s.reason -like 'Resource reserve*') { 'Пауза: недостаточно свободных ресурсов. Освободите память или диск.' } elseif ($isBuild -and $phase -eq 'Completed') { 'Сборка завершена. Отдельные версии и проверка SHA-256 — в каталоге дистрибутивов.' } elseif ($isBuild -and $phase -eq 'Running') { 'Общий процент приблизительный: граф задач меняется. Время — по сессии сборки. Закрытие окна не останавливает сборку.' } elseif ($isPrep -and $phase -eq 'Completed') { 'GN готов. Нажмите «Компилировать».' } elseif ($isPrep -and $phase -eq 'Running') { 'Подготовка выполняется. Процент текущего этапа может быть неизвестен.' } elseif ($isFetch -and $phase -eq 'Completed') { 'Загрузка завершена. Нажмите «Подготовить».' } elseif ($isFetch -and $phase -eq 'Running') { 'Общий процент загрузки неизвестен. Полоса операции — по журналу Git/gclient.' } else { 'Закрытие окна не останавливает сборку. Параллельных задач: '+$requested.parallel_jobs }
            if($snap.ArgsChanged){$note.Text='Настройки GN изменены. Предыдущая сборка сохранена; перед новой упаковкой нажмите «Компилировать».'}
        } catch {
            # Keep last rendered progress; do not allow commands based on stale state.
            $start.Enabled=$false;$pause.Enabled=$false;$resume.Enabled=$false
            $note.Text='Состояние временно недоступно; повторяем чтение.'
        }
    }
    $start.Add_Click({try{
        if(-not (Test-FreshSnapshot)){return}
        $current=$script:uiSnapshot.State
        if($script:uiSnapshot.HasNinja){
            if([Windows.Forms.MessageBox]::Show($form,'Компилировать текущие исходники и args.gn? Сохранённые дистрибутивы не изменяются.','CEF',[Windows.Forms.MessageBoxButtons]::YesNo) -eq 'Yes'){Invoke-UICommand 'Compile'}
        }elseif($current -and $current.stage -eq 'SourceDownload' -and $current.status -eq 'Completed'){Invoke-UICommand 'Prepare'}else{Invoke-UICommand 'Fetch'}
    }catch{$note.Text=$_.Exception.Message}})
    $pause.Add_Click({ Invoke-UICommand 'Pause' })
    $resume.Add_Click({ Invoke-UICommand 'Resume' })
    $apply.Add_Click({ Apply-UISettings })
    $quiet.Add_Click({ $limit.Value=25; $jobsBox.Value=[decimal][math]::Max(1,[math]::Floor($logicalCpu*0.25)); $priorityBox.SelectedIndex=0; Apply-UISettings })
    $balanced.Add_Click({ $limit.Value=50; $jobsBox.Value=[decimal][math]::Max(1,[math]::Floor($logicalCpu*0.50)); $priorityBox.SelectedIndex=1; Apply-UISettings })
    $fast.Add_Click({ $limit.Value=100; $jobsBox.Value=[decimal]$logicalCpu; $priorityBox.SelectedIndex=2; Apply-UISettings })
    $logButton.Add_Click({ try { if ($script:uiLastLog) { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"'+$script:uiLastLog+'"') } } catch { $note.Text=$_.Exception.Message } })
    # Keep the application message loop alive while the main form is hidden.
    $life=@{Exit=$false;RequestingExit=$false;Notice='';ReleaseNotice='';NextNotice=[datetime]::MinValue}
    $tray=New-Object Windows.Forms.NotifyIcon
    $tray.Icon=$builderIcon
    $tray.Text=Get-BuilderTitle
    $menu=New-Object Windows.Forms.ContextMenuStrip
    $trayOpen=$menu.Items.Add('Открыть Builder')
    $trayHide=$menu.Items.Add('Свернуть в трей')
    $trayTest=$menu.Items.Add('Проверить уведомление')
    $trayExit=$menu.Items.Add('Выход из Builder')
    $tray.ContextMenuStrip=$menu
    function Show-BuilderWindow {
        if(-not $form.Visible){$form.Show()}
        if($form.WindowState -eq 'Minimized'){$form.WindowState='Normal'}
        $child=@([Windows.Forms.Application]::OpenForms | Where-Object {$_ -ne $form -and $_.Visible})|Select-Object -Last 1
        if($child){$child.Activate();[void]$child.Focus()}else{$form.Activate();[void]$form.Focus()}
    }
    function Update-ReleaseCompletion {
        $op=$script:releaseOperation
        if($op -and $null -eq $op.ExitCode -and $op.Process -and $op.Process.HasExited){
            $op.ExitCode=$op.Process.ExitCode;$op.Finished=[datetime]::Now;$op.Process.Dispose();$op.Process=$null
        }
    }
    function Update-BuilderTray {
        Update-ReleaseCompletion
        $op=$script:releaseOperation
        $snap=$script:uiSnapshot
        if($op -and $null -ne $op.ExitCode -and $life.ReleaseNotice -ne $op.Id -and (Test-FreshSnapshot) -and $snap.Release -and $snap.Release.Id -eq $op.Id -and $snap.Started -ge $op.Finished.ToUniversalTime()){
            $life.ReleaseNotice=$op.Id
            $success=($op.ExitCode -eq 0 -and ($op.Kind -in @('verify','package','zip') -or $snap.Release.ManifestExists))
            $label=if($op.Kind -eq 'verify'){'SHA-256'}else{'Упаковка'}
            $tray.ShowBalloonTip(8000,'TOMNY CEF Builder',("$label — $($op.Name): "+$(if($success){'PASS'}else{'FAIL, код '+$op.ExitCode})), $(if($success){[Windows.Forms.ToolTipIcon]::Info}else{[Windows.Forms.ToolTipIcon]::Error}))
        }
        if([datetime]::UtcNow -lt $life.NextNotice){return}
        $life.NextNotice=[datetime]::UtcNow.AddSeconds(5)
        if(-not (Test-FreshSnapshot)){$tray.Text='TOMNY CEF — данные устарели';return}
        $st=$snap.State
        if(-not $st){$tray.Text='TOMNY CEF — нет состояния';return}
        $phase=$snap.Phase
        $stage=switch([string]$st.stage){'SourceDownload'{'Загрузка'} 'BuildPreparation'{'Подготовка GN'} 'Compilation'{'Компиляция'} default{'Сборка'}}
        $description=switch($phase){'Failed'{'Ошибка'} 'Completed'{'Завершено'} 'Paused'{'Пауза'} 'Pausing'{'Остановка'} 'Running'{'Выполняется'} 'Interrupted'{'Прервана'} default{'Ожидание'}}
        $tray.Text="TOMNY CEF — $description"
        $keyNotice="$($st.run_id):$phase"
        if($keyNotice -eq $life.Notice){return}
        $previous=$life.Notice;$life.Notice=$keyNotice
        # Do not replay old success notifications just because the UI was reopened.
        if(-not $previous){return}
        if($phase -eq 'Completed'){$tray.ShowBalloonTip(8000,'TOMNY CEF — завершено',"${stage}: успешно завершено.",[Windows.Forms.ToolTipIcon]::Info)}
        elseif($phase -eq 'Failed'){$tray.ShowBalloonTip(10000,'TOMNY CEF — ошибка',"${stage}: код $($st.exit_code). Откройте журнал.",[Windows.Forms.ToolTipIcon]::Error)}
        elseif($phase -eq 'Paused' -and [string]$st.reason -like 'Resource reserve:*'){$tray.ShowBalloonTip(10000,'TOMNY CEF — автоматическая пауза','Сработал резерв памяти или диска.',[Windows.Forms.ToolTipIcon]::Warning)}
    }
    function Request-BuilderExit {
        if($life.RequestingExit){return};$life.RequestingExit=$true
        try{
            Show-BuilderWindow
            if(@([Windows.Forms.Application]::OpenForms | Where-Object {$_ -ne $form -and $_.Visible}).Count){[void][Windows.Forms.MessageBox]::Show('Закройте открытое окно настроек или дистрибутивов, затем повторите выход.','TOMNY CEF Builder');return}
            if($script:managementProcess -and -not $script:managementProcess.HasExited){[void][Windows.Forms.MessageBox]::Show($form,'Закройте окно конфигураций и диагностики, затем повторите выход.','TOMNY CEF Builder');return}
            Update-ReleaseCompletion
            if($script:releaseOperation -and $null -eq $script:releaseOperation.ExitCode){[void][Windows.Forms.MessageBox]::Show($form,'Операция с дистрибутивом ещё выполняется. Можно свернуть Builder в трей, но для полного выхода дождитесь завершения операции.','TOMNY CEF Builder');return}
            if($script:uiCommand -and -not $script:uiCommand.HasExited){[void][Windows.Forms.MessageBox]::Show($form,'Команда контроллера ещё выполняется. Повторите выход после её завершения.','TOMNY CEF Builder');return}
            if(-not (Test-FreshSnapshot) -or $script:uiSnapshot.Locked){
                $answer=[Windows.Forms.MessageBox]::Show($form,'Фоновая задача может продолжаться без интерфейса и уведомлений. Выйти? Для паузы нажмите «Нет», затем «Пауза».','TOMNY CEF Builder',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
                if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
            }
            $life.Exit=$true;$form.Close()
        }catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'TOMNY CEF Builder')}finally{$life.RequestingExit=$false}
    }
    $trayOpen.Add_Click({Show-BuilderWindow})
    $tray.Add_DoubleClick({Show-BuilderWindow})
    $trayHide.Add_Click({if(@([Windows.Forms.Application]::OpenForms | Where-Object {$_ -ne $form -and $_.Visible}).Count -eq 0){$form.Hide()}})
    $trayTest.Add_Click({$tray.ShowBalloonTip(8000,'TOMNY CEF Builder','Проверка уведомлений.',[Windows.Forms.ToolTipIcon]::Info)})
    $trayExit.Add_Click({Request-BuilderExit})
    $exitButton.Add_Click({Request-BuilderExit})
    $form.Add_FormClosing({param($sender,$eventArgs)
        if(-not $life.Exit -and $eventArgs.CloseReason -eq [Windows.Forms.CloseReason]::UserClosing){$eventArgs.Cancel=$true;$form.Hide()}
    })
    . (Join-Path $PSScriptRoot 'TOMNY-CEF-UpdateCheck.ps1')
    $autoUpdateSlot=New-Object TomnyUiPoll
    if(Get-BuilderAutoCheck (Split-Path -Parent $PSScriptRoot)){
        $autoUpdateCode='param($version)'+[Environment]::NewLine+[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'TOMNY-CEF-UpdateCheck.ps1'))+[Environment]::NewLine+'Invoke-BuilderUpdateCheck $version'
        [void]$autoUpdateSlot.Start($autoUpdateCode,@((Get-BuilderVersion)))
    }
    $timer=New-Object Windows.Forms.Timer; $timer.Interval=1000
    $timer.Add_Tick({
        try {
            if($autoUpdateSlot.Ready){$update=$autoUpdateSlot.Take();if($update -and $update.Newer){$tray.ShowBalloonTip(8000,'TOMNY CEF Builder',('Доступна версия '+$update.Available+'. Откройте «О программе».'),[Windows.Forms.ToolTipIcon]::Info)}}
            if($ActivationEvent.WaitOne(0)){Show-BuilderWindow};Update-UiSnapshot;Update-Panel;Update-Monitor;Update-BuilderTray
        }
        catch { $note.Text='Монитор временно недоступен; повторяем опрос.' }
    })
    try { $tray.Visible=$true;Update-UiSnapshot;Update-Panel;Update-Monitor;Update-BuilderTray;$timer.Start();[Windows.Forms.Application]::Run($form) } catch [System.Management.Automation.PipelineStoppedException] { }
    finally {
        $timer.Stop(); $timer.Dispose();$autoUpdateSlot.Close()
        $tray.Visible=$false;$tray.Dispose();$menu.Dispose()
        if($script:sizeScan){$script:sizeScan.Cancel()}
        foreach($slot in @($script:snapshotSlot,$script:monitorSlot,$script:sizeSaveSlot)){$slot.Close()}
        $resourceTips.Dispose();$form.Dispose();$builderIcon.Dispose(); if ($script:uiCommand) { $script:uiCommand.Dispose() }
        if($script:managementProcess){$script:managementProcess.Dispose()}
        if($script:releaseOperation -and $script:releaseOperation.Process){$script:releaseOperation.Process.Dispose()}
    }
}

switch ($Action) {
    'UI' { try{Invoke-BuilderUI}catch{Add-Type -AssemblyName System.Windows.Forms;[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'TOMNY CEF Builder');throw}; return }
    'Configure' { Set-Policy $CpuLimit $Priority $ParallelJobs; Read-Policy; return }
    'Status' { Show-Status; return }
    'Test' {
        $s=Read-State
        if($s -and $s.stage -in @('SourceDownload','BuildPreparation','Compilation')){ throw 'A real build session exists; refusing to overwrite its state.' }
        Start-Worker ([guid]::NewGuid().ToString('N')) 0; return
    }
    'Fetch' {
        $s=Read-State
        if($s -and $s.stage -in @('SourceDownload','BuildPreparation','Compilation')){ throw 'Real build session already started; use Resume for interrupted work.' }
        Start-Worker ([guid]::NewGuid().ToString('N')) 0 'SourceDownload'; return
    }
    'Prepare' {
        if($cfg.cef_commit -ne '89004482e7003e635a6178275ac8c294c1512103' -or $cfg.chromium_checkout -ne 'refs/tags/158.0.8127.108' -or $cfg.depot_tools_commit -ne '132599ebbd8d22d1b1bd5ea703a6d3bc493edd71'){throw 'Source downloaded, but automatic GN preparation for this revision is not yet supported.'}
        if(Test-Locked){throw 'Worker is active'}
        $s=Read-State
        if(-not $s -or $s.stage -ne 'SourceDownload' -or $s.status -ne 'Completed' -or $s.completed_tasks -ne 3 -or $s.exit_code -ne 0){throw 'Source download must be completed before preparation'}
        Assert-Id $s.session_id
        if((Get-Count $s.session_id) -ne 3){throw 'Source download checkpoints missing'}
        if([IO.File]::Exists((Join-Path $StateDir 'source-bootstrap.json'))){
            $tools=Get-BuilderPrerequisites $Root $PSScriptRoot
            if(-not $tools.VS -or -not $tools.SDK){throw 'Для подготовки сборки установите Visual Studio 2026: компоненты C++ x64/x86 и Windows SDK. Затем снова нажмите «Подготовить».'}
        }
        $saved=Join-Path $StateDir ('source-download-'+$s.session_id+'.json')
        if(-not (Test-Path -LiteralPath $saved)){[IO.File]::Copy($StateFile,$saved)}
        Start-Worker ([guid]::NewGuid().ToString('N')) 0 'BuildPreparation'; return
    }
    'Compile' {
        if(Test-Locked){throw 'Worker is active'}
        $s=Read-State
        if($s -and $s.status -in @('Starting','Running','Pausing','Paused','Interrupted','Failed')){throw 'Use Resume for interrupted work, or finish the previous operation.'}
        Assert-CompileTree
        Start-Worker ([guid]::NewGuid().ToString('N')) 0 'Compilation'; return
    }
    'RebuildSdk' {
        $sid=New-SdkIntent
        Start-Worker $sid 0 'Compilation'; return
    }
    'RebuildMedia' {
        $sid=New-MediaIntent
        Start-Worker $sid 0 'Compilation'; return
    }
    'Resume' {
        if (Test-Locked) { throw 'Worker is still active; run Status' }
        $s = Read-State
        if (-not $s -or $s.status -eq 'Completed') { throw 'No interrupted test to resume; use Test for a new run' }
        Assert-Id $s.session_id
        $stage=[string]$s.stage
        if($stage -notin @('SourceDownload','SyntheticTest','BuildPreparation','Compilation')){throw 'Unknown stage'}
        Start-Worker $s.session_id ([int]$s.pause_count) $stage
        return
    }
    'Pause' {
        $s = Read-State
        if ($s -and $s.status -eq 'Paused' -and -not (Test-Locked)) { Write-Host 'Already paused.'; return }
        if ($s -and $s.status -eq 'Pausing') { Write-Host 'Pause already requested.'; return }
        if (-not $s -or -not (Test-Locked) -or $s.status -notin @('Starting','Running','Pausing')) { throw 'No running test to pause' }
        Assert-Id $s.run_id
        [IO.File]::WriteAllText((Join-Path $StateDir "$($s.run_id).pause"),'manual')
        Write-Host 'Pause requested. Use Status until Paused; do not resume while the worker is active.'
        return
    }
}
Assert-Id $RunId
Assert-Id $SessionId
$TestDir = Get-TestDir $SessionId
$testPauseFile = Join-Path $StateDir "$RunId.pause"
if ($Action -eq 'FetchPayload') {
    $depot=Join-Path $Root 'depot_tools'
    $download=Join-Path $Root 'chromium_git'
    $cef=Join-Path $download 'cef'
    $chromium=Join-Path $download 'chromium'
    $src=Join-Path $chromium 'src'
    $git=(Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $gclient=Join-Path $depot 'gclient.bat'
    if($Root -match '\s'){throw 'CEF source root must not contain spaces'}
    if($cfg.cef_commit -notmatch '^[a-f0-9]{40}$' -or $cfg.depot_tools_commit -notmatch '^[a-f0-9]{40}$' -or $cfg.chromium_checkout -notmatch '^refs/tags/(\d+\.\d+\.\d+\.\d+)$'){throw 'Invalid pinned versions'}
    $version=([regex]::Match([string]$cfg.chromium_checkout,'^refs/tags/(\d+\.\d+\.\d+\.\d+)$')).Groups[1].Value
    if(-not(Test-Path -LiteralPath $gclient -PathType Leaf)){throw 'Missing depot_tools gclient'}
    $actual=( & $git -C $depot rev-parse HEAD )
    if($LASTEXITCODE -ne 0 -or $actual -ne $cfg.depot_tools_commit){throw 'depot_tools revision mismatch'}
    # The upstream automation script is preserved, not executed at this stage.
    if((Get-FileHash -LiteralPath (Join-Path $Root 'automate\automate-git.py') -Algorithm SHA256).Hash -ne $cfg.automate_sha256){throw 'CEF automation SHA256 mismatch'}
    if((Test-Path -LiteralPath (Join-Path $src 'out')) -or (Test-Path -LiteralPath (Join-Path $download ('out_'+$cfg.cef_branch)))){throw 'Build output exists. Source downloader refuses to modify an existing build tree.'}
    $env:PATH="$depot;$env:PATH"; $env:DEPOT_TOOLS_UPDATE='0'; $env:DEPOT_TOOLS_WIN_TOOLCHAIN='0'
    $env:GCLIENT_JOBS=[string]$jobs; $env:GIT_TERMINAL_PROMPT='0'; $env:PYTHONUNBUFFERED='1'
    # Scope Chromium's Git defaults to this process tree only.
    $env:GIT_CONFIG_COUNT='4'
    $env:GIT_CONFIG_KEY_0='core.autocrlf'; $env:GIT_CONFIG_VALUE_0='false'
    $env:GIT_CONFIG_KEY_1='core.filemode'; $env:GIT_CONFIG_VALUE_1='false'
    $env:GIT_CONFIG_KEY_2='core.fscache'; $env:GIT_CONFIG_VALUE_2='true'
    $env:GIT_CONFIG_KEY_3='core.preloadindex'; $env:GIT_CONFIG_VALUE_3='true'
    function Invoke-Native([string]$exe,[string[]]$arguments) {
        # Git/gclient use stderr for progress. A nonzero native exit is still fatal.
        $ErrorActionPreference='Continue'
        & $exe @arguments
        $code=$LASTEXITCODE
        if($code -ne 0){throw "Native command failed ($code): $exe $($arguments -join ' ')"}
    }
    function Save-Checkpoint([int]$n){
        $path=Join-Path $TestDir ('{0:D2}.done' -f $n)
        if(-not [IO.File]::Exists($path)){
            $tmp="$path.$RunId.tmp"; [IO.File]::WriteAllText($tmp,[datetime]::UtcNow.ToString('o')); [IO.File]::Move($tmp,$path)
        }
    }
    function Test-Checkpoint([int]$n){Test-Path -LiteralPath (Join-Path $TestDir ('{0:D2}.done' -f $n)) -PathType Leaf}
    $url='https://github.com/chromiumembedded/cef.git'
    Write-Output 'TOMNY: CEF source repository'
    if(-not(Test-Checkpoint 1)){
        New-Item -ItemType Directory -Path $cef -Force | Out-Null
        if(-not(Test-Path -LiteralPath (Join-Path $cef '.git'))){
            if(@(Get-ChildItem -LiteralPath $cef -Force).Count -ne 0){throw 'CEF directory is not an empty Git repository'}
            Invoke-Native $git @('-C',$cef,'init')
        }
        $origin=& $git -C $cef remote
        if($LASTEXITCODE -ne 0){throw 'Cannot read CEF remotes'}
        if('origin' -notin @($origin)){Invoke-Native $git @('-C',$cef,'remote','add','origin',$url)}
        $remote=& $git -C $cef remote get-url origin
        if($LASTEXITCODE -ne 0 -or $remote -ne $url){throw 'CEF origin mismatch'}
        Invoke-Native $git @('-C',$cef,'fetch','--progress','--depth=1','origin',[string]$cfg.cef_commit)
        Invoke-Native $git @('-C',$cef,'checkout','--detach',[string]$cfg.cef_commit)
        Save-Checkpoint 1
    }
    $actual=& $git -C $cef rev-parse HEAD
    if($LASTEXITCODE -ne 0 -or $actual -ne $cfg.cef_commit){throw 'CEF revision mismatch'}
    $compatPath=Join-Path $cef 'CHROMIUM_BUILD_COMPATIBILITY.txt'
    if($cfg.compatibility_sha256 -and (Get-FileHash -LiteralPath $compatPath -Algorithm SHA256).Hash -ne [string]$cfg.compatibility_sha256){throw 'CEF compatibility file changed since source selection'}
    $compat=Get-Content -LiteralPath $compatPath -Raw
    if($compat -notmatch [regex]::Escape([string]$cfg.chromium_checkout) -or $compat -notmatch [regex]::Escape([string]$cfg.depot_tools_commit)){throw 'CEF compatibility mismatch'}
    if($cfg.chromium_commit){
        $pinRef=[string]$cfg.chromium_checkout
        $pinLines=@(& $git ls-remote --exit-code 'https://chromium.googlesource.com/chromium/src.git' $pinRef "$pinRef^{}")
        if($LASTEXITCODE -ne 0){throw 'Cannot resolve pinned Chromium tag'}
        $pinTag=$null;$pinPeeled=$null
        foreach($line in $pinLines){$parts=$line -split "`t",2;if($parts.Count -eq 2){if($parts[1] -ceq $pinRef){$pinTag=$parts[0]}elseif($parts[1] -ceq "$pinRef^{}"){$pinPeeled=$parts[0]}}}
        if($pinPeeled){$pinTag=$pinPeeled}
        if($pinTag -ne [string]$cfg.chromium_commit){throw 'Chromium tag changed; no sync performed'}
    }
    Write-Output 'TOMNY: Chromium and dependencies (no hooks)'
    if(-not(Test-Checkpoint 2)){
        New-Item -ItemType Directory -Path $chromium -Force | Out-Null
        $gfile=Join-Path $chromium '.gclient'
        $checkoutRevision=if($cfg.chromium_commit){[string]$cfg.chromium_commit}else{$version}
        if($checkoutRevision -notmatch '^(?:[a-f0-9]{40}|\d+\.\d+\.\d+\.\d+)$'){throw 'Invalid Chromium checkout revision'}
        $spec="solutions = [{'managed': False, 'name': 'src', 'url': 'https://chromium.googlesource.com/chromium/src.git@$checkoutRevision', 'custom_vars': {'checkout_pgo_profiles': False, 'source_tarball': False, 'siso_version': 'latest'}, 'custom_deps': {}, 'deps_file': 'DEPS', 'safesync_url': ''}]"
        if([IO.File]::Exists($gfile)){
            if([IO.File]::ReadAllText($gfile).Trim() -ne $spec){throw 'Existing .gclient differs; refusing overwrite'}
        }else{
            if(Test-Path -LiteralPath $src){throw 'Existing src without expected .gclient; inspect first'}
            $tmp="$gfile.$RunId.tmp"; [IO.File]::WriteAllText($tmp,$spec,([Text.UTF8Encoding]::new($false))); [IO.File]::Move($tmp,$gfile)
        }
        Push-Location $chromium
        try{Invoke-Native $gclient @('sync','--nohooks','--no-history',"--jobs=$jobs")}finally{Pop-Location}
        Save-Checkpoint 2
    }
    Write-Output 'TOMNY: verify pinned Chromium version'
    $actual=& $git -C $src rev-parse HEAD
    if($LASTEXITCODE -ne 0 -or $actual -notmatch '^[a-f0-9]{40}$'){throw 'Chromium Git checkout not valid'}
    # A shallow checkout need not have a local tag. Resolve the remote tag,
    # including the peeled commit for an annotated tag, without changing src.
    $ref=[string]$cfg.chromium_checkout
    $refs=@(& $git ls-remote --exit-code 'https://chromium.googlesource.com/chromium/src.git' $ref "$ref^{}")
    if($LASTEXITCODE -ne 0){throw 'Cannot verify remote Chromium tag'}
    $tag=$null; $peeled=$null
    foreach($line in $refs){
        $parts=$line -split "`t",2
        if($parts.Count -eq 2 -and $parts[0] -match '^[a-f0-9]{40}$'){
            if($parts[1] -ceq $ref){$tag=$parts[0]}
            elseif($parts[1] -ceq "$ref^{}"){$peeled=$parts[0]}
        }
    }
    if($peeled){$tag=$peeled}
    if(-not $tag -or $tag -ne $actual){throw 'Chromium tag/HEAD mismatch; inspect before build'}
    if($cfg.chromium_commit -and $tag -ne [string]$cfg.chromium_commit){throw 'Chromium tag changed since source selection'}
    $v=Get-Content -LiteralPath (Join-Path $src 'chrome\VERSION') -Raw | ConvertFrom-StringData
    if("$($v.MAJOR).$($v.MINOR).$($v.BUILD).$($v.PATCH)" -ne $version){throw 'Chromium version mismatch'}
    if(-not(Test-Path -LiteralPath (Join-Path $src 'DEPS') -PathType Leaf)){throw 'Chromium DEPS missing'}
    Save-Checkpoint 3
    Write-Output 'TOMNY: source download complete; CEF patches, hooks, GN and build are not run'
    exit 0
}
if ($Action -eq 'PreparePayload') {
    $depot=Join-Path $Root 'depot_tools'
    $download=Join-Path $Root 'chromium_git'
    $cef=Join-Path $download 'cef'
    $chromium=Join-Path $download 'chromium'
    $src=Join-Path $chromium 'src'
    $cefInSrc=Join-Path $src 'cef'
    $staging=Join-Path $download "cef-prep-$SessionId"
    $out=Join-Path $src 'out\Release_GN_x64'
    $git=(Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $python=Join-Path $depot 'python3.bat'
    $gclient=Join-Path $depot 'gclient.bat'
    if($Root -match '\s'){throw 'CEF source root must not contain spaces'}
    if($cfg.cef_commit -ne '89004482e7003e635a6178275ac8c294c1512103' -or $cfg.chromium_checkout -ne 'refs/tags/158.0.8127.108' -or $cfg.depot_tools_commit -ne '132599ebbd8d22d1b1bd5ea703a6d3bc493edd71'){throw 'Build Foundation requires the pinned CEF/Chromium/depot_tools revisions'}
    $env:PATH="$depot;$env:PATH"; $env:DEPOT_TOOLS_UPDATE='0'; $env:DEPOT_TOOLS_WIN_TOOLCHAIN='0'
    $env:GCLIENT_JOBS=[string]$jobs; $env:GIT_TERMINAL_PROMPT='0'; $env:PYTHONUNBUFFERED='1'
    $env:GIT_CONFIG_COUNT='4'
    $env:GIT_CONFIG_KEY_0='core.autocrlf'; $env:GIT_CONFIG_VALUE_0='false'
    $env:GIT_CONFIG_KEY_1='core.filemode'; $env:GIT_CONFIG_VALUE_1='false'
    $env:GIT_CONFIG_KEY_2='core.fscache'; $env:GIT_CONFIG_VALUE_2='true'
    $env:GIT_CONFIG_KEY_3='core.preloadindex'; $env:GIT_CONFIG_VALUE_3='true'
    # Local toolchain, no inherited custom GN/GYP override from Qt builds.
    foreach($name in @('GN_ARGUMENTS','GN_DEFINES','GN_OUT_CONFIGS','GYP_DEFINES','GYP_MSVS_OVERRIDE_PATH','GYP_MSVS_VERSION','WIN_CUSTOM_TOOLCHAIN','CEF_VCVARS','CEF_INSTALL_SYSROOT','CEF_USE_GN','SDK_ROOT','SDK_VERSION','VS_CRT_ROOT')){Remove-Item "Env:$name" -ErrorAction SilentlyContinue}
    $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if(-not(Test-Path -LiteralPath $vswhere)){throw 'vswhere not found'}
    $vs=@(& $vswhere -latest -products '*' -version '[18.0,19.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath)
    if($LASTEXITCODE -ne 0 -or $vs.Count -ne 1 -or -not(Test-Path -LiteralPath (Join-Path $vs[0] 'VC\Auxiliary\Build\vcvarsall.bat'))){throw 'VS 2026 C++ toolchain not found'}
    $env:vs2026_install=[string]$vs[0]
    $env:GN_DEFINES='is_official_build=false chrome_pgo_phase=0'
    $env:GN_OUT_CONFIGS='Release_GN_x64'
    function Invoke-PrepNative([string]$exe,[string[]]$arguments){
        $ErrorActionPreference='Continue'; & $exe @arguments; $code=$LASTEXITCODE
        if($code -ne 0){throw "Native command failed ($code): $exe $($arguments -join ' ')"}
    }
    function Assert-Revision([string]$path,[string]$expected){
        $actual=& $git -C $path rev-parse HEAD
        if($LASTEXITCODE -ne 0 -or $actual -ne $expected){throw "Git revision mismatch: $path"}
    }
    function Save-Prep([int]$n){
        $path=Join-Path $TestDir ('{0:D2}.done' -f $n)
        if(-not [IO.File]::Exists($path)){$tmp="$path.$RunId.tmp"; [IO.File]::WriteAllText($tmp,[datetime]::UtcNow.ToString('o')); [IO.File]::Move($tmp,$path)}
    }
    function Test-Prep([int]$n){Test-Path -LiteralPath (Join-Path $TestDir ('{0:D2}.done' -f $n)) -PathType Leaf}
    function Check-Pause {if(Test-Path -LiteralPath $testPauseFile){exit 125}}
    Assert-Revision $depot $cfg.depot_tools_commit
    Assert-Revision $cef $cfg.cef_commit
    Assert-Revision $src '5ff9b21a37fbc784561076fb23670ae4694bb605'
    if((Get-FileHash -LiteralPath (Join-Path $Root 'automate\automate-git.py') -Algorithm SHA256).Hash -ne $cfg.automate_sha256){throw 'CEF automation SHA256 mismatch'}
    foreach($path in @($python,$gclient,(Join-Path $cef 'tools\patcher.py'),(Join-Path $cef 'tools\gclient_hook.py'),(Join-Path $cef 'patch\patches\runhooks.patch'),(Join-Path $chromium '.gclient'))){if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Required file missing: $path"}}
    if(Test-Path -LiteralPath (Join-Path $cef 'patch\patches\DEPS.patch')){throw 'Unexpected DEPS.patch; review dependency sync before proceeding'}
    if(-not(Test-Prep 1)){
        Write-Output 'TOMNY: 1/4 verify toolchain and CEF Git history'
        if(Test-Path -LiteralPath $cefInSrc){throw 'Unexpected src/cef before preparation'}
        $shallow=& $git -C $cef rev-parse --is-shallow-repository
        if($LASTEXITCODE -ne 0){throw 'Cannot inspect CEF repository history'}
        # CEF version tools may require commit history. Never unshallow Chromium.
        if($shallow -eq 'true'){Invoke-PrepNative $git @('-C',$cef,'fetch','--unshallow','--progress','origin',[string]$cfg.cef_commit)}
        $shallow=& $git -C $cef rev-parse --is-shallow-repository
        if($LASTEXITCODE -ne 0 -or $shallow -ne 'false'){throw 'CEF history remains shallow'}
        Assert-Revision $cef $cfg.cef_commit
        Save-Prep 1
    }
    Check-Pause
    if(-not(Test-Prep 2)){
        Write-Output 'TOMNY: 2/4 apply runhooks patch and download remaining tools'
        Push-Location $src
        try {Invoke-PrepNative $python @((Join-Path $cef 'tools\patcher.py'),'--patch-file',(Join-Path $cef 'patch\patches\runhooks'),'--patch-dir',$src)}finally{Pop-Location}
        Check-Pause
        Push-Location $chromium
        try {Invoke-PrepNative $gclient @('runhooks')}finally{Pop-Location}
        Save-Prep 2
    }
    Check-Pause
    if(-not(Test-Prep 3)){
        Write-Output 'TOMNY: 3/4 copy CEF into Chromium'
        $owner=Join-Path $TestDir 'cef-copy-owned.txt'
        if(Test-Path -LiteralPath $cefInSrc){
            if(-not(Test-Path -LiteralPath $owner -PathType Leaf) -or (Test-Path -LiteralPath $staging)){throw 'Unexpected existing src/cef; refusing overwrite'}
        }else{
            if(-not(Test-Path -LiteralPath $owner)){[IO.File]::WriteAllText($owner,$SessionId)}
            New-Item -ItemType Directory -Path $staging -Force | Out-Null
            $ErrorActionPreference='Continue'
            try{& robocopy.exe $cef $staging /E /XJ /R:1 /W:1 /NP /NFL /NDL; $rc=$LASTEXITCODE}finally{$ErrorActionPreference='Stop'}
            if($rc -ge 8){throw "CEF copy failed: robocopy $rc"}
            Assert-Revision $staging $cfg.cef_commit
            Check-Pause
            [IO.Directory]::Move($staging,$cefInSrc)
        }
        Assert-Revision $cefInSrc $cfg.cef_commit
        if(-not(Test-Path -LiteralPath (Join-Path $cefInSrc 'BUILD.gn') -PathType Leaf)){throw 'CEF BUILD.gn missing'}
        Save-Prep 3
    }
    Check-Pause
    Assert-Revision $cefInSrc $cfg.cef_commit
    if(-not(Test-Prep 4)){
        Write-Output 'TOMNY: 4/4 generate Release_GN_x64 using CEF gclient_hook.py'
        Push-Location $cefInSrc
        try {Invoke-PrepNative $python @((Join-Path $cefInSrc 'tools\gclient_hook.py'))}finally{Pop-Location}
        foreach($file in @('args.gn','build.ninja')){if(-not(Test-Path -LiteralPath (Join-Path $out $file) -PathType Leaf)){throw "GN output missing: $file"}}
        $argsText=Get-Content -LiteralPath (Join-Path $out 'args.gn') -Raw
        if($argsText -notmatch '(?m)^\s*target_cpu\s*=\s*"x64"\s*$' -or $argsText -notmatch '(?m)^\s*is_debug\s*=\s*false\s*$'){throw 'Expected Release x64 GN arguments not found'}
        Save-Prep 4
    }
    foreach($file in @('args.gn','build.ninja')){if(-not(Test-Path -LiteralPath (Join-Path $out $file) -PathType Leaf)){throw "GN output missing: $file"}}
    Write-Output 'TOMNY: preparation complete; Release_GN_x64 generated; compilation not started'
    exit 0
}
if ($Action -eq 'Task') {
    if ($TaskNumber -lt 1 -or $TaskNumber -gt 8) { throw 'Invalid task' }
    $done = Join-Path $TestDir ("{0:D2}.done" -f $TaskNumber)
    if (Test-Path -LiteralPath $done) { exit 0 }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $x = 0.0
    while ($watch.Elapsed.TotalSeconds -lt 22) {
        if (Test-Path -LiteralPath $testPauseFile) { exit 125 }
        for ($i=1; $i -le 4000; $i++) { $x += [math]::Sqrt($i) }
    }
    $tmp = "$done.$RunId.tmp"
    [IO.File]::WriteAllText($tmp, "task=$TaskNumber result=$x completed=$([datetime]::UtcNow.ToString('o'))")
    [IO.File]::Move($tmp,$done)
    Write-Output "Task $TaskNumber complete"
    exit 0
}
if ($Action -eq 'Payload') {
    $active = @()
    $pending = @(1..8 | Where-Object { -not (Test-Path -LiteralPath (Join-Path $TestDir ("{0:D2}.done" -f $_))) })
    Write-Output "Already completed: $(8-$pending.Count)/8; pending: $($pending.Count)"
    while ($pending.Count -gt 0 -or $active.Count -gt 0) {
        while ($pending.Count -gt 0 -and $active.Count -lt $jobs -and -not (Test-Path -LiteralPath $testPauseFile)) {
            $n = $pending[0]
            $pending = @($pending | Select-Object -Skip 1)
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $PowerShellExe
            $psi.Arguments = New-Args 'Task' $RunId $SessionId $n
            $psi.UseShellExecute = $false
            $p = New-Object System.Diagnostics.Process
            $p.StartInfo = $psi
            try {
                if (-not $p.Start()) { throw "Task $n failed to start" }
                # Retain the original process handle until exit code is read.
                $handle = $p.Handle
                if ($null -eq $handle -or $handle -eq [IntPtr]::Zero) { throw "Task $n process handle unavailable" }
                $active += [pscustomobject]@{ Process=$p; Number=$n }
            } catch { $p.Dispose(); throw }
        }
        $still = @()
        foreach ($entry in $active) {
            $p = $entry.Process
            if ($p.HasExited) {
                try {
                    $p.WaitForExit()
                    $code = $p.ExitCode
                    if ($null -eq $code) { throw "Task $($entry.Number): exit code unavailable" }
                    if ($code -eq 125 -and (Test-Path -LiteralPath $testPauseFile)) { Write-Output "Task $($entry.Number) paused"; continue }
                    if ($code -ne 0) { throw "Task $($entry.Number) failed: exit code $code" }
                    $marker = Join-Path $TestDir ("{0:D2}.done" -f $entry.Number)
                    if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) { throw "Task $($entry.Number): completion marker missing" }
                    Write-Output "Task $($entry.Number) exit code verified: $code"
                } finally { $p.Dispose() }
            } else { $still += $entry }
        }
        $active = $still
        if ($active.Count -eq 0 -and (Test-Path -LiteralPath $testPauseFile)) { exit 125 }
        Start-Sleep -Milliseconds 250
    }
    if ((Get-Count $SessionId) -ne 8) { throw 'Missing completed task markers' }
    exit 0
}
# Only the worker below uses the native Windows API. No separate executable/service.
$lock = $null
$native = $null
$state = $null
$terminalPublishing=$false
$timingClock=$null
. (Join-Path $PSScriptRoot 'TOMNY-CEF-CompilationTiming.ps1')
$script:statePublishFailures=0
try {
    try { $lock = [IO.File]::Open($LockFile,'OpenOrCreate','ReadWrite','None') }
    catch [IO.IOException] { exit 2 }
    if($Mode -eq 'Compilation'){$timingClock=[Diagnostics.Stopwatch]::StartNew()}
    New-Item -ItemType Directory -Path $TestDir -Force | Out-Null
    $log = Join-Path (Join-Path $Root 'logs') "background-$Mode-$RunId.log"
    $policy = Read-Policy
    $jobs = [int]$policy.parallel_jobs
    $cap = [int]$policy.cpu_limit_percent
    $total=if($Mode -eq 'SourceDownload'){3}elseif($Mode -eq 'BuildPreparation'){4}elseif($Mode -eq 'Compilation'){1}else{8}
    $sdk=$null;$media=$null
    if($Mode -eq 'Compilation'){
        $previous=Read-State
        if($previous -and $previous.session_id -eq $SessionId -and $previous.build_profile -eq 'universal' -and (Get-FileHash -LiteralPath (Join-Path $Root 'chromium_git\chromium\src\out\Release_GN_x64\args.gn') -Algorithm SHA256).Hash -ne $previous.args_sha256){throw 'GN args changed since interrupted compilation'}
        $sdk=Get-SdkIntent $SessionId
        $media=Get-MediaIntent $SessionId
        if($sdk -and $media){throw 'Conflicting build intents'}
        if($previous.build_profile -eq 'media' -and $previous.session_id -eq $SessionId -and -not $media){throw 'Media intent missing; refuse to resume as a normal build'}
        if($media){
            $initial=($previous.run_id -eq $media.base_run_id -and $previous.status -eq 'Completed' -and $previous.exit_code -eq 0 -and $previous.build_profile -eq 'sdk')
            $continuation=($previous.session_id -eq $SessionId -and $previous.build_profile -eq 'media' -and $previous.status -ne 'Completed')
            if(-not ($initial -or $continuation)){throw 'Media intent does not match the current build state'}
        }
        if($previous.build_profile -eq 'sdk' -and $previous.session_id -eq $SessionId -and -not $sdk){throw 'SDK intent missing; refuse to resume as a normal build'}
        if($sdk){
            $initial=($previous.run_id -eq $sdk.base_run_id -and $previous.status -eq 'Completed' -and $previous.exit_code -eq 0)
            $continuation=($previous.session_id -eq $SessionId -and $previous.build_profile -eq 'sdk' -and $previous.status -ne 'Completed')
            if(-not ($initial -or $continuation)){throw 'SDK intent does not match the current build state'}
        }
    }
    $state = [ordered]@{ process_priority=[string]$policy.process_priority; status='Starting'; stage=$Mode; run_id=$RunId; session_id=$SessionId; worker_pid=$PID; pause_count=$TaskNumber; completed_tasks=(Get-Count $SessionId); total_tasks=$total; parallel_jobs=$jobs; cpu_cap_percent=$cap; cpu_cap_applied=$false; cpu_percent=$null; peak_sample_cpu_percent=0; active_processes=0; reason=''; exit_code=$null; log=$log; updated_utc=[datetime]::UtcNow.ToString('o') }
    if($Mode -eq 'Compilation'){
        $timing=New-CompilationTiming $previous $SessionId $RunId $Root
        $state.timing_schema=1;$state.timing_prior_seconds=$timing.Prior
        $state.timing_partial=$timing.Partial;$state.timing_first_run_id=$timing.FirstRunId
        Set-CompilationCheckpoint $state $timingClock
        if(-not $sdk -and -not $media){
            $state.build_profile='universal';$source=Join-Path $Root 'chromium_git\chromium\src'
            $state.args_sha256=(Get-FileHash -LiteralPath (Join-Path $source 'out\Release_GN_x64\args.gn') -Algorithm SHA256).Hash.ToLowerInvariant()
            $state.chromium_commit=[string](& git.exe -C $source rev-parse HEAD);if($LASTEXITCODE -ne 0){throw 'Cannot read Chromium revision'}
            $state.cef_commit=[string](& git.exe -C (Join-Path $source 'cef') rev-parse HEAD);if($LASTEXITCODE -ne 0){throw 'Cannot read CEF revision'}
            $state.packager_sha256=(Get-FileHash -LiteralPath (Join-Path $source 'cef\tools\make_distrib.py') -Algorithm SHA256).Hash.ToLowerInvariant()
            $state.gn_regeneration_required=$false
            $gnMarker=Join-Path $StateDir 'gn-config-active.json'
            if([IO.File]::Exists($gnMarker)){
                $gnRecord=Read-SharedJson $gnMarker
                if($gnRecord.schema -ne 1 -or $gnRecord.after_sha256 -notmatch '^[a-f0-9]{64}$'){throw 'Invalid GN configuration marker'}
                if($gnRecord.after_sha256 -eq $state.args_sha256 -and (-not $previous -or $previous.status -ne 'Completed' -or $previous.args_sha256 -ne $state.args_sha256)){$state.gn_regeneration_required=$true}
            }
            if($previous -and $previous.session_id -eq $SessionId -and $previous.gn_regeneration_required){$state.gn_regeneration_required=$true}

        }
        if($sdk){
            $state.build_profile='sdk';$state.args_sha256=$sdk.args_sha256;$state.base_run_id=$sdk.base_run_id
            $logIndex=Join-Path $StateDir "sdk-$SessionId-$RunId.logref"
            [IO.File]::WriteAllText($logIndex,$log,([Text.UTF8Encoding]::new($false)))
        }elseif($media){
            $state.build_profile='media';$state.args_sha256=$media.args_sha256;$state.base_run_id=$media.base_run_id;$state.preparation_id=$media.preparation_id
            $logIndex=Join-Path $StateDir "media-$SessionId-$RunId.logref"
            [IO.File]::WriteAllText($logIndex,$log,([Text.UTF8Encoding]::new($false)))
        }
    }
    Set-CompilationCheckpoint $state $timingClock
    $state.updated_utc=[datetime]::UtcNow.ToString('o')
    Write-State $state
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.ComponentModel;
public sealed class TomnyJob : IDisposable {
  [StructLayout(LayoutKind.Sequential)] struct BasicLimit { public long PerProcess, PerJob; public uint Flags; public UIntPtr MinWS, MaxWS; public uint ActiveLimit; public UIntPtr Affinity; public uint Priority, Scheduling; }
  [StructLayout(LayoutKind.Sequential)] struct Io { public ulong ReadOps, WriteOps, OtherOps, ReadBytes, WriteBytes, OtherBytes; }
  [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit { public BasicLimit Basic; public Io IO; public UIntPtr ProcessMemory, JobMemory, PeakProcess, PeakJob; }
  [StructLayout(LayoutKind.Sequential)] struct Cpu { public uint Flags, Rate; }
  [StructLayout(LayoutKind.Sequential)] public struct Accounting { public long User, Kernel, PeriodUser, PeriodKernel; public uint Faults, Total, Active, Terminated; }
  [StructLayout(LayoutKind.Sequential)] struct Security { public int Length; public IntPtr Descriptor; [MarshalAs(UnmanagedType.Bool)] public bool Inherit; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct Startup { public int cb; public string Reserved, Desktop, Title; public uint X,Y,XSize,YSize,XCount,YCount,Fill,Flags; public ushort Show, Reserved2Size; public IntPtr Reserved2, Input, Output, Error; }
  [StructLayout(LayoutKind.Sequential)] struct Proc { public IntPtr Process, Thread; public uint Id, ThreadId; }
  [DllImport("kernel32", SetLastError=true)] static extern IntPtr CreateJobObject(IntPtr a, string n);
  [DllImport("kernel32", SetLastError=true)] static extern bool SetInformationJobObject(IntPtr j,int cls,IntPtr p,uint len);
  [DllImport("kernel32", SetLastError=true)] static extern bool QueryInformationJobObject(IntPtr j,int cls,out Accounting a,uint len,IntPtr ret);
  [DllImport("kernel32", SetLastError=true)] static extern bool AssignProcessToJobObject(IntPtr j,IntPtr p);
  [DllImport("kernel32", SetLastError=true)] static extern bool TerminateJobObject(IntPtr j,uint code);
  [DllImport("kernel32", SetLastError=true)] static extern bool TerminateProcess(IntPtr p,uint code);
  [DllImport("kernel32", SetLastError=true)] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32", SetLastError=true)] static extern uint ResumeThread(IntPtr h);
  [DllImport("kernel32", SetLastError=true)] static extern bool GetExitCodeProcess(IntPtr h,out uint code);
  [DllImport("kernel32", SetLastError=true)] static extern bool GenerateConsoleCtrlEvent(uint e,uint g);
  [DllImport("kernel32")] static extern uint GetConsoleCP();
  [DllImport("kernel32", SetLastError=true)] static extern bool AllocConsole();
  [DllImport("kernel32")] static extern IntPtr GetConsoleWindow();
  [DllImport("user32")] static extern bool ShowWindow(IntPtr w,int n);
  [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr CreateFile(string path,uint access,uint share,ref Security sa,uint creation,uint flags,IntPtr template);
  [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateProcess(string app,StringBuilder cmd,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr env,string cwd,ref Startup si,out Proc pi);
  IntPtr job, process; uint group;
  static Exception Err(string s) { return new Win32Exception(Marshal.GetLastWin32Error(),s); }
  static void Close(IntPtr h) { if(h!=IntPtr.Zero && h!=new IntPtr(-1)) CloseHandle(h); }
  void Set<T>(int cls,T value) where T:struct { int n=Marshal.SizeOf(typeof(T)); IntPtr p=Marshal.AllocHGlobal(n); try { Marshal.StructureToPtr(value,p,false); if(!SetInformationJobObject(job,cls,p,(uint)n)) throw Err("SetInformationJobObject "+cls); } finally { Marshal.FreeHGlobal(p); } }
  public TomnyJob(int percent, string priority) {
    if(GetConsoleCP()==0) { if(!AllocConsole()) throw Err("AllocConsole"); ShowWindow(GetConsoleWindow(),0); }
    job=CreateJobObject(IntPtr.Zero,null); if(job==IntPtr.Zero) throw Err("CreateJobObject");
    try { SetPolicy(percent, priority); } catch { Dispose(); throw; }
  }
  public void SetPolicy(int percent, string priority) {
    if(percent < 1 || percent > 100) throw new ArgumentOutOfRangeException("percent");
    uint pc = priority == "Idle" ? 0x40u : priority == "BelowNormal" ? 0x4000u : priority == "Normal" ? 0x20u : 0u;
    if(pc == 0) throw new ArgumentException("priority");
    ExtendedLimit l=new ExtendedLimit(); l.Basic.Flags=0x2000|0x20; l.Basic.Priority=pc; Set(9,l);
    Cpu c=new Cpu(); c.Flags=1|4; c.Rate=(uint)(percent*100); Set(15,c);
  }
  public void Start(string exe,string args,string cwd,string log) {
    Security sa=new Security(); sa.Length=Marshal.SizeOf(typeof(Security)); sa.Inherit=true;
    IntPtr output=IntPtr.Zero,input=IntPtr.Zero; Proc pi=new Proc(); bool assigned=false;
    try {
      output=CreateFile(log,0x40000000,1|2,ref sa,1,0x80,IntPtr.Zero); if(output==new IntPtr(-1)) throw Err("Create log");
      input=CreateFile("NUL",0x80000000,1|2,ref sa,3,0x80,IntPtr.Zero); if(input==new IntPtr(-1)) throw Err("Open NUL");
      Startup si=new Startup(); si.cb=Marshal.SizeOf(typeof(Startup)); si.Flags=0x100; si.Input=input; si.Output=output; si.Error=output;
      if(!CreateProcess(exe,new StringBuilder("\""+exe+"\" "+args),IntPtr.Zero,IntPtr.Zero,true,0x4|0x200,IntPtr.Zero,cwd,ref si,out pi)) throw Err("CreateProcess");
      if(!AssignProcessToJobObject(job,pi.Process)) throw Err("AssignProcessToJobObject"); assigned=true;
      if(ResumeThread(pi.Thread)==0xffffffff) throw Err("ResumeThread");
      process=pi.Process; group=pi.Id; pi.Process=IntPtr.Zero;
    } catch { if(pi.Process!=IntPtr.Zero) { if(assigned) TerminateJobObject(job,1); else TerminateProcess(pi.Process,1); } throw; }
    finally { Close(pi.Thread); Close(pi.Process); Close(output); Close(input); }
  }
  public Accounting Read() { Accounting a; if(!QueryInformationJobObject(job,1,out a,(uint)Marshal.SizeOf(typeof(Accounting)),IntPtr.Zero)) throw Err("QueryInformationJobObject"); return a; }
  public bool Interrupt() { return GenerateConsoleCtrlEvent(1,group); }
  public void Kill() { if(!TerminateJobObject(job,125)) throw Err("TerminateJobObject"); }
  public uint ExitCode() { uint c; if(!GetExitCodeProcess(process,out c)) throw Err("GetExitCodeProcess"); return c; }
  public void Dispose() { Close(job); job=IntPtr.Zero; Close(process); process=IntPtr.Zero; }
}
'@
    $native = [TomnyJob]::new($cap,[string]$policy.process_priority)
    $state.cpu_cap_applied = $true
    $r = Get-FreeResources
    if (-not (Test-Reserve $r)) { throw 'Reserve fell below threshold before launch' }
    $payload=if($Mode -eq 'SourceDownload'){'FetchPayload'}elseif($Mode -eq 'BuildPreparation'){'PreparePayload'}else{'Payload'}
    if($Mode -eq 'Compilation'){
        Assert-CompileTree
        $src=Join-Path $Root 'chromium_git\chromium\src'
        $depot=Join-Path $Root 'depot_tools'
        $env:PATH="$depot;$env:PATH"; $env:DEPOT_TOOLS_UPDATE='0'; $env:DEPOT_TOOLS_WIN_TOOLCHAIN='0'
        # Use the toolchain already recorded by the prepared GN output. No fixed VS install path.
        $env:GN_OUT_CONFIGS='Release_GN_x64'
        $env:NINJA_STATUS='[%f/%t] '; $env:PYTHONUNBUFFERED='1'; $env:GCLIENT_JOBS=[string]$jobs
        $env:AUTONINJA_BUILD_ID=$RunId
        # No PowerShell payload in this group: CTRL_BREAK must not enter its debugger.
        $cmd=Join-Path $env:SystemRoot 'System32\cmd.exe'
        $targets='cefclient cefsimple';if($sdk -or $media -or [IO.File]::Exists((Join-Path $src 'out\Release_GN_x64\bootstrap.exe')) -or (Select-String -LiteralPath (Join-Path $src 'out\Release_GN_x64\build.ninja') -Pattern 'bootstrap\.exe' -Quiet)){$targets+=' bootstrap.exe bootstrapc.exe'}
        $buildCommand='call '+$depot+'\autoninja.bat -C out\Release_GN_x64 -j '+$jobs+' '+$targets
        if($media){
            $python=Join-Path $src 'third_party\cpython3\host\bin\python3.exe'
            $tool=Join-Path $PSScriptRoot 'TOMNY-CEF-MediaBuild.py'
            if($PSScriptRoot -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\.-]+$'){throw 'Legacy Media resume requires an ASCII tool path without spaces'}
            # Assert-CompileTree restricts root to shell-safe ASCII paths; IDs are validated above.
            $prefix="$python -B -u -X utf8 $tool --root $Root --session $SessionId --run $RunId --mode "
            $buildCommand=$prefix+'apply && '+$buildCommand+' && '+$prefix+'seal'
        }
        if(-not $sdk -and -not $media -and $state.gn_regeneration_required){
            $python=Join-Path $src 'third_party\cpython3\host\bin\python3.exe'
            $tool=Join-Path $PSScriptRoot 'TOMNY-CEF-GnConfig.py'
            if($PSScriptRoot -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\ .-]+$'){throw 'Unsupported tool path for GN regeneration command shell'}
            # Regenerate explicitly under the same worker Job Object before compilation.
            # Root is shell-safe (Assert-CompileTree); quote the independently located tool.
            $buildCommand=('call "{0}" -B -u -X utf8 "{1}" --root "{2}" regenerate --run {3} && ' -f $python,$tool,$Root,$RunId)+$buildCommand
        }
        $native.Start($cmd,('/d /c '+$buildCommand),$src,$log)
    }else{$native.Start($PowerShellExe,(New-Args $payload $RunId $SessionId 0 $Mode),$Root,$log)}
    $state.status = 'Running'
    $prev = $native.Read(); $clock = [Diagnostics.Stopwatch]::StartNew(); $previousMs = $clock.Elapsed.TotalMilliseconds
    $pauseAt = $null; $forced = $false; $reason = ''; $pauseFile = Join-Path $StateDir "$RunId.pause"
    while ($true) {
        $a = $native.Read(); $now = $clock.Elapsed.TotalMilliseconds
        if ($now-$previousMs -ge 500) {
            $pct = [math]::Round((($a.User+$a.Kernel)-($prev.User+$prev.Kernel))/10000/($now-$previousMs)/[Environment]::ProcessorCount*100,1)
            $state.cpu_percent = $pct
            $state.peak_sample_cpu_percent = [math]::Max([double]$state.peak_sample_cpu_percent,$pct)
            $prev=$a; $previousMs=$now
        }
        $state.active_processes = $a.Active
        $state.completed_tasks = Get-Count $SessionId
        # A cooperative payload can exit before this polling iteration observes the request.
        if ($null -eq $pauseAt -and (Test-Path -LiteralPath $pauseFile)) {
            $pauseAt=[datetime]::UtcNow; $state.status='Pausing'; $state.reason='Manual pause'; $state.pause_count++
            if($Mode -eq 'Compilation' -and $a.Active -gt 0){$null=$native.Interrupt()}
        }
        if ($a.Active -eq 0) { break }
        if ($null -eq $pauseAt) {
            $policy = Read-Policy
            if ([int]$policy.cpu_limit_percent -ne $state.cpu_cap_percent -or $policy.process_priority -ne $state.process_priority) {
                $native.SetPolicy([int]$policy.cpu_limit_percent,[string]$policy.process_priority)
                $state.cpu_cap_percent=[int]$policy.cpu_limit_percent
                $state.process_priority=[string]$policy.process_priority
            }

            if (Test-Path -LiteralPath $pauseFile) { $reason='Manual pause' }
            else { $r=Get-FreeResources; if (-not (Test-Reserve $r)) { $reason="Resource reserve: RAM $($r.RamGB) GB; disk $($r.DiskGB) GB" } }
            if ($reason) {
                $pauseAt = [datetime]::UtcNow; $state.status='Pausing'; $state.reason=$reason
                $state.pause_count++
                # Synthetic PowerShell tasks stop cooperatively; CTRL_BREAK enters its debugger.
                [IO.File]::WriteAllText($pauseFile,'resource')
                if($Mode -eq 'Compilation'){$null=$native.Interrupt()}
            }
        } elseif (-not $forced -and ($Mode -in @('SourceDownload','BuildPreparation') -or ([datetime]::UtcNow-$pauseAt).TotalSeconds -ge 30)) {
            $native.Kill(); $forced=$true; $state.reason += '; forced job termination'
        }
        Set-CompilationCheckpoint $state $timingClock
        $state.updated_utc = [datetime]::UtcNow.ToString('o'); Update-StateTelemetry $state
        Start-Sleep -Seconds 2
    }
    $state.exit_code = $native.ExitCode()
    if($Mode -eq 'Compilation' -and $state.exit_code -eq 0 -and $null -eq $pauseAt){
        $out=Join-Path $Root 'chromium_git\chromium\src\out\Release_GN_x64'
        $required=@('libcef.dll','cefclient.exe','cefsimple.exe')
        if($sdk){$required+=@('bootstrap.exe','bootstrapc.exe');$null=Get-SdkIntent $SessionId}
        if($media){
            $required+=@('bootstrap.exe','bootstrapc.exe');$null=Get-MediaIntent $SessionId
            $sealed=Read-SharedJson (Join-Path $StateDir "media-result-$RunId.json")
            if($sealed.kind -ne 'media_build_result' -or $sealed.session_id -ne $SessionId -or $sealed.run_id -ne $RunId -or $sealed.args_sha256 -ne $media.args_sha256 -or $sealed.preparation_id -ne $media.preparation_id -or (Get-FileHash -LiteralPath (Join-Path $out 'args.gn') -Algorithm SHA256).Hash -ne $media.args_sha256){throw 'Media result not sealed or GN configuration changed'}
        }
        if($state.build_profile -eq 'universal' -and (Get-FileHash -LiteralPath (Join-Path $out 'args.gn') -Algorithm SHA256).Hash -ne $state.args_sha256){throw 'GN args changed during build'}
        foreach($name in $required){
            $artifact=Get-Item -LiteralPath (Join-Path $out $name) -ErrorAction Stop
            if($artifact.PSIsContainer -or $artifact.Length -le 0){throw "Build artifact invalid: $name"}
        }
        $marker=Join-Path $TestDir '01.done'
        if(-not [IO.File]::Exists($marker)){[IO.File]::WriteAllText($marker,[datetime]::UtcNow.ToString('o'))}
        $state.completed_tasks=1
    }
    if ($state.completed_tasks -eq $total -and $state.exit_code -eq 0 -and ($Mode -ne 'Compilation' -or $null -eq $pauseAt)) { $state.status='Completed' }
    elseif ($null -ne $pauseAt -and ($state.exit_code -eq 125 -or $forced -or $Mode -eq 'Compilation')) { $state.status='Paused' }
    else {
        $state.status='Failed'
        $state.reason="Payload exit code $($state.exit_code); markers $($state.completed_tasks)/$total. See log."
    }
    $state.active_processes=0;$state.cpu_percent=$null
    $terminalPublishing=$true
    Set-CompilationCheckpoint $state $timingClock
    $state.updated_utc = [datetime]::UtcNow.ToString('o'); Publish-TerminalState $state
} catch {
    $failure=$_
    if ($state -and -not $terminalPublishing) {
        if($native){$native.Dispose();$native=$null}
        $state.status='Failed'; $state.reason=$failure.Exception.ToString(); $state.active_processes=0;$state.cpu_percent=$null
        Set-CompilationCheckpoint $state $timingClock
        $state.updated_utc=[datetime]::UtcNow.ToString('o')
        try{Publish-TerminalState $state}catch{Write-MonitorEvent ('FAILED_STATE_PUBLICATION: '+$_.Exception.ToString())}
    }
    throw $failure
} finally {
    if ($native) { $native.Dispose() }
    if ($lock) { $lock.Dispose() }
}
