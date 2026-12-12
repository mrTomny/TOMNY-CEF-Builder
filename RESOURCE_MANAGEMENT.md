# Управление ресурсами / Resource management

[Русский](#русский) · [English](#english)

## Русский

CPU-бюджет Windows Job Object, приоритет и число параллельных задач — независимые настройки. Пресеты и ручной выбор; число задач вступает в силу при следующей попытке, при превышении логических ЦП требуется предупреждение. Лимит не является целевой загрузкой, ограничением частоты или гарантией скорости. Сохранённая политика наследуется новой средой; существующие конфигурации не меняются автоматически.

Фоновый мониторинг снижает нагрузку UI; при недоступности отображаются последние снимки. Сетевой адаптер выбирается отдельно, его трафик общесистемный. Прогресс Siso и суммарное время имеют ограничения, особенно при старой истории и линковке. Учитывать резервы диска/памяти. Не выполнять неявную очистку или перезапуск. Автоматический тепловой регулятор не заявлен как реализованный.

---

## English

Windows Job Object CPU budget, process priority and parallel job count are independent settings. Presets and manual selection; job count applies on the next attempt, with a warning above logical CPU count. CPU budget is not target utilization, a clock limit or a throughput guarantee. New workspaces inherit saved policy; existing configuration is not changed automatically.

Background polling reduces UI load; last snapshots are displayed when monitoring is unavailable. Network adapter selection is separate and its traffic is system-wide. Siso progress and cumulative timing have limitations, especially for old history and linking. Respect disk/RAM reserves. No implicit cleanup or restart. Automated thermal regulation is not claimed as implemented.
