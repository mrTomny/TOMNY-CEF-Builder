# Инструкции для агентов / Agent instructions

[Русский](#русский) · [English](#english)

## Русский

- Защищать текущую локальную компиляцию: не очищать, не перемещать, не сбрасывать, не синхронизировать, не менять ревизию и не останавливать без явного согласия. Репозиторий отделён от сборки.
- Перед изменениями прочитать README, ARCHITECTURE, BUILD, TESTING, RELEASE_CHECKLIST. Отмечать планы, непроверенные и заблокированные функции.
- Небольшие проверяемые изменения, резервные копии, предусловия ревизии/SHA, безопасный отказ. Сохранять файлы пользователя; без force-push и обхода проверок.
- Не хранить в Git секреты, учётные данные, профили, личные пути, необработанные журналы, деревья upstream, кеши, результаты компиляции. Без непроверенных бинарных загрузок.
- Сохранять лицензии и уведомления upstream. Не выбирать лицензию, не публиковать релиз и не менять приватность без согласия владельца.
- Тестировать изолированно; сообщать команды, среду, PASS/FAIL/SKIP и непроверенное поведение Windows. Не выдумывать результаты.
- UI/планировщик не меняют команды worker, состояние или эффективную конфигурацию; изменения исполнения требуют явной проверки.
- Русский и английский равноправны: обновлять оба раздела в одном коммите. Команды, технические идентификаторы и форматы данных не переводить.

---

## English

- Treat the active local compilation as protected; do not clean, move, reset, sync, switch revisions or stop it without explicit approval. This repository is separate from the active build.
- Read README, ARCHITECTURE, BUILD, TESTING and RELEASE_CHECKLIST before changes. Keep documentation aligned with demonstrated behavior; label planned, untested and blocked features.
- Prefer small reviewable changes, backups, revision/sha preconditions and fail-closed validation. Preserve existing files and user changes; never force-push or bypass safety checks.
- Keep secrets, credentials, user profiles, personal paths, raw logs, upstream worktrees, caches and compiled artifacts out of Git. No unreviewed binary uploads.
- Preserve upstream notices and licenses; do not choose a license, publish a release or make a private repo public without owner approval.
- Test in isolated workspaces; report commands, environment, pass/fail/skips and unverified Windows behavior. Never invent test results.
- UI/planner changes must not alter worker commands, state or effective configuration; changes affecting execution require explicit review.

- Russian and English have equal standing. Update both sections in the same commit. Keep technical identifiers, commands and data formats unchanged.
