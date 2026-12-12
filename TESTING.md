# Тестирование / Testing

[Русский](#русский) · [English](#english)

## Русский

### Зафиксированные результаты
- RC4: 20/20 пользовательских проверок владельца.
- 0.1.0 до GPL-интеграции: 10/10 Windows Sandbox.
- GPL-интеграция: 13/13 на Windows.
- Повторная проверка присланного лицензированного комплекта: SHA-256 4/4, совпадение исходников и дистрибутива 30/30, offline Python 20/20 (Linux, без сети).

Это результаты определённых сценариев, не гарантия всех функций. Повторный запуск полного лицензированного ZIP на чистой Windows, полная компиляция новой среды и реальное RC4 → 0.1.0 через GitHub ещё не подтверждены.

### Воспроизведение после импорта
```powershell
python .\release-tools\tests\test_first_run.py .\scripts\TOMNY-CEF-SourceManager.py
```
Windows-тесты патча требуют соответствующей установленной версии и изоляции; не запускать установку поверх готовой среды без предусловий. Проверять сбои сети, пути, блокировки, паузу, ресурсы, обновление/откат, чистую Windows. Записывать дату, среду, команду, результат, пропуски и обезличенный журнал.

---

## English

### Recorded evidence
- RC4: 20/20 owner-reported acceptance checks.
- 0.1.0 before GPL integration: 10/10 Windows Sandbox checks.
- GPL integration: 13/13 on Windows.
- Independent recheck of the supplied licensed kit: SHA-256 4/4, source/distribution parity 30/30, offline Python 20/20 (Linux, no network).

These are specific scenario results, not a guarantee of all functionality. A fresh Windows run of the final licensed ZIP, a complete new-workspace compilation and a live RC4 → 0.1.0 GitHub update are not yet confirmed.

### Reproduce after import
```powershell
python .\release-tools\tests\test_first_run.py .\scripts\TOMNY-CEF-SourceManager.py
```
Windows patch tests require the matching installed version and isolation; never install over a prepared workspace without preconditions. Validate network failures, paths, locks, pause, resources, update/rollback and clean Windows. Record date, environment, commands, results, skips and sanitized logs.
