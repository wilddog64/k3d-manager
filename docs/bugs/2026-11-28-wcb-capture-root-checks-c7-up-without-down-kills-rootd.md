# wcb-capture: root-checks asks for up-c7 while the c13 sshd is up, and rootd exits instead of refusing the request

**Status:** LANDED — fix `5b1f731e` (plan `docs/plans/wcb-fix-luna-kit-flow.md`, 2026-11-28); live check at the next sitting (K-E4)
**Priority:** P2 (c7 cannot be captured; C13 unaffected; workaround: none in the kit, a fix is small)
**Introduced by:** `7d51ca09` (capture kit a1)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (both)
**Waiting on:** live check — since 2026-11-28
**Fix commit:** 5b1f731e
**Prior art:** `make find-similar-docs` (n/a: vector store unavailable; exact-slug glob none) — none above threshold

## What happened (operator, m4-air, sitting 3, 2026-11-28 17:28 PST)

`root-checks` finished C13 (swap back to CA-1 logged `c13 pid before 27979 after 27979`), then submitted `up-c7`
with the c13 sshd still running. rootd raised `ValueError('daemon already running')` (`rootd.py:268-269`), its
`finally` ran `down()` and logged `exit error`; window 1 printed `driver refused: daemon already running`. Window 2:
`c7 exit=255` (no sshd). Requests `0029-up-c7`, `0030-install-c7-key`, `0031-down` were never acted on.

## Causes

1. `scripts/lib/wcb_capture/rootchecks.py:72-74` submits `up-c7` straight after `c13()` with no `down` (and no wait
   for `down`).
2. `rootd.py` `run()` lets any exception from `act()` end the daemon; one bad request kills the session instead of
   being logged as refused.
3. Minor: `c13()` waits for `'up c13-ca2'` / a second `'up c13-ca1'`, but a running-daemon switch logs only
   `c13 pid before … after …` (`rootd.py:261-263`), and the first `up c13-ca1` line already matches; check `_wait`.

## Fix direction

root-checks submits `down` and waits for it between C13 and c7; rootd logs `<verb> refused <reason>` and keeps polling
on a ValueError from `act()`; tests drive the real `act()` loop with root-checks' request order (stub rootd hid it).
Rerun c7 only after the fix.
