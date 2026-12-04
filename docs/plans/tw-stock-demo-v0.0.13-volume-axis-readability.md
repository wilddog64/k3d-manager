# tw-stock-demo v0.0.13 — volume and turnover bar charts: a y-axis you can read

**Status:** DRAFT rev 1 — spec written 2026-12-04 from the stub; Neon + Fable blind reviews pending; intents not yet sent
**Approval:** operator, 2026-12-04 — "would max() work?" → "yes, please" (fit the axis to the data); "let's start with
default" (volume in 張, panel height 6)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.13` cut from `main` `0d19a7c` (v0.0.12 merge)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude.
**Risk:** low (one chart script, one SQL column, three panel heights, tests)
**Source:** operator, 2026-12-04: "this seems to be too hard to tell as y-axis has only two numbers?" (phone screenshot of
the 2330 Volume panel: labels `50,000,000` and `100,000,000` only, bars about 40 px tall)

## Intent lines (for the operator)

- **I1.** On a phone, the Volume chart and both TAIEX turnover charts show about four round numbers on the y-axis
  instead of two, and the tallest bar reaches near the top of the chart instead of sitting low in it.
- **I2.** Volume is shown in 張 (1 張 = 1,000 shares), as Taiwanese trading apps show it, so 2330's bars read about
  `50,000`, not `50,000,000`; the panel title says `(張)`.
- **I3.** Nothing else changes: the K-line, the colours, the dates, the tooltip format, the MA5 tile and the 近10個交易日
  table stay as they are; the panels below the taller charts just move down.

## Context (inlined; the worker cannot read other specs)

All three bar panels draw with the Business Charts panel (ECharts 5.6.0) and share one script,
`dashboards/echarts/bars.js`; each panel's `options.getOption` is the exact stripped text of that file
(`tests/test_assets.py:284-302` asserts it):

| Panel | Dashboard | Query | `gridPos` today |
|---|---|---|---|
| `Volume` (id 7) | `dashboards/tw-stock-demo.json` | `daily_bar.volume` as `up_volume` / `down_volume` | `{x 0, y 21, w 16, h 4}` |
| `TAIEX turnover (億元)` (id 9) | `dashboards/tw-stock-demo.json` | `index_bar.value / 100000000.0` | `{x 0, y 8, w 24, h 4}` |
| `TAIEX turnover (億元)` (id 2) | `dashboards/tw-stock-taiex.json` | same as id 9 | `{x 0, y 9, w 24, h 4}` |

Today, `bars.js:23` sets `yAxis.splitNumber: 2` (about two intervals, so two labels), `h: 4` leaves about 40 px of plot
on a phone (`bars.js:21` reserves 16 px top and 56 px bottom), and the axis top is ECharts' own round-up (for 2330,
`100,000,000` above a tallest bar of about `93,000,000`).

`daily_bar.volume` is in **shares** from every source: TWSE `STOCK_DAY_ALL` `TradeVolume` and `STOCK_DAY` column 1
(`stockdemo/parse.py:41,51`, 成交股數) and FinMind `Trading_Volume`. The turnover panels are already in 億元 (values up
to a few thousand).

Scripts must not use `fetch`, `XMLHttpRequest`, `WebSocket`, `window`, `document`, `globalThis`, `self`, `parent`,
`frames`, `opener`, `constructor`, `locationService`, `eventBus`, `eval`, `Function(`, `import(` (the safety scan in
`tests/test_echarts_scripts.py:11-12`). Keep the script stateless.

## Proof (Claude, m4, 2026-12-04, ECharts 5.6.0 from npm, server-side render 400 × 140)

Evidence: `docs/tw-stock-demo/evidence/2026-12-04-v0.0.13-proof-echarts-axis-max.txt` (k3d-manager repo).

- A `yAxis.max` function gets `{min, max}` of the full data extent and a `null` return leaves the max unfixed (ECharts'
  default): `lib/coord/scaleRawExtentInfo.js:80-89, 133-141`.
- With `splitNumber: 4` and `max: (v) => niceCeil(v.max)`:

| Data max | Axis extent | Ticks |
|---|---|---|
| 93,456,789 | 0 – 95,000,000 | 0, 20M, 40M, 60M, 80M, 95M |
| 123,456,789 | 0 – 150,000,000 | 0, 30M, 60M, 90M, 120M, 150M |
| no data (`null`) | default | default |
| today (`splitNumber: 2`, no max) | 0 – 100,000,000 | 0, 50M, 100M |

## Change

