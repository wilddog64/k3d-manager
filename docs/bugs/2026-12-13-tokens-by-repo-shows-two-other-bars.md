# Agent Activity: two bars named "other", and a "Value" bar that is the total

**Status:** LIVE-VERIFIED — `129255ca`; live check passed 2026-12-15 01:2xZ on the hub (deploy/hub `cc6f1f7a`). Earlier: LANDED — 129255ca, offline tested by Claude 2026-12-13; live check after the next hub update
**Fix commit:** `129255ca`
**Live evidence:** 2026-12-15 · run claude-prometheus-query-tokens-by-repo · env hub-m5-deploy-cc6f1f7a · scenario panel-queries-8-repos-one-other-no-value · commit 129255ca · proves E2
**Live evidence notes:** the panel's two deployed queries on the hub Prometheus: window 7d gives 8 repos plus one other (288028), 30d gives 8 repos plus one other (3718836); every series has a repo label, so no Value bar; repos plus other equals sum(k3dm_codex_tokens) in both windows.
**Priority:** P3 (cosmetic; the numbers are right)
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now → v1.50.0 — operator, 2026-12-13 ("so can you kick off bug fixing dispatch?")
**Branch:** `k3d-manager-v1.50.0`
**Intent approval words:** "so can you kick off bug fixing dispatch?" (2026-12-13, after Claude described the fix: remove "Value", merge the two "other" bars, add a test so no chart can show the same name twice)
**Intent approved:** operator, 2026-12-13
**Prior art:** `docs/bugs/2026-11-21-sessions-by-mode-value-bar-from-category-series.md` (exact-slug pass; similarity search not available on this Mac) — same panel row; its "Value" bar is fixed by this spec too

## Symptom

Operator, 2026-12-13: "what does value mean?" and "why two other categroies?" Panel "Codex sessions by mode": Value 691, headless 689, interactive 2. Panel "Tokens by repo": seven named repos, then `other` 3.50 Mil and `other` 676 K.

## Cause

1. **Two "other" bars.** `bin/k3dm-dispatch-metrics:2137` keeps the ten repos with the most sessions in 30 days and writes every other repo as `repo="other"` (the 3.50 Mil bar). Panels 54 and 56 of
   `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-activity.yaml` draw the top 8 of those series, and their second query labels what is left over `other` as well (the 676 K bar).
2. **The "Value" bar.** `k3dm_codex_sessions` has two shapes: `{window,mode,repo}` and `{window,category}` (`bin/k3dm-dispatch-metrics:2118` and `:2146`). Panel 55 sums by `mode` without a filter, so all category series become one series without a label.

## Change

Only queries in the dashboard file change; no metric, name or label changes.

1. Panel 55: `sum by (mode) (k3dm_codex_sessions{window="$window",mode!=""})`.
2. Panel 56: first query `topk(8, sum by (repo) (k3dm_codex_tokens{window="$window",repo!="other"}))`; second query, legend `other`:
   `(sum(k3dm_codex_tokens{window="$window"}) - (sum(topk(8, sum by (repo) (k3dm_codex_tokens{window="$window",repo!="other"}))) or vector(0))) > 0`.
3. Panel 54: the same pattern with `sum by (repo, mode)` and `k3dm_codex_untracked_sessions`.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `k3dm_codex_sessions`, `k3dm_codex_tokens`, `k3dm_codex_untracked_sessions` | writer: `bin/k3dm-dispatch-metrics` (unchanged); readers: panels 54 to 56 here (changed), `grafana-dashboard-agent-cost.yaml:377` (filters `category`, unchanged) |

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-activity.yaml` | the queries of panels 54, 55, 56 |
| `scripts/tests/bin/test_agent_activity_bar_names.py` | new; runs the real queries from the file with promtool (`scripts/tests/promtool_helper.py`) |
| `scripts/tests/plugins/agent_dispatch_dashboard.bats` | only lines that quote the old queries, if any |
| `CHANGELOG.md` | one line |

## Tests (each by this name)

1 `test_tokens_by_repo_has_one_other_bar`: ten named repos plus `repo="other"`: eight names, one `other`, and all bars add up to the total
2 `test_untracked_by_repo_has_one_other_bar`: the same with two modes
3 `test_other_bar_is_absent_when_nothing_is_left_over`: three named repos, no `other` series
4 `test_only_other_is_one_bar_with_the_total`: every series is `repo="other"`
5 `test_sessions_by_mode_has_no_unnamed_bar`: both series shapes loaded; only the modes come back, with their right numbers
6 `test_no_bar_panel_returns_one_name_twice`: for every bar gauge panel in the file whose targets use the three metrics, the names after legend and rename are unique and not empty; a fixture panel with the old queries must fail this check (control)

## What NOT to do

- No change to the exporter, to panel sizes, titles or colours, or to the Agent Cost dashboard. No cluster access. No test that only searches the file for text.

## Acceptance

```yaml
must:
  - id: AB-1
    text: Every bar on the three panels has its own name, and the bars of a repo panel add up to the total.
must_not:
  - id: AB-N1
    text: A panel shows two bars with one name, or a bar named Value.
evidence:
  - id: AB-E1
    proves: [AB-1, AB-N1]
    kind: offline
    intent: Run the dashboard's own queries on sample numbers and show that "Value" is gone, there is only one "other" bar, and the totals still add up.
    command: python3 -m pytest -q scripts/tests/bin/test_agent_activity_bar_names.py && bats scripts/tests/plugins/agent_dispatch_dashboard.bats
  - id: AB-E2
    proves: [AB-1]
    kind: live
    intent: After the next hub update, look at the dashboard and see one "other" bar and no "Value" bar.
    command: the operator opens Agent Activity on the hub
interface:
  - Grafana dashboard k3dm-agent-activity, panels 54, 55, 56
```
