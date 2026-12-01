# tw-stock-demo: an unpruned old dashboard ConfigMap blocks every sidecar dashboard update in Grafana

**Status:** OPEN — triaged 2026-12-01
**Priority:** P3 (proposed; Argon classifies) — docs; only on the manual `kubectl apply -k` upgrade path (ArgoCD prunes)
**Introduced by:** tw-stock-demo v0.0.4d (ConfigMap renamed to `tw-stock-demo-dashboard-v2`)
**Should have been caught by:** review (the spec's upgrade note says "delete the old one once" without saying what happens if not)
**Introducing change reviewed:** yes (Fable)
**Waiting on:** dispatch — since 2026-12-01
**Triage:** patch → tw-stock-demo v0.0.6, dispatch A (docs/operations.md) — operator, 2026-12-01 ("As proposed")
**Branch:** tw-stock-demo `v0.0.6`
**Prior art:** none above threshold (exact-slug pass; semantic pass not run, keychain locked)

## What happens

While both the old (`tw-stock-demo.json`, generated uid) and new (`tw-stock-demo-v2.json`, uid `tw-stock-demo`) files
exist, Grafana 12.4.15 logs `dashboard title is not unique in folder` and `provider has no database write permissions
because of duplicates`: updates to **every** dashboard from that sidecar provider stall, not just this one. Through ArgoCD
the old ConfigMap is pruned and it clears (Fable and Claude reproduced this in containers, 2026-11-30). On the
`kubectl apply -k` path nothing prunes, so it stays blocked until the old ConfigMap is deleted.

## Fix direction

In `docs/operations.md` (upgrade note), make the delete mandatory and say why (all sidecar dashboards stop updating).
