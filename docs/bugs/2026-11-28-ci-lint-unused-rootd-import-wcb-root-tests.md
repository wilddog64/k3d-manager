# Release-branch CI lint red: unused `import rootd` in wcb capture root tests

**Status:** LANDED — `1e6d7428` + `496a72cc` 2026-11-29 (lint-python red 2× F401 pre-fix → clean; 197 capture tests pass on M4)
**Priority:** P2 (release-branch CI lint job red; no runtime impact; blocks a green release PR)
**Introduced by:** `5b1f731e` (wcb Luna fix, landed by Claude 2026-11-28)
**Should have been caught by:** deploy step
**Introducing change reviewed:** no
**Waiting on:** live check — since 2026-11-29 (release-branch CI `lint` and pytest green on the pushed SHA)
**Prior art:** exact-slug glob none; `make find-similar-docs` not run (M4 under memory pressure)

## What happened

CI run on `de5e8d08` (2026-11-29 04:12 UTC), job `lint`, step "Lint Python (pyflakes)":
`F401 'rootd' imported but unused` at `scripts/tests/bin/test_wcb_capture_root.py:189` and `:215` (function-local
`import rootd` in `test_K_N1_poll_refusal_keeps_daemon_and_processes_next_request` and
`test_K_M12_run_keeps_fatal_errors_fatal`). `make lint-python` reproduces it locally.

## Why it escaped

The land ran the six capture suites and the fast gate; the fast gate checks changed files with per-type checks but
does not run `make lint-python` (pyflakes/ruff F401), and Claude did not run it before landing. CI caught it after push.

## Fix

Remove the two unused function-local imports (or use them if a test meant to reference `rootd.RequestRefused`).
Spec: `docs/plans/v1.47.0-fix-wcb-root-test-unused-import.md`.

## Follow-up (process)

Run `make lint-python` in the verification step before every land that touches Python (until the fast gate runs it).
