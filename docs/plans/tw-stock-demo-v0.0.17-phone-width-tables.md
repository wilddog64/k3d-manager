# tw-stock-demo v0.0.17 — tables that work on a phone (Valuation, 均線趨勢 (MA20), 近10個交易日, KD row)

**Status:** SPEC — rev 2, 2026-12-04 (blind reviews by Fable and Neon, both NEEDS FIXES, all findings taken; KD row added by the operator); intents approved, dispatch next
**Source:** `docs/tw-stock-demo/bugs/2026-12-04-tw-stock-demo-tables-cut-off-at-phone-width.md` (folds in
`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-pb-column-cut-off.md`); the KD (9,3,3) row seen in the
v0.0.16 live check
**Operator decisions (2026-12-04):** "Wrap + trim columns (Recommended)"; dates "Short date MM/DD (Recommended)"; the
two wide tables "Freeze first column (Recommended)"; KD row "Add to v0.0.17"
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Approved" (E1/E2 intents as sent with rev 2)
**Repo / branch:** `wilddog64/tw-stock-demo`, new branch `v0.0.17` from `main` @ `dc2bbfc`
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low–medium (dashboard JSON and tests; one SQL ordering trap, below)

## Context (inlined; the worker cannot read the bug doc)

Two Grafana dashboards: `dashboards/tw-stock-demo.json` (main) and `dashboards/tw-stock-taiex.json` (TAIEX public
share). On a 402 px phone each panel's table is 352 px wide (measured live 2026-12-04, Playwright, `role=grid`
`clientWidth` 352). Three tables cut off columns there: main panel 3 **Valuation** (5 columns), main panel 10
**均線趨勢 (MA20)** (7 columns), TAIEX panel 4 **近10個交易日** (6 columns). In TAIEX panel 5 the **KD (9,3,3)** row is
one line too short, so its two-line rate text spills over the row border.

**Grafana 12.4.15 (deployed on the hub), source at tag `v12.4.15`, read 2026-12-04:**
- `computeColWidths` (`packages/grafana-ui/src/components/Table/TableNG/utils.ts:925-950`): a column with
  `custom.width` gets exactly that; every other column gets `max(custom.minWidth ?? 150, (available − sum of fixed
  widths) / autoCount)`. The share is **not** reduced when another auto column sits above it, so a large `minWidth`
  overflows; only a fixed `custom.width` is subtracted first.
- `TableOptions.frozenColumns?: { left?: number }` (`packages/grafana-schema/src/common/common.gen.ts:1024`);
  `TablePanel.tsx:84` passes `options.frozenColumns?.left` to TableNG, which pins that many left columns while the
  rest scroll sideways (`TableNG.tsx:731`, `hooks.ts:510-529`). A partial `options` object merges onto the plugin
  defaults (TAIEX panel 3 already ships `{"showHeader": false}` and renders).
- `TableFieldOptions` has `minWidth`, `width`, `wrapText`, `wrapHeaderText` (`common.gen.ts:1074-1096`).
- Text space in a column: cell width − 13 (2 × 6 padding + 1 border, `hooks.ts:351-353`); header width − 14
  (`hooks.ts:284-301`). The measuring canvas adds 0.15 px letter-spacing per character (`utils.ts:107-112`).
- **Row height** (`getRowHeight`, `utils.ts:346-400`): for each row Grafana *estimates* every wrapped cell's line count
  from its character count (`getTextHeightEstimator`, `utils.ts:150-166`: a string with no space counts as one line),
  keeps the cell with the largest estimate (strict `>`, so on a tie the **leftmost** cell wins), and measures only that
  cell precisely. Panel 5's KD row: label `KD (9,3,3)` and rate `56% (n=64)` are both 10 characters, so the label
  wins, measures one line, and the row is 36 px while the rate needs two lines (live: rate cell `scrollHeight` 40 >
  `clientHeight` 35; 價量配合 row with the same 10-character rate is 56 px because its label is 4 characters).
- **Heights, measured live 2026-12-04 at 402 px:** header 34 px; one-line row 36 px; two-line row 56 px; a two-line
  header 56 px. A panel of height h is `h × 30 + (h − 1) × 8` px, of which about 48 px is title and padding; a
  sideways-scrolling table also loses up to 15 px to a scrollbar.

