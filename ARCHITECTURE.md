# Architecture

## Current local architecture (reported, not yet imported)
PowerShell controller → Windows Forms UI → worker / Windows Job Object → pinned upstream CEF tooling → Chromium/Siso. State and logs are local. A separate notification monitor is available as an unvalidated add-on.

## Target boundaries
- UI: display immutable status snapshots; commands through controller only.
- Planner: resolves desired revision and directories into a proposed plan; never changes active configuration.
- Workspace registry: one immutable revision/toolchain/configuration identity per workspace; distinct locks, state and logs.
- Executor: download, prepare, compile, package, verify as explicit stages with persisted outcomes. Only one writer per workspace.
- Resource governor: CPU cap, priority and parallelism as separate controls. Restart-required changes must be explicit; disk and thermal telemetry are future work.
- Release inventory: validated archives, manifests and hashes; no raw output directories treated as releases.

## Invariants
Closing the UI must not stop the worker. Resume uses existing output. No implicit clean, migration, environment installation, version switch or upstream patch application. Failed/stale state must be distinguished from running state. Avoid path traversal and unsafe shell interpolation; redact secrets and local personal paths from exported logs.
