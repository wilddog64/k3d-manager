# tw-stock: the live K-line home page shows the wrong 昨收, change and percent (stale script copy)

**Status:** LIVE-VERIFIED — 2026-12-18 on stock-demo.3ai-talk.org, tw-stock-demo `8d447de4`
**Fix commit:** 8d447de4a8a0168f23e2ed6ce62b48ce04830830
**Live evidence:** 2026-12-18 · run tsd-v0021-live-kline-json · env kgi-vm · scenario home-page-header · commit 8d447de4a8a0168f23e2ed6ce62b48ce04830830 · proves fix
**Priority:** P2 (proposed: headline numbers are wrong on the home page; workaround: read the candles or the TAIEX dashboard)
**Introduced by:** tw-stock-demo `1f73684` (v0.0.21 child K, 2026-12-17)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Intent approved:** operator, 2026-12-18
**Intent approval note:** KJ-E1 and KJ-E2, to "Do you approve intents KJ-E1 and KJ-E2, so I can send this chart fix to Luna to build on tw-stock-demo's v0.0.21 branch?": "yes"
**Prior art:** docs/bugs/2026-12-17-tw-stock-live-writer-close-is-kgi-1330-tick-not-official-close.md (grep `index_live|昨收|kline-live`) — read by title only, different subject (stored close value, not the chart)

## Symptom

2026-12-18 after close the page showed `38,437.38 ▼ 8,743.37 (-18.53%)`, `昨收 47,180.75`. The TAIEX dashboard on
the same site lists the 12/17 close as 38,267.23, so the correct header is `▲ 170.15 (0.44%)`, `昨收 38,267.23`. Arrow and colour are wrong too.

## Cause

The script exists twice and the copies differ:
- `dashboards/echarts/kline-live.js:20` (tested): `closes[Math.max(0, last - 1)]`, the previous trading day.
- `dashboards/tw-stock-taiex-live.json`, panel 1 `getOption` (what Grafana runs): `closes[Math.max(0, first - 1)]`, the
  day before the 60 days shown. The ConfigMap on kgi-vm has this version (read 2026-12-18).

The JSON also misses the other changes in the JS file: dimming when the feed is lost, rounded axis labels, tooltip number
format, the guard for a missing high/low mark, and label-safe margins. `tests/test_live_dashboard.py:11` runs only the JS
file; `tests/test_assets.py:294` compares script and JSON for other panels, not this one.

## Fix

Copy the tested script into the dashboard JSON and add a test that keeps the two equal.

## Files
| File | Change |
|---|---|
| `dashboards/tw-stock-taiex-live.json` | panel 1 `getOption` = exact content of `dashboards/echarts/kline-live.js` |
| `tests/test_live_dashboard.py` | new `test_live_dashboard_json_runs_the_tested_script` (equal text) and `test_header_uses_previous_trading_day` (runs the JSON's own script on 70 days, where the day before and the day before the window differ; checks 昨收, change, percent, arrow) |

## Acceptance

```yaml
must:
  - id: KJ-1
    text: The home page compares the last price with the previous trading day's close, using the script the tests run.
must_not:
  - id: KJ-N1
    text: The dashboard JSON and kline-live.js can differ without a test failing.
evidence:
  - id: KJ-E1
    kind: offline
    proves: [KJ-1, KJ-N1]
    intent: "Tests run the exact chart script the site loads and show 昨收 is yesterday's close; they fail on today's version and if the two copies ever differ again."
    command: python3 -m pytest -q tests/test_live_dashboard.py; both new tests red on 1f73684
  - id: KJ-E2
    kind: live
    proves: [KJ-1]
    intent: "After the update, the home page's 昨收 equals the previous day's closing price, and the change and percent match it."
    command: operator opens the home page after deploy; Claude compares the screenshot with the previous candle's close
```

Deploy: the operator-run demo-host deploy; only the dashboard ConfigMap and the Grafana rollout change.
