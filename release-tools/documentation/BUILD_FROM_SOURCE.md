# Сборка запускателя Builder из исходников

Для Windows x64 требуется системный Windows PowerShell 5.1 и .NET Framework 4.x с 64-разрядным csc.exe. Сборка запускателя не требует Chromium, Git или Visual Studio. Для компиляции CEF они потребуются отдельно (см. руководство).

В каталоге `source-review` с папкой `scripts` выполните:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\TOMNY-CEF-BuildLauncher.ps1" -Output "$PWD\TOMNY CEF Builder.exe" -Icon "$PWD\scripts\TOMNY-CEF-Builder.ico"
```

Запускатель должен отсутствовать перед компиляцией. Сохраните все файлы scripts рядом с EXE. Для создания официального ZIP с манифестом применяйте `export-release.ps1` из патча подготовки релиза после установки. Не включайте рабочие конфигурации, реестр, логи, исходники Chromium или резервные копии.

Лицензия Builder: GPL-3.0-only. Полный текст в LICENSE. Папка release-tools содержит комплект сборки и экспорта.
