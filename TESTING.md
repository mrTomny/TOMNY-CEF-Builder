# Тестирование / Testing

[Русский](#русский) · [English](#english)

## Русский

### Доказательства
Сообщалось о ходе первой локальной сборки; результаты тестов и исполняемые файлы ещё не импортированы. Приёмка Windows и публичный релиз ожидаются.

### Обязательные проверки
- Unit: динамический прогресс, пропущенные задачи, перезапуски, повреждённые журналы, коды сбоя и маркеры успеха.
- Unit: пути, блокировки, изоляция планировщика, разрешение ревизий, параметры ресурсов, переходы состояния.
- Integration: синтетический worker, изменение ЦП/приоритета, пауза/возобновление, дедупликация уведомлений, закрытие/открытие UI, откат установки.
- Acceptance: чистая Windows, отсутствующие зависимости, прерванная загрузка, реальная инкрементальная сборка и упаковка.

Запись: дата, коммит, среда, команда, ожидаемый и фактический результат, PASS/FAIL/SKIP, ссылка на журнал. Незапущенный тест не считать PASS; не использовать активное пространство для разрушительных тестов.

---

## English

### Evidence status
Local first-build progress has been reported; no test results or executable artifacts have been imported here. Windows acceptance and public release remain pending.

### Required tests
- Unit: progress parser with dynamic totals, skipped tasks, restarts, malformed logs, failed exits and success markers.
- Unit: path validation, workspace locks, planner isolation, revision resolution, resource settings and state transitions.
- Integration: synthetic worker, CPU/priority change, pause/resume, notification deduplication, closing/reopening UI, installer rollback.
- Acceptance: fresh Windows, missing prerequisites, interrupted download, real incremental compile and packaging.

Test record: date, commit, environment, command, expected result, actual result, pass/fail/skip, log reference. Never count an unexecuted test as PASS. Do not use the active production workspace for destructive tests.
