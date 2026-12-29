# Some dispatcher tests wait a fixed time and fail on a busy machine

**Status:** OPEN
**Priority:** P3 (test only)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Test-only flakiness from fixed sleeps under load; production code is unaffected and tests pass when run alone."
**Severity:** Low
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-24
**Prior art:** `docs/bugs/2026-12-23-papercut-pull-test-stops-its-helper-too-early.md` (same kind, another test). `make find-similar-docs` could not run (the Keychain is locked on the m4).

## Symptom

Seen 2026-12-24 on the m4 with several test files at a time. Each test passes 3 of 3 times alone, on old and new code.

| Test | What it waits for |
|---|---|
| `codex_dispatch_worker.bats` 1 | the stub sleeps 5 s, the test looks after 6 s |
| `codex_dispatch_metrics.bats` 4 | the lock is gone after 1.2 s |
| `codex_dispatch_project_spec.bats` T6, T7 | the worker has ended after 2 s; the file has its own `dispatch` |
| `test_dispatch_metrics.py::test_agy_quota_timeout_kills_process_group` | the stub writes its process id before the time limit |

It stopped two landings and can turn CI red for no real reason.

## Done already

The shared helper `scripts/tests/bin/codex_dispatch_helpers.bash` waits until the stub workers have ended (batch 3b). That covers about 100 fixed seconds in the other files.

## Fix (proposal)

Wait for the state itself (the `exit` file, the lock, the process id file) with an upper limit of 10 s, not for a fixed time. Then remove the fixed `sleep 1` lines, which also makes the suites faster.
