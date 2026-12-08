# Управление версиями / Version management

[Русский](#русский) · [English](#english)

## Русский

Обнаружение ревизий через официальные метаданные CEF и Git refs upstream планируется. Отображаемая версия должна однозначно разрешаться в неизменяемый коммит CEF, совместимую ревизию Chromium, ревизию depot_tools, требования к инструментам и эффективную конфигурацию. Не угадывать по major-номеру.

Планы отделены от активного состояния. Подготовленный планировщик принимает ревизию/каталоги вручную, но не скачивает и не меняет активную сборку. Проверять пути и пересечения с защищёнными пространствами, различать вывод и кеш. Повторно использовать кеш только при корректности и совместимости.

Идентичность пространства включает ревизии, архитектуру, конфигурацию, патчи и отпечаток инструментов. Блокировать конкурентную запись. Не применять локаль/MIDL автоматически к другим ревизиям. Смена версии — новое или явно выбранное изолированное пространство, без скрытого checkout.

---

## English

Discovery from official CEF metadata and upstream Git refs is planned. A display version must resolve to immutable CEF commit, compatible Chromium revision, depot_tools revision, toolchain requirements and effective configuration; never guess compatibility from major version alone.

Plans are separate from live state. The prepared planner allows manual revision and directories but does not download or change active builds. Validate paths, reject overlap with protected workspaces and distinguish output/cache roots. Cache reuse must preserve correctness and toolchain compatibility.

Workspace identity includes source revisions, architecture, configuration, patch set and toolchain fingerprint. Lock each workspace against concurrent writers. Do not automatically apply existing locale/MIDL workarounds to unrelated revisions. Version changes create or explicitly select isolated workspaces; no silent checkout in an active build.
