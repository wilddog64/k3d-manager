# tw-stock-demo: hub app stays OutOfSync while Healthy (StatefulSet and both ExternalSecrets)

**Status:** OPEN — triaged 2026-12-01
**Priority:** P3 (proposed; Argon classifies)
**Introduced by:** M2b (`d97fc544`, ApplicationSet without ignoreDifferences)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Fable)
**Waiting on:** investigation — since 2026-12-01
**Triage:** carry → k3d-manager v1.47.0 carried-bug cleanup (scripts/etc/argocd/applicationsets/tw-stock-demo.yaml); first a read-only argocd app diff capture — operator, 2026-12-01 ("As proposed")
**Branch:** k3d-manager `k3d-manager-v1.47.0`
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
