# k3dm Agent Skills dashboard: panels use half the screen, tables show job columns, legend shows raw labels

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (scripts/etc/argocd/platform-ops/grafana-dashboard-agent-skills.yaml:82-86, 326-330, 337-350), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3
**Classified:** P3 by Neon (gemini-4-neon-medium), 2026-12-06
**Triage:** close — operator, 2026-12-27 (was: carry → v1.50.0)
**Branch:** `k3d-manager-v1.50.0`
**Introduced by:** 0d659430 (v149-skill-metrics)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (both) — the spec, not the dashboard JSON
**Prior art:** `docs/bugs/2026-10-01-grafana-overview-raw-series-labels.md` (0.715) — read, same defect class on another dashboard (closed); also `docs/issues/2026-08-25-e2e-grafana-table-raw-labels.md` (0.695). The class recurs on each new dashboard.

## What happened

E2 live check of `k3dm Agent Skills` (uid `k3dm-agent-skills`), hub Grafana, deploy/hub 4b644df9, operator screenshots
2026-12-05 ~12:55 PST (desktop browser):

1. Every panel has `gridPos.w` 12 or less (`scripts/etc/argocd/platform-ops/grafana-dashboard-agent-skills.yaml`:
   stats w=4 at x=0/4/8, tables and time series w=12 at x=0), so the dashboard fills only the left half of a 24-column
   screen.
2. Both tables (`Skill usage`, `Missed skills by rule`) show `job 1`, `job 2` (and per-query `instance`) columns: the
   `joinByField` on `skill` keeps each query's `job`/`instance` labels and the `organize` step only excludes `Time`,
   `window`, `__name__`. The extra columns push `Missed sessions` and `Missed rate` off the right edge of the panel.
3. The `Missed rate over time (30d)` legend shows `{job="k3dm-dispatch",skill="bugfix",window="30d"}`: the target has no
   `legendFormat` (`{{skill}}`).

Also seen, not a defect: with the dashboard's default `now-30d` range the time series showed "No data" for its first
hour (series first pushed ~12:26), because the query step is ~40-70 min; it filled in with "Last 1 hour".

## Fix options (for triage)

- Panel widths to 24 (stats 8 each); exclude `job`, `instance` (all suffixes) in both `organize` steps; `legendFormat:
  "{{skill}}"`.
- Fold into the mobile-view work for all k3d dashboards (operator request 2026-12-05), and add a dashboard check in
  `scripts/tests/plugins/agent_dispatch_dashboard.bats` or `grafana_dashboard_appsets.bats` (no `job`/`instance`
  columns in joined tables, a `legendFormat` on every time-series target) so the class stops recurring.
