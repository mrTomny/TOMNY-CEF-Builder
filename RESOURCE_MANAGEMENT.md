# Управление ресурсами / Resource management

[Русский](#русский) · [English](#english)

## Русский

Локальный прототип использует бюджет ЦП Windows Job Object и приоритет. Текущая конфигурация предусматривает четыре параллельные задачи, лимиты 25% и 50% испытывались. Лимит не ограничивает частоту и не гарантирует скорость; короткие интервалы измерения могут отличаться от интервалов контроля. Параллелизм и приоритет независимы. Не выводить число задач из процента ЦП.

Цель: количество задач, процессорное время, commit/working set ОЗУ, активное время/задержка диска, температура при надёжном поддерживаемом датчике, скользящая скорость. Трафик адаптера/диска считать общесистемным до атрибуции. Не выдумывать датчики. Тепловое управление добровольное, ограниченное, с безопасным отказом, гистерезисом и задержкой между изменениями.

Статичные индикаторы. Итог Siso динамичен, остаток = всего минус выполнено; накопленный прогресс приблизительный, успех только после проверки. Сравнивать одну ревизию и конфигурацию, а не только число задач. Соблюдать резерв ОЗУ/диска, без неявных перезапусков и автоматической очистки.

---

## English

Local prototype uses Windows Job Object CPU budgeting and priority controls. The current build was configured with four parallel jobs; reported 25% and 50% CPU budgets have been exercised during compilation. A CPU cap is not a clock limit or a guarantee of throughput; short sampling intervals can differ from enforcement windows. Parallelism and process priority are independent. Do not infer actual job count from CPU percentage.

Target: expose job count, CPU time, memory commit/working set, disk active time/latency, temperatures when a reliable supported sensor exists, and rolling task throughput. Show adapter/disk traffic as system-wide unless attributed to the build. No fabricated sensor values. Thermal controls should be opt-in, bounded and fail safely; hysteresis and cooldown to prevent oscillation.

Keep progress static. Siso totals change; estimate remaining as total minus completed, report cumulative estimates as approximate and only mark success after verified completion. Measure against the same revision/configuration, not task count alone. Respect RAM/disk reserves; avoid implicit job restarts. No automatic cleanup.
