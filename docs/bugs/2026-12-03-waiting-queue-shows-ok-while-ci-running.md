# `bin/k3dm-waiting` prints `ok` under ci while the release head's checks are still running

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** c33c69c6 (v1.48.0 plan 4, operator waiting queue)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Neon)
**Waiting on:** operator decision — since 2026-12-03
**Prior art:** exact-slug scan: none; name scan "waiting": promote-waiting docs, different component — none above threshold

## What happened

m4, 2026-12-03, E2 live run of plan 4 right after landing: `bin/k3dm-waiting` printed `ci:` / `- ok` while all seven
check-runs on the release head `d8cab4ae` were `queued`/`in_progress`. `ci()` returns `status: ok` for every overall state
except `failure` (`scripts/lib/waiting_queue.py:84-85`) and `render()` prints the status, so "running" and "pending" read
as green. The spec (M1) only defined the red case.

## Fix options (for triage)

1. Return the overall state (`success`, `running`, `none`) and render `green`, `running (N checks)` or `no checks`.
2. Leave it; the queue lists only what waits on the operator, and running CI does not.
