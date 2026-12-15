# m4 dispatch stall-watch: every Slack notice fails `404 no_service`; stalls are detected but never reported

**Status:** VERIFIED — the m4 Keychain item was replaced 2026-11-17T03:14:32Z, three minutes after the last failed notice
**Priority:** P2 (alerting silently degraded; a stalled dispatch on m4 is logged but the operator is never told)
**Introduced by:** unknown (the m4 Keychain item `k3dm-slack-webhook` holds a URL Slack rejects; first seen 2026-11-17)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** none needed, already fixed (corrected 2026-12-13)
**Prior art:** `docs/bugs/2026-11-06-hermes-slack-webhook-item-still-holds-revoked-url.md` (manual) — same `no_service` reply on the hub's item; `docs/bugs/2026-11-14-dispatch-stall-a-detector.md` (manual) — the detector this notice belongs to; `make find-similar-docs` not run

## What

`~/.local/share/k3d-manager/logs/dispatch-stall-watch.log` on m4-air (agent `com.k3d-manager.dispatch-stall-watch`
loaded, `StartInterval` 300) has four lines, the last written 2026-11-16 19:11 PST:

```
Slack summary post failed: HTTP 404 no_service
[stall-watch] notice failed: /Users/cliang/.local/share/k3d-manager/worktrees/v1.44.1/e8-toy-stall.run/stall-20261117T030605Z
```

(twice). That run is the stall detector's live check E8 (`docs/bugs/2026-11-14-dispatch-stall-a-detector.md`,
LIVE-VERIFIED 2026-11-17). Detection and capture worked; the notice through `bin/k3dm-slack-notify` (Keychain item
`k3dm-slack-webhook`, `bin/k3dm-slack-notify:14`) did not. The detector spec's M9 requires the notice, so E8 should not
have counted as passing M9. `404 no_service` is Slack's reply for a revoked or deleted incoming-webhook URL.

## Also found (no fix here)

The watcher scans only dispatch run folders (`<version>/*.run`). A Claude Code background shell task is outside it.
On 2026-12-08 one such task hung 2h13m on an interactive `rm -i` prompt with nothing to notice it (Claude's own
mistake; memory note updated). Not a defect in the watcher; noted so the scope is known.

## Fix direction

1. Operator: re-seed `k3dm-slack-webhook` on m4 with the current relay URL, entered outside Claude (as the hub's item
   was fixed for the 2026-11-06 bug).
2. Then a live check: the toy-stall drill from the detector's E8 on m4, and the notice arrives in Slack.
3. Consider: the watcher's notice failure is only in a log file nobody reads. A failed notice could also raise a
   Prometheus/Alertmanager alert or a dashboard flag, so a broken alert path is itself visible.

## Update — 2026-12-13 (Claude, m4)

The Keychain item `k3dm-slack-webhook` on m4 was last changed 2026-11-17T03:14:32Z (attributes only, no value read). The last
`no_service` line is from 19:11 PST the same evening, three minutes earlier. On 2026-12-10 two notices sent from m4 through the
same script and item arrived in Slack (`docs/assets/2026-12-10-v150-power-watch-e2-live.txt`). The bug was already fixed when it was
captured. Fix direction 3 (a failed notice is visible somewhere) stays open as an idea, not a bug.
