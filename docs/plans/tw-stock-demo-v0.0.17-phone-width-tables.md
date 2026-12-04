# tw-stock-demo v0.0.17 — tables that work on a phone (Valuation, 均線趨勢 (MA20), 近10個交易日)

**Status:** SPEC — rev 1, 2026-12-04; blind reviews (Fable, Neon) pending
**Source:** `docs/tw-stock-demo/bugs/2026-12-04-tw-stock-demo-tables-cut-off-at-phone-width.md` (folds in
`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-pb-column-cut-off.md`)
**Operator decisions (2026-12-04):** "Wrap + trim columns (Recommended)"; dates "Short date MM/DD (Recommended)"; the
two wide tables "Freeze first column (Recommended)"
**Intent approved:** (pending)
**Repo / branch:** `wilddog64/tw-stock-demo`, new branch `v0.0.17` from `main` @ `dc2bbfc`
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low–medium (dashboard JSON and tests; one SQL ordering trap, below)

## Context (inlined; the worker cannot read the bug doc)

Two Grafana dashboards: `dashboards/tw-stock-demo.json` (main) and `dashboards/tw-stock-taiex.json` (TAIEX public
share). On a 402 px phone each panel's table is 352 px wide (measured live 2026-12-04, Playwright, `role=grid`
`clientWidth` 352). Three tables cut off columns there: main panel 3 **Valuation** (5 columns), main panel 10
**均線趨勢 (MA20)** (7 columns), TAIEX panel 4 **近10個交易日** (6 columns).

**Grafana 12.4.15 (deployed on the hub), source at tag `v12.4.15`, read 2026-12-04:**
- `computeColWidths` (`packages/grafana-ui/src/components/Table/TableNG/utils.ts:925`): a column with
  `custom.width` gets exactly that; every other column gets `max(custom.minWidth ?? 150, (available − sum of fixed
  widths) / autoCount)`. No width settings → each column at least 150 px, so 750 / 1050 / 900 px tables.
- `TableOptions.frozenColumns?: { left?: number }` (`packages/grafana-schema/src/common/common.gen.ts:1024`);
  `TablePanel.tsx:84` passes `options.frozenColumns?.left` to TableNG, which pins that many left columns while the
  rest scroll sideways (`TableNG.tsx:731`).
- `TableFieldOptions` has `minWidth`, `width`, `wrapText`, `wrapHeaderText` (`common.gen.ts:1074-1096`); wrapped
  text and wrapped headers grow the row/header height.
- Height constants (`constants.ts`): line 22 px, cell padding 6 px each side; a 1-line row is 34 px, a 2-line row
  56 px, a 1-line header 34 px, a 2-line header 56 px. A panel of height h is `h × 30 + (h − 1) × 8` px, of which
  about 48 px is title and padding.

**Text widths, measured live 2026-12-04** with the table's own font (`400 14px Inter`; headers `500 14px Inter`), add
12 px cell padding: `12/04` 38; `2026-12-04` 80; `40963.46` 66; `40,963.46` 69; `3.26%` 44; `64.26` 39; `10.08` 36;
`均線上` 42; `貼近均線` 56; `資料不足` 56; `2330 台積電` 81; `3711 日月光投控` 102; `TAIEX 加權指數` 100;
`0050 元大台灣50` 113; headers `Dividend yield` 95, `Yield`-sized words ≤ 41, `Price vs` ≈ 55, `direction` 59.

**PostgreSQL ordering trap, proven on the hub 2026-12-04** (PostgreSQL 17.12, as `grafana_ro`):
`SELECT to_char(d,'MM/DD') AS d FROM (VALUES ('2026-12-31'::date),('2027-01-02'),('2026-12-30')) v(d) ORDER BY d DESC LIMIT 2`
returns `12/31, 12/30` — a bare name in ORDER BY that matches an output alias sorts by the **formatted text**. With
`ORDER BY v.d DESC` it returns `01/02, 12/31`. Today's dates are `YYYY-MM-DD`, whose text order equals date order, so
the unqualified `ORDER BY trade_date` in TAIEX panel 4 is harmless now and becomes wrong (wrong order and wrong 10
rows across New Year) once the alias is `MM/DD`. Every ORDER BY that touches the date must name the table column.

## Change