1. **`dashboards/echarts/bars.js`:**
   - Add `const niceCeil = (m) => { if (!Number.isFinite(m) || m <= 0) return null; const step = 5 * 10 ** (Math.floor(Math.log10(m)) - 1); return Math.ceil(m / step) * step; };`
     so `niceCeil` rounds up to the next multiple of `5 × 10^(floor(log10 m) − 1)`. Expected values:

     | Input | Output |
     |---|---|
     | 0, −5, `NaN`, `null` | `null` |
     | 1 | 1 |
     | 9,999 | 10,000 |
     | 93,456 | 95,000 |
     | 100,000 | 100,000 |
     | 123,456 | 150,000 |
     | 5,432.1 | 5,450 |
     | 93,456,789 | 95,000,000 |

   - Change `yAxis` to `{ type: 'value', splitNumber: 4, max: (v) => niceCeil(v.max), axisLabel: …unchanged…, splitLine: …unchanged… }`.

   Nothing else in the script changes: `number()`, the tooltip, the legend, the grid, the x-axis and the colours stay
   as they are.
2. **Panel 7 SQL:** `volume` becomes `volume / 1000.0` in both `CASE` arms. Keep the column names `up_volume` /
   `down_volume` and everything else in the query. The title becomes `Volume (張)`. Add to the description:
   ` Volume in 張 (1 張 = 1,000 shares).`
3. **Heights:** panels 7, 9 and share panel 2 become `h: 6`. The panels below move down by 2 or 4 rows. Expected
   `gridPos` values (no overlap; `tests/test_assets.py:54-62` `_disjoint` checks it):

   | Dashboard | Panel | New `gridPos` |
   |---|---|---|
   | main | 8 | `{0, 0, 24, 8}` |
   | main | 9 | `{0, 8, 24, 6}` |
   | main | 1 | `{0, 14, 16, 9}` |
   | main | 7 | `{0, 23, 16, 6}` |
   | main | 2 | `{16, 14, 8, 15}` |
   | main | 3 | `{0, 29, 8, 8}` |
   | main | 4 | `{8, 29, 6, 5}` |
   | main | 5 | `{14, 29, 6, 5}` |
   | main | 6 | `{20, 29, 4, 5}` |
   | main | 11 | `{8, 34, 16, 3}` |
   | main | 10 | `{0, 37, 24, 13}` |
   | share | 1 | `{0, 0, 24, 9}` |
   | share | 2 | `{0, 9, 24, 6}` |
   | share | 3 | `{0, 15, 8, 11}` |
   | share | 4 | `{8, 15, 16, 11}` |

   Panel 2 (flows) grows to `h: 15` so it stays level with the K-line and Volume column.
4. Copy the new stripped `bars.js` into the `getOption` of main panels 7 and 9 and share panel 2.
5. `CHANGELOG.md`: add a `## v0.0.13 (unreleased)` line. `docs/data-model.md:59`: the Volume row says 張 (1,000 shares)
   with about four axis labels; the example becomes `45,000`.

**Dropped from the stub:** axis labels in 萬/億. The script is shared with the turnover panels, which are already in
億元, and TAIEX turnover above 10,000 億 would then print as `1萬`, meaning 1 萬億. With volume in 張 and turnover in
億元, plain thousands-separated labels stay at most 6 digits.

## Known look (operator decides with the intents)

With a fitted max, ECharts keeps its round step and adds the max as the last tick: 0, 20,000, 40,000, 60,000, 80,000,
95,000. The top gap is shorter than the others, though every label is round. Options:

- **(a)** Accept it, as the stub's approved rule gives. Claude recommends (a).
- **(b)** Round the max up to a multiple of ECharts' own step instead (93,456 → 100,000, even gaps). The tallest bar
  then reaches 93% of the height instead of 98%.

## Files

| File | Change |
|---|---|
| `dashboards/echarts/bars.js` | `niceCeil`, `splitNumber: 4`, `max` |
| `dashboards/tw-stock-demo.json` | panels 7 and 9 `getOption`; panel 7 SQL, title, description; the `gridPos` table above |
| `dashboards/tw-stock-taiex.json` | panel 2 `getOption`; the `gridPos` table above |
| `tests/test_echarts_scripts.py` | `niceCeil` table, axis options, legacy fields pinned |
| `tests/test_assets.py` | `expected_grid` (`:224`), panel 7 SQL (`:273`) and title (`:255`), share `gridPos` |
| `tests/test_sql.py` | panel 7 against Postgres returns 張 |
| `CHANGELOG.md`, `docs/data-model.md` | as above |

## What NOT to do

