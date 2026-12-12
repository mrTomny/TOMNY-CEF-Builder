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
- [ ] Тег v0.1.0 на проверенном исходном коммите; загрузить пять файлов вместе.
- [ ] Проверить анонимное скачивание, digest и реальное RC4 → 0.1.0 в отдельной копии.
- [ ] Полный цикл загрузки/сборки/упаковки новой среды (не испытан).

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
- [ ] Tag v0.1.0 at verified source commit; upload five assets together.
- [ ] Verify anonymous downloads, digest and live RC4 → 0.1.0 on a separate copy.
- [ ] Complete fresh-workspace download/build/package cycle (untested).

Never mark untested scenarios PASS. Do not add LICENSE inside the strict update ZIP. If owner publishes before end-to-end acceptance, explicitly state limitations in release notes.
