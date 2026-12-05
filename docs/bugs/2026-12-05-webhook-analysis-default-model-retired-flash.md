# Webhook AI analysis defaults to the retired `gemini-3.8-flash-medium`

**Status:** OPEN — captured 2026-12-05, not yet confirmed live
**Priority:** P2 (proposed; Neon to classify) — AI analysis degraded, alerts and actions unaffected
**Introduced by:** b5500db2 (2026-10-02, default moved to `gemini-3.8-flash-medium`); exposed when Flash was retired (operator, 2026-12-05)
**Should have been caught by:** none (a provider retirement, not a code change)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-05
**Prior art:** `docs/bugs/v1.23.0-bugfix-webhook-agy-model-drift.md` (exact slug/grep pass; `make find-similar-docs` not run, unavailable on m4) — read, **same root cause, second occurrence** (then `gemini-2.5-flash`)

## Problem

`scripts/lib/webhook/agent.py:37` — `GEMINI_MODEL = os.environ.get("K3DM_ANALYSIS_MODEL", "gemini-3.8-flash-medium")`.
No launch agent on the hub (m5) sets `K3DM_ANALYSIS_MODEL` (checked 2026-12-05), so Slack `/ask`, cluster-ask and alert
analysis call a model the operator reports retired. Not yet seen failing: the webhook log was not found at the paths tried.

## Confirm (live, read-only)

One Slack `/ask` on the hub: an empty answer or an agy model error confirms it.

## Fix direction

Second time a hardcoded model default has drifted. Move the default to the current Google reviewer model (Neon, low or
medium; operator picks), and make the hub's launch agent set `K3DM_ANALYSIS_MODEL` explicitly so the next retirement is
a config change. The metrics and stall-diagnose model lists (`bin/k3dm-dispatch-metrics:52`,
`bin/k3dm-dispatch-stall-diagnose:34`) keep the Flash IDs so old ledger records still parse.
