# Руководство пользователя / User guide

[Русский](#русский) · [English](#english)

## Русский

Устанавливаемый Builder пока не импортирован. Здесь описаны локальный прототип и целевой процесс.

Доступные локальные функции: запуск/продолжение существующей сборки, пауза, журналы, лимит ЦП и приоритет, прогресс попытки, дисковая/сетевая активность. Закрытие монитора по замыслу не останавливает сборку. Использовать установленный контроллер; не запускать другую копию в том же пространстве.

Safe Builder Preview добавляет тёмный UI, приблизительный накопленный прогресс и планы. Устанавливать только при остановленном worker после проверки хеша контроллера и резервных копий. Не ставить вместе с заменённым Cumulative Progress. Планы не применяются к текущей сборке. Приёмка Windows ожидается.

Цель: версия → пространство/вывод → диагностика → загрузка → компиляция → упаковка → проверка. Универсальные операции ещё недоступны. При ошибке сохранить причину и контекст, исправить и возобновить без очистки; сообщать владельцу о неожиданном состоянии.

---

## English

This repository does not yet contain an installable Builder. The following describes the local prototype and planned workflow.

Current local controls: start/continue an existing build, pause, view logs, select CPU budget and priority, monitor per-attempt progress and disk/network activity. Closing the monitor is intended not to stop compilation. Use the installed controller; do not run a new copy against the same workspace.

The prepared Safe Builder Preview adds a dark UI, estimated cumulative progress and future-build plans. It must be installed only while the worker is stopped after verifying its expected controller hash and backups. Do not install both it and the superseded Cumulative Progress patch. Future plans do not apply to the current build. Windows acceptance is pending.

Target workflow: choose version → select workspace/output → diagnose prerequisites → download → compile → package → verify. These generic operations are not yet available. On error, save the exact error and context, correct the cause, resume without cleaning. Notify the owner of unexpected state.
