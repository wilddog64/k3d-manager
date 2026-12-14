# Agent Activity "Tokens by repo" shows two bars named "other"

**Status:** OPEN — captured 2026-12-13
**Priority:** P3 (proposed; cosmetic, the numbers are right)
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-13
**Branch:** `k3d-manager-v1.50.0`
**Prior art:** `docs/bugs/2026-11-06-agent-activity-repo-gauges-clip-values-at-nine-rows.md` (exact-slug pass; similarity search not available on this Mac) — read, different root cause

## Symptom

Operator, 2026-12-13: "why two other categroies?" Panel "Tokens by repo": seven named repos, then `other` 3.50 Mil and `other` 676 K.

## Cause

Two different leftovers get the same name:

1. `bin/k3dm-dispatch-metrics:2137` keeps the ten repos with the most sessions in 30 days and writes every other repo as `repo="other"`. That is the 3.50 Mil bar.
2. The panel (`scripts/etc/argocd/platform-ops/grafana-dashboard-agent-activity.yaml`, panel 56) draws the top 8 of those series, and its second query labels what is left over `other` as well. That is the 676 K bar.

The same pair of queries is used in the other three `topk(8, ...)` panels of this dashboard.

## Fix direction (for triage)

In the panels only: take the top 8 of `repo!="other"`, and let the second query be the total minus those, so both leftovers become one bar. Fix together with the "Value" bar
(`2026-11-21-sessions-by-mode-value-bar-from-category-series.md`, same file) and one test that no panel can draw two series with one name.
