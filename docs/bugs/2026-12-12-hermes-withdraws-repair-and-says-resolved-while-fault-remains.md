# Hermes says "resolved" and withdraws a repair while the fault is still there

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.0 (operator, 2026-12-12)
**Branch:** `k3d-manager-v1.50.0`
**Prior art:** `docs/bugs/2026-11-18-hermes-resolve-during-approval-resample-skips-withdraw.md`, `docs/bugs/2026-11-08-hermes-resolved-message-names-no-sensors.md` (grep on "withdraw") — same area, different cause from their titles, not read in full; `make find-similar-docs` not run

## What happened

Reported by the operator 2026-12-12 ("there are two requests that I missed"). Read from the hub's Hermes log and state, read-only.

Two node-exporter pods kept a stale node address after the hub nodes came back. The `hostnet_drift` sensor was `degraded` with
the same 2 pods in every reading from 2026-12-10 20:09Z to 2026-12-12 about 12:02Z, 40 hours. Slack said:

| UTC | Slack | `hostnet_drift` | `ci` |
|---|---|---|---|
| 12-10 20:09 | nothing | degraded, 2 pods | healthy |
| 12-11 19:28 | incident, repair r8 offered | degraded, 2 pods | went red |
| 12-11 20:41 | "resolved ... without a repair. Withdrawn: r8 ... Nothing to approve" | **still degraded, 2 pods** | went green |
| 12-12 04:19 | incident, r8 offered | degraded, 2 pods | went red |
| 12-12 04:46 | "resolved ... Withdrawn: r8" | **still degraded, 2 pods** | went green |
| 12-12 05:01 | incident, r8 offered | degraded, 2 pods | went red |
| 12-12 12:01 | r8 approved and executed (rc 0), pods recreated 12:02 | healthy from 12:12 | red |

## Cause (code read at `2e2fe79e`)

- An incident needs two different degraded sensors (`scripts/lib/hermes/correlator.py`, `active = len(contributors) >= 2`). The drift alone
  opened nothing, so the repair was first offered 23 hours late, when an unrelated CI failure supplied the second sensor.
- When CI turned green, one sensor was left, so the incident "resolved". `bin/k3dm-hermes:280-290` then clears every pending repair and replaces
  the correlator's text, which would have said `Still degraded: hostnet_drift`, with "Nothing to approve".
- The two-sensor rule itself is documented (`docs/guides/hermes.md`, Correlation and reporting). A false "resolved" is not.

## Fix options (for triage)

1. On resolve, withdraw only repairs whose own condition no longer holds; keep the others open, and name in the message what is still degraded.
2. Offer an allowlisted repair as soon as its own sensor has been degraded past its debounce, without waiting for a second, unrelated sensor. This changes the documented
   two-sensor rule for repairs only; ordinary single-sensor problems stay silent.

## Operator decision (2026-12-12)

Claude asked: "Do you want me to write the fix spec for this Hermes bug with both changes, include it in v1.50.0, get it reviewed by Fable
and Astra, and send you the intents?" Operator: "approved. for such approval happen can we delivere a text message to me?"

This approves writing the spec with both fix options. It does not approve the evidence intents or a dispatch. The text message is a new
request; its policy choices (route, night hours, reminders) are asked before that part is specified.
