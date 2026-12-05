# tw-stock-demo v0.0.11 — child B2: PR #13 review fixes

**Status:** LANDED — tw-stock-demo@970197b2 (auto: land 2026-12-03; verify pending); ready for dispatch
**Parent:** `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` (rev 2c); follows child B (`tsd-v011-child-b-trading-day-panels`, landed `d434046`)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "approved" (parent I1-I6, E1-E6). These fixes make the landed code meet those approved lines; no new intent.
**Source:** blind Neon review of PR #13 (`tsd-v011-pr13-neon-review`), NEEDS FIXES, 7 findings; all checked by Claude, 6 confirmed as written, 1 (labels) confirmed with a different cause
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.11` (head `d434046`)
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (chart scripts, tests, docs)

## Context (inlined)

v0.0.11 replaced six Grafana panels with the Business Charts (ECharts) panel so the K-line and volume bars use a
trading-day (category) X axis. Each panel's `options.getOption` is the exact text (stripped) of
`dashboards/echarts/kline.js` or `dashboards/echarts/bars.js`; `tests/test_assets.py` asserts that match, so **every
script change must be copied into the panels** (main dashboard panels 1, 8 use kline.js; 7, 9 use bars.js; share
dashboard panel 1 uses kline.js, panel 2 bars.js). The plugin bundles ECharts 5.6.0. Scripts must not use `fetch`,
`XMLHttpRequest`, `WebSocket`, `document.`, `window.`, `locationService`, `eventBus`, `eval`, `Function(`, `import(`.

## Changes

1. **Tooltip nulls (both scripts).** Formatters return `-` for `null`, `undefined` or non-numeric input instead of
   `0`/`NaN` (bars always have one of `up_*`/`down_*` null; MAs are null before their window fills). Applies to
   `tooltip.valueFormatter` and the Y-axis formatter.
2. **Date labels (both scripts).** Replace `dateLabel`. Proven with ECharts 5.6.0 (Claude, m4, 2026-12-03): the
   formatter's `index` is the category index, but with ~125 dates ECharts labels about every third date and skips the
   first trading day of a new year, and it calls the formatter more than once and out of order. So the rule must be
   stateless: if the first and last dates in `trade_date` have different years, every label is `YY/MM/DD`; otherwise the
   label at index 0 is `YYYY/MM/DD` and all others `MM/DD`. Tooltip keeps the full `YYYY-MM-DD`.
3. **Markers point at the candle (kline.js).** The arrow sits between the label and the candle and points at it: high
   marker label above, arrow pointing down; low marker label below, arrow pointing up (`symbol: 'arrow'`, rotate
   180 for high, 0 for low, `symbolOffset` so the arrow does not cover the wick tip). Drop the redundant ternary.
4. **SQL tests (`tests/test_sql.py`).**
   - Seed `index_bar` TAIEX rows on `2026-09-30` and `2026-12-01`.
   - For `taiex` and `taiex_turnover`, assert every date is within `2026-10-01..2026-11-30` and that `pg_typeof(trade_date)` is `text`.
   - In the MA edge loop, assert `len(edge_rows) == 10`.
   - Remove the no-op `.replace("'TAIEX'", "'TAIEX'")`.
5. **Asset tests (`tests/test_assets.py`).**
   - Replace the dead `KLINE_V005_SQL` with a v0.0.11 K-line SQL constant.
   - Assert exact SQL for main panels 1, 7, 8, 9 and share 1, 2. The TAIEX and turnover SQL derive from the constants, as the old `test_dashboard_v008_taiex` did.
   - Restore: no `${code` in panels 8/9 SQL; panels 8/9 `description` unchanged from `7a86cda`; panel id order `[...][-4:] == [8, 9, 10, 11]`.
6. **Script tests (`tests/test_echarts_scripts.py`).**
   - Labels on both scripts: index 0 within a single year; a same-year `MM/DD` label; the `YY/MM/DD` form when the range spans two years.
   - `bars` Y-axis format is `1,235`; formatters return `-` for `null`.
   - Both empty forms (`[]` and a zero-row frame) on both scripts.
   - Markers: a `null` in `low`/`high` is skipped; a single-digit month/day date gives e.g. `最低 8.00(1/5)`.
   - Marker arrows: high has rotate 180 and label `top`; low has rotate 0 and label `bottom`.
7. **Docs.** `docs/data-model.md:57`: TAIEX turnover type reads `Business Charts / ECharts bars`. `CHANGELOG.md`: remove the double blank line.

## Files

| File | Change |
|---|---|
| `dashboards/echarts/kline.js`, `dashboards/echarts/bars.js` | 1, 2, 3 |
| `dashboards/tw-stock-demo.json`, `dashboards/tw-stock-taiex.json` | sync `getOption` text for the six panels only |
| `tests/test_sql.py`, `tests/test_assets.py`, `tests/test_echarts_scripts.py` | 4, 5, 6 |
| `docs/data-model.md`, `CHANGELOG.md` | 7 |

## What NOT to do

- Do not change SQL, panel ids, `gridPos`, titles, descriptions, uids or any panel other than the six `getOption`s.
- Do not add npm dependencies, CI steps, or any banned name; do not keep any label state between formatter calls.
- Do not edit the frozen run spec; report a needed change to an unlisted file.

## Acceptance

```yaml
must:
  - id: M1
    text: Tooltip and Y-axis formatters in both scripts return "-" for null/undefined/non-numeric values.
  - id: M2
    text: Labels are YY/MM/DD on every tick when the range spans two years; otherwise YYYY/MM/DD at index 0 and MM/DD elsewhere; no state between calls.
  - id: M3
    text: High marker arrow points down at the candle with its label above; low marker arrow points up with its label below.
  - id: M4
    text: The six panels' getOption equal the stripped script files; make test-all green with REQUIRE_NODE=1.
must_not:
  - id: N1
    text: No formatter renders 0 or NaN for a null value.   # red on d434046: Number(null) -> 0
  - id: N2
    text: No two-year range renders a 2027 label without a year.   # red on d434046 (dates[i-1] rule)
  - id: N3
    text: The TAIEX and turnover queries do not return a row outside the substituted range, and the MA edge query returns exactly 10 rows.   # red on a mutant removing $__timeFilter from panel 9
interface:
  - getOption text of the six panels (unchanged contract, new behaviour)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3]
    command: make test-all (REQUIRE_NODE=1), plus Claude's pre-fix run of the new script tests against d434046 scripts and the panel-9 filter mutant
    intent: "Hovering shows '-' for days without a value, the year is never lost at a year change, the high/low arrows point at the candles, and the turnover chart is proven to respect the time range."
```
