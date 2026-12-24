# Контроль релиза / Release checklist

[Русский](#русский) · [English](#english)

## Русский

- [x] Версия 0.1.0 и GPL-3.0-only утверждены.
- [x] RC4, Sandbox до GPL-интеграции, GPL-интеграция приняты владельцем.
- [x] Комплект 4/4 SHA-256; 30/30 исходников совпадают с бинарным ZIP; 20/20 offline Python.
- [x] Предварительный аудит трёх прежних коммитов и известных шаблонов секретов.
- [x] Импорт точных исходников и инструментов; сверка Git-объектов с архивом.
- [ ] Повторить запуск именно лицензированного ZIP на чистой Windows.
- [ ] Проверить происхождение ресурсов, права распространения, приватный канал безопасности.
- [ ] Владелец явно согласовал публичный доступ и публикацию.
- [x] Тег v0.1.0 существует; пять файлов опубликованы. Соответствие исходной ревизии и повторная приёмка остаются отдельными проверками.
- [ ] Проверить анонимное скачивание, digest и реальное RC4 → 0.1.0 в отдельной копии.
- [ ] Полный цикл загрузки/сборки/упаковки новой среды (не испытан).

**Перед 0.2.0:** экспортировать соответствующие исходники и новый комплект, проверить реальную линковку с адаптивной памятью, сценарии обновления и хранения, запуск и настройку новой среды на чистой Windows; проверить лицензии, уведомления и хеши, затем согласовать публикацию.

Непроверенные сценарии не считать PASS. Не добавлять LICENSE внутрь строгого ZIP обновления. Если владелец публикует до сквозной приёмки, явно указать ограничения в release notes.

---

## English

- [x] Version 0.1.0 and GPL-3.0-only approved.
- [x] RC4, pre-license Sandbox and GPL integration accepted by owner.
- [x] Kit SHA-256 4/4; source/binary parity 30/30; offline Python 20/20.
- [x] Preliminary audit of the three previous commits and known secret patterns.
- [x] Import exact source and tools; verify Git objects against the archive.
- [ ] Repeat first run of the licensed ZIP on clean Windows.
- [ ] Review resource provenance, redistribution rights and private security channel.
- [ ] Owner explicitly approves public visibility and publication.
- [x] Tag v0.1.0 exists; five assets published. Corresponding source revision and repeat acceptance remain separate checks.
- [ ] Verify anonymous downloads, digest and live RC4 → 0.1.0 on a separate copy.
- [ ] Complete fresh-workspace download/build/package cycle (untested).

**Before 0.2.0:** export matching source and a new kit; verify actual adaptive-memory linking, update and storage scenarios, first run and workspace configuration on clean Windows; review licenses/notices and hashes, then approve publication.

Never mark untested scenarios PASS. Do not add LICENSE inside the strict update ZIP. If owner publishes before end-to-end acceptance, explicitly state limitations in release notes.
