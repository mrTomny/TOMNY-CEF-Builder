# История изменений / Changelog

[Русский](#русский) · [English](#english)

## Русский

### 0.2.0 — не опубликовано, 24.12.2026
- Выбор компонентов и инкрементальные сборки, SSD-линковка, контролируемая упаковка полного комплекта после замены DLL.
- SDK/Runtime/ZIP, проверка манифеста, компактное хранение и восстановление.
- Настраиваемый резерв памяти 2 Гб, автоматическая оценка по успешной истории. 102 доступных проверки пройдены; 14 не запустились (нет вспомогательных LLVM-инструментов); реальная линковка с этой последней правкой ещё не проверена.
- Исходники текущей локальной ветки и установочный комплект 0.2.0 пока не опубликованы.

### 0.1.0 — опубликован 12.12.2026
- GPL-3.0-only, полный текст офлайн в About, отдельные LICENSE/NOTICE и соответствующий архив исходников.
- Версия 0.1.0, подготовка переносимого дистрибутива и документации. Первый запуск до GPL-интеграции принят в Sandbox; интеграция принята на Windows.
- RC4: реестр сред, выбор при старте, имена, среда по умолчанию, безопасное удаление записи.
- RC3: повторные запросы, curl/API fallback, справочный кэш, UTF-8 отчёты, восстановление созданной среды и наследование ресурсов.
- RC2: первый запуск без Chromium, диагностика зависимостей, создание изолированной среды.
- RC: понятные настройки GN, технические сведения, локальный журнал обновлений.
- Beta: проверка, скачивание, SHA-256, подтверждение, резервная копия, откат.
- Alpha: x64 EXE, portable, About, поддержка.
- 0.0.9.7: ресурсы, фоновый мониторинг, иконка, время компиляции, устранение гонки приёмки Runtime.

Реальная доставка через GitHub и полный цикл новой среды остаются непроверенными.

---

## English

### 0.2.0 — unreleased, 2026-12-24
- Selective incremental builds, SSD linking, packaging a full kit after replacing a DLL.
- SDK/Runtime/ZIP, manifest verification, compact storage and recovery.
- Configurable 2 GB memory reserve and history-based estimation. 102 available checks passed; 14 could not start due to missing auxiliary LLVM tools; actual linking with this final change is not yet tested.
- Current local source changes and the 0.2.0 distribution are not published yet.

### 0.1.0 — published 2026-12-12
- GPL-3.0-only, full offline text in About, separate LICENSE/NOTICE and corresponding source archive.
- Version 0.1.0, portable distribution and documentation. Pre-license final first run accepted in Sandbox; license integration accepted on Windows.
- RC4: workspace registry, startup picker, names, default workspace, safe record removal.
- RC3: retries, curl/API fallback, informational cache, UTF-8 reports, workspace recovery and inherited resource settings.
- RC2: first run without Chromium, prerequisite detection, isolated workspace bootstrap.
- RC: readable GN settings, technical details, local update log.
- Beta: check, download, SHA-256, confirmation, backup, rollback.
- Alpha: x64 launcher, portable, About, project support.
- 0.0.9.7: resource controls, background monitoring, icon, compilation timing, Runtime acceptance race fix.

Live GitHub delivery and a complete fresh-workspace build remain untested.