**Text widths, measured live 2026-12-04** with the table's own font (`400 14px Inter`; headers `500 14px Inter`), raw
(add letter-spacing 0.15 × characters, then 13 for a cell or 14 for a header): `12/04` 38; `40963.46` 66;
`40,963.46` 69; `3.26%` 44; `64.26` 39; `10.08` 36; `均線上` 42; `貼近均線` 56; `資料不足` 56;
`2330 台積電` 81; `3711 日月光投控` 102; `TAIEX 加權指數` 100; `0050 元大台灣50` 113; headers `Dividend yield` 95,
`Price vs` ≈ 55, `direction` 59. Every width below leaves at least 3 px over that sum.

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
  Its window ORDER BYs run on the raw date in CTEs; its final ORDER BY has no date.
- TAIEX panel 4: `to_char(trade_date, 'YYYY-MM-DD') AS trade_date` → `to_char(trade_date, 'MM/DD') AS trade_date`,
  **and** `ORDER BY trade_date DESC LIMIT 10` → `ORDER BY s.trade_date DESC LIMIT 10`.
- No other SQL text changes. Other panels' `YYYY-MM-DD` (K-line, volume, turnover, TAIEX chart) stay: they feed chart
  axes, not tables.

### 2. Main panel 3 Valuation — fits with no swipe
- `fieldConfig.defaults` `{}` → `{"custom": {"minWidth": 50, "wrapText": true}}`.
- `code` override gains `{"id": "custom.width", "value": 108}` after its `displayName`. At 352 px the other four
  columns get (352 − 108) / 4 = 61 px, 48 px of text space; the widest values (`3.26%` 44 + 1, a date ≈ 41) fit. In
  `code` (95 px of space) only `3711 日月光投控` (104) wraps.
- `dividend_yield` override: `displayName` `Dividend yield` → `Yield` (a 95 px header cannot fit 47 px); unit and
  decimals unchanged.
- `gridPos` `{0, 29, 8, 8}` → `{0, 29, 8, 12}` (phone: 34 + 7 × 36 + 56 = 342 px of table; h 12 ≈ 400 px, room for one
  more ticker). No `options` key (an existing test asserts none).
- Main panel 11 (stat tile `均線趨勢 ${code:text}`) `gridPos` `{8, 34, 16, 3}` → `{8, 34, 16, 7}`, so the desktop row
  ends at y 41 with Valuation and leaves no gap.

### 3. Main panel 10 均線趨勢 (MA20) — first column frozen
- `fieldConfig.defaults` `{}` → `{"custom": {"minWidth": 50, "wrapText": true, "wrapHeaderText": true}}`.
- Append, after each override's existing properties: `code` `custom.width` 120; `trade_date` `custom.minWidth` 56;
  `close` `custom.minWidth` 84; `ma20` `custom.minWidth` 84; `position` `custom.minWidth` 74; `ma20_direction`
  `custom.minWidth` 76; `signal` `custom.minWidth` 74. Phone width 120 + 56 + 84 + 84 + 74 + 76 + 74 = 568 px: the
  frozen `Code` column stays while about 216 px scrolls. Only `0050 元大台灣50` (115 in 107) wraps.
- Add `"options": {"showHeader": true, "frozenColumns": {"left": 1}}`.
- `gridPos` `{0, 37, 24, 13}` → `{0, 41, 24, 15}` (phone: 56 two-line header + 10 × 36 + 56 = 472 px, plus 15 px
  scrollbar = 487; h 15 ≈ 514 px).

### 4. TAIEX panel 4 近10個交易日 — first column frozen
- `fieldConfig.defaults` `{}` → `{"custom": {"minWidth": 50, "wrapText": true, "wrapHeaderText": true}}`.
- Append: `trade_date` `custom.width` 56; `close` `custom.minWidth` 86; `ma5` `custom.minWidth` 86; `position`
  `custom.minWidth` 74; `ma5_direction` `custom.minWidth` 76; `signal` `custom.minWidth` 74 (452 px; the date stays
  while about 100 px scrolls).
- Add `"options": {"showHeader": true, "frozenColumns": {"left": 1}}`.
- `gridPos` `{10, 15, 14, 11}` → `{10, 15, 14, 14}` (phone: 56 + 10 × 36 = 416 px, plus 15 = 431; h 14 ≈ 476 px).
- TAIEX panel 3 `gridPos` `{0, 15, 10, 11}` → `{0, 15, 10, 14}` (same desktop row); panel 5 `{0, 26, 24, 18}` →
  `{0, 29, 24, 18}`.

