# Testing

## Evidence status
Local first-build progress has been reported; no test results or executable artifacts have been imported here. Windows acceptance and public release remain pending.

## Required tests
- Unit: progress parser with dynamic totals, skipped tasks, restarts, malformed logs, failed exits and success markers.
- Unit: path validation, workspace locks, planner isolation, revision resolution, resource settings and state transitions.
- Integration: synthetic worker, CPU/priority change, pause/resume, notification deduplication, closing/reopening UI, installer rollback.
- Acceptance: fresh Windows, missing prerequisites, interrupted download, real incremental compile and packaging.

Test record: date, commit, environment, command, expected result, actual result, pass/fail/skip, log reference. Never count an unexecuted test as PASS. Do not use the active production workspace for destructive tests.
