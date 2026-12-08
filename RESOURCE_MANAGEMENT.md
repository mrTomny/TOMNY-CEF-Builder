# Resource management

Local prototype uses Windows Job Object CPU budgeting and priority controls. The current build was configured with four parallel jobs; reported 25% and 50% CPU budgets have been exercised during compilation. A CPU cap is not a clock limit or a guarantee of throughput; short sampling intervals can differ from enforcement windows. Parallelism and process priority are independent. Do not infer actual job count from CPU percentage.

Target: expose job count, CPU time, memory commit/working set, disk active time/latency, temperatures when a reliable supported sensor exists, and rolling task throughput. Show adapter/disk traffic as system-wide unless attributed to the build. No fabricated sensor values. Thermal controls should be opt-in, bounded and fail safely; hysteresis and cooldown to prevent oscillation.

Keep progress static. Siso totals change; estimate remaining as total minus completed, report cumulative estimates as approximate and only mark success after verified completion. Measure against the same revision/configuration, not task count alone. Respect RAM/disk reserves; avoid implicit job restarts. No automatic cleanup.