### 1. Dates as MM/DD (three queries)
- Main panel 3: `to_char(v.trade_date, 'YYYY-MM-DD') AS trade_date` → `to_char(v.trade_date, 'MM/DD') AS trade_date`.
  Its `ORDER BY v.code, v.trade_date DESC` is already qualified; keep it.
- Main panel 10: `to_char(s.trade_date, 'YYYY-MM-DD') AS trade_date` → `to_char(s.trade_date, 'MM/DD') AS trade_date`.
- TAIEX panel 4: `to_char(trade_date, 'YYYY-MM-DD') AS trade_date` → `to_char(trade_date, 'MM/DD') AS trade_date`,
  **and** `ORDER BY trade_date DESC LIMIT 10` → `ORDER BY s.trade_date DESC LIMIT 10`.
- No other SQL text changes. Other panels' `YYYY-MM-DD` (K-line, volume, turnover, TAIEX chart) stay: they feed chart
  axes, not tables.

### 2. Main panel 3 Valuation — fits with no swipe
- `fieldConfig.defaults` `{}` → `{"custom": {"minWidth": 50, "wrapText": true}}`.
- `code` override gains `{"id": "custom.width", "value": 108}` after its `displayName` (at 352 px the other four
  columns get (352 − 108) / 4 = 61 px each; widest value `3.26%` needs 56; only `3711 日月光投控` (114) wraps).
- `dividend_yield` override: `displayName` `Dividend yield` → `Yield` (95 px header cannot fit 61); unit and decimals
  unchanged.
- `gridPos` `{0, 29, 8, 8}` → `{0, 29, 8, 11}` (phone: 7 × 34 + 56 + 34 = 328 px of table; h 11 ≈ 362 px). No
  `options` key (test asserts none).

### 3. Main panel 10 均線趨勢 (MA20) — first column frozen
- `fieldConfig.defaults` `{}` → `{"custom": {"minWidth": 50, "wrapText": true, "wrapHeaderText": true}}`.
- Append, after each override's existing properties: `code` `custom.width` 116; `close` `custom.minWidth` 80;
  `ma20` `custom.minWidth` 80; `position` `custom.minWidth` 70; `ma20_direction` `custom.minWidth` 72; `signal`
  `custom.minWidth` 70. (`trade_date` uses the default 50.) Phone floor 116 + 50 + 80 + 80 + 70 + 72 + 70 = 538 px:
  the frozen `Code` column stays while about 190 px scrolls.
- Add `"options": {"showHeader": true, "frozenColumns": {"left": 1}}`.
- `gridPos` `{0, 37, 24, 13}` → `{0, 40, 24, 15}` (phone: 56 header + 10 × 34 + 56 (`0050 元大台灣50` wraps) = 452 px
  plus a scrollbar; h 15 ≈ 514 px).
- Main panel 11 (stat tile `均線趨勢 ${code:text}`) `gridPos` `{8, 34, 16, 3}` → `{8, 34, 16, 6}`, so the desktop row
  ends at y 40 with Valuation and leaves no gap.

### 4. TAIEX panel 4 近10個交易日 — first column frozen
- `fieldConfig.defaults` `{}` → `{"custom": {"minWidth": 50, "wrapText": true, "wrapHeaderText": true}}`.
- Append: `trade_date` `custom.width` 56; `close` `custom.minWidth` 82; `ma5` `custom.minWidth` 82; `position`
  `custom.minWidth` 70; `ma5_direction` `custom.minWidth` 72; `signal` `custom.minWidth` 70 (floor 432 px; the date
  stays while about 80 px scrolls).
- Add `"options": {"showHeader": true, "frozenColumns": {"left": 1}}`.
- `gridPos` `{10, 15, 14, 11}` → `{10, 15, 14, 13}` (phone: 56 + 10 × 34 = 396 px plus a scrollbar; h 13 ≈ 438 px).
- TAIEX panel 3 `gridPos` `{0, 15, 10, 11}` → `{0, 15, 10, 13}` (same desktop row); panel 5 `{0, 26, 24, 18}` →
  `{0, 28, 24, 18}`.

