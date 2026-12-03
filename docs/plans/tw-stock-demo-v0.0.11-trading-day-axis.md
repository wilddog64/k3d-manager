# tw-stock-demo v0.0.11 — K-line and volume on a trading-day axis (no weekend or holiday gaps)

**Status:** DRAFT rev 1 — proof done; awaiting blind reviews (Neon, Fable) and intent approval
**Approval:** operator, 2026-12-03 — "go ahead to write v0.0.11 spec, have neon/fable review them then send me intents"
**Intent approved:** pending
**Supersedes:** `docs/plans/tw-stock-demo-v0.0.10-kline-trading-day-axis.md` (placeholder; its proof steps 1-3 are done below)
**Bug:** [`2026-12-01-tw-stock-demo-kline-weekend-gaps.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-kline-weekend-gaps.md) (P3)
**Repos / branches:** child A `k3d-manager` on `k3d-manager-v1.48.0`; child B `wilddog64/tw-stock-demo` on `v0.0.11` (cut from `main` `7a86cda`)
**Risk:** medium — adds a third-party panel plugin to the hub Grafana and replaces six dashboard panels
**Implementer:** Luna (codex), one dispatch per child. **Verifier:** Claude. **Reviewers:** Neon + Fable, blind.
**Enabling work:** child A rides with this plan (CLAUDE.md "Enabling work rides with its parent"): no k3d-manager WIP slot, no cap count.

## Why

The friend who reads the shared TAIEX dashboard asked twice (2026-12-01 "看K線每四五根就會空白兩根"; 2026-12-03
"X軸用資料裡的日期就不會有空格了"): the X-axis should step through the trading dates in the data, one slot per date,
with no weekend or holiday gaps, the way Taiwan charting tools draw it. Grafana's built-in candlestick and time-series
panels only draw a calendar time axis, so every weekend and market holiday shows as an empty slot. The data is correct;
the axis type is the problem.

## Intent lines (operator-facing, for approval)

- **I1.** On the shared TAIEX link and on the main dashboard, the K-line and the volume/turnover bars step through
  trading days only: one slot per date in the data, no blank weekend or holiday slots.
- **I2.** The candles, MA5/10/20/60 lines, red-up/green-down colours, and the time picker ("Last 6 months") keep working;
  the moving averages at the left edge still use the days before the visible range.
- **I3.** The friend's existing share link keeps working unchanged (same URL).
- **I4.** The hub Grafana gets one pinned, signed panel plugin (Business Charts / ECharts 7.3.0, Apache-2.0, published
  by Grafana Labs). If grafana.com is unreachable at a restart, Grafana still starts.
- **I5.** The "Low" marker on the stock K-line moves from a Grafana annotation into the chart itself, and the TAIEX
  K-line gets the same marker (operator decision D4: keep, or drop the marker from TAIEX).

## Proof (prove external behaviour before dispatch)

All on **m4**, 2026-12-03, a throwaway local stack (nothing touched the hub): Docker 29.8.2 (OrbStack);
`grafana/grafana:12.4.15@sha256:2894082f6cf7081aefdc1389265c04000812309208c190d75e8c65f7a30e4b7e` (the hub's exact
image; `/api/health` reported `12.4.15`, commit `22e86c4f`); `postgres:17-alpine`, a synthetic `index_bar` table with
63 weekday-only rows 2026-09-01..2026-11-27 and one holiday (2026-10-09) removed; headless Chromium via Playwright
1.65.3.

| # | Question | Result |
|---|---|---|
| P1 | Does the hub image load `volkovlabs-echarts-panel@7.3.0`? | Yes: `/api/plugins/.../settings` → `version 7.3.0, signature valid, signatureType community`. Plugin `LICENSE` is Apache 2.0; grafana.com lists the publisher as Grafana Labs (`github.com/grafana/business-charts`); 7.3.0 published 2026-11-03, `grafanaDependency >=12.3.0` |
| P2 | Does an ECharts candlestick with `xAxis.type: 'category'` from the SQL's date strings draw gap-free inside a **public dashboard** (external share), with no login? | Yes. Public panel query API returned 63 rows for each panel; the Playwright render of `/public-dashboards/<token>` drew the ECharts panel with consecutive candles (09/25, 09/26, 09/29: weekend skipped; 10/08 → 10/12 holiday skipped), MA lines, 0 console errors. Screenshot: [`docs/tw-stock-demo/evidence/2026-12-03-trading-day-axis-proof-public-share.png`](../tw-stock-demo/evidence/2026-12-03-trading-day-axis-proof-public-share.png) (panel 1 = today's built-in candlestick with gaps, the control; panel 3b = the ECharts K-line) |
| P3 | Control: is the headless render method able to show a working share? | Yes: the same script rendered the hub's live TAIEX share (`grafana.3ai-talk.org/public-dashboards/1284…`) with all 4 panels (2 canvases, 0 errors). Plain `chrome --headless --screenshot` drew an empty page for both, so it is not a valid method |
| P4 | Built-in alternative: does the bar chart with a string date field give a category axis? | Yes (panel 2 in the screenshot, gap-free). Kept as the fallback for the bar panels only; it cannot draw candles |
| P5 | How does the pinned chart (kube-prometheus-stack 67.9.0, Grafana subchart 8.8.2) pass plugins? | `grafana.plugins: [...]` renders `GF_INSTALL_PLUGINS` from the chart ConfigMap; the 12.4.15 image logs `GF_INSTALL_PLUGINS is deprecated. Use GF_PLUGINS_PREINSTALL or GF_PLUGINS_PREINSTALL_SYNC`. `grafana.env: {GF_PLUGINS_PREINSTALL: "volkovlabs-echarts-panel@7.3.0"}` renders as a plain env var on the Grafana container (`helm template`, no conflict with existing values) |
| P6 | What happens when grafana.com is unreachable at start? | `GF_PLUGINS_PREINSTALL_SYNC` with `--network none` and an empty data dir: Grafana **exits 1** (`Failed to install plugins ... dial tcp`). With the plugin already on the data volume, the sync form starts. The async form (`GF_PLUGINS_PREINSTALL`) logs install failures and keeps serving (seen for the image's own default async preinstall under `--network none`). The hub's `/var/lib/grafana` is the PVC from v0.0.10 child A, so the plugin persists across restarts |

## Design decisions

- **D1. Plugin, not a workaround.** Only a plugin draws candles on a category axis (P2, P4). Business Charts 7.3.0 is
  signed, Apache-2.0 and Grafana Labs-published (P1). Pin the exact version; Grafana verifies the signature at load.
- **D2. Async preinstall via `grafana.env`.** `GF_PLUGINS_PREINSTALL` (not the deprecated `plugins:` list, and not the
  `_SYNC` form, which turns a grafana.com outage into a Grafana crash loop, P6). Cost: on a first install without
  network, the six panels show "Panel plugin not found" until the next start with network; the PVC keeps it after that.
- **D3. Same chart code everywhere, kept as files.** Two ECharts option scripts, `dashboards/echarts/kline.js` and
  `dashboards/echarts/bars.js`, are the single source; each panel's `options.getOption` is that file's text, and a test
  asserts the match. No build step.
- **D4. "Low" marker.** The dashboard annotation "Low" (filter `ids: [1]`) cannot render on a plugin panel. `kline.js`
  draws an ECharts `markPoint` on the lowest `low` in the range, labelled `Low <value>`, and the annotation is removed.
  Because the script is shared, the TAIEX K-line gets the marker too (operator may choose to drop it there: then
  `kline.js` draws it only when the query returns a `low_marker` column — reviewers, weigh in).
- **D5. Time range in SQL.** A time axis let Grafana clip a full-history query; a category axis draws every row, so each
  query filters with `$__timeFilter(trade_date)` in the **outer** select, after the window functions, so MAs at the left
  edge still use earlier days (I2).
- **D6. Panel ids, positions and the share stay.** Panel ids, `gridPos`, titles and descriptions are unchanged; the
  share is keyed by dashboard uid `tw-stock-taiex`, so its URL survives (I3).
- **Known limits (accepted):** plugin panels do not join Grafana's shared crosshair (`graphTooltip: 1`), so hovering the
  K-line no longer moves a crosshair on the volume panel; X positions still line up because both scripts use the same
  grid margins. Drag-to-zoom on the panel is gone (the time picker still works).

## Child A — k3d-manager: install the plugin on the hub Grafana

### Change A1 — `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, under `grafana:`

Add (after `deploymentStrategy:`):

```yaml
  env:
    GF_PLUGINS_PREINSTALL: "volkovlabs-echarts-panel@7.3.0"
```

No other key changes. `kube-prometheus-stack-acg-values.yaml` is not touched.

### Change A2 — `scripts/tests/plugins/observability_grafana_plugins.bats` (new)

1. `.grafana.env` is exactly `{"GF_PLUGINS_PREINSTALL":"volkovlabs-echarts-panel@7.3.0"}` (yq, JSON form).
2. `.grafana | has("plugins")` is `false` and no value anywhere under `.grafana.env` names `GF_PLUGINS_PREINSTALL_SYNC`
   or `GF_INSTALL_PLUGINS`.
3. The ACG values file has no `.grafana.env.GF_PLUGINS_PREINSTALL`.
4. Positive control for 2: a scratch copy of the values file with `GF_PLUGINS_PREINSTALL_SYNC` added makes check 2 fail
   (the check is a function run on both files).

### Files (child A)

| File | Change |
|---|---|
| `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` | A1 |
| `scripts/tests/plugins/observability_grafana_plugins.bats` | A2 (new) |
| `scripts/tests/plugins/observability_grafana_persistence.bats`, `observability_grafana_image.bats` | read-only: must stay green (they read the same file) |

## Child B — tw-stock-demo: move six panels to the ECharts panel

### Change B1 — `dashboards/echarts/kline.js`, `dashboards/echarts/bars.js` (new)

Reference implementation for `kline.js` (proven in P2; the worker adds the D4 marker and the Y-axis label format):

```js
const s = context.panel.data.series[0];
if (!s) { return {}; }
const col = (n) => { const f = s.fields.find((x) => x.name === n); return f ? f.values : []; };
const d = col('trade_date'), o = col('open'), c = col('close'), l = col('low'), h = col('high');
const ma = [['ma5', '#fade2a'], ['ma10', '#8ab8ff'], ['ma20', '#ca95e5'], ['ma60', '#ff9830']];
return {
  backgroundColor: 'transparent',
  tooltip: { trigger: 'axis', axisPointer: { type: 'cross' } },
  legend: { data: ma.map((m) => m[0]), bottom: 0, textStyle: { color: '#ccccdc' } },
  grid: { left: 60, right: 20, top: 16, bottom: 56 },
  xAxis: { type: 'category', data: d, boundaryGap: true, axisLabel: { color: '#ccccdc' } },
  yAxis: { scale: true, axisLabel: { color: '#ccccdc' }, splitLine: { lineStyle: { color: '#2c3235' } } },
  series: [
    { name: 'K', type: 'candlestick', data: d.map((_, i) => [o[i], c[i], l[i], h[i]]),
      itemStyle: { color: '#f2495c', color0: '#73bf69', borderColor: '#f2495c', borderColor0: '#73bf69' } },
    ...ma.map((m) => ({ name: m[0], type: 'line', data: col(m[0]), showSymbol: false,
      lineStyle: { width: 1, color: m[1] }, itemStyle: { color: m[1] } }))
  ]
};
```

Rules for both scripts: category X axis from the first column (`trade_date`, text `YYYY-MM-DD`), axis labels shown as
`MM/DD`, tooltip shows the full date; red `#f2495c` for up, green `#73bf69` for down; identical `grid` left/right
margins in both files. `bars.js` draws every column after `trade_date` as a stacked bar series, red when the column name
starts with `up_` and green when it starts with `down_`; nulls draw nothing. An empty result returns `{}` (no throw).

### Change B2 — `dashboards/tw-stock-demo.json` panels 1, 7, 8, 9 and `dashboards/tw-stock-taiex.json` panels 1, 2

Each becomes `"type": "volkovlabs-echarts-panel"` with `options: {"renderer": "canvas", "editorMode": "code",
"getOption": <kline.js or bars.js text>}`; candlestick/time-series `options` and `fieldConfig.custom`/overrides that
the plugin ignores are removed (`fieldConfig: {"defaults": {}, "overrides": []}`). `id`, `title`, `description`,
`gridPos`, `datasource` and targets' `datasource`/`refId` are unchanged. SQL:

- K-line (main 1 on `daily_bar` with `${code:sqlstring}`; main 8 and share 1 on `index_bar` with `'TAIEX'`): the
  existing `WITH bars AS (...)` CTE unchanged except it selects `trade_date` instead of `trade_date AS time`; outer
  select `to_char(bars.trade_date, 'YYYY-MM-DD') AS trade_date, open, high, low, close, <the four CASE WHEN n >= k MA
  columns> FROM bars WHERE $__timeFilter(bars.trade_date) ORDER BY bars.trade_date`.
- Bars (main 7 volume `up_volume`/`down_volume`; main 9 and share 2 turnover `up_value`/`down_value` in 億元): same
  expressions as today, first column `to_char(trade_date, 'YYYY-MM-DD') AS trade_date`, `AND $__timeFilter(trade_date)`
  in the WHERE, `ORDER BY trade_date` on the date column.
- Main dashboard: annotation "Low" removed (D4). Share 1 stays equal to main 8 (minus `id`, `gridPos`, `description`)
  and share 2 equal to main 9 (the existing contract test keeps that).

### Change B3 — tests

- `tests/test_assets.py`: the six panels are `volkovlabs-echarts-panel`; each `getOption` equals its file in
  `dashboards/echarts/`; both files contain `type: 'category'` and no `type: 'time'`; no `candlestick` or `timeseries`
  panel remains among ids 1, 7, 8, 9 (main) and 1, 2 (share); the "Low" annotation is gone; existing contract checks
  (ids `[1, 2, 3, 4]`, datasource dicts, share = main 8/9) stay. Update the old asserts that pinned
  `candlestick`/`timeseries`, `KLINE_V005_SQL`, the MA override and `showPoints` checks, and the Low-annotation checks:
  each removed or rewritten assert is listed in the PR body with its replacement.
- `tests/test_sql.py` (against a real Postgres, as today): the four new queries run with `$__timeFilter(...)`
  substituted; first column is text `YYYY-MM-DD`, ascending; seeded weekend dates are absent; a row count equals the
  seeded trading days inside the range; and the **MA edge check**: with 70 seeded trading days and a range starting at
  day 61, the first returned row's `ma5` equals the average of days 57-61 (fails if the filter moves into the CTE).
- `tests/test_echarts_scripts.py` (new, Node via `subprocess` if `node` is on PATH, else skipped with a reason; CI
  installs Node only if it is already present — do not add a CI step): run each script with a stub `context` built from
  a fixed frame and assert `xAxis.type == 'category'`, `xAxis.data` equals the input dates, candle data order is
  `[open, close, low, high]`, the Low marker sits on the lowest low, and an empty frame returns `{}`.

### Change B4 — docs

`CHANGELOG.md` v0.0.11 entry; `README.md` one line: "K-line and volume use a trading-day axis (Business Charts
plugin, installed on the hub Grafana by k3d-manager)"; `docs/development.md` test table gains the new test file.

