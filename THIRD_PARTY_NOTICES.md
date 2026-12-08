# Сторонние компоненты / Third-party notices

[Русский](#русский) · [English](#english)

## Русский

Перечень для будущей проверки, не полный комплект лицензионных уведомлений.

- CEF: https://github.com/chromiumembedded/cef — сохранять исходную лицензию и уведомления.
- Chromium: https://chromium.googlesource.com/chromium/src/ — компоненты имеют отдельные лицензии; собирать уведомления для фактически распространяемых артефактов.
- depot_tools: https://chromium.googlesource.com/chromium/tools/depot_tools/ — проверить условия при распространении инструментов.
- Visual Studio / Windows SDK / runtime Microsoft: проверить правила распространения; возможность установки не означает право распространять.
- PowerShell и .NET/Windows Forms: зафиксировать зависимости и условия; не включать системные бинарные файлы по умолчанию.

Для каждой зависимости записать название, версию, источник, лицензию, обязательные уведомления, артефакты и решение проверки. Сохранять оригинальные уведомления. Бинарные файлы этим документом не одобрены.

---

## English

This is a tracking document, not a complete redistribution notice.

- CEF: https://github.com/chromiumembedded/cef — upstream license and notices must be retained as required.
- Chromium: https://chromium.googlesource.com/chromium/src/ — many components have independent licenses; collect notices from the exact shipped artifacts.
- depot_tools: https://chromium.googlesource.com/chromium/tools/depot_tools/ — verify terms if redistributing any tooling.
- Microsoft Visual Studio / Windows SDK / runtime components: review applicable redistribution terms; installation availability is not redistribution permission.
- PowerShell and .NET/Windows Forms: record dependencies and terms for any redistributed components. Do not bundle system binaries by default.

For every shipped dependency record name, exact version, source, license, applicable notice text, artifacts and review decision. Preserve original upstream notices. No binaries are approved by this document.
