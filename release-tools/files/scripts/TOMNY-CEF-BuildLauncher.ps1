param([Parameter(Mandatory=$true)][string]$Output,[Parameter(Mandatory=$true)][string]$Icon)
$ErrorActionPreference='Stop'
$csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if(-not (Test-Path -LiteralPath $csc -PathType Leaf)){throw '64-bit .NET Framework C# compiler missing; .NET Framework 4.x is required.'}
$source=Join-Path $PSScriptRoot 'TOMNY-CEF-Launcher.cs'
if(Test-Path -LiteralPath $Output){throw 'Launcher output already exists'}
& $csc /nologo /codepage:65001 /target:winexe /platform:x64 /optimize+ /reference:System.Windows.Forms.dll "/win32icon:$Icon" "/out:$Output" $source
if($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Output -PathType Leaf)){throw 'Launcher compilation failed'}
$v=[Diagnostics.FileVersionInfo]::GetVersionInfo($Output)
if($v.FileVersion -ne '0.1.0.0'){throw 'Unexpected EXE version'}
Write-Host 'PASS: x64 launcher compiled with embedded icon.'
