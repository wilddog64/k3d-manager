# wcb-capture: c5-exit exits 3 before writing done-c5-exit, so browser-up waits the full hour

**Status:** LANDED — fix `5b1f731e` (plan `docs/plans/wcb-fix-luna-kit-flow.md`, 2026-11-28); live check at the next sitting (K-E4)
**Priority:** P2 (workaround: operator types `result accepted` in window 2 after `exit 3`)
**Introduced by:** `7d51ca09` (capture kit a1)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (both)
**Waiting on:** live check — since 2026-11-28
**Fix commit:** 5b1f731e
**Prior art:** `make find-similar-docs` (n/a: vector store unavailable; exact-slug glob none) — none above threshold

## What happened (operator, sitting 2, 2026-11-28)

c5-exit recorded `prev c5 other` / `exit 3` at 15:59, then window 2 kept waiting. Earlier, an unattended run had
already burned c5 and c5-exit to `not run` by the 1 h timeout. Operator ended the round with `result accepted`.

## Cause

`scripts/lib/wcb_capture/recorder.py:160-161` returns 3 for c5-exit before the done-marker code (`:194-198`);
`supervisor.py:152-157` ends a round only on `done-*`, `abandoned-*` or a typed command. Unit tests checked the recorder
output and the supervisor advance separately; none checks every profile produces the signal the supervisor waits for.

## Fix direction

Write `done-c5-exit` (or a distinct `exited-c5-exit` marker the supervisor accepts) before exiting 3; add a test that
every profile in the browser sequence ends with a marker the supervisor recognises.
