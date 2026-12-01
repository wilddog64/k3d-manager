# tw-stock-demo v0.0.4d — PR #5 review fixes: new dashboard path, Last price decimals, tighter tests, docs

**Status:** LIVE-VERIFIED 2026-12-01 — `c4ce9b06` live on the hub via PR #5 merge `9c3d5255`, pin `eddb9488`; ladder marks deployed + live_verified (evidence ~/.local/share/k3d-manager/evidence/v0.0.4/tsd-v004-live-20261201.txt); operator screenshots: candles, Low marker, tiles, Chinese dropdown, Grafana search shows one dashboard. Valuation panel error captured separately (P2, panel unchanged since M1). Was: LANDED — tw-stock-demo@c4ce9b06 (Luna, 2 runs: correction made the promtool group check read the written file and moved a misplaced ops sentence). Claude verified outside the sandbox: 27 passed / 3 Postgres skips (test_sql untouched); both new tests red on pre-fix; 15/15 mutants caught (E1 12, E2 3); ladder mark offline_tested recorded; evidence `~/.local/share/k3d-manager/evidence/v0.0.4/tsd-v004d-offline-20261130T2000-run2.txt`. E3 live pending (merge PR #5, pin bump, hub-deploy).
**Parent:** [`tw-stock-demo-v0.0.4-taiwan-dashboard.md`](tw-stock-demo-v0.0.4-taiwan-dashboard.md); children a, b, c have landed on `v0.0.4`. Everything you need is in this file.
**Source:** [`docs/issues/2026-11-30-tw-stock-demo-pr5-fable-review.md`](../issues/2026-11-30-tw-stock-demo-pr5-fable-review.md) (blocker 1, should-fix 2–5, nits 6–7)
**Approval:** operator 2026-11-30 — "go for A" (blocker fix option A: rename the dashboard ConfigMap)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.4`
**Risk:** low (dashboard JSON, one manifest name, tests, docs)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (rev 2 intents E1–E4 as shown ~20:25 PST)

## Why

Adding `uid` to a dashboard file Grafana has already provisioned, at the same file path, leaves Grafana 12.4.15 with
two dashboards sharing one internal id; opening either returns HTTP 500 and later file edits fail. Claude reproduced
it on m4, 2026-11-30, `grafana/grafana:12.4.15`, file provider: same-path swap → 2 dashboards, both GET 500. Serving
the file under a new name instead gave one dashboard, GET 200 and working edits, whether the new file appeared before
or after the old one was removed. The ApplicationSet syncs with `prune: true`, so a renamed ConfigMap removes the old
one and the sidecar removes its file.
Proof of the sidecar step: the hub runs kube-prometheus-stack 67.9.0 (`k3d-manager/scripts/etc/argocd/applicationsets/observability.yaml:18`),
whose Grafana subchart uses `kiwigrid/k8s-sidecar:1.28.0`, `watchMethod: WATCH`, `searchNamespace: ALL` (chart values, pulled
2026-11-30). At tag 1.28.0, a `DELETED` event calls `_process_config_map(..., is_removed=True)`, which removes each key's file
(`src/resources.py:338-354`, `202-238`; a key dropped by a `MODIFIED` event is removed too, `227-238`). If the event were
missed, the result is two working dashboards (no 500), and restarting the Grafana pod clears it (E3).

## Change 1 — new ConfigMap name and key (blocker)

`kustomization.yaml:21-23`: rename the generator `tw-stock-demo-dashboard` → `tw-stock-demo-dashboard-v2` and the key
`tw-stock-demo.json=dashboards/tw-stock-demo.json` → `tw-stock-demo-v2.json=dashboards/tw-stock-demo.json`. Keep
`disableNameSuffixHash: true` and the `grafana_dashboard: "1"` label. Do not rename `dashboards/tw-stock-demo.json`.
Keep `"uid": "tw-stock-demo"`.

## Change 2 — Last price shows two decimals

Panel 4 (`Last price`) has no `fieldConfig`. Add `"fieldConfig": {"defaults": {"decimals": 2}, "overrides": []}`.

## Change 3 — live-tile subquery resolution

In panels 4 and 5, change both `[3d:1m]` subqueries to `[3d:15s]` (a tile can otherwise show the old pod's value for
up to a minute after a rollout). Nothing else in the expressions changes. Update the expected expression in
`tests/test_assets.py` (`live_tile_problems`) to match.

## Change 4 — `tests/test_assets.py` asserts what the dashboard must be

In `test_hub_ready_assets`:
- ConfigMap: look up `tw-stock-demo-dashboard-v2`, its data key `tw-stock-demo-v2.json`
  equal to the file bytes, and assert no ConfigMap named `tw-stock-demo-dashboard` and no data key
  `tw-stock-demo.json` exist in the build (in any ConfigMap).

In `test_dashboard_v004a_features`:
- Candlestick: `"volume" not in candle["options"]["fields"].values()` and `"volume" not in sql` (the SQL selects no
  volume column); `options["colorStrategy"] == "open-close"`; `options["colors"]["flat"] == "gray"`.
- Moving-average windows: parse the K-line SQL with a regex over
  `ROWS BETWEEN (\d+) PRECEDING AND CURRENT ROW\) AS (ma\d+)`, build `{name: int(n)}`, and assert it is exactly
  `{"ma5": 4, "ma10": 9, "ma20": 19, "ma60": 59}`.
- Panels 4, 5, 6: `options["graphMode"] == "none"`, `options["textMode"] == "value"`,
  `options["reduceOptions"]["calcs"] == ["lastNotNull"]`; panel 4 `fieldConfig.defaults.decimals == 2` and
  `colorMode == "none"`; panel 5 `fieldConfig.defaults.decimals == 2` and `colorMode == "value"`; panel 6
  `colorMode == "value"`.
- Annotation `Low`: `enable is True`.

## Change 5 — `tests/test_promql.py` cannot pass by skipping its scenarios

promtool 3.1.0 (m4, 2026-11-30, Claude probe): `promtool test rules --run '<no match>'` prints `SUCCESS` and exits 0,
and a value mismatch prints `exp: {code="0050"} 9.5E+01` / `got: {code="0050"} 1E+02`. So:
- Write the three real scenarios to one file and the plain-max mutant to a second file; run each **without** `--run`.
- Before running, assert in Python that the real file's test group names are exactly the six
  `{rollout,restart_while_closed,single_live_pod}_{tw_stock_last_price,tw_stock_change_percent}` and the mutant file
  has exactly one group (promtool 3.1.0 also prints `SUCCESS`, exit 0, for `tests: []`).
- Real file: assert exit 0. Mutant file: assert exit non-zero **and** that stdout + stderr contains
  `got: {code="0050"} 1E+02` (promtool writes the FAILED block to stderr).
- Keep the capture comment (promtool 3.1.0, m4, 2026-11-30).

## Change 6 — `docs/operations.md` (lines 17-18, 40, 63-64)

The poller keeps exporting its last values while the market is closed (`stockdemo/live.py` `metrics()` writes
`poller.values` whatever `market_open` says, live.py:43-54; `poll_once` only skips fetching, live.py:21; a restart
empties the values, live.py:16).

- Lines 17-18: keep that the poller makes no calls outside trading hours, and replace "so prices only appear on weekdays
  09:00–13:35 …" with: prices change only during weekday trading hours 09:00–13:35 Taipei (17:00–21:35 Pacific, Sunday to
  Thursday, in winter); outside them the tiles keep the last session's closing price.
- After line 40 add: "Upgrading from v0.0.3 with `kubectl apply -k`: the dashboard ConfigMap is renamed to
  `tw-stock-demo-dashboard-v2`; `apply` does not prune, so delete the old one once:
  `kubectl -n stock-demo delete configmap tw-stock-demo-dashboard`. ArgoCD (prune) does this by itself."
- Replace the two troubleshooting rows (63-64) with:

| Symptom | Likely cause |
|---|---|
| Live tiles empty | the poller restarted while the market was closed and Prometheus holds no sample from the last 3 days (long holiday) — values return at the next session's first poll; no usable bid or ask and no earlier price; or MIS blocking: `tw_stock_poll_errors_total` rising. |

and add one row after it:

| Live tiles do not change outside trading hours | expected: they show the last session's closing price while closed; `Market open` shows Closed. |

Accepted without a behavioural test (Fable nit 9): the 15s resolution is checked only by the expected-expression
string in `test_assets.py`; all three promtool scenarios pass with either resolution.

## What NOT to Do

- Touch only the files in `## Files`. Do not rename `dashboards/tw-stock-demo.json`, do not drop `uid`, do not edit
  `stockdemo/`, `sql/`, `deploy/`, `tests/test_sql.py`.