### 5. TAIEX panel 5 — KD row label without a space
- In panel 5's SQL `(5,'KD (9,3,3)')` → `(5,'KD(9,3,3)')` (one occurrence), and in its description
  `KD (9,3,3)（` → `KD(9,3,3)（` (one occurrence). A label with no space is estimated as one line and can never be the
  row's chosen cell, so Grafana measures the rate text and sizes the row for its two lines. No other text changes.

### 6. Tests
`tests/test_assets.py`:
- Update `PANEL_3_SQL`, `TREND_SQL`, `VALUATION_FIELD_CONFIG`, `TREND_FIELD_CONFIG` (`:8`) to the new exact values;
  the main `expected_grid` (`:224`: 3, 10, 11); `test_dashboard_v009_trend`'s two `gridPos` asserts (`:314`, `:319`)
  and add `table["options"] == {"showHeader": True, "frozenColumns": {"left": 1}}`; the TAIEX `gridPos` dict in
  `test_taiex_share_dashboard_contract` (`:339`), and in its `sql10` loop assert `to_char(trade_date, 'MM/DD')`,
  `"ORDER BY s.trade_date DESC LIMIT 10" in query` and `"YYYY-MM-DD" not in query`;
  `test_taiex_scorecard_panel_contract` `gridPos` (`:389`, y 26 → 29) and description (`:390`, `KD(9,3,3)`).
- Add an exact contract for TAIEX panel 4: `fieldConfig` equal to the full expected dict (defaults and all six
  overrides, existing properties first, the new width property last), `options` as above, exactly six overrides.
- Add `test_tables_fit_phone_or_freeze_first_column` with an explicit map of every table panel's columns in SQL order:
  main 3 `code, trade_date, pe, dividend_yield, pb`; main 10 `code, trade_date, close, ma20, position,
  ma20_direction, signal`; TAIEX 3 `item, text`; TAIEX 4 `trade_date, close, ma5, position, ma5_direction, signal`;
  TAIEX 5 `signal, reading, bull_rate, bear_rate`. Assert the map's keys equal every `type == "table"` panel on both
  dashboards, and each panel's `byName` override list equals its tuple in order. For each column take `custom.width`
  if its override sets one (fixed), else its override's `custom.minWidth`, else `defaults.custom.minWidth`, else 150
  (auto). Mirror Grafana: `rendered = fixed_sum + Σ max(min_i, (352 − fixed_sum) / auto_count)` over auto columns.
  Assert `rendered <= 352 + 1e-9`, **or** `options.frozenColumns.left == 1` and column 0 has a numeric `custom.width`
  with `0 < width <= 176`. (Today: TAIEX 3 `56 + max(150, 296) = 352`; TAIEX 5 `4 × max(50, 88) = 352`.)

`tests/test_sql.py` (Docker `test-sql`):
- `SIGNAL_NAMES` (`:17`): `"KD (9,3,3)"` → `"KD(9,3,3)"`.
- Valuation (`:701`): expected `2026-11-28` → `11/28`. Before that assert, insert one older row
  `('2317','2025-12-31',99.9,9.9,9.9)`; the expected rows stay exactly as today (2317 still shows `11/28`, `13.8`).
- Trend (`:819`): `trend_by_code[code][1] == max(trend_dates[:len(trend_cases[code])]).strftime("%m/%d")` (format the
  max date; never take the max of formatted strings); `:831` `trend_by_code["TAIEX"][1] == "12/31"`.
- Panel 4: `:870` first column equals `[d.strftime("%m/%d") for d in sorted(ma5_dates[-10:], reverse=True)]`; `:878`
  `ignored_rows[0][0] == ma5_cases[3][0][-1].strftime("%m/%d")`.
- New year-crossing read, placed directly after the `ignored_rows` assert (`:878`) and before any scorecard call
  (`replace_scorecard_rows`, `:464-465`, deletes the TAIEX rows it needs):
  `constrained_ma5(ma5_queries[4], [datetime.date(2026, 12, 25), datetime.date(2030, 1, 5)], 1)` (TAIEX `index_bar`
  rows exist on 2026-12-02..31 from the trend case, `:803-807`, and 2030-01-01..15 from the MA5 case, `:839-851`)
  returns 10 rows whose first column is exactly
  `["01/05","01/04","01/03","01/02","01/01","12/31","12/30","12/29","12/28","12/27"]`.
- `pg_typeof(trade_date)` asserts stay `text`.

