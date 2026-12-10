# Webhook make route leaks the make-job lock when job setup raises before the thread starts

**Status:** LANDED — ed9de7bc (2026-12-07, Luna; Claude verify: 9/9 new + 222 neighbouring webhook tests, 6 red on pre-fix, all 6 named mutants killed incl. finally and release-before-acquire)
**Priority:** P2
**Classified:** P2 by Neon (gemini-4-neon-medium), 2026-12-06 — 409 on every later make until a webhook restart; raised from P3 (operator accepted)
**Triage:** fix now → v1.49.0 (operator, groom 2026-12-06)
**Branch:** `k3d-manager-v1.49.0`
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-07 (E-live: two `fix-list` /k3dm makes in a row on the hub after hub-deploy; operator sitting 1)
**Prior art:** docs/plans/v1.6.0-bugfix-webhook-restart-orphan.md (0.717) — read, different root cause (restart orphans a running job; this is a lock never released because the job never started)

## What happened

Found by Neon's blind review of the A0a spec (`v149-p3-a0a-spec-neon`, 2026-12-06, finding 3), and confirmed by Claude
from the code at `d0e726ab` (read-only, m4).

In `POST /api/v1/make` (`bin/k3dm-webhook:3185-3219`) the handler calls `_MAKE_JOB_LOCK.acquire(blocking=False)`. It
then creates the job dir, writes `status`/`target`/`via`, may call `_start_bot_thread`, writes the routing files, and
calls `threading.Thread(target=_run_make_target, ...).start()`. The only release is in `_run_make_target`'s `finally`
(`scripts/lib/webhook/lifecycle.py:240`). If any step between the acquire and `Thread.start()` raises, the lock is never
released. Examples: an `OSError` writing the job dir (disk full, permissions), or a `RuntimeError` from `Thread.start()`.
Every later `/k3dm` make request then gets 409 "a /k3dm job is already running" until the webhook restarts.

Not observed live; the trigger needs a disk or thread-start failure. Workaround: restart the webhook
(`launchctl kickstart -k gui/$(id -u)/com.k3d-manager.webhook` on the hub). The Slack `/k3dm` acquire at
`bin/k3dm-webhook:993` was not checked for the same shape.

## Fix options (for triage)

- Wrap everything from the successful acquire through `Thread(...).start()` in `try/except BaseException: release; raise`.
  This is the shape A0a rev 2 specifies for the new quiet-lookup semaphore. Check the Slack path at `:993` for the same gap.
