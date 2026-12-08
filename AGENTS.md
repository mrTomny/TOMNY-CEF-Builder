# Agent instructions — TOMNY CEF Builder

- Treat the active local compilation as protected; do not clean, move, reset, sync, switch revisions or stop it without explicit approval. This repository is separate from the active build.
- Read README, ARCHITECTURE, BUILD, TESTING and RELEASE_CHECKLIST before changes. Keep documentation aligned with demonstrated behavior; label planned, untested and blocked features.
- Prefer small reviewable changes, backups, revision/sha preconditions and fail-closed validation. Preserve existing files and user changes; never force-push or bypass safety checks.
- Keep secrets, credentials, user profiles, personal paths, raw logs, upstream worktrees, caches and compiled artifacts out of Git. No unreviewed binary uploads.
- Preserve upstream notices and licenses; do not choose a license, publish a release or make a private repo public without owner approval.
- Test in isolated workspaces; report commands, environment, pass/fail/skips and unverified Windows behavior. Never invent test results.
- UI/planner changes must not alter worker commands, state or effective configuration; changes affecting execution require explicit review.
