# tw-stock-demo v0.0.13 — volume and turnover bar charts: a y-axis you can read

**Status:** LANDED — tw-stock-demo@9eaa6226 on branch v0.0.13 (land 2026-12-04, out-of-scope fixture approved by the operator); offline_tested; release PR, pin bump and live check pending
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (operator, 2026-12-04, approving the I1–I3 intent lines of both v0.0.13 and v0.0.14 rev 2 sent that day)
**Approval:**
- operator, 2026-12-04 — "would max() work?" → "yes, please" (fit the axis to the data);
- "let's start with default" (volume in 張, panel height 6);
- axis rule "Even steps, top labelled" chosen 2026-12-04 after both reviews, replacing the rev 1 `niceCeil` rule.

**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.13` cut from `main` `0d19a7c` (v0.0.12 merge)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude.
**Risk:** low (one chart script, one SQL column, one title, three panel heights, tests)
**Source:** operator, 2026-12-04: "this seems to be too hard to tell as y-axis has only two numbers?" (phone screenshot of
the 2330 Volume panel: labels `50,000,000` and `100,000,000` only, bars about 40 px tall)

## Intent lines (for the operator)

- **I1.** On a phone, the Volume chart and both TAIEX turnover charts show 4 to 7 evenly spaced round numbers on the
  y-axis instead of two, with a number at the top, and the tallest bar reaches at least three quarters of the chart's
  height.
- **I2.** Volume is shown in 張 (1 張 = 1,000 shares), as Taiwanese trading apps show it, so 2330's bars read about
  `50,000`, not `50,000,000`; the panel title says `Volume (張)`.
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

Today:
- `bars.js:23` sets `yAxis.splitNumber: 2`: about two intervals, so two labels.
- `h: 4` leaves about 40 px of plot on a phone (`bars.js:21` reserves 16 px top and 56 px bottom).
- The axis top is ECharts' own round-up.

`daily_bar.volume` is in **shares** from every source: TWSE `STOCK_DAY_ALL` `TradeVolume` and `STOCK_DAY` column 1
(`stockdemo/parse.py:41,51`), TPEx `TradingShares` (`:124`) and FinMind `Trading_Volume` (`:134`). The repo fixture
`tests/fixtures/twse_stock_day_2330_202611.json` peaks at 110,714,587 shares (110,715 張). The turnover panels are already
in 億元 (values up to a few thousand). In each row exactly one of `up_*` / `down_*` is non-null, so the stacked bar height
is that one value.

Scripts must not use `fetch`, `XMLHttpRequest`, `WebSocket`, `window`, `document`, `globalThis`, `self`, `parent`,
`frames`, `opener`, `constructor`, `locationService`, `eventBus`, `eval`, `Function(`, `import(` (the safety scan in
`tests/test_echarts_scripts.py:11-12`). Keep the script stateless.

## Proof (Claude, m4, 2026-12-04, ECharts 5.6.0 from npm, server-side render 400 × 140)

Evidence (k3d-manager repo): `docs/tw-stock-demo/evidence/2026-12-04-v0.0.13-proof-echarts-axis-max.txt` (how a fixed
`max` behaves) and `docs/tw-stock-demo/evidence/2026-12-04-v0.0.13-axis-options.txt` (the three rules compared).

- Over 600 data maxima from 1,000 to 1,000,000, setting `interval` and `max` together gives:
  - even gaps every time;
  - a labelled top every time;
  - 4–7 labels;
  - a worst fill (tallest bar ÷ axis top) of 75.3%.
- The rev 1 rule (fitted `max` only):
  - put 2330's 110,715 at 74%, with a worst fill of 66.7%;
  - left the top gap uneven for 36% of maxima;
  - hid the top label when it sat close to the previous tick.

## Change

1. **`dashboards/echarts/bars.js`:**
   - Add the step function:
     ```js
     const axisStep = (m) => { if (!Number.isFinite(m) || m <= 0) return null; const q = m / 4, e = 10 ** Math.floor(Math.log10(q)), f = q / e; return Math.max(1, (f < 1.5 ? 1 : f < 2.5 ? 2 : f < 4 ? 3 : f < 7 ? 5 : 10) * e); };
     ```
     It picks a round step (1, 2, 3, 5 or 10 × 10^k, never below 1) for about four gaps.
   - Compute `dataMax` as the largest per-row sum over all series of the finite `Number(value)` entries. Use `-Infinity`
     when no value is finite.
   - Set `const step = axisStep(dataMax)`.
   - `yAxis` becomes:
     ```js
     { type: 'value', splitNumber: 4, ...(step ? { interval: step, max: Math.ceil(dataMax / step) * step } : {}), axisLabel: …unchanged…, splitLine: …unchanged… }
     ```
     When `step` is `null` (no finite positive value), there is no `interval` or `max` key, and ECharts' default applies.
   - Expected values (computed in Node 2026-12-04):

     | `dataMax` | `step` | `max` | labels |
     |---|---|---|---|
     | 0, −5, `NaN`, `Infinity`, `-Infinity` | `null` (no keys) | — | default |
     | 1 | 1 | 1 | 2 |
     | 3 | 1 | 3 | 4 |
     | 7.3 | 2 | 8 | 5 |
     | 9,999 | 2,000 | 10,000 | 6 |
     | 15,500 | 3,000 | 18,000 | 7 |
     | 61,000 | 20,000 | 80,000 | 5 |
     | 93,456 | 20,000 | 100,000 | 6 |
     | 100,000 | 30,000 | 120,000 | 5 |
     | 110,715 | 30,000 | 120,000 | 5 |
     | 5,432.1 | 1,000 | 6,000 | 7 |
     | 6,100 | 2,000 | 8,000 | 5 |

   Nothing else in the script changes: `number()`, the tooltip, the legend, the grid, the x-axis and the colours stay as
   they are.
2. **Panel 7:** `volume` becomes `volume / 1000.0` in both `CASE` arms, with the same column names `up_volume` /
   `down_volume` and everything else in the query as it is. The title becomes `Volume (張)`. The description does
   **not** change: `tests/test_assets.py:251-252` pins it to the shared Taipei-time text, and the title carries the
   unit.
3. **Heights:** panels 7, 9 and share panel 2 become `h: 6`; the panels below move down by 2 or 4 rows. Expected
   `gridPos`, with no overlap on either dashboard:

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

   Main panel 2 (flows) grows to `h: 15` so it stays level with the K-line and Volume column.
4. Copy the new stripped `bars.js` into the `getOption` of main panels 7 and 9 and share panel 2.
5. **Tests:**
   - **`tests/test_echarts_scripts.py`:**
     - Extend `run_script` (`:15-23`) to also return the formatter outputs over
       `[0, -1, 1234.5, 93456, null, '', 'bad']` for `axisLabel.formatter` and `tooltip.valueFormatter`.
     - Add a frame helper with `up_volume` and `down_volume`, in single-year and multi-year versions.
     - Assert the table above: `interval` and `max` for each `dataMax`, given as one non-null value per row, the others
       null. For the non-positive and non-finite rows, assert there is no `interval` or `max` key.
     - Assert that every non-null `max` is a whole multiple of `interval` and gives at least 4 labels for `dataMax ≥ 3`.
     - Assert the whole `result` JSON equals the pre-change script's output on the same frames, apart from
       `yAxis.splitNumber`, `yAxis.interval` and `yAxis.max`. Keep the pre-change script's expected JSON as a test
       fixture, generated once from `0d19a7c`'s `bars.js`.
   - **`tests/test_assets.py`:**
     - `expected_grid` (`:224`).
     - Panel 7 title in the title map (`:255`) and SQL (`:273`).
     - The panels 10 and 11 `gridPos` asserts (`:314`, `:319`).
     - In `test_taiex_share_dashboard_contract`, add the exact share `gridPos` values and `assert _disjoint(shared["panels"])`.
   - **`tests/test_sql.py`:**
     - Look up the volume panel by `id == 7`, not by title (`:149`).
     - Expect `Decimal(1000 + index) / Decimal(1000)` at `:228` and `:230`.
6. **`CHANGELOG.md` and docs:**
   - `CHANGELOG.md`: add a `## v0.0.13 (unreleased)` line.
   - `docs/data-model.md:59`: the Volume row becomes `Volume (張)`, in 張 (1,000 shares), with 4–7 even y-axis labels;
     the example becomes `45,000`.

## Files

| File | Change |
|---|---|
| `dashboards/echarts/bars.js` | `axisStep`, `dataMax`, `yAxis.interval` / `max` |
| `dashboards/tw-stock-demo.json` | panels 7 and 9 `getOption`; panel 7 SQL and title; the `gridPos` table above |
| `dashboards/tw-stock-taiex.json` | panel 2 `getOption`; the `gridPos` table above |
| `tests/test_echarts_scripts.py` | step table, harness formatter probes, old-vs-new JSON |
| `tests/fixtures/bars_prechange.json` | pre-change `bars.js` output on the new frames (rev 2 listed only the folder; land refused it as out of scope; operator approved the out-of-scope land 2026-12-04: "approved") |
| `tests/test_assets.py` | `:224`, `:255`, `:273`, `:314`, `:319`; share `gridPos` and `_disjoint` |
| `tests/test_sql.py` | `:149` lookup by id, `:228-230` 張 |
| `CHANGELOG.md`, `docs/data-model.md` | as above |

## What NOT to do

- Do not change `kline.js`, the turnover SQL, panel descriptions, panel ids, uids, dashboard titles, the MA5 tile or the
  近10個交易日 table.
- Do not change `number()`, the tooltip, the legend, the grid margins, the x-axis or the colours in `bars.js`.
- Do not add npm dependencies, CI steps or any banned name. Keep no state between calls.
- Do not edit the frozen run spec. Report any needed change to an unlisted file.

## Contract readers

- **`options.getOption` of main panels 7 and 9 and share panel 2.**
  - Writer: this change.
  - Reader: Business Charts in viewers' browsers.
  - Test readers:
    - `tests/test_assets.py:284-302` (getOption equals the stripped script);
    - `tests/test_assets.py:346-355` (share panel 2 equals main panel 9 apart from `id` and `gridPos`);
    - `tests/test_echarts_scripts.py:15-23` (the harness, extended) and `:30-40` (labels and formatters, unchanged
      values).
- **Panel 7 `rawSql` and `title`.**
  - Readers:
    - `tests/test_assets.py:255` (title map) and `:273` (SQL);
    - `tests/test_sql.py:149` (lookup by title, becomes by id) and `:220-230` (values, become 張).
  - `tests/test_assets.py:251-252` (panel 7 description) does not change, because the description is not edited.
  - `README.md:6,11` say "volume" without units, so they don't change.
- **`gridPos`.** Readers:
  - `tests/test_assets.py:224-230` (main, exact);
  - `tests/test_assets.py:314,319` (panels 10 and 11, exact);
  - share panels have no `gridPos` assert today; this change adds one.
- **Packaging.** `kustomization.yaml:21-33` builds the dashboard ConfigMaps from the whole files. It needs no change.
- **Hub pin.**
  - The hub serves whatever tw-stock-demo commit k3d-manager pins in
    `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (`targetRevision`, today
    `0d19a7c937290b3eee734e14e530bae0400fd76c`).
  - `scripts/tests/plugins/argocd_tw_stock_demo.bats:11` requires a full 40-hex SHA.
  - After the PR merges, Claude bumps the pin to the full merge SHA on the open k3d-manager release branch, and the
    operator runs `make hub-deploy`.

## Acceptance

```yaml
must:
  - id: M1
    text: bars.js sets yAxis.interval = axisStep(dataMax) and yAxis.max = ceil(dataMax / step) * step for every non-null row of the Change table, with splitNumber 4; max is a whole multiple of interval.
  - id: M2
    text: Panel 7 returns volume / 1000.0 as up_volume / down_volume and is titled "Volume (張)"; its description and the turnover SQL are unchanged.
  - id: M3
    text: Main panels 7, 9 and share panel 2 are h 6 and every gridPos on both dashboards equals the Change table; neither dashboard has overlapping panels.
  - id: M4
    text: The three bar panels' getOption equal the stripped bars.js; on the same frames the result JSON equals 0d19a7c's apart from yAxis.splitNumber, interval and max, and labels and both formatters give identical outputs over the probe list.
must_not:
  - id: N1
    text: The bar y-axis never asks for two splits.   # red on 0d19a7c (bars.js:23 splitNumber 2)
  - id: N2
    text: The bar y-axis top is never left to ECharts when a positive value exists (dataMax 110,715 gives interval 30,000 and max 120,000).   # red on 0d19a7c (no interval or max)
  - id: N3
    text: No interval or max key is set when no value is finite and positive (all-null, all-zero, empty).   # red on a mutant returning step 1 for m <= 0 or non-finite
  - id: N4
    text: Volume is never shown in shares.   # red on 0d19a7c (panel 7 SQL selects volume)
  - id: N5
    text: The axis top is never off the step grid (uneven top gap).   # red on a mutant with max = dataMax rounded up to 5 x 10^(k-1) (the rev 1 rule) for dataMax 93,456
interface:
  - getOption text of main panels 7, 9 and share panel 2; panel 7 rawSql and title; gridPos of all panels on both dashboards
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    command: Claude runs make test-all (with Docker test-sql) outside the sandbox under REQUIRE_NODE=1; the new tests against 0d19a7c (red for N1, N2, N4) and the N3 and N5 mutants (red, each proven applied); and Claude's own ECharts 5.6.0 render of the new bars.js on the table's maxima, checking even gaps, a labelled top and 4-7 labels
    intent: "Proves before release that the bar charts use even, round steps with a labelled top, that volume is in 張, and that nothing else in the charts changed."
  - id: E2
    kind: live
    proves: [M1, M2, M3]
    command: after merge, pin bump and hub-deploy, Claude takes the bar panels' rows from the main dashboard (2330) and the friend's public share (Grafana query API), computes the expected step and top, and renders both dashboards at 402 px and 1400 px (Playwright screenshots, 0 console errors), checking by eye that the labels match the expected steps with a labelled top, at least 4 labels, and Volume in 張; the operator checks the phone view, pass or fail
    intent: "Shows on the real site, at phone width, that the volume and turnover charts have even, readable y-axes and volume reads in 張."
```

## Worker environment

No network (no PyPI, no npm) and no Docker. Node is on PATH for the script tests. Worker gate:
`make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`. `tests/test_sql.py` skips without
`psql`, so the `:149` and `:228-230` edits are checked only at Claude's gate: `make test-all` with the Docker `test-sql`
target, outside the sandbox.

## Review dispositions (rev 1 → rev 2, 2026-12-04)

Reviews: `docs/reviews/2026-12-04-tw-stock-demo-v0.0.13-v0.0.14-specs-fable.md` (F) and `…-neon.md` (N).

| # | Finding | Disposition |
|---|---|---|
| F1, N1 | `niceCeil(5,432.1)` is 5,500, not 5,450 | Superseded: the rule is replaced (operator's choice); the new table was computed in Node |
| F2, N2 | `test_sql.py:149` title lookup and `:228-230` shares; `test_assets.py:251-252` description | Fixed: lookup by id, 張 values; description no longer edited |
| F9, N3 | the JSON harness drops functions, so `max` and the formatters are invisible | Fixed by design: `interval` and `max` are numbers in the JSON; the harness probes formatters over a list; old-vs-new JSON fixture |
| F7, N4 | E2's 80% fill fails on correct code (2330: 74%) | Fixed: the new rule's proven floor is 75%; E2 checks against the computed step, and says how (query API + screenshots) |
| F8, N5 | the top label is hidden or crowded near the previous tick | Fixed by the new rule: the top is always on the step grid (N5) |
| N6 | `-Infinity`/`Infinity` (ECharts' empty-data input) not in the table | Fixed: in the table and in N3 |
| N7 | no share `gridPos` or `_disjoint` assert | Fixed: added |
| F18, N8 | TPEx omitted from the sources | Fixed: `parse.py:124`, `:134` |
| F19, N9 | fractional steps below 10 | Fixed: the step is never below 1 |
| F20 | N3 reachable only through all-null/all-zero columns | Accepted: N3 tests through the frame |
| F21 | `kustomization.yaml` reader | Fixed: listed |
| N10 | exact lines for panels 10/11; `data-model.md:59` title | Fixed |
| N11 | the pin needs a full 40-hex SHA | Fixed: stated |
