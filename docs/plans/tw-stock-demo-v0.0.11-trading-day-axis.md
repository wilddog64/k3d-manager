# tw-stock-demo v0.0.11 — K-line and volume on a trading-day axis (no weekend or holiday gaps)

**Status:** APPROVED rev 2c — blind reviews folded in (Neon and Fable, both NEEDS FIXES rev 1, all findings confirmed by Claude); intents approved; split into child A and child B for dispatch
**Approval:** operator, 2026-12-03 — "go ahead to write v0.0.11 spec, have neon/fable review them then send me intents"
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "approved" (I1-I6 and E1-E6 of rev 2b, with I5 as updated in rev 2c: period high and low markers in the friend's sample style)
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
  K-line shows it too; both K-lines also mark the period high (D4, friend and operator 2026-12-03).
- **I6.** The chart code runs in viewers' browsers, so it is limited to drawing: no network calls, no page access,
  no HTML built from database text; a test enforces this.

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
  Because the script is shared, the TAIEX K-line gets the marker too. **Decided 2026-12-03** (friend, relayed by the
  operator): "有是最好, 不是每根K線都顯示, 只顯示波段低點, 沒有也沒關係" — one marker at the period low on both K-lines;
  no `low_marker` gate. Friend: "可顯示波段低點的話應該也可以顯示高點"; operator 2026-12-03 chose "Add period high": each
  K-line also marks the highest `high` in the range (`High <value>`). Marking every swing low/high is the next release.
- **D5. Time range in SQL.** A time axis let Grafana clip a full-history query; a category axis draws every row, so each
  query filters with `$__timeFilter(trade_date)` in the **outer** select, after the window functions, so MAs at the left
  edge still use earlier days (I2).
- **D6. Panel ids, positions and the share stay.** Panel ids, `gridPos`, titles and descriptions are unchanged; the
  share is keyed by dashboard uid `tw-stock-taiex`, so its URL survives (I3).
- **D7. Number formats move into the scripts.** The plugin ignores `fieldConfig`, so formats are set in JS: K-line
  axis and tooltip `toLocaleString` with 2 decimals; bars 0 decimals with thousands separators; no currency symbol in
  either (TAIEX is index points; the stock K-line loses its `NT$` prefix, accepted). `grid.left: 80` in both scripts so
  a 10-character volume label (`45,000,000`) is not clipped.
- **D8. Date labels.** Data stays `YYYY-MM-DD`; axis labels show `MM/DD`, except the first label and the first label
  of a new year show `YYYY/MM/DD`; `axisLabel.hideOverlap: true` for ~125 bars at 6 months; tooltip shows the full date.
- **Known limits (accepted):** plugin panels do not join Grafana's shared crosshair (`graphTooltip: 1`), so hovering the
  K-line no longer moves a crosshair on the volume panel; X positions still line up because both scripts use the same
  grid margins. Drag-to-zoom on the panel is gone (the time picker still works). The dashboard's `graphTooltip: 1`
  stays but no longer affects the six panels.

## Threat model (the plugin runs dashboard JavaScript)

Business Charts runs `options.getOption` with `new Function('context', ...)` in the Grafana page (business-charts
v7.3.0 `src/components/EchartsPanel/EchartsPanel.tsx:174-176`, per Fable's review; `context` exposes `locationService`,
`eventBus`, `replaceVariables`). So:

- **Who can supply code:** whoever merges dashboard JSON to tw-stock-demo `main` (ArgoCD syncs the ConfigMaps; the
  sidecar's `allowUiUpdates: false` keeps provisioned dashboards read-only in the UI), and, after child A, any hub
  Grafana Editor on any dashboard. The hub has one operator and no other Editors; this spec adds none.
- **Who runs it:** every viewer, including the operator's logged-in admin session and anonymous share viewers.
  Anonymous viewers cannot inject code; they only run the reviewed scripts.
- **Control:** the scripts are reviewed files (`dashboards/echarts/*.js`) and a test bans `fetch`, `XMLHttpRequest`,
  `WebSocket`, `document.`, `window.`, `locationService`, `eventBus`, `eval`, `Function(` and `import(`; tooltips use
  `renderMode: 'richText'` or format only numbers and dates, never database text as HTML.
- **Later:** turning on Grafana's CSP would need `unsafe-eval` for this plugin; no CSP is set today
  (`kube-prometheus-stack-values.yaml` `grafana.ini` has no `content_security_policy`).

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
2. A function `forbidden_plugin_forms <file>` fails when `.grafana | has("plugins")` or `.grafana.env` has a
   `GF_PLUGINS_PREINSTALL_SYNC` or `GF_INSTALL_PLUGINS` key; it passes on the real values file.
3. The ACG values file has no `.grafana.env.GF_PLUGINS_PREINSTALL`.
4. Positive controls for 2, one per forbidden form (loop, as in `observability_grafana_image.bats:32-49`): a scratch
   copy with `grafana.plugins`, then `GF_PLUGINS_PREINSTALL_SYNC`, then `GF_INSTALL_PLUGINS` added each makes the
   function fail; the fixture first asserts the scratch path is under `BATS_TEST_TMPDIR`.

### Files (child A)

| File | Change |
|---|---|
| `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` | A1 |
| `scripts/tests/plugins/observability_grafana_plugins.bats` | A2 (new) |
| `scripts/tests/plugins/observability_grafana_persistence.bats`, `observability_grafana_image.bats` | read-only: must stay green (they read the same file) |

## Child B — tw-stock-demo: move six panels to the ECharts panel

### Change B1 — `dashboards/echarts/kline.js`, `dashboards/echarts/bars.js` (new)

Reference implementation for `kline.js` (proven in P2). The worker adds D4, D7, D8, the empty guard and the colour
fix below; this block is a starting point, not the final file:

```js
const s = context.panel.data.series[0];
if (!s) { return {}; }
const col = (n) => { const f = s.fields.find((x) => x.name === n); return f ? f.values : []; };
const d = col('trade_date'), o = col('open'), c = col('close'), l = col('low'), h = col('high');
const ma = [['ma5', '#f2cc0c'], ['ma10', '#8ab8ff'], ['ma20', '#ca95e5'], ['ma60', '#ff9830']];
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

Rules for both scripts:

- Category X axis whose data is the `trade_date` column (text `YYYY-MM-DD`) in row order; labels per D8; formats per D7.
- Red `#f2495c` up, green `#73bf69` down; MA colours as today (`#f2cc0c`, `#8ab8ff`, `#ca95e5`, `#ff9830`).
- Identical `grid` (`left: 80, right: 20`) in both files.
- `if (!s || !col('trade_date').length) { return {}; }` — no frame and a zero-row frame both return `{}`.
- `bars.js` draws every column after `trade_date` as a stacked bar series, red for names starting `up_`, green for
  `down_`; nulls draw nothing.
- Low marker (D4): `kline.js` computes `minIdx` itself (lowest non-null `low`, earliest date on ties, matching the old
  annotation's `ORDER BY low, trade_date LIMIT 1`) and emits a candlestick `markPoint` `{ coord: [d[minIdx], minLow],
  value: <label> }`; no ECharts `type: 'min'`. Likewise `maxIdx` (highest non-null `high`, earliest
  date on ties) gives `{ coord: [d[maxIdx], maxHigh], value: <label> }`. Exactly one Low and one
  High marker per chart, on both K-lines. **Label style from the friend's sample** (2026-12-03,
  [`docs/tw-stock-demo/evidence/2026-12-03-friend-sample-high-low-markers.jpg`](../tw-stock-demo/evidence/2026-12-03-friend-sample-high-low-markers.jpg)):
  text `最高 49,968.92(10/6)` in red beside the highest candle and `最低 35,442.41(11/23)` in green beside the lowest,
  with a short arrow pointing at the candle; value with thousands separators and 2 decimals, date as `M/D` (no
  leading zeros). Implement as a `markPoint` with an arrow `symbol` and a `label.formatter` (rich text, not HTML).
  The sample's last-price tag on the right axis (price and % change) is not in v0.0.11.
- Threat-model limits: none of the banned names listed there.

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
  in the WHERE (WHERE resolves the table column), and `ORDER BY daily_bar.trade_date` / `ORDER BY index_bar.trade_date`
  (a bare `ORDER BY trade_date` would resolve to the text alias).
- Main dashboard: annotation "Low" removed (D4). Share 1 stays equal to main 8 (minus `id`, `gridPos`, `description`)
  and share 2 equal to main 9 (the existing contract test keeps that).

### Change B3 — tests

Every existing assert the change breaks is rewritten or removed, and each one is listed in the PR body with its
replacement. Known list (Neon and Fable, checked by Claude against `origin/main` `7a86cda`):

| File:line | Today | After |
|---|---|---|
| `tests/test_assets.py:78` | `any candlestick` in main | any `volkovlabs-echarts-panel` |
| `:188-217` | panel 1 candlestick options, MA windows/overrides, panel 7 Volume `timeseries` | SQL windows kept (`ma5..ma60` 4/9/19/59); type, options per B2 |
| `:268-269`, `:309-311`, `:389-390` | "Low" annotation lookups (`next()` would raise) | assert no annotation named "Low" |
| `:273`, `:275` | panel 7 `locale`; panel 1 `NT$`/2 decimals | `fieldConfig == {"defaults": {}, "overrides": []}` for the six |
| `:290` | panel 1 SQL `== KLINE_V005_SQL` | new K-line SQL constant |
| `:293-305` | panel 8 candlestick, panel 9 `timeseries`/`turnover_sql`, 8/9 defaults/overrides, no `NT$` | new SQL, ECharts type, `NT$` absent from both scripts and the six panels |
| `:314-336` | MA lines with `showPoints: never` | removed (no Grafana overrides); `showSymbol: false` checked in the script test |
| `:354-395` (share contract) | stays, minus the Low lookup at `:389-390` | unchanged otherwise |
| `tests/test_sql.py:149`, `:229-231` | "Low" annotation query and its result | removed; the marker is tested in the script test |
| `:160-165` | replaces only the literal `$__timeFilter(trade_date)` | regex `\$__timeFilter\(([^)]+)\)` → `\1 BETWEEN '<from>' AND '<to>'`; `"$" not in query` kept |
| `:203-220` | `len(kline) == 13`, `len(volume) == 13`, index-based MA asserts; seeded `2026-10-20` sits outside the 11-03..11-30 range | range widened to 2026-10-01..2026-11-30 so the 13 rows stay, asserts kept; plus a new out-of-range row that must not appear (N2) |
| `:267-287` | 65-row `2454` K-line check | its own range from 2026-06-01, substituted by the same regex |

New tests:

- `tests/test_sql.py`: the four queries' first column is text `YYYY-MM-DD`, ascending; a seeded row before the range
  and one after it are absent (N2); **MA edge**, on both `daily_bar` (main 1) and `index_bar` (main 8 / share 1):
  with 70 seeded trading days and a range starting at day 61, the first row's `ma5` equals the average of days 57-61.
- `tests/test_echarts_scripts.py` (new; runs each script in `node` with a stub `context`): a frame with a weekend gap
  (Fri → Mon) and a holiday gap gives `xAxis.type == 'category'` and `xAxis.data` equal to exactly the input dates;
  candle data `[open, close, low, high]`; MA series `showSymbol: false`; the Low marker on the earliest lowest low and the High marker on the earliest highest high, with labels exactly `最低 <n>(<M/D>)` / `最高 <n>(<M/D>)`;
  a frame with no series and a zero-row frame both return `{}`; label formatter output for a year boundary (D8);
  tooltip/axis formatters produce 2 decimals (K-line) and 0 (bars) with no currency symbol (D7). A source scan asserts
  none of the threat-model banned names appear in either script (N5). When `node` is missing it skips, unless
  `REQUIRE_NODE=1`, when it fails (same pattern as `REQUIRE_PSQL`, `tests/test_sql.py:16-18`).
- `tests/test_assets.py`: each `getOption` equals its file; both files contain `type: 'category'`, no `type: 'time'`.

### Change B4 — docs

`CHANGELOG.md` v0.0.11 entry; `README.md` one line: "K-line and volume use a trading-day axis (Business Charts
plugin, installed on the hub Grafana by k3d-manager)"; `docs/development.md` test table gains the new test file;
`docs/data-model.md:49` (shared crosshair: not on the six plugin panels) and `:56-60` (panel types; Low is a marker
drawn by the K-line script, not an annotation). `Makefile` `test-all`: `REQUIRE_NODE=1` on the pytest line (the CI
runner `ubuntu-24.04` ships Node; no workflow change).

### Files (child B)

| File | Change |
|---|---|
| `dashboards/echarts/kline.js`, `dashboards/echarts/bars.js` | B1 (new) |
| `dashboards/tw-stock-demo.json` | B2 (panels 1, 7, 8, 9; annotation removed) |
| `dashboards/tw-stock-taiex.json` | B2 (panels 1, 2) |
| `tests/test_assets.py`, `tests/test_sql.py` | B3 |
| `tests/test_echarts_scripts.py` | B3 (new) |
| `CHANGELOG.md`, `README.md`, `docs/development.md`, `docs/data-model.md` | B4 |
| `Makefile` | B4 (`REQUIRE_NODE=1` in `test-all`) |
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
| Panel type, options and SQL of the six panels; "Low" annotation | B2 | hub Grafana (needs A first); every test line in the B3 table; `tests/test_sql.py:145-147` (query lookups by id, unchanged), `:236-247` (taiex, taiex_turnover rows); `docs/data-model.md:49`, `:56-60` | Rewritten per B3/B4 |
| Dashboard uid `tw-stock-taiex` and its public share | unchanged | hub Grafana share record (Grafana DB on the PVC) | None (I3) |

## What NOT to do

- Do not use `grafana.plugins:` or `GF_PLUGINS_PREINSTALL_SYNC` (P5, P6); do not install any other plugin; do not use an
  unpinned version or a download URL.
- Do not change panel ids, `gridPos`, titles, descriptions, dashboard uids, the share, or panels other than the six.
- Do not move `$__timeFilter` into the CTE (breaks the MA edge, I2).
- Do not use any threat-model banned name in the scripts, and do not render database text as HTML.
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
    text: Both scripts draw a category X axis whose data is exactly the query's trade_date values in order (a Fri->Mon and a holiday gap add no slot); candles [open, close, low, high]; up red, down green; formats per D7, labels per D8.
  - id: M4
    text: Every changed query filters with $__timeFilter in the outer select; MAs at the first visible row use the days before the range, on daily_bar and index_bar.
  - id: M5
    text: Panel ids, gridPos, titles, descriptions, uids and the share-equals-main-8/9 contract are unchanged.
  - id: M6
    text: kline.js draws one Low marker on the earliest lowest low and one High marker on the earliest highest high; the dashboard annotation "Low" is removed.
  - id: M7
    text: make test-all runs the script test with REQUIRE_NODE=1 (0 skipped for it).
must_not:
  - id: N1
    text: No candlestick or timeseries panel remains among main 1, 7, 8, 9 and share 1, 2.   # red on pre-fix: all six are built-in today
  - id: N2
    text: No changed query returns a row before or after the substituted time range.   # red on pre-fix: today's queries have no time filter
  - id: N3
    text: The first visible row's ma5 is not computed from in-range rows only.   # mutant-proven (moving the filter into the CTE makes n=1 at the edge, ma5 NULL); pre-fix has no range to test
  - id: N4
    text: The hub values do not use GF_PLUGINS_PREINSTALL_SYNC, grafana.plugins or GF_INSTALL_PLUGINS.   # mutant-proven: green on pre-fix (no keys); the A2 controls add each form and must go red
  - id: N5
    text: Neither script contains fetch, XMLHttpRequest, WebSocket, document., window., locationService, eventBus, eval, Function( or import(.   # red on a mutant adding fetch('/api') to kline.js; scripts do not exist pre-fix
interface:
  - hub Grafana env GF_PLUGINS_PREINSTALL (child A)
  - panel type, options.getOption and SQL of the six panels; removal of the "Low" annotation (child B)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N4]
    command: bats scripts/tests/plugins/observability_grafana_plugins.bats scripts/tests/plugins/observability_grafana_persistence.bats scripts/tests/plugins/observability_grafana_image.bats (bash 5 and bash 3.2)
    intent: "The hub Grafana is told to install exactly one pinned plugin, in the way that cannot stop Grafana from starting; the sandbox clusters are untouched."
  - id: E2
    kind: offline
    proves: [M2, M3, M5, M6, M7, N1, N5]
    command: make test-all (tw-stock-demo; REQUIRE_NODE=1, script test 0 skipped), plus Claude's N5 mutant
    intent: "All six price and volume panels use the trading-day chart code, the dates step with no added weekend or holiday slots, the chart code cannot reach the network or the page, and nothing else on the dashboards moved."
  - id: E3
    kind: offline
    proves: [M4, N2, N3]
    command: make test-sql (real Postgres), plus Claude's mutant moving $__timeFilter into the CTE (must go red)
    intent: "The charts show only the picked time range, and the moving averages at the left edge are still correct."
  - id: E4
    kind: live
    proves: [M1]
    by: Claude (read-only), after the operator's promote of child A
    command: poll GET /api/plugins/volkovlabs-echarts-panel/settings on the hub Grafana until it answers (async install, up to 5 minutes); new Grafana pod Ready with restarts 0
    intent: "The hub Grafana has the plugin, version 7.3.0 with a valid signature, and is running normally."
  - id: E5
    kind: live
    proves: [M2, M3, I3]
    by: Claude (read-only), after child B is synced
    command: Playwright render of the friend's existing share URL (same token) from outside the hub, asserting 0 console errors, no "Panel plugin not found" text, and drawn canvases for panels 1 and 2; public panel query row count equals the SQL count of TAIEX trading days in the last 6 months; screenshot attached
    intent: "The friend's same link now shows the K-line and turnover with one slot per trading day and no blank weekend gaps."
  - id: E6
    kind: live
    proves: [M2, M6]
    by: Claude (read-only, operator's logged-in view or a viewer API key the operator provides), after child B is synced
    command: Playwright render of the main dashboard for code 2330, same assertions as E5 for panels 1, 7, 8, 9, and the Low marker visible on panel 1; screenshot attached
    intent: "The main dashboard's stock and TAIEX charts also step by trading day, and each K-line marks the period's low and high."
```

## Review record (rev 1 → rev 2, 2026-12-03)

- **Neon** (`gemini-4-neon-medium`, dispatch `tsd-v011-trading-day-axis-neon-review`): NEEDS FIXES, 11 findings.
- **Fable** (blind agent): NEEDS FIXES, 12 findings.
- Claude checked each against `origin/main` `7a86cda` and the plugin files; all confirmed. Overlap: unlisted test
  breakage, vacuous weekend clause in N2, silent Node skip, the threat model, lost number formats, `docs/data-model.md`,
  bare `ORDER BY` alias, N4 controls. Neon only: `grid.left` clipping, label crowding, zero-row guard, explicit
  `minIdx`, E4 async race, main-dashboard live check (E6), MA5 colour `#f2cc0c`. Fable only: banned-name must_not,
  `low_marker` gate preference. All folded into rev 2. D4 decided by the friend's answer (rev 2a).
