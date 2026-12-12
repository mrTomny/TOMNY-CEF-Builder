# Архитектура / Architecture

[Русский](#русский) · [English](#english)

## Русский

### Реализация 0.1.0
C# x64-запускатель (системный .NET Framework) → Windows PowerShell 5.1 / WinForms → контроллер сборки → worker / Windows Job Object → инструменты CEF/Chromium. Python-модули выполняют подготовку, проверку метаданных, GN-диагностику, упаковку и тесты. UI получает фоновые снимки состояния. 

- scripts/TOMNY-CEF-Launcher.cs, BuildLauncher.ps1 — запускатель и его сборка.
- TOMNY-CEF-Build.ps1, Brand.ps1, AttachWorkspace.ps1 — контроллер, интерфейс, реестр сред.
- SourceManager.ps1/.py, Universal.py — проверка ревизий и подготовка.
- UiPoll.ps1, UiSnapshot.ps1, CompilationTiming.ps1 — фоновый мониторинг и время.
- Management, GnConfig, Release, SdkRelease, RuntimeAcceptance, VerifyRelease — настройки, упаковка и проверка.
- About, UpdateCheck, UpdateCore, UpdateRunner — сведения, GPL и обновления.

Реестр хранится в профиле Windows; рабочие конфигурации, состояние и журналы отделены от приложения. Обновление меняет только разрешённые файлы Builder. Закрытие UI не должно останавливать worker; не очищать, не мигрировать и не менять ревизию без явного согласия. Одно пространство — один пишущий процесс. Статус и прогресс могут быть устаревшими или приблизительными. Полная независимая компиляция новой среды ещё не испытана.

---

## English

### 0.1.0 implementation
C# x64 launcher (system .NET Framework) → Windows PowerShell 5.1 / WinForms → build controller → worker / Windows Job Object → CEF/Chromium tools. Python modules perform setup, metadata validation, GN diagnostics, packaging and tests. UI receives background status snapshots.

- scripts/TOMNY-CEF-Launcher.cs, BuildLauncher.ps1 — launcher and compiler wrapper.
- TOMNY-CEF-Build.ps1, Brand.ps1, AttachWorkspace.ps1 — controller, UI and registry.
- SourceManager.ps1/.py, Universal.py — revision validation and bootstrap.
- UiPoll.ps1, UiSnapshot.ps1, CompilationTiming.ps1 — background monitoring and timing.
- Management, GnConfig, Release, SdkRelease, RuntimeAcceptance, VerifyRelease — configuration, packaging and validation.
- About, UpdateCheck, UpdateCore, UpdateRunner — application information, GPL and updates.

Registry lives in the Windows profile; workspace configuration, state and logs are separate from the application. Updates modify allowlisted Builder files only. Closing the UI must not stop the worker; no implicit clean, migration or revision switch. One writer per workspace. Status may be stale and progress approximate. Full independent compilation from a fresh workspace remains untested.