- Do not hard-code dashboard query text in tests beyond the assertions listed; read it from the JSON. No network.

## Files

| File | Change |
|---|---|
| `kustomization.yaml` | edit (Change 1) |
| `dashboards/tw-stock-demo.json` | edit (Changes 2, 3) |
| `tests/test_assets.py` | edit (Changes 3, 4) |
| `tests/test_promql.py` | edit (Change 5) |
| `docs/operations.md` | edit (Change 6: lines 17-18, after 40, 63-64) |
| `docs/architecture.md` | edit line 30: ConfigMap name `tw-stock-demo-dashboard-v2` |

## Contract readers

The dashboard ConfigMap name and key (grep `tw-stock-demo-dashboard`, `tw-stock-demo.json`, 2026-11-30):
- writer: `kustomization.yaml:21-23` (generator) — renamed.
- readers: `tests/test_assets.py:100,102,103` — updated; `docs/architecture.md:30` — updated. `tests/test_assets.py:41,153`,
  `tests/test_promql.py:16`, `tests/test_sql.py:135` read the source file path, which does not change.
- hub: the Grafana dashboard sidecar selects ConfigMaps by the `grafana_dashboard: "1"` label, not by name; ArgoCD
  (`k3d-manager/scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:37`, `prune: true`) deletes the old ConfigMap.
  k3d-manager has no reader of the name (grep of `scripts/`, `bin/`: none).

