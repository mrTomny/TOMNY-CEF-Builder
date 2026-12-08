# TOMNY CEF Builder

[Русский](#русский) · [English](#english)

## Русский

Графический инструмент управления сборкой CEF от TOMNY LABS. [English](#english).

### Состояние
На 08.12.2026 локальный прототип PowerShell/WinForms управляет первой сборкой Windows x64: ограничение ЦП, приоритет, журналы, мониторинг и управление остановкой/возобновлением. Тёмный интерфейс, накопленный прогресс и планирование будущих сборок подготовлены отдельным патчем, но ещё не установлены на активную сборку. Исходники сборщика пока не импортированы в этот репозиторий.

### Цель
Выбор версии CEF, каталогов исходников и дистрибутивов; диагностика среды; загрузка, компиляция, упаковка и проверка. Автоматизация этих этапов для произвольных версий пока не завершена.

[Руководство](USER_GUIDE.md) · [Архитектура](ARCHITECTURE.md) · [Дорожная карта](ROADMAP.md). Движок: [TOMNY CEF](https://github.com/mrTomny/TOMNY-CEF).

Лицензирование рассматривается. Публичного релиза пока нет.

---

## English

A resource-aware graphical build manager for Chromium Embedded Framework by TOMNY LABS.

[Русская версия](README_RU.md) · [User guide](USER_GUIDE.md) · [Roadmap](ROADMAP.md)

**Status: private development preview, 2026-12-08.** The current PowerShell / Windows Forms controller is being exercised on a real Windows x64 build. Source code and downloadable Builder releases are not yet imported into this repository.

Current local prototype: background builds, CPU budget and priority, progress monitoring, pause/resume controls, diagnostics and logs. The separate notification add-on and combined dark UI / cumulative progress / future-build planner patch require local validation; the combined patch is not installed on the active build.

Target: choose a compatible CEF revision, select a workspace and output directory, check prerequisites, download, compile, package and validate without monopolizing a desktop PC. Multi-version orchestration and automated packaging are planned, not operational claims.

The companion [TOMNY CEF](https://github.com/mrTomny/TOMNY-CEF) repository owns engine-specific patches and binary distributions. Builder must work independently of Genesis and never silently modify an active workspace.

See [architecture](ARCHITECTURE.md), [resource management](RESOURCE_MANAGEMENT.md), [version management](VERSION_MANAGEMENT.md) and [release checklist](RELEASE_CHECKLIST.md). Licensing decision pending.

## Документация / Documentation

| Русский | English |
|---|---|
| [Архитектура](ARCHITECTURE.md#русский) | [Architecture](ARCHITECTURE.md#english) |
| [Сборка](BUILD.md#русский) | [Build](BUILD.md#english) |
| [Инструкции для агентов](AGENTS.md#русский) | [Agent instructions](AGENTS.md#english) |
| [История изменений](CHANGELOG.md#русский) | [Changelog](CHANGELOG.md#english) |
| [Участие в разработке](CONTRIBUTING.md#русский) | [Contributing](CONTRIBUTING.md#english) |
| [Проверка лицензий](LICENSE_REVIEW.md#русский) | [License review](LICENSE_REVIEW.md#english) |
| [Контроль релиза](RELEASE_CHECKLIST.md#русский) | [Release checklist](RELEASE_CHECKLIST.md#english) |
| [Дорожная карта](ROADMAP.md#русский) | [Roadmap](ROADMAP.md#english) |
| [Безопасность](SECURITY.md#русский) | [Security](SECURITY.md#english) |
| [Тестирование](TESTING.md#русский) | [Testing](TESTING.md#english) |
| [Сторонние компоненты](THIRD_PARTY_NOTICES.md#русский) | [Third-party notices](THIRD_PARTY_NOTICES.md#english) |
| [Управление ресурсами](RESOURCE_MANAGEMENT.md#русский) | [Resource management](RESOURCE_MANAGEMENT.md#english) |
| [Управление версиями](VERSION_MANAGEMENT.md#русский) | [Version management](VERSION_MANAGEMENT.md#english) |
| [Руководство пользователя](USER_GUIDE.md#русский) | [User guide](USER_GUIDE.md#english) |

**Языки / Languages:** RU и EN равноправны; обновлять оба раздела одновременно. / Russian and English have equal standing; update both sections together.
