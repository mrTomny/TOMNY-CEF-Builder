# User guide — preview

This repository does not yet contain an installable Builder. The following describes the local prototype and planned workflow.

Current local controls: start/continue an existing build, pause, view logs, select CPU budget and priority, monitor per-attempt progress and disk/network activity. Closing the monitor is intended not to stop compilation. Use the installed controller; do not run a new copy against the same workspace.

The prepared Safe Builder Preview adds a dark UI, estimated cumulative progress and future-build plans. It must be installed only while the worker is stopped after verifying its expected controller hash and backups. Do not install both it and the superseded Cumulative Progress patch. Future plans do not apply to the current build. Windows acceptance is pending.

Target workflow: choose version → select workspace/output → diagnose prerequisites → download → compile → package → verify. These generic operations are not yet available. On error, save the exact error and context, correct the cause, resume without cleaning. Notify the owner of unexpected state.