## Acceptance

```yaml
must:
  - id: V4D-M1
    text: the build serves the dashboard from ConfigMap tw-stock-demo-dashboard-v2, key tw-stock-demo-v2.json, with the sidecar label; the old name and key are gone
  - id: V4D-M2
    text: Last price shows two decimals; live-tile subqueries use 15s resolution
  - id: V4D-M3
    text: operations.md states when live tiles go blank and that they keep the last values while closed
must_not:
  - id: V4D-N1
    text: the build still contains ConfigMap tw-stock-demo-dashboard or key tw-stock-demo.json and the tests pass
  - id: V4D-N2
    text: a dashboard with volume back in the candlestick, colorStrategy close-close, panel 4-6 options changed, panel 5 decimals 0 or the Low annotation disabled passes the tests
  - id: V4D-N3
    text: an MA20 or MA60 window other than 20 or 60 rows passes the tests
  - id: V4D-N4
    text: the promtool test passes when its scenarios are not run, or when the mutant fails for a reason other than returning the old value
evidence:
  - id: V4D-E1
    proves: [V4D-M1, V4D-M2, V4D-N1, V4D-N2, V4D-N3]
    kind: offline
    command: make test (Claude on m4; the manifest tests use the kubectl kustomize fallback); mutants — old ConfigMap name, new name with the old key tw-stock-demo.json, volume in fields, colorStrategy close-close, panel 4 graphMode area, panel 5 decimals 0, annotation enable false, ma20 19→2, ma60 59→3 — each makes test_assets fail
    intent: >-
      The dashboard ships under a new file name so Grafana loads it once instead of making a broken duplicate, and
      the tests now fail if any of the dashboard's chosen settings or moving-average windows drift.
  - id: V4D-E2
    proves: [V4D-N4]
    kind: offline
    command: python3 -m pytest -q tests/test_promql.py with promtool 3.1.0 (Claude on m4); mutants — empty the real scenarios file's tests list, and change the mutant to fail on a different value — each makes the test fail
    intent: >-
      The price-tile check can no longer pass by silently running nothing, and its negative control fails only for
      the reason it is meant to catch.
  - id: V4D-E3
    proves: [V4D-M1]
    kind: live
    command: after the operator merges PR #5, Claude bumps the tw-stock-demo pin (k3d-manager scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30) to the merge commit and the operator runs make hub-deploy — operator screenshot of Grafana Dashboards search for "Taiwan Stock" showing one entry and /d/tw-stock-demo opening without an error; read-only kubectl -n stock-demo get cm shows tw-stock-demo-dashboard-v2 and no tw-stock-demo-dashboard (the Grafana viewer token returns 401, so no API read); if two entries show, the operator restarts the Grafana pod and re-checks
    intent: >-
      On the hub, the dashboard appears once at its fixed link and the old copy is gone.
  - id: V4D-E4
    proves: [V4D-M3]
    kind: offline
    command: Claude reads docs/operations.md troubleshooting rows against stockdemo/live.py metrics() and poll_once
    intent: >-
      The troubleshooting table tells you correctly when the price tiles go blank and why.
interface:
  - kustomization.yaml ConfigMap tw-stock-demo-dashboard-v2 / key tw-stock-demo-v2.json
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason; `test_promql.py` and kustomize tests may skip in the
sandbox), `make lint` clean. The worktree `.git` is read-only: do not commit; list the changed files in your last
message.
