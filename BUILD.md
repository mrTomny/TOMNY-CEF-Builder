# Сборка / Build

[Русский](#русский) · [English](#english)

## Русский

### Запускатель
После импорта исходников клонируйте репозиторий в отдельный каталог. Windows x64, Windows PowerShell 5.1, системный .NET Framework 4.x и 64-битный csc.exe. Chromium, Git и Visual Studio не нужны именно для сборки запускателя (Git нужен для клонирования). EXE не должен существовать до запуска команды.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\TOMNY-CEF-BuildLauncher.ps1" -Output "$PWD\TOMNY CEF Builder.exe" -Icon "$PWD\scripts\TOMNY-CEF-Builder.ico"
```

Оставьте scripts рядом с EXE. Не изменяйте байты файлов принятого релиза: манифесты зависят от SHA-256. release-tools содержит точный комплект экспорта принятого патча; его install/rollback предназначены для указанной версии, не для чистого checkout. Для официального экспорта из принятой установленной среды используйте release-tools/export-release.ps1 с параметрами -Root и -Destination (новая папка). Не запускайте на активной компиляции.

Для сборки CEF отдельно требуются Git for Windows, Python 3 x64 3.9+, Visual Studio / Build Tools 2026 C++, Windows SDK, закреплённые depot_tools и достаточное место. Проверяйте совместимость выбранной ревизии. Полный цикл новой среды не принят.

---

## English

### Launcher
After source import, clone into a separate directory. Windows x64, Windows PowerShell 5.1, system .NET Framework 4.x and its 64-bit csc.exe are required. Chromium, Git and Visual Studio are not required for compiling the launcher itself (Git is needed to clone). The output EXE must not exist.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\TOMNY-CEF-BuildLauncher.ps1" -Output "$PWD\TOMNY CEF Builder.exe" -Icon "$PWD\scripts\TOMNY-CEF-Builder.ico"
```

Keep scripts beside the EXE. Preserve accepted release file bytes; manifests depend on SHA-256. release-tools contains the exact accepted patch export kit; install/rollback target the specified installed version, not a clean checkout. For official export from an accepted installed workspace use release-tools/export-release.ps1 with -Root and -Destination (new directory). Do not run during active compilation.

Building CEF separately requires Git for Windows, Python 3 x64 3.9+, Visual Studio / Build Tools 2026 C++, Windows SDK, pinned depot_tools and sufficient disk space. Verify selected revision compatibility. Fresh-workspace end-to-end compilation is not accepted yet.