### 5. Tests
`tests/test_assets.py`:
- Update `PANEL_3_SQL`, `TREND_SQL`, `VALUATION_FIELD_CONFIG`, `TREND_FIELD_CONFIG` to the new exact values; update
  the main `expected_grid` (3, 10, 11), `test_dashboard_v009_trend`'s two `gridPos` asserts and add
  `table["options"] == {"showHeader": True, "frozenColumns": {"left": 1}}`; update the TAIEX `gridPos` dict in
  `test_taiex_share_dashboard_contract`, and in its `sql10` loop assert `to_char(trade_date, 'MM/DD')`,
  `"ORDER BY s.trade_date DESC LIMIT 10" in query` and `"YYYY-MM-DD" not in query`.
- Add an exact contract for TAIEX panel 4: `fieldConfig` equal to the full expected dict (defaults and all six
  overrides, existing properties first, the new width property last), `options` as above, exactly six overrides.
- Add `test_tables_fit_phone_or_freeze_first_column`: for every `type == "table"` panel on both dashboards compute the
  phone floor `Σ (custom.width if set, else custom.minWidth from the override, else from defaults, else 150)`; assert
  floor ≤ 352, **or** `options.frozenColumns.left == 1` and the first column has a `custom.width` ≤ 176. The test
  reads columns from the overrides' `byName` matchers in SQL column order; it must fail if a table has a column with
  no override (treat it as 150 from defaults).

`tests/test_sql.py` (Docker `test-sql`):
- Valuation expected rows: `2026-11-28` → `11/28`. Before that assert, insert one older row
  `('2317','2025-12-31',99.9,9.9,9.9)`; the expected rows stay exactly as today (2317 still shows `11/28`, `13.8`).
- Trend: `trend_by_code[code][1] == max(...)` compares with `.strftime("%m/%d")`; `trend_by_code["TAIEX"][1] == "12/31"`.
- Panel 4: `latest_ten` first column equals `[d.strftime("%m/%d") for d in sorted(ma5_dates[-10:], reverse=True)]`;
  `ignored_rows[0][0] == ma5_cases[3][0][-1].strftime("%m/%d")`.
- New year-crossing read of panel 4: `constrained_ma5(ma5_queries[4], [datetime.date(2026, 12, 25),
  datetime.date(2030, 1, 5)], 1)` (TAIEX `index_bar` rows exist on 2026-12-02..31 from the trend case and on
  2030-01-01..15 from the MA5 case) returns 10 rows whose first column is exactly
  `["01/05","01/04","01/03","01/02","01/01","12/31","12/30","12/29","12/28","12/27"]`.
- `pg_typeof(trade_date)` asserts stay `text`.

### 6. Docs
- `docs/data-model.md`: Valuation row — "date only" → "date as MM/DD", header list `Dividend yield` → `Yield`;
  均線趨勢 (MA20) row — say the Date column shows MM/DD and that Code stays in view while the table scrolls sideways
  on a phone; TAIEX panel 4 row — "dates as MM/DD; the date stays in view on a phone".
- `CHANGELOG.md`: new `## v0.0.17 (unreleased)` section at the top: "Valuation, 均線趨勢 (MA20) and 近10個交易日 work
  on a phone: dates as MM/DD, wrapped cells, and the two wide tables keep their first column in view."

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | §1, §2, §3 |
| `dashboards/tw-stock-taiex.json` | §1, §4 |
| `tests/test_assets.py` | §5 |
| `tests/test_sql.py` | §5 |
| `docs/data-model.md` | §6 |
| `CHANGELOG.md` | §6 |

## What NOT to do

- Do not change any other panel, query, title, description, mapping, color or panel id; do not reorder panels.
- Do not use an unqualified date name in any ORDER BY; do not change `YYYY-MM-DD` in chart queries.
- Do not drop a column or round a number; do not add `options` to Valuation.
- Do not weaken or delete an existing assertion except to change the exact values listed in §5.
- Do not edit the frozen run spec; report a needed change to an unlisted file. Do not commit, push or open a PR.

## Contract readers

Dashboard JSON is read by: `kustomization.yaml` (packs both files into the Grafana ConfigMap, unchanged shape);
`tests/test_assets.py` (constants at `:5`, `:14`, `:17-26`, `expected_grid` `:224`, `:313-314`, `:326-375`, panel 5
`:385-411`, panel 3 `:415-435`); `tests/test_sql.py` (queries loaded at `:617-622`; valuation `:701-702`; trend
`:811-831`; panel 4 `:868-878`); `tests/test_promql.py` and `docs/architecture.md` (file names only, unaffected);
`docs/data-model.md:62,66,80-82`; `CHANGELOG.md:44` (history line, leave). Header text `Dividend yield` appears only in
`dashboards/tw-stock-demo.json:204`, `tests/test_assets.py:23`, `docs/data-model.md:62` and `CHANGELOG.md:44`. Grafana
on the hub reads the ConfigMap through ArgoCD (`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` pin, k3d-manager,
bumped after merge). The date text is shown only in Grafana; nothing parses it.

