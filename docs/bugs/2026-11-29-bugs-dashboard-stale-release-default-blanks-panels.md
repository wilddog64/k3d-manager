# Bug Tracking dashboard: a stale saved "Manual releases" value blanks 21 panels, even in Auto mode

**Status:** LANDED — `7d401bbd`, `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md`, checked offline by Claude 2026-12-26; live check after the next hub deploy; was: OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (Neon 2026-12-05; was: P2 (proposed; Argon classifies) — degraded with a workaround: Plans and 20 other panels show No data until the viewer pi)
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Classified:** P2 by Fable (blind, doc only; agy sign-in expired), 2026-11-29 — read-only observability view with a one-click workaround (pick All); no outage, data loss or security exposure.
**Introduced by:** `61256041` (v1.43.6, 2026-10-25) saved `current` = `v1.43.6` for the `release` variable; exposed once v1.43.6 left the variable's options
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-26
**Prior art:** exact-slug glob: none; keyword grep (`Select value`, `Manual releases`, `$release`): `docs/bugs/2026-10-25-bug-dashboard-current-release-row-ignores-manual-mode.md` and `docs/bugs/2026-10-23-dashboard-queries-untested-against-metric-labels.md` read, different root cause; `make find-similar-docs` not run (embeddings credential unavailable: login keychain locked to this session)
**Component:** `scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml` (`k3dm-bugs.json`, `templating.list` entry `release`)
**Filed:** 2026-11-29, Claude, from an operator report with screenshots

## What happened

Operator, 2026-11-29 ~20:30 PST, hub Grafana, Bug Tracking dashboard, Repo `k3d-manager`, Release mode **Auto
(current)**, time range Last 7 days: the **Plans** table (panel 107) showed **No data**, while the stat tiles above it
(Releases to target 16, Median gap 2.12, Earliest/Latest v1.47.0, Target state blocked) had data. The "Manual releases
(ignored in Auto)" control showed **Select value** (empty). After the operator selected **All** in that control, the
Plans table filled with the v1.47.0 plans (plan 2 child 0, plan 1 children 0/0b/0c/a, ...).

Dashboard source (Claude, read at `k3d-manager-v1.47.0` 2026-11-29):

- `release` variable: `type: query`, `label_values({__name__=~"k3dm_bug_info|k3dm_plan_release_docs",repo="$repo"}, release_order)`,
  `refresh: 2` (on time range change), `multi: true`, `includeAll: true`, `allValue: ".*"`, and a saved
  `current` of `["v1.43.6"]`.
- 21 panels interpolate `$release`: Release, Bugs filed, Bugs open, Bugs fixed, Open P0-P3, Fixed, Verified,
  Live-verified (two), Deferred, Bugs, Plans in release, Not yet implemented, Implemented unverified, Status unknown,
  Status lags dispatch, Plans, Undeclared plan overlaps. In Auto mode the `$release` branch is multiplied away by
  `vector($release_mode) == 0`, but the query still contains the variable.
- The panels that kept data (the target forecast tiles) do not use `$release`.

So when the saved `v1.43.6` is no longer among the options returned for the time range, Grafana leaves the variable
with no value ("Select value"), and the panels whose queries contain `$release` return nothing, Auto mode or not. Which
Grafana mechanism blanks them (an unresolved variable stopping the query, or the empty interpolation) is not proven.

## Fix options (for triage)

1. Save `current` as All (`{"text": ["All"], "value": ["$__all"]}`) so a fresh load never depends on a release that
   can age out; add a dashboard test that the `release` variable's saved `current` is `$__all`.
2. Also make the Auto branch independent of `$release` (or hide the control in Auto), so the "ignored in Auto" label is
   true whatever the control holds.
