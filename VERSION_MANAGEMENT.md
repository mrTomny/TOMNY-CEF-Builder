# Управление версиями / Version management

[Русский](#русский) · [English](#english)

## Русский

Менеджер исходников получает список веток CEF, отображает поколения Chromium и проверяет официальные закреплённые ревизии. Повторы и резервные HTTPS-транспорты применяются при временных ошибках; TLS не отключается. Кэш поколений справочный и не заменяет проверку совместимости.

Автоматическая подготовка в 0.1.0 ограничена CEF 8127 / Chromium 158.0.8127.108:
- CEF: 89004482e7003e635a6178275ac8c294c1512103
- Chromium: 5ff9b21a37fbc784561076fb23670ae4694bb605
- depot_tools: 132599ebbd8d22d1b1bd5ea703a6d3bc493edd71

Новая папка отдельно от существующих исходников; конфигурация публикуется после подготовки инструментов. Реестр хранится в профиле Windows, удаление записи не удаляет файлы. Наличие других веток не означает поддержку автоматической подготовки. Не переносить патчи движка автоматически. CEF 160 не входит в текущую приёмку.

---

## English

Source Manager lists CEF branches, displays Chromium milestones and validates official pinned revisions. Retries and alternate HTTPS transports handle transient failures; TLS remains enabled. The milestone cache is informational, not a replacement for compatibility checks.

Automatic bootstrap in 0.1.0 is restricted to CEF 8127 / Chromium 158.0.8127.108:
- CEF: 89004482e7003e635a6178275ac8c294c1512103
- Chromium: 5ff9b21a37fbc784561076fb23670ae4694bb605
- depot_tools: 132599ebbd8d22d1b1bd5ea703a6d3bc493edd71

Use a new folder separate from existing source trees; configuration is published after tooling setup. The registry lives in the Windows profile; removing a record does not delete files. Listing other branches does not imply automatic bootstrap support. Do not transfer engine patches automatically. CEF 160 is outside current acceptance.
