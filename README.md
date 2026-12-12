# TOMNY CEF Builder

[Русский](#русский) · [English](#english)

## Русский

**Разработчик создаёт. Builder собирает.**

Графический менеджер подготовки и сборки Chromium Embedded Framework (CEF) от TOMNY Labs. Windows x64, переносимый комплект, GPL-3.0-only.

### 0.1.0
Функциональность принята владельцем; первый запуск финальной версии до интеграции лицензии прошёл Windows Sandbox (10/10), интеграция GPL — 13/13 на Windows. Релизный комплект сформирован. Публикация и проверка сетевого обновления ещё впереди.

- Выбор и проверка совместимых ревизий, подготовка отдельной рабочей среды.
- Реестр рабочих сред, выбор при запуске, независимые настройки.
- Управление загрузкой, подготовкой, компиляцией, паузой и продолжением.
- Лимит ЦП, параллелизм, приоритет, мониторинг, журналы, GN-диагностика.
- Инструменты упаковки SDK/Runtime, проверки целостности и запуска.
- Проверка обновлений, SHA-256, подтверждение установки и откат.
- Полный текст GPL v3 в окне «О программе».

### Установка
После публикации скачайте [релиз v0.1.0](https://github.com/mrTomny/TOMNY-CEF-Builder/releases/tag/v0.1.0), проверьте SHA256SUMS.txt, распакуйте TOMNY-CEF-Builder-win-x64.zip целиком и запустите TOMNY CEF Builder.exe. EXE неподписан. Не отделяйте его от scripts. Первый запуск не требует готового Chromium. Для сборки движка нужны отдельные инструменты.

### Ограничения
Автоматическая подготовка ограничена CEF 8127 / Chromium 158.0.8127.108. Другие ветки доступны справочно; полный цикл загрузки и компиляции новой среды и реальное обновление через GitHub пока не испытаны. Это не готовый движок и не браузер. Локальные патчи движка не переносятся автоматически. 

Точные исходники выпуска находятся в scripts, инструменты сборки и экспорта — в release-tools, документация комплекта — в documentation. Соответствующие исходники также поставляются отдельным архивом. [Сборка](BUILD.md) · [Руководство](USER_GUIDE.md) · [Проверки](TESTING.md) · [Лицензия](LICENSE) · [Уведомления](NOTICE).

Движок TOMNY CEF — отдельный проект; GPL Builder не перелицензирует CEF, Chromium или сторонние инструменты.

---

## English

**Developers create. Builder builds.**

A graphical manager for preparing and building Chromium Embedded Framework (CEF), by TOMNY Labs. Windows x64, portable package, GPL-3.0-only.

### 0.1.0
Owner acceptance completed; the final build before license integration passed Windows Sandbox first-run acceptance (10/10), and GPL integration passed 13/13 on Windows. Release assets are prepared. Publication and a live network update test are pending.

- Compatible revision discovery and validation, isolated workspace bootstrap.
- Persistent workspace registry, startup selection and independent settings.
- Download, prepare, compile, pause and resume controls.
- CPU budget, parallel jobs, priority, monitoring, logs and GN diagnostics.
- SDK/Runtime packaging, integrity and launch checks.
- Update checks, SHA-256 verification, installation confirmation and rollback.
- Full offline GPL v3 text in About.

### Installation
Once published, download [release v0.1.0](https://github.com/mrTomny/TOMNY-CEF-Builder/releases/tag/v0.1.0), verify SHA256SUMS.txt, extract all of TOMNY-CEF-Builder-win-x64.zip and launch TOMNY CEF Builder.exe. The executable is unsigned. Keep scripts beside it. First-run UI requires no prepared Chromium tree; building the engine needs separate tooling.

### Limitations
Automatic bootstrap is restricted to CEF 8127 / Chromium 158.0.8127.108. Other branches are informational; full download and compilation from a fresh workspace and a live GitHub update remain untested. This is not a ready-made engine or browser. Local engine patches are not automatically transferred.

Exact release source is in scripts, build and export tools in release-tools, and package documentation in documentation. Corresponding source also ships as a separate archive. [Build](BUILD.md) · [User guide](USER_GUIDE.md) · [Testing](TESTING.md) · [License](LICENSE) · [Notice](NOTICE).

TOMNY CEF is a separate project; the Builder GPL does not relicense CEF, Chromium or third-party tools.

## Документация / Documentation

| Русский | English |
|---|---|
| [Архитектура](ARCHITECTURE.md#русский) | [Architecture](ARCHITECTURE.md#english) |
| [Сборка](BUILD.md#русский) | [Build](BUILD.md#english) |
| [Инструкции для агентов](AGENTS.md#русский) | [Agent instructions](AGENTS.md#english) |
| [История изменений](CHANGELOG.md#русский) | [Changelog](CHANGELOG.md#english) |
| [Участие](CONTRIBUTING.md#русский) | [Contributing](CONTRIBUTING.md#english) |
| [Лицензирование](LICENSE_REVIEW.md#русский) | [License review](LICENSE_REVIEW.md#english) |
| [Релиз](RELEASE_CHECKLIST.md#русский) | [Release checklist](RELEASE_CHECKLIST.md#english) |
| [Ресурсы](RESOURCE_MANAGEMENT.md#русский) | [Resource management](RESOURCE_MANAGEMENT.md#english) |
| [Дорожная карта](ROADMAP.md#русский) | [Roadmap](ROADMAP.md#english) |
| [Безопасность](SECURITY.md#русский) | [Security](SECURITY.md#english) |
| [Тестирование](TESTING.md#русский) | [Testing](TESTING.md#english) |
| [Сторонние компоненты](THIRD_PARTY_NOTICES.md#русский) | [Third-party notices](THIRD_PARTY_NOTICES.md#english) |
| [Руководство](USER_GUIDE.md#русский) | [User guide](USER_GUIDE.md#english) |
| [Версии](VERSION_MANAGEMENT.md#русский) | [Version management](VERSION_MANAGEMENT.md#english) |
| [Примечания релиза](RELEASE_NOTES.md#русский) | [Release notes](RELEASE_NOTES.md#english) |

Русский и английский равноправны. / Russian and English have equal standing.
