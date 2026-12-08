# Сборка / Build

[Русский](#русский) · [English](#english)

## Русский

Локальный прототип: PowerShell и Windows Forms. Исходники ещё не импортированы, репозиторий не запускается и не предоставляет установщик.

Импортировать только согласованные скрипты, тесты, UI-ресурсы и обезличенные настройки. Не направлять тесты разработки на активную сборку; использовать одноразовое пространство.

Целевая диагностика Git, Visual Studio Build Tools, Windows SDK, закреплённых depot_tools и Python upstream должна учитывать требования конкретной ревизии. Контроллер должен поддерживать dry-run/test/status, загрузку, подготовку, сборку, паузу/возобновление и упаковку с явными кодами выхода. Текущий UI запускается установленным TOMNY-CEF-Build.ps1 -Action UI. Точные пути и команды — после импорта.

---

## English

The current Builder prototype uses PowerShell and Windows Forms on Windows. Source import is pending; this repository is not yet runnable. Do not clone it expecting a working installer.

When importing: stage only approved controller scripts, tests, UI assets and sanitized configuration. Preserve the existing live workspace; do not point development tests at it. Use a disposable workspace for test runs.

Target prerequisite detection: Git, supported Visual Studio Build Tools, compatible Windows SDK, pinned depot_tools and upstream Python; verify requirements for the selected CEF revision rather than assume they are universal.

The controller should expose dry-run/test/status, download, prepare, compile, pause/resume and package actions with explicit exit codes. The current local UI is started with the installed TOMNY-CEF-Build.ps1 -Action UI; exact commands and paths will be documented after source import.
