# Архитектура / Architecture

[Русский](#русский) · [English](#english)

## Русский

### Текущая архитектура (по локальному прототипу, код ещё не импортирован)
PowerShell-контроллер → Windows Forms → рабочий процесс / Windows Job Object → закреплённые инструменты CEF → Chromium/Siso. Состояние и журналы локальные. Отдельное дополнение уведомлений ожидает приёмки.

### Целевые компоненты
- UI показывает неизменяемые снимки состояния, команды передаются через контроллер.
- Планировщик формирует план из ревизии и путей, не меняя активную конфигурацию.
- Реестр пространств: неизменяемая идентичность ревизии, инструментов и конфигурации; отдельные блокировки, состояние и журналы.
- Исполнитель: загрузка, подготовка, компиляция, упаковка, проверка с сохранением результатов. Один пишущий процесс на пространство.
- Регулятор: независимые лимит ЦП, приоритет и параллелизм; перезапуски только явно. Телеметрия диска и температуры планируется.
- Библиотека релизов: проверенные архивы, манифесты и хеши; необработанный вывод не является релизом.

### Инварианты
Закрытие UI не останавливает worker, возобновление использует существующие результаты. Запрещены неявная очистка, миграция, установка окружения, смена ревизии и применение патчей. Отличать сбой и устаревшее состояние от работы. Предотвращать выход за границы путей и небезопасную подстановку команд; обезличивать журналы.

---

## English

### Current local architecture (reported, not yet imported)
PowerShell controller → Windows Forms UI → worker / Windows Job Object → pinned upstream CEF tooling → Chromium/Siso. State and logs are local. A separate notification monitor is available as an unvalidated add-on.

### Target boundaries
- UI: display immutable status snapshots; commands through controller only.
- Planner: resolves desired revision and directories into a proposed plan; never changes active configuration.
- Workspace registry: one immutable revision/toolchain/configuration identity per workspace; distinct locks, state and logs.
- Executor: download, prepare, compile, package, verify as explicit stages with persisted outcomes. Only one writer per workspace.
- Resource governor: CPU cap, priority and parallelism as separate controls. Restart-required changes must be explicit; disk and thermal telemetry are future work.
- Release inventory: validated archives, manifests and hashes; no raw output directories treated as releases.

### Invariants
Closing the UI must not stop the worker. Resume uses existing output. No implicit clean, migration, environment installation, version switch or upstream patch application. Failed/stale state must be distinguished from running state. Avoid path traversal and unsafe shell interpolation; redact secrets and local personal paths from exported logs.
