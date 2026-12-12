# Руководство пользователя / User guide

[Русский](#русский) · [English](#english)

## Русский

1. После публикации скачайте бинарный ZIP, LICENSE, NOTICE и SHA256SUMS.txt. Проверьте контрольную сумму ZIP, распакуйте целиком и запустите EXE. EXE неподписан.
2. Первый запуск: проверьте зависимости, открывайте официальные установщики по необходимости. Builder не устанавливает системные программы без участия пользователя.
3. Подключите настроенную среду (configs/build.json) или создайте новую: CEF 8127 / Chromium 158.0.8127.108, проверка совместимости, новый локальный путь латиницей без пробелов. Рекомендуется 500 Гб свободного места для полной сборки; стартовый резерв 32 Гб диска и 8 Гб памяти не гарантирует достаточность.
4. После подготовки откройте среду и отдельно запустите загрузку, подготовку, компиляцию. Не перезаписывайте готовые среды. Полный цикл новой среды ещё не проверен.
5. Рабочие среды: выбор при старте, автоматический выбор по желанию, переименование, подключение и удаление записи без удаления файлов. Реестр: %LOCALAPPDATA%\TOMNY Labs\CEF Builder\workspaces.json.
6. Ресурсы: отдельно задайте ЦП, задачи и приоритет. Пауза/продолжение используют сохранённые результаты. Не завершайте ПК до подтверждения паузы.
7. GN: сначала предпросмотр и проверка без сборки, затем явное применение. «Не задано явно» не равно «выключено». Дистрибутивы: SDK, Runtime, PDB; проверка целостности и запуска не заменяет полную приёмку.
8. О программе: лицензия доступна офлайн. Обновление требует согласия; перед установкой завершите активные операции, закройте другие окна, не выключайте ПК. При ошибке смотрите журнал.

Полное русское руководство экспортированного комплекта: documentation/USER_GUIDE_RU.md (после импорта). См. [ограничения](README.md#русский).

---

## English

1. Once published, download the binary ZIP, LICENSE, NOTICE and SHA256SUMS.txt. Verify the ZIP digest, extract everything and start the EXE. It is unsigned.
2. First run: check prerequisites and open official installers as needed. Builder does not silently install system software.
3. Attach a configured workspace (configs/build.json) or create a new one: CEF 8127 / Chromium 158.0.8127.108, compatibility check, new local ASCII path without spaces. 500 GB free space is recommended for a full build; the bootstrap reservation of 32 GB disk and 8 GB RAM does not guarantee sufficiency.
4. Open the prepared workspace and start download, prepare and compile separately. Never overwrite prepared workspaces. Fresh-workspace end-to-end build remains untested.
5. Workspaces: startup selection, optional automatic selection, renaming, attaching and removing records without deleting files. Registry: %LOCALAPPDATA%\TOMNY Labs\CEF Builder\workspaces.json.
6. Resources: set CPU, jobs and priority separately. Pause/resume reuse existing outputs. Wait for pause confirmation before shutting down.
7. GN: preview and validate without building, then explicitly apply. “Not explicitly set” does not mean disabled. Distributions: SDK, Runtime, PDB; integrity and launch checks do not replace full acceptance.
8. About: license is available offline. Updates require consent; finish active operations, close other windows and do not shut down during installation. Consult the update log on failure.

See [limitations](README.md#english). The exact exported Russian manual is preserved in documentation/USER_GUIDE_RU.md after import.
