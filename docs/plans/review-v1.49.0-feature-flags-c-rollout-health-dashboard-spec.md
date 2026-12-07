# Blind review brief — v1.49.0 plan 2 child C (rollout-health dashboard + basket ServiceMonitor)

**Status:** REVIEW BRIEF round 1 — 2026-12-07 (spec rev 1) · reviewer: Neon (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "please write specs for 4 P2 bug fixes" / "we should complete Plan 2 instead pushing it to next release so let's get that start" / "get start small idea lane L235, L232 started" (covers writing and blind-reviewing these specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-feature-flags-c-rollout-health-dashboard.md` (the spec under review); scripts/etc/feature-flags/ (all, landed by child B), scripts/tests/lib/feature_flags_manifests.bats, scripts/etc/grafana/dashboards/ (sibling dashboard ConfigMaps), scripts/etc/argocd/ (feature-flags ApplicationSet, platform AppProject), the ACG kube-prometheus-stack values, docs/plans/v1.49.0-feature-flags-b-flagd-sandbox-manifests.md, docs/plans/v1.49.0-feature-flags-a-basket-flag.md; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. The spec adds a ServiceMonitor in namespace shopping-cart-apps from the feature-flags kustomization. Does the feature-flags Argo Application / AppProject allow that destination namespace, and will the NetworkPolicy / Istio ambient setup let Prometheus in monitoring scrape basket:8083? If not, what must be added (and to which Files)?
2. Is every PromQL query correct for the proven series (basket_flag_evaluations_total{flag,variant,reason}, basket_cart_get_duration_seconds{flag_variant,status_class}) — histogram_quantile over _bucket with le, rate windows, fallback share definition?
3. Are the edits to B's existing tests T3/T6 kept as strict as before? Is any new test vacuous; does each must_not have a red pre-change test or named mutant?
4. Contract readers: anything else that reads the feature-flags kustomization or dashboards by grep?

Also check generally: every file:line citation is accurate at HEAD; every must_not is red on pre-change code or tied to a named non-equivalent mutant; every new test is named; ## Files lists every file the change touches, including existing tests that need edits; contract readers were found by grep.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