### Files (child B)

| File | Change |
|---|---|
| `dashboards/echarts/kline.js`, `dashboards/echarts/bars.js` | B1 (new) |
| `dashboards/tw-stock-demo.json` | B2 (panels 1, 7, 8, 9; annotation removed) |
| `dashboards/tw-stock-taiex.json` | B2 (panels 1, 2) |
| `tests/test_assets.py`, `tests/test_sql.py` | B3 |
| `tests/test_echarts_scripts.py` | B3 (new) |
| `CHANGELOG.md`, `README.md`, `docs/development.md` | B4 |
| `kustomization.yaml` | read-only: the dashboard ConfigMaps still carry both JSON files; the `.js` files are not deployed |

## Rollout order (operator-run steps)

1. Child A lands on `k3d-manager-v1.48.0`; operator promotes (`make hub-deploy REF=<sha>`); Claude confirms the plugin
   is loaded on the hub (read-only: `/api/plugins/volkovlabs-echarts-panel/settings` → 7.3.0, signature valid).
2. Only then child B merges to tw-stock-demo `main` (ArgoCD syncs the dashboard ConfigMaps). Merging B first would show
   "Panel plugin not found" on six panels until step 1.

Rollback: revert B's merge (dashboards return to the built-in panels); A can stay (an unused plugin is harmless) or be
reverted and promoted.