### 7. Docs
- `docs/data-model.md`: Valuation row (`:62`) — "date only" → "date as MM/DD", header list `Dividend yield` → `Yield`;
  均線趨勢 (MA20) row (`:66`) — the Date column shows MM/DD, Code stays in view while the table scrolls sideways on a
  phone, and a stale row is visible by its Date (keep that sentence true); TAIEX panel 4 row (`:81`) — "dates as MM/DD;
  the date stays in view on a phone"; panel 5 row (`:82`) — if it names the KD signal, write `KD(9,3,3)`.
- `CHANGELOG.md`: new `## v0.0.17 (unreleased)` section at the top: "Valuation, 均線趨勢 (MA20) and 近10個交易日 work
  on a phone: dates as MM/DD, wrapped cells, and the two wide tables keep their first column in view. The KD row of
  the signal table is tall enough for its rates."

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | §1, §2, §3 |
| `dashboards/tw-stock-taiex.json` | §1, §4, §5 |
| `tests/test_assets.py` | §6 |
| `tests/test_sql.py` | §6 |
| `docs/data-model.md` | §7 |
| `CHANGELOG.md` | §7 |

## What NOT to do

- Do not change any other panel, query, title, description, mapping, color or panel id; do not reorder panels.
- Do not use an unqualified date name in any ORDER BY; do not change `YYYY-MM-DD` in chart queries.
- Do not drop a column or round a number; do not add `options` to Valuation.
- Do not weaken or delete an existing assertion except to change the exact values listed in §6.
- Do not edit the frozen run spec; report a needed change to an unlisted file. Do not commit, push or open a PR.

## Contract readers

Dashboard JSON is read by: `kustomization.yaml` (packs both files into the Grafana ConfigMap, unchanged shape);
`tests/test_assets.py` (constants `:5`, `:8`, `:14`, `:17-26`; `expected_grid` `:224`; `:313-319`; `:326-375`;
panel 5 `:385-411` incl. gridPos `:389` and description `:390`; panel 3 `:415-435`); `tests/test_sql.py`
(`SIGNAL_NAMES` `:17`, used at `:234`, `:428`, `:930`; queries loaded `:617-622`; valuation `:663`, `:701-702`;
trend `:795-831`; panel 4 `:868-878`; `replace_scorecard_rows` `:464-465`); `tests/test_promql.py` and
`docs/architecture.md` (file names only, unaffected); `docs/data-model.md:62,66,80-82`; `CHANGELOG.md:44` (history
line, leave). Header text `Dividend yield` appears only in `dashboards/tw-stock-demo.json:204`,
`tests/test_assets.py:23`, `docs/data-model.md:62` and `CHANGELOG.md:44`. The label `KD (9,3,3)` appears only in
`dashboards/tw-stock-taiex.json` (panel 5 SQL and description), `tests/test_assets.py:390` and `tests/test_sql.py:17`.
Grafana on the hub reads the ConfigMap through ArgoCD (k3d-manager `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`
pin, bumped after merge). The date text is shown only in Grafana; nothing parses it.

## Accepted trade-offs

- MM/DD drops the year. The dashboards cover 6 months; a stale MA20 row older than a year would show an ambiguous
  date. Clicking a Date header sorts by text (`01/02` before `12/31`).