- Do not change `kline.js`, the turnover SQL, panel ids, uids, the dashboard titles, the MA5 tile or the 近10個交易日
  table.
- Do not change `number()`, the tooltip, the legend, the grid margins, the x-axis or the colours in `bars.js`.
- Do not add npm dependencies, CI steps or any banned name. Keep no state between calls.
- Do not edit the frozen run spec. Report any needed change to an unlisted file.

## Contract readers

- **`options.getOption` of main panels 7 and 9 and share panel 2.**
  - Writer: this change.
  - Reader: Business Charts in viewers' browsers.
  - Test readers:
    - `tests/test_assets.py:284-302` (getOption equals the stripped script);
    - `tests/test_assets.py:346-355` (share panel 2 equals main panel 9 apart from `id` and `gridPos`, so both stay in step);
    - `tests/test_echarts_scripts.py:30-40` (labels and formatters, unchanged).
- **Panel 7 `rawSql`, `title` and `description`.**
  - Readers:
    - `tests/test_assets.py:255` (title map, becomes `Volume (張)`) and `:273` (SQL);
    - `tests/test_sql.py` (dashboard SQL against Postgres).
  - `README.md:6,11` say "volume" without units: no change.
- **`gridPos`.**
  - Readers: `tests/test_assets.py:224-230` (main, exact) and `tests/test_assets.py:309-323` (panels 10 and 11, exact:
    becomes `{0, 37, 24, 13}` and `{8, 34, 16, 3}`).
- **Hub pin.** The hub serves whatever tw-stock-demo commit k3d-manager pins in
  `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (`targetRevision`, today `0d19a7c`). After the PR merges,
  Claude bumps the pin to the merge commit on the open k3d-manager release branch, and the operator runs
  `make hub-deploy`.

## Acceptance

```yaml
must:
  - id: M1
    text: bars.js yAxis has splitNumber 4 and max (v) => niceCeil(v.max); niceCeil matches the Change table for every row (null for 0, negative, NaN, null).
  - id: M2
    text: Panel 7 returns volume / 1000.0 as up_volume / down_volume, title "Volume (張)", description ends with the 張 sentence; turnover SQL unchanged.
  - id: M3
    text: Main panels 7, 9 and share panel 2 are h 6 and every gridPos equals the Change table; no panels overlap.
  - id: M4
    text: The three bar panels' getOption equal the stripped bars.js; number(), tooltip, legend, grid, xAxis and colours are unchanged (full-dict asserts of the harness output against the pre-change script on the same frame, apart from yAxis.splitNumber and yAxis.max).
must_not:
  - id: N1
    text: The bar y-axis never asks for two splits.   # red on 0d19a7c (bars.js:23 splitNumber 2)
  - id: N2
    text: The bar y-axis top is never left to ECharts' default when data exists (niceCeil(93,456) is 95,000, not absent).   # red on 0d19a7c (no max)
  - id: N3
    text: niceCeil never returns a fixed max for empty or non-positive data.   # red on a mutant returning 0 for m <= 0
  - id: N4
    text: Volume is never shown in shares.   # red on 0d19a7c (panel 7 SQL selects volume)
interface:
  - getOption text of main panels 7, 9 and share panel 2; panel 7 rawSql, title and description; gridPos of all panels on both dashboards
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    command: Claude runs make test-all (with Docker test-sql) outside the sandbox under REQUIRE_NODE=1; the new tests against 0d19a7c (red for N1, N2, N4) and the N3 mutant (red); the old and new bars.js on the same frame through the Node harness, diffing the JSON so the only differences are yAxis.splitNumber and yAxis.max
    intent: "Proves before release that the bar charts ask for about four labels and a fitted top, that volume is in 張, and that nothing else in the charts changed."
  - id: E2
    kind: live
    proves: [M1, M2, M3]
    command: after merge, pin bump and hub-deploy, Claude renders the main dashboard (2330) and the friend's public share at 402 px and 1400 px (Playwright), 0 console errors, each bar panel showing at least 4 y-axis labels, the tallest bar above 80% of the plot height, and Volume labels in 張; the operator checks the phone view, pass or fail
    intent: "Shows on the real site, at phone width, that the volume and turnover charts have readable y-axes and volume reads in 張."
```

## Worker environment

No network (no PyPI, no npm) and no Docker. Node is on PATH for the script tests. Worker gate:
`make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests` (`tests/test_sql.py` skips without
`psql`). `make test-all` also runs the Docker `test-sql` target, so it is Claude's verify and land gate, run outside the
sandbox.