## Contract readers

| Contract | Writer | Readers (grep, file:line) | What changes |
|---|---|---|---|
| Hub Grafana env `GF_PLUGINS_PREINSTALL` | `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` (A1) | Grafana subchart deployment template (env rendered on the container, P5); new A2 bats. No other reader: `git grep GF_PLUGINS_PREINSTALL` and `git grep GF_INSTALL_PLUGINS` in k3d-manager return nothing today | New key |
| `.grafana` block of the hub values | same | `scripts/tests/plugins/observability_grafana_persistence.bats:8-24`, `observability_grafana_image.bats` (read keys under `.grafana`; unaffected, must stay green) | Sibling key added |
| Panel type `volkovlabs-echarts-panel` in tw-stock-demo dashboards | B2 | hub Grafana (needs A first); `tests/test_assets.py:78` (`any candlestick`), `:188-210` (panel 1 candle, panel 7 Volume `timeseries`), `:219-220` (Low annotation), `:290`, `:293-298` (`panels[8]["type"]=="candlestick"`), `:314-336` (MA lines, no points), `:354-395` (share contract); `tests/test_sql.py:146-147`, `:236-247` (taiex, taiex_turnover rows), Low annotation query `:150` | Rewritten per B3 |
| Dashboard uid `tw-stock-taiex` and its public share | unchanged | hub Grafana share record (Grafana DB on the PVC) | None (I3) |

