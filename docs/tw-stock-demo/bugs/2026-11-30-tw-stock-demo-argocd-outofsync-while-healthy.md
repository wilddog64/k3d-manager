# tw-stock-demo: hub app stays OutOfSync while Healthy (StatefulSet and both ExternalSecrets)

**Status:** OPEN — triaged 2026-12-01
**Priority:** P3 (proposed; Argon classifies)
**Introduced by:** M2b (`d97fc544`, ApplicationSet without ignoreDifferences)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Fable)
**Waiting on:** dispatch — since 2026-12-05 (after PR #169 merges; intents pending)
**Triage:** carry → k3d-manager v1.47.0 carried-bug cleanup (scripts/etc/argocd/applicationsets/tw-stock-demo.yaml); first a read-only argocd app diff capture — operator, 2026-12-01 ("As proposed")
**Branch:** k3d-manager `k3d-manager-v1.47.0`
**Fix specs:** `docs/plans/tw-stock-demo-v0.0.19-backfill-hook-cleanup.md` (Job: `HookSucceeded,BeforeHookCreation`), `docs/plans/k3d-manager-tw-stock-demo-appset-ignore-sts-defaults.md` (StatefulSet claim defaults, data-git precedent) — operator 2026-12-05 "go with your recommendation for both"
**Prior art:** not run (Pass 1 exact slug: no match)

## What happened

Hub, 2026-11-30 17:39 PST after the first sync: `hub-tw-stock-demo` sync Succeeded, health Healthy, status
`OutOfSync`; out-of-sync resources: `StatefulSet/stock-demo-pg`, `ExternalSecret/stock-demo-pg`,
`ExternalSecret/tw-stock-demo-grafana-datasource`. Likely controller-defaulted fields (ESO defaults, StatefulSet
`volumeClaimTemplates` status/defaults) read as drift. Other ApplicationSets handle this with `ignoreDifferences` and
`RespectIgnoreDifferences=true` (`scripts/etc/argocd/applicationsets/data-git.yaml:39,63`).

## Fix options (for triage)

1. Capture the actual diff (`argocd app diff` or the UI) and add matching `ignoreDifferences` to
   `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml`.

## Recurrence — 2026-12-05 (Hermes incident, Claude read-only check)

Hermes "argocd + ci" at 2026-12-05T01:42:56Z: `platform/hub-tw-stock-demo Healthy/OutOfSync`. Live (m5, 01:58Z):
OutOfSync resources are the StatefulSet `stock-demo-pg` and the Job `stock-demo-backfill`; the two ExternalSecrets
are now Synced. The Job is a Sync hook (`argocd.argoproj.io/hook: Sync`, `hook-delete-policy: BeforeHookCreation`,
wave 1), recreated on each sync and `succeeded=1` at 00:02:53Z (v0.0.18 deploy). `argocd app diff
hub-tw-stock-demo --core` (argocd CLI on m5, temporary kubeconfig copy) exits 0 with no output: no field
differs from Git. Last three syncs (19:54Z, 21:30Z, 00:09Z) succeeded with no conditions. Same harmless class;
nothing to fix. The alert's CI half was the flaky `shopping_cart.bats` #20 (run 47460564766, fixed in `d289aeb2`).