## Accepted trade-offs

- MM/DD drops the year. The dashboards cover 6 months; a stale MA20 row (a code removed from `STOCKDEMO_TICKERS`)
  older than a year would show an ambiguous date. Clicking a Date header sorts by text (`01/02` before `12/31`).
- The two wide tables still scroll sideways on a phone (operator's choice: keep every column, freeze the first).
- Desktop: Valuation, MA20 and TAIEX panels 3–4 get taller, with some empty space under the rows.

## Acceptance

```yaml
must:
  - id: M1
    text: Valuation, 均線趨勢 (MA20) and 近10個交易日 return the same rows and values as on dc2bbfc, with the date column as MM/DD text.
  - id: M2
    text: 近10個交易日 shows the ten latest stored trading days by calendar date, newest first, across a New Year boundary.
  - id: M3
    text: Valuation shows each code's latest row by calendar date even when an older row's MM/DD sorts higher as text.
  - id: M4
    text: The three tables' fieldConfig, options and every changed gridPos equal §2-§4 exactly; both dashboards' panels stay disjoint.
  - id: M5
    text: make test-all (pyflakes 3.2.0, Docker test-sql) is green.
must_not:
  - id: N1
    text: No table on either dashboard needs more than 352 px of minimum column width unless it freezes a fixed-width first column.   # red on dc2bbfc (Valuation floor 750); red on mutants removing Valuation's defaults.minWidth, removing MA20's frozenColumns, and removing panel 4's trade_date custom.width
  - id: N2
    text: 近10個交易日 never orders or limits by the formatted date text.   # red on dc2bbfc (YYYY-MM-DD) and on a mutant reverting ORDER BY s.trade_date to ORDER BY trade_date (year-crossing read returns 12/31 first)
  - id: N3
    text: Valuation never picks a row by the formatted date text.   # red on a mutant changing ORDER BY v.code, v.trade_date DESC to ORDER BY v.code, trade_date DESC (2317 shows 12/31, 99.9)
  - id: N4
    text: No changed table shows a four-digit year in its date column.   # red on dc2bbfc and on a mutant restoring 'YYYY-MM-DD' in main panel 10 only
interface:
  - dashboards/tw-stock-demo.json panels 3, 10, 11; dashboards/tw-stock-taiex.json panels 3, 4, 5 (gridPos only for 3 and 5)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4]
    command: make test-all (pyflakes 3.2.0, Docker test-sql) by Claude on the task branch; dc2bbfc's dashboards under the new tests (red); each mutant proven applied, red under the new tests
    intent: "Proves before release that the three tables show the same rows and numbers as today with dates as MM/DD, that the date order stays right across New Year, and that every table on both dashboards either fits a phone or keeps its first column in view."
  - id: E2
    kind: live
    proves: [M1, M4]
    command: after merge, pin bump and hub-deploy, Claude renders the TAIEX public share, and the main dashboard through its public share if not yet revoked (else the operator's logged-in phone view), at 402 px and 1400 px (Playwright, 0 page errors); Valuation's grid has scrollWidth <= clientWidth and scrollHeight <= clientHeight with 5 headers and no clipped cell; MA20 and 近10個交易日 have no vertical inner scroll, and after scrolling each grid fully right the first column's left edge equals the grid's and the last column is fully visible; no clipped cell; at 1400 px no table scrolls; cell values equal a grafana_ro read of the three queries; the operator checks the phone view
    intent: "Shows on a phone that Valuation fits with no swipe, that the MA20 and 10-day tables keep the stock or date in view while you swipe to the other columns, that nothing is cut off, and that desktop shows the same tables, only taller."
```

## Worker environment

No network and no Docker; `tests/test_sql.py` skips its database part, so write those edits carefully (Claude runs
them in Docker). Worker gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`
(pyflakes may be missing; then run the pytest part and say so).