## What NOT to do

- Do not use `grafana.plugins:` or `GF_PLUGINS_PREINSTALL_SYNC` (P5, P6); do not install any other plugin; do not use an
  unpinned version or a download URL.
- Do not change panel ids, `gridPos`, titles, descriptions, dashboard uids, the share, or panels other than the six.
- Do not move `$__timeFilter` into the CTE (breaks the MA edge, I2).
- Do not add a build step, npm dependencies, or CI steps; do not change `.github/workflows/`.
- Do not touch the ACG values file or anything on the hub; live steps are the operator's.
- Do not edit the frozen run spec; a needed change to an unlisted file is reported, not made.

## Acceptance

```yaml
must:
  - id: M1
    text: Hub values set grafana.env.GF_PLUGINS_PREINSTALL to exactly "volkovlabs-echarts-panel@7.3.0"; no grafana.plugins, no _SYNC, no GF_INSTALL_PLUGINS; ACG values unchanged.
  - id: M2
    text: Main panels 1, 7, 8, 9 and share panels 1, 2 are volkovlabs-echarts-panel with getOption equal to dashboards/echarts/kline.js or bars.js.
  - id: M3
    text: Both scripts draw a category X axis whose data is the query's trade_date column (YYYY-MM-DD text) in order; candles are [open, close, low, high]; up red, down green.
  - id: M4
    text: Every changed query filters with $__timeFilter in the outer select; MAs at the first visible row use the days before the range.
  - id: M5
    text: Panel ids, gridPos, titles, descriptions, uids and the share-equals-main-8/9 contract are unchanged.
  - id: M6
    text: The Low marker is drawn by kline.js on the lowest low; the dashboard annotation "Low" is removed.
must_not:
  - id: N1
    text: No candlestick or timeseries panel remains among main 1, 7, 8, 9 and share 1, 2.   # red on pre-fix: all six are built-in today
  - id: N2
    text: No changed query returns rows outside the time range, and none returns a weekend date from seeded data.   # red on pre-fix: today's queries have no time filter
  - id: N3
    text: The first visible row's ma5 is not computed from in-range rows only (filter inside the CTE).   # red on a mutant that moves the filter; pre-fix queries have no range at all, so this must_not is shown red by the mutant, stated as such
  - id: N4
    text: The hub values do not use GF_PLUGINS_PREINSTALL_SYNC, grafana.plugins or GF_INSTALL_PLUGINS.   # red on pre-fix: M1's exact-value check fails (key absent); _SYNC branch shown by the A2 positive control
interface:
  - hub Grafana env GF_PLUGINS_PREINSTALL (child A)
  - panel type and options.getOption of the six panels (child B)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N4]
    command: bats scripts/tests/plugins/observability_grafana_plugins.bats scripts/tests/plugins/observability_grafana_persistence.bats scripts/tests/plugins/observability_grafana_image.bats (bash 5 and bash 3.2)
    intent: "The hub Grafana is told to install exactly one pinned plugin, in the way that cannot stop Grafana from starting; the sandbox clusters are untouched."
  - id: E2
    kind: offline
    proves: [M2, M3, M5, M6, N1]
    command: pytest tests/test_assets.py tests/test_echarts_scripts.py (tw-stock-demo)
    intent: "All six price and volume panels use the trading-day chart code, the shared TAIEX dashboard still matches the main one, and nothing else on the dashboards moved."
  - id: E3
    kind: offline
    proves: [M4, N2, N3]
    command: pytest tests/test_sql.py (real Postgres), plus Claude's mutant moving $__timeFilter into the CTE (must go red)
    intent: "The charts show only the picked time range, with no weekend dates, and the moving averages at the left edge are still correct."
  - id: E4
    kind: live
    proves: [M1]
    by: Claude (read-only), after the operator's promote of child A
    command: GET /api/plugins/volkovlabs-echarts-panel/settings on the hub Grafana; kubectl get pod restart count unchanged
    intent: "The hub Grafana has the plugin, version 7.3.0 with a valid signature, and is running normally."
  - id: E5
    kind: live
    proves: [M2, M3, I3]
    by: Claude (read-only), after child B is synced
    command: Playwright render of the friend's existing share URL (same token as today) from outside the hub; public panel query API row count for panels 1 and 2 equals the SQL count of TAIEX trading days in the last 6 months; screenshot attached
    intent: "The friend's same link now shows the K-line and turnover with one slot per trading day and no blank weekend gaps."
```
