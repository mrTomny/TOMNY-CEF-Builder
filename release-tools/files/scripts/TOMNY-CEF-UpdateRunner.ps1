param([Parameter(Mandatory=$true)][string]$Root,[Parameter(Mandatory=$true)][string]$Workspace,[Parameter(Mandatory=$true)][string]$Zip,[Parameter(Mandatory=$true)][string]$Sha,[Parameter(Mandatory=$true)][string]$Version,[int]$OwnerPid)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
. (Join-Path $PSScriptRoot 'TOMNY-CEF-UpdateCore.ps1')
. (Join-Path $PSScriptRoot 'TOMNY-CEF-UpdateCheck.ps1')
$stage=Join-Path $PSScriptRoot 'stage';$log=Join-Path $PSScriptRoot 'update-result.txt';$backup=$null
try{
    $candidate=Convert-BuilderTag $Version
    . (Join-Path $Root 'scripts\TOMNY-CEF-Brand.ps1')
    if(-not $candidate -or -not (Test-BuilderNewer $candidate (Convert-BuilderTag (Get-BuilderVersion)))){throw 'Update is not newer than installed version'}
    $null=Expand-BuilderRelease $Zip $Sha $Version $stage
    $owner=Get-Process -Id $OwnerPid -ErrorAction SilentlyContinue
    if($owner){try{if(-not $owner.WaitForExit(60000)){throw 'Builder did not close'}}finally{$owner.Dispose()}}
    # EXE parent exits shortly after its PowerShell controller. Never kill processes.
    $until=[datetime]::UtcNow.AddSeconds(10)
    while(@(Get-Process -Name 'TOMNY CEF Builder' -ErrorAction SilentlyContinue).Count -and [datetime]::UtcNow -lt $until){Start-Sleep -Milliseconds 250}
    $backup=Install-BuilderTree $Root $stage $Version (Get-BuilderVersion)
    [IO.File]::WriteAllText($log,"PASS: $Version`r`nBackup: $backup")
    if([IO.File]::Exists((Join-Path $Workspace 'configs\build.json'))){Start-Process -FilePath (Join-Path $Root 'TOMNY CEF Builder.exe') -ArgumentList ('--root "'+$Workspace+'"') -WorkingDirectory $Root}else{Start-Process -FilePath (Join-Path $Root 'TOMNY CEF Builder.exe') -WorkingDirectory $Root}
    [void][Windows.Forms.MessageBox]::Show("Обновление установлено: $Version`r`nРезервная копия: $backup",'TOMNY CEF Builder')
}catch{
    $errorText=$_.Exception.Message
    [IO.File]::WriteAllText($log,"FAIL: $errorText`r`nBackup: $backup")
    Write-BuilderUpdateDiagnostic 'install' $errorText
    [void][Windows.Forms.MessageBox]::Show("Не удалось завершить обновление. Проверьте состояние Builder перед повторной попыткой.`r`nПодробности: $log",'TOMNY CEF Builder')
    exit 1
}finally{if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force};if(Test-Path -LiteralPath $Zip){Remove-Item -LiteralPath $Zip -Force}}