- The two wide tables still scroll sideways on a phone (operator's choice: keep every column, freeze the first).
- Panels grow on desktop **and** phone (phones stack panels at their own height): Valuation +4, tile 11 +4, MA20 +2,
  TAIEX panels 3 and 4 +3 grid rows, with some empty space under the rows.
- Fixed `Code` widths apply at every size: `3711 日月光投控` (Valuation) and `0050 元大台灣50` (MA20) wrap on desktop
  too.
- Between Grafana's stacked layout and about 1000 px (tablet portrait) Valuation (w 8) is narrower than its columns and
  scrolls sideways without a frozen column; MA20 and panel 4 scroll at some intermediate widths. E2 checks 402 and
  1400 px.
- Heights fit today's 8 Valuation rows and 11 MA20 rows (default `STOCKDEMO_TICKERS`); each added ticker adds 36 px.
  A yield of 10% or more or a four-digit P/E would overflow Valuation's 48 px of text space (numbers do not wrap).
- Valuation's year-crossing check (M3) is an invariant: `dc2bbfc` already orders by `v.trade_date`, so it is proved on
  a named mutant, not on pre-fix code.

## Acceptance

```yaml
must:
  - id: M1
    text: Valuation, 均線趨勢 (MA20) and 近10個交易日 return the same rows and values as on dc2bbfc, with the date column as MM/DD text.
  - id: M2
    text: 近10個交易日 shows the ten latest stored trading days by calendar date, newest first, across a New Year boundary.
  - id: M3
    text: Valuation shows each code's latest row by calendar date even when an older row's MM/DD sorts higher as text.   # invariant on dc2bbfc; red on a mutant changing ORDER BY v.code, v.trade_date DESC to ORDER BY v.code, trade_date DESC (2317 shows 12/31, 99.9)
  - id: M4
    text: The three tables' fieldConfig, options, the KD label and every changed gridPos equal §2-§5 exactly; both dashboards' panels stay disjoint.
  - id: M5
    text: make test-all (pyflakes 3.2.0, Docker test-sql) is green.
must_not:
  - id: N1
    text: No table on either dashboard renders wider than 352 px at phone width unless it freezes a fixed-width first column.   # red on dc2bbfc (Valuation 750); red on mutants removing Valuation's defaults.minWidth, changing Valuation's code custom.width 108 to custom.minWidth 108 (renders 389.6), removing MA20's frozenColumns, and removing panel 4's trade_date custom.width
  - id: N2
    text: 近10個交易日 never orders or limits by the formatted date text.   # red on dc2bbfc (YYYY-MM-DD) and on a mutant reverting ORDER BY s.trade_date to ORDER BY trade_date (year-crossing read returns 12/31 first)
  - id: N3
    text: No changed table shows a four-digit year in its date column.   # red on dc2bbfc and on a mutant restoring 'YYYY-MM-DD' in main panel 10 only
  - id: N4
    text: The signal table's KD row label never contains a space (a spaced label ties the rate text and Grafana sizes the row one line short).   # red on dc2bbfc (label 'KD (9,3,3)'), in test_sql SIGNAL_NAMES rows and the test_assets description
interface:
  - dashboards/tw-stock-demo.json panels 3, 10, 11; dashboards/tw-stock-taiex.json panels 3, 4, 5 (gridPos only for 3; gridPos, KD label and description for 5)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4]
    command: make test-all (pyflakes 3.2.0, Docker test-sql) by Claude on the task branch; dc2bbfc's dashboards under the new tests (red); each mutant proven applied, red under the new tests
    intent: "Proves before release that the three tables show the same rows and numbers as today with dates as MM/DD, that the date order stays right across New Year, that every table on both dashboards either fits a phone or keeps its first column in view, and that the KD row's label can no longer make Grafana size the row too short."
  - id: E2
    kind: live
    proves: [M1, M4]
    command: after merge, pin bump and hub-deploy, Claude renders the TAIEX public share, and the main dashboard through its public share if not yet revoked (else the operator's logged-in phone view), at 402 px and 1400 px (Playwright, 0 page errors); Valuation's grid has scrollWidth <= clientWidth and scrollHeight <= clientHeight with 5 headers; MA20 and 近10個交易日 have no vertical inner scroll, and after scrolling each grid fully right the first column's left edge equals the grid's and the last column is fully visible; no cell in any table on either dashboard has scrollHeight > clientHeight or scrollWidth > clientWidth (the KD row included); at 1400 px no table scrolls; cell values equal a grafana_ro read of the three queries; the operator checks the phone view in Safari
    intent: "Shows on a phone that Valuation fits with no swipe, that the MA20 and 10-day tables keep the stock or date in view while you swipe to the other columns, that nothing is cut off or spills over a row (the KD row included), and that desktop shows the same tables, only taller."
```

## Worker environment

No network and no Docker; `tests/test_sql.py` skips its database part, so write those edits carefully (Claude runs
them in Docker). Worker gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`
(pyflakes may be missing; then run the pytest part and say so).

## Review dispositions (rev 1 → rev 2)

Fable (agent, blind) and Neon (`tsd-v0017-spec-neon`, blind), both NEEDS FIXES. Taken: panel 5 gridPos assert `:389`
missing from §5 (both); widths 1–2 px short once padding is 13/14 and letter-spacing 0.15 — all raised by ≥3 px (both;
Neon: MA20 `trade_date` minWidth 56); phone-fit test must mirror `computeColWidths` with an explicit column map, plus
the `custom.minWidth` mutant (both); rows are 36 px, not 34 — measured live and heights re-budgeted (Fable); placement
of the year-crossing read before `replace_scorecard_rows` (both); `max(dates).strftime` (both); N3 (Valuation) moved
to M3 as an invariant (Fable); trade-offs and contract-reader line refs completed (both). Bug priority: Fable P3,
Neon P2 — the higher stands until the operator decides.
