# Hub m5: no alert when it runs on battery or goes dark — alerting lives on the hub and dies with it

**Status:** OPEN — found in the 2026-12-10 power-loss incident
**Priority:** P2 (proposed; Neon classifies) — a full hub outage went unnoticed for 4.5 h (and 14.7 h on battery before it)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Hub power loss and full outage go completely unalerted because alerting dies with the hub."
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Branch:** `k3d-manager-v1.52.1`
**Waiting on:** spec — since 2026-12-27
**Prior art:** not run (embeddings credential unavailable this session; exact-slug glob found no match)

## What happened

m5 ran on battery from 2026-12-10T00:26Z (80%) until it shut down at 15:07Z (1%), then stayed dark until 19:43Z.
Nothing alerted at either stage; the operator found it by chance. Hostinger's secret store failed at 15:26Z (Vault
unreachable) and nothing alerted on that either. Incident: `docs/issues/2026-12-10-hub-m5-power-loss-incident.md`.

## Cause

Alertmanager, Grafana alerting, the webhook and Slack notices all run on m5, so a dead hub cannot report itself.
There is no off-host check that notices the hub has stopped reporting, and nothing watches the power source.

## Direction (for the fix spec)

- Layer 1 howto: [laptop power watch](../howto/laptop-power-watch.md).

- Off-host liveness: something not on m5 expects a regular heartbeat from the hub and alerts Slack when it stops
  (e.g. a dead-man's-switch from the existing heartbeat, checked from Hostinger or another host).
- Power: a hub-side check of `pmset -g batt` that alerts on battery power and again below a threshold, while the hub
  can still send.
- Cross-cluster: alert when Hostinger's `ClusterSecretStore vault-backend` is not ready for more than a few minutes.

## Tests that the repair must pass (2026-12-29, idea from a reader of the LinkedIn post)

1. The hub is taken down on purpose, in an agreed window: an alert arrives by a way that does not use the hub.
2. The hub stays up and answers its health check, but its alerts are blocked: something outside notices the silence and says so.

The second one is the harder one: a health check alone passes there. Both are live checks; the operator approves the time.
