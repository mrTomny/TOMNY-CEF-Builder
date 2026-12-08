# Контроль релиза / Release checklist

[Русский](#русский) · [English](#english)

## Русский

Все пункты открыты до появления доказательств. Приватный Preview не является публичным релизом.

- [ ] Версия/тег, коммит и рабочее дерево проверены.
- [ ] Записано происхождение upstream, инструментов и конфигурация.
- [ ] Нет секретов, личных путей и несогласованных ресурсов.
- [ ] Автотесты пройдены; ошибки и пропуски зафиксированы.
- [ ] Приёмка чистой Windows x64 пройдена; среда и журналы записаны.
- [ ] Пауза/возобновление, закрытие UI, восстановление после сбоя и лимиты проверены в одноразовом пространстве.
- [ ] Изоляция версий/путей, установка и откат проверены без изменения чужих пространств.
- [ ] Реальный сквозной цикл загрузки, сборки и упаковки проверен для поддерживаемых версий.
- [ ] Состав файлов и уведомления проверены; лицензия и распространение согласованы владельцем.
- [ ] SHA256SUMS и манифест созданы и независимо проверены.
- [ ] Примечания релиза отражают ограничения, нет неподтверждённых заявлений о скорости/безопасности.
- [ ] Владелец согласовал публикацию и изменение приватности.

Отметки одинаковых проверок в двух языковых разделах синхронизируются.

---

## English

All unchecked until evidence is attached. Private preview is not a public release.

- [ ] Exact version/tag and source commit recorded; working tree reviewed.
- [ ] Upstream/toolchain provenance and build configuration recorded.
- [ ] No secrets, personal paths or unapproved assets in source or package.
- [ ] Automated tests pass; failures/skips explicitly documented.
- [ ] Clean Windows x64 acceptance passes; logs and environment recorded.
- [ ] Pause/resume, UI close, crash recovery and limits validated in disposable workspace.
- [ ] Version/path isolation and installer/rollback tested; no mutation of unrelated workspace.
- [ ] Real end-to-end download/build/package validated for supported versions.
- [ ] Exact shipped files and third-party notices reviewed; owner approves project license and redistribution.
- [ ] SHA256SUMS and manifest generated and independently checked.
- [ ] Release notes accurately describe limitations; no unsupported performance/security claims.
- [ ] Owner approves publishing and visibility change.

Synchronize completion of the same checks in both language sections.
