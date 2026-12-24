# DRDrillStale and DRDrillFailed go silent when the hub Pushgateway loses the drill series

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed; Neon classifies) — redundant alerting: the data repo's drill-freshness workflow is an independent backstop and did report both stale periods
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Redundant alert gap on Pushgateway restart; independent GitHub freshness workflow still catches stale drills."
**Introduced by:** `edfc9a5c` (v1.43.0, `dr.alerts` rule group)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** docs/bugs/2026-10-05-nightly-test-metrics-push-failure-is-silent.md (0.770) — read, different producer; same class as docs/bugs/2026-10-16-hub-rebuild-loses-e2e-results.md (fixed for e2e with `absent()`), not a recurrence

## What happened

Found 2026-12-08 by Claude while answering the operator's question about `DRDrillStale` (email 10:51 PST).

- `scripts/etc/argocd/platform-ops/prometheusrule.yaml:227-240`: `DRDrillFailed` is `k3dm_dr_drill_success == 0` and
  `DRDrillStale` is `time() - k3dm_dr_drill_last_run_timestamp_seconds > 691200`. Both return no result when the
  series is absent, so neither fires.
- The hub Pushgateway (`prometheus-pushgateway` chart 2.14.0, `scripts/etc/helm/observability/pushgateway-hub-values.yaml`)
  sets no `--persistence.file` and no volume. A pod restart or hub rebuild wipes the series, and only
  `bin/dr-drill-publish:58` writes it again, after the next manual drill.
- The export has a guard for this (`HubDataExportNeverRan`, `absent(...)` for 48h); the drill does not.
- Whether the series was ever lost cannot be shown: hub Prometheus keeps 3 days (`retention: 3d`).

**Drill cadence** (`results` branch of `wilddog64/k3dm-hub-data`, read 2026-12-08): published 2026-10-10, 11-04
(+25 days) and 11-28 (+24 days); none since. The how-to says weekly.

**The backstop worked:** the data repo's freshness workflow failed daily 2026-10-31 to 11-04 and 11-13 to 11-28, and
again from 12-07, which is day 9 after each drill as designed. So staleness was reported by GitHub failure email even if
the Prometheus alert was quiet.

## Fix options (for triage)

1. Add `DRDrillNeverReported`: `absent(k3dm_dr_drill_last_run_timestamp_seconds)` for 8d, mirroring
   `HubDataExportNeverRan`.
2. Persist the hub Pushgateway (`--persistence.file` on a PVC), which also protects every other pushed series.
3. Fold into `docs/plans/v1.55.0-scheduled-dr-drill.md`, which publishes daily and would rewrite the series.
