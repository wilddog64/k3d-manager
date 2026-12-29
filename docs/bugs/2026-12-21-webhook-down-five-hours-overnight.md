# The hub webhook gave no health answer for five hours overnight, then recovered

**Status:** OPEN — captured 2026-12-21 (operator's Slack screenshots)
**Priority:** P2 (proposed: Slack buttons can stop for hours; `make restart-webhook` is the workaround; it recovered)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Intermittent five-hour webhook outage with unknown cause; recovered and workaround exists via restart, but needs incident capture."
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** spec — since 2026-12-27
**Prior art:** `docs/bugs/2026-10-26-webhook-unresponsive-minimal-diagnosis-recovery.md` (closed, cause never found) — read; similarity search not run (Keychain locked)

## What happened

- 2026-12-20 23:47 PST, Slack: "Hermes: k3dm webhook DOWN (no health for 2 polls). Try: make restart-webhook"
- 2026-12-21 04:54 PST, Slack: "Hermes: k3dm webhook recovered"
- 2026-12-21 05:25 PST, Claude from m4: the public address answers 401, so it is reachable.

Nobody is known to have restarted it. The page comes from `scripts/lib/hermes/pager.py`: all webhook sensors must be `unknown` two times.

## Not known

The cause. Possible, none proven: the hub Mac slept or lost its network; the webhook process hung or ended; only Hermes could not reach it.
If the hub slept, the daily CVE re-scan (about 01:00 PST) and the other night jobs may also be late or missing.

**Update 2026-12-21:** the hub cluster was awake during the outage: the CVE re-scan wrote a result at 2026-12-21T09:07:29Z (01:07 PST, operator's
screenshot of the dashboard). So a hub that slept all night is ruled out. Left: the webhook process, the way from Hermes to it, or short sleeps.

## Next

Read on m5: launchd state and exit code, the last log lines around 23:40 and 04:50, and the sleep log for the same hours.

The page held no facts, and nothing was saved at 23:47: `scripts/lib/hermes/incident_capture.py` runs only for the public-site check
(`bin/k3dm-hermes:334`-`:340`). A capture on "webhook DOWN" belongs to this bug's fix (part 1 of the ideas row 2026-12-21).
