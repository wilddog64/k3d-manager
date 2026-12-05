# tw-stock-demo v0.0.16 — PR #17 review follow-ups and a phone-width rate table (TAIEX share dashboard)

**Status:** LIVE-VERIFIED — tw-stock-demo PR #18 merge `dc2bbfc0` via deploy/hub `17d10f44`: Claude E2 at 402/1400 px and operator phone check ("Pass"), 2026-12-04
**Source:** [`docs/issues/2026-12-04-tw-stock-demo-pr17-neon-review.md`](../issues/2026-12-04-tw-stock-demo-pr17-neon-review.md) findings 1–5 (deferred from v0.0.15 by the operator, 2026-12-04); Claude's v0.0.15 E2 live check (panel 5 cut off at 402 px)
**Approval:** operator, 2026-12-04 — panel 5 layout: "Shorter text + wrap (Recommended)" (drop the rate prefixes from the cells, the headers carry them, wrap every column, taller panel)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Approved" (rev 2 intents I1 and I2 as sent 2026-12-04)
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.16` cut from `main` (v0.0.15 merge `1016f1e`)
**Risk:** medium (panel 3 SQL restructured, its output must not change; panel 5 text and layout change on the friends' link)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.

## Intent lines (for the operator)

- **I1 (offline):** "Proves before release that the cleaned-up explanation gives exactly the same five lines as today's
  on every test case, that the rate table's numbers are unchanged apart from the shorter text, and that the
  strengthened tests catch every broken setting the review found."
- **I2 (live):** "Shows on the friend's link, on a phone, that the whole signal table fits on screen with no sideways or
  inner scrolling, and that the explanation panel still reads the same."

## Why

v0.0.15 merged with five review findings deferred: all were test strength or SQL structure, not wrong output (Neon and
Claude each recomputed every case with exact fractions: 0 mismatches). This release closes them. Separately, on a phone
panel 5's two rate columns are off screen: the table is 600 px wide inside a 352 px panel.

## Context (inlined; the worker cannot read other specs)

**Share dashboard** `dashboards/tw-stock-taiex.json` (uid `tw-stock-taiex`), a Grafana **public dashboard**: no template
variables (public mode does not substitute them). Panels: 1 K-line `{0,0,24,9}`; 2 turnover `{0,9,24,6}`; 3 MA5
explanation table `{0,15,10,11}` (5 rows `item`, `text`); 4 latest ten days `{10,15,14,11}`; 5 scorecard table
`{0,26,24,12}` (9 rows `signal`, `reading`, `bull_rate`, `bear_rate`). Panels 3–5 read only `index_bar`.

**Panel 3 rounding pairs (definition, unchanged).** Three pairs: (`close`, `ma5`) on the 價格 line; (`ma5_prev`, `ma5`)
and (`close`, `out_close`) on the 均線 line. Each pair is decided on its own, both numbers at the same precision:
integers (`'FM999,999,990'`), unless `round(a) = round(b) AND a <> b`; then 2 decimals (`'FM999,999,990.00'`), unless
`round(a, 2) = round(b, 2) AND a <> b`; then 3 decimals (`'FM999,999,990.000'`). The 3-decimal tier applies only to the
two pairs containing `ma5` (closes have 2 decimals, so (`close`, `out_close`) never collides at 2). Today's SQL repeats
this CASE inside each direction branch (`>`, `<`, `=`) of both lines: 18 copies, several unreachable (in an `=` branch
`a <> b` is false).

**Panel 3's 過去 line.** `同樣情況 <M> 次，隔日上漲 <p>%（全部 <b>%）` when M ≥ 30. Because M counts rows with n ≥ 6 that
have a next row, M ≥ 30 implies the baseline total ≥ 35, so `CASE WHEN totals.total<30 THEN '樣本不足'` inside that branch
(and `if b<30` in the test reference) can never run.

**Panel 5 today.** Rows: 合計, six signals, 整理（回檔）, 整理（反彈）. Rate cells: signal rows `'<pct>% (n=<count>)'`;
合計 `'上漲日 <pct>% (n=N)'` / `'下跌日 <pct>% (n=N)'`; 整理 rows `'隔日上漲 <pct>% (n=M)'` / `'隔日下跌 <pct>% (n=M)'`; any
side with count < 30 shows `'樣本不足 (n=<count>)'`. Headers (displayName overrides): 訊號, 今日, 過去偏多準確率,
過去偏空準確率. The final `ORDER BY CASE signal WHEN '合計' THEN 0 … WHEN 'RSI (14)' THEN 6 WHEN '整理（回檔）' THEN 8 WHEN
'整理（反彈）' THEN 9 ELSE 10 END` repeats the nine names; the `output` CTE already has a `sort_key` (0–6) that the outer
`UNION ALL` drops. `fieldConfig.defaults` is `{}`.

**Grafana 12.4.15 (deployed on the hub), why 600 px.** Source at tag `v12.4.15`, read 2026-12-04:
`packages/grafana-ui/src/components/Table/TableNG/utils.ts` `computeColWidths` gives every column without
`custom.width` the width `Math.max(field.config.custom?.minWidth ?? COLUMN.DEFAULT_WIDTH, (availWidth - definedWidth) /
autoCount)`, and `constants.ts` sets `COLUMN.DEFAULT_WIDTH: 150` and `COLUMN.MIN_WIDTH: 50`. Four auto columns are
therefore at least 4 × 150 = 600 px. Setting `custom.minWidth` lowers that floor. Wrapping: `shouldTextWrap(field)` is
`Boolean(field.config.custom?.wrapText)`, and a wrapped string field whose renderer is `AutoCellRenderer` gets a
row-height measurer (`utils.ts`, the measurer setup loop); `Cells/renderers.tsx` maps both `auto` and
`color-background` to `AutoCellRenderer`. So `custom.wrapText: true` grows each row to its wrapped text in all four
columns, including the colour-background `reading` column. On a narrow screen Grafana stacks every panel at full width
and keeps each panel's `gridPos.h`. Height budget (`constants.ts`: `TABLE.LINE_HEIGHT 22`, `CELL_PADDING 6`,
`HEADER_HEIGHT 34`): at 402 px each column is about 88 px, so every row wraps to 2 lines (56 px) and the 合計 row to 3
(78 px): 34 + 78 + 8 × 56 = 560 px of table. A panel of height h is `h × 30 + (h − 1) × 8` px, less about 48 px of title
and padding: h 16 gives about 552 px (too tight), h 18 about 628 px.

## Change

### 1. Panel 3 SQL: one formatting step per rounding pair (finding 2, nit 5b)

- Add one CTE (named `fmt`) that selects `FROM vals` (never `FROM latest`, which has no row when `index_bar` is empty)
  and carries `n`, `close`, `ma5`, `ma5_prev`, `out_close`, `out_date`, `case_name`, plus six display strings: `close_p`, `ma5_p` (pair `close`,
  `ma5`, three tiers), `prev_m`, `ma5_m` (pair `ma5_prev`, `ma5`, three tiers), `close_o`, `out_o` (pair `close`,
  `out_close`, two tiers). Each string is one CASE written once. The 價格 and 均線 lines use only these strings; their
  direction branches keep only the words (高於/低於/等於, 上升/下降/持平) and the line templates. The 價格 and 均線 lines
  select `FROM fmt`; for n < 6 and zero rows the strings are NULL and the lines take their `需至少 6 個交易日` branch.
- In panel 3's SQL `'FM999,999,990.000'` appears exactly 4 times (today 12), `'FM999,999,990.00'` exactly 6 and
  `'FM999,999,990'` exactly 6 (each quoted literal counted on its own).
- Remove the unreachable `CASE WHEN totals.total<30 THEN '樣本不足' ELSE … END` in the 過去 line (keep its ELSE).
- **Output must not change:** every case gives byte-identical rows to v0.0.15's query. Rows for n < 6 and zero rows
  are unchanged.

### 2. Panel 5: shorter rate text, wrapping, taller (operator's choice)

- Rate cells of the 合計 row become `'<pct>% (n=N)'` (no `上漲日 ` / `下跌日 `); of the 整理 rows `'<pct>% (n=M)'` (no
  `隔日上漲 ` / `隔日下跌 `). Percentages, counts, the 30-day threshold and `樣本不足 (n=…)` cells are unchanged. The six
  signal rows, the 合計 `reading` and every `reading` cell are unchanged.
- Headers: `bull_rate` displayName `隔日上漲`, `bear_rate` displayName `隔日下跌`. 訊號 and 今日 unchanged.
- `fieldConfig.defaults` becomes exactly `{"custom": {"minWidth": 50, "wrapText": true}}`. Overrides unchanged except the
  two displayNames.
- `gridPos` `{0, 26, 24, 18}` (h 12 → 18; height budget in Context). Desktop shows empty space under the rows.
- Order: carry a `sort_key` through the outer `UNION ALL` (整理（回檔） 7, 整理（反彈） 8) and end with `ORDER BY
  sort_key` (nit 5e). Row order unchanged.
- `description`, exactly:
  `過去統計，不代表未來走勢；僅供示範，非投資建議。訊號：收盤 vs MA5（收盤在5日均線上/下）；MA5 vs MA20（5日均線在20日均線上/下）；MA5 方向（5日均線往上/往下）；價量配合（漲/跌且成交金額大於前5日均額）；KD (9,3,3)（K>D且K<80 偏多，K<D且K>20 偏空）；RSI (14)（50–70 偏多，30–50 偏空）。隔日上漲 = 該訊號偏多的日子裡，下一個交易日收盤上漲的比例；隔日下跌 = 該訊號偏空的日子裡，下一個交易日收盤下跌的比例；n = 計入天數，每邊至少 30 天才顯示。合計列算全部日子，是同期大盤本身的漲跌比例，可作比較基準；整理列算該情況的日子。整理（回檔）＝收盤在均線下但均線仍上升；整理（反彈）＝收盤在均線上但均線仍下降。Past statistics, not a forecast. Demo, not investment advice.`
- Title, dashboard description, panels 1–4 and their gridPos unchanged.

### 3. Tests

- **`tests/test_sql.py`:**
  - `_ma5_pair` (`:25-37`): the 2- and 3-decimal formats quantize with `ROUND_HALF_UP` explicitly, never the context's
    mode (nit 5a). New unit test: `_ma5_pair(Decimal("1.005"), Decimal("1.015")) == ("1.01", "1.02")` and
    `_ma5_pair(Decimal("1.0005"), Decimal("1.0015"), moving_average=True) == ("1.001", "1.002")` (today
    `("1.00", "1.02")` and `("1.000", "1.002")`).
  - Reference: drop the unreachable `if b<30` (`:86`); drop the four prefixes in `scorecard_reference` (`:224-225`,
    `:244`).
  - **Three new hand cases** in `ma5_hand_cases` (`:136-154`), dates from `make_ma5_rows` (start 2026-01-01), each with
    a literal in `test_ma5_explanation_reference_hand_case_literals_and_properties` (`:252`) and a property assert on
    which pair collides:
    - `round_close_out_only`, closes `999.90, 1000.60, 1000.60, 1000.60, 1000.60, 1000.40`: (`close`, `out_close`)
      collides at the integer, (`ma5_prev`, `ma5`) = (1000.46, 1000.56) does not. Literal:
      `整理（回檔）` / `收盤 1,000 低於均線 1,001，偏弱` / `1,000→1,001 上升：今收 1,000.40 高於移出的 1/1 收盤 999.90` /
      `價格在均線下但均線仍上升，方向不一致` / `同樣情況 0 次，樣本不足（需 30 次）`.
    - `round_rebound_three_decimals`, closes `105.00, 100.00, 100.00, 100.00, 99.99, 100.00`: (`close`, `ma5`) =
      (100.00, 99.998) at 3 decimals with close above, while (`ma5_prev`, `ma5`) = (100.998, 99.998) and (`close`,
      `out_close`) stay integers (no existing case has (`close`, `ma5`) at 3 decimals without (`ma5_prev`, `ma5`) too).
      Literal: `整理（反彈）` / `收盤 100.000 高於均線 99.998，偏強` / `101→100 下降：今收 100 低於移出的 1/1 收盤 105` /
      `價格在均線上但均線仍下降，方向不一致` / `同樣情況 0 次，樣本不足（需 30 次）`.
    - `round_pullback_two_decimals`, closes `100.00, 100.30, 100.30, 100.30, 100.30, 100.20`: all three pairs at 2
      decimals, close below. Literal: `整理（回檔）` / `收盤 100.20 低於均線 100.28，偏弱` /
      `100.24→100.28 上升：今收 100.20 高於移出的 1/1 收盤 100.00` / `價格在均線下但均線仍上升，方向不一致` /
      `同樣情況 0 次，樣本不足（需 30 次）`.
  - **Samples literals (finding 4):** expand the single `matching_row[2]` check (`:291-296`) to the full reference rows
    1, 8 and 9 of panel 5:
    - `samples_pullback`: `['合計', '2 多 / 4 空 / 0 中性', '49% (n=239)', '46% (n=239)']`,
      `['整理（回檔）', '今日', '69% (n=32)', '19% (n=32)']`, `['整理（反彈）', '—', '27% (n=33)', '70% (n=33)']`;
    - `samples_rebound`: `['合計', '5 多 / 1 空 / 0 中性', '48% (n=239)', '47% (n=239)']`,
      `['整理（回檔）', '—', '62% (n=34)', '32% (n=34)']`, `['整理（反彈）', '今日', '42% (n=33)', '55% (n=33)']`;
    - keep the check that the matching 整理 row's `bull_rate` equals panel 3's 過去 `p` and `M`, now as
      `f"{rate} (n={m})"`.
  - **grafana_ro on every case (finding 3):** `compare_scorecard` (`:856-862`) runs the query as owner and as
    `grafana_ro` (`readonly_args`) and asserts `owner == reader == expected`, as `compare_explanation` does. This also
    covers the 29→30 boundary loops (`:944-968`), which call only `compare_scorecard`. The standalone main-fixture
    check (`:880-882`) stays.
  - Literal updates for the prefix change: `:914` (`["100% (n=30)", "0% (n=30)"]`), `:918`
    (`["51% (n=219)", "45% (n=219)"]`); the zero-row, four-row and eight-row literals (`:901-911`) are unchanged.
  - Remove the duplicate direct `("zero rows", [])` entry (`:884`); the `ma5_hand_cases` one stays and still meets the
    zero-row literal branch (nit 5c).
- **`tests/test_assets.py`:**
  - share contract (`:339`): panel 5 gridPos h 18. Panel 4's SQL check (`:370`) also bans `inst_flow`, `valuation` and
    `ticker`.
  - panel 5 contract (`:385-408`): gridPos, the new description, displayNames 隔日上漲/隔日下跌,
    `p["fieldConfig"]["defaults"] == {"custom": {"minWidth": 50, "wrapText": True}}`, SQL ends with `ORDER BY sort_key`
    and contains no `THEN 8 WHEN`; exactly 4 overrides with exact property-id sets (`{"displayName"}` for `signal`,
    `bull_rate`, `bear_rate`; `{"displayName", "custom.cellOptions", "mappings", "thresholds"}` for `reading`, replacing
    the `>=` at `:398`); `p.get("options", {}) == {}`; `prometheus` added to the banned sources (`:404`); remove the
    duplicate `"$" not in sql` (`:408`, nit 5d).
  - panel 3 contract (`:411-424`, finding 1): exactly 2 overrides, every matcher `{"id": "byName", ...}`; exact values:
    `item` `custom.width` 56; `text` `custom.wrapText` `True`, `custom.cellOptions` `{"type": "color-background"}`,
    `thresholds` `{"mode": "absolute", "steps": [{"color": "transparent", "value": None}]}`, `mappings` exactly the
    one-element list `[{"type": "value", "options": {...}}]` with six entries (偏多 red 0, 偏空 green 1, 整理（回檔） gray 2,
    整理（反彈） gray 3, 整理 gray 4, 資料不足 transparent 5);
    SQL contains none of `$`, `daily_bar`, `inst_flow`, `valuation`, `ticker`, `prometheus`; the three format-literal
    counts above (4, 6, 6); `樣本不足` occurs once and `total<30` / `total < 30` not at all (nit 5b).

### 4. Docs

- `CHANGELOG.md`: `## v0.0.16 (unreleased)` — one line: panel 5 fits a phone (shorter rate text, wrapped columns);
  panel 3 SQL and test hardening from the v0.0.15 review.
- `docs/data-model.md:82` (panel 5 row): the columns are 隔日上漲 / 隔日下跌 and wrap on narrow screens.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex.json` | panel 3 SQL (`fmt` CTE, unreachable branch); panel 5 SQL text and order, defaults, displayNames, gridPos, description |
| `tests/test_sql.py` | `_ma5_pair` rounding; reference prefixes and `b<30`; three hand cases; samples literals; grafana_ro in `compare_scorecard`; literal updates; duplicate zero-rows case |
| `tests/test_assets.py` | share contract gridPos; panel 5 contract; panel 3 contract values |
| `CHANGELOG.md`, `docs/data-model.md` | as above |

## What NOT to do

- Do not change any panel 3 output, panel 5's percentages or counts, the 30-day threshold, the six signal rows, or the
  `reading` column. Do not touch panels 1–2, panel 4, `dashboards/tw-stock-demo.json`, `sql/`, `stockdemo/` or
  `deploy/`.
- Do not set `custom.width` on any panel 5 column, and do not add `wrapHeaderText`.
- Do not add a dashboard variable, `$__timeFilter`, or a table other than `index_bar`. Do not use `預測`, `買`, `賣`.
- Do not weaken or delete an existing assertion except those this spec replaces. Do not edit the frozen run spec;
  report any needed change to an unlisted file. Do not commit.

## Contract readers

- **Panel 5 cell text, displayNames, defaults, gridPos, description.** Writer: this change. Readers:
  - Grafana public dashboard (queries as `grafana_ro` through `tw-stock-pg`);
  - `tests/test_sql.py:224-225`, `:244` (reference prefixes), `:291-296` (samples check), `:914`, `:918` (literals),
    `:856-862` (`compare_scorecard`), `:901-911` (zero/four/eight-row literals, unchanged);
  - `tests/test_assets.py:339` (gridPos), `:389-390` (gridPos, description), `:396` (displayNames), `:404-408` (SQL
    checks);
  - `docs/data-model.md:82`; `kustomization.yaml` dashboard ConfigMap (whole file, no change).
- **Panel 3 SQL.** Readers: `tests/test_sql.py:594` (reads panels 3–5 by id), `:825-839` (`constrained_ma5` asserts
  `FROM index_bar WHERE code = 'TAIEX'` occurs once; the `fmt` CTE must not repeat that string), `:864-875`
  (`compare_explanation`), `:880-882` (main-fixture reader check); `tests/test_assets.py:411-424`.
- **Read-only role:** no grant change.
- **Hub pin:** k3d-manager `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (full 40-hex, per
  `scripts/tests/plugins/argocd_tw_stock_demo.bats:11`). After merge Claude bumps it; the operator runs `make hub-deploy`.

## Acceptance

```yaml
must:
  - id: M1
    text: Panel 3's SQL formats each rounding pair once (format literals .000 ×4, .00 ×6, integer ×6), has no unreachable baseline 樣本不足 branch, and its rows equal the Decimal reference on the main fixture and every hand case, including round_close_out_only, round_rebound_three_decimals and round_pullback_two_decimals with the literals in this spec, as owner and as grafana_ro.
  - id: M2
    text: Panel 5 returns 9 rows in the same order (ORDER BY sort_key); 合計 and 整理 rate cells read '<pct>% (n=<count>)' or '樣本不足 (n=<count>)'; headers 隔日上漲/隔日下跌; defaults exactly {custom {minWidth 50, wrapText true}}; gridPos {0,26,24,18}; the description exactly as written; owner == grafana_ro == reference on the main fixture and every hand case; samples_pullback and samples_rebound rows 1, 8, 9 equal the literals in this spec.
  - id: M3
    text: The panel 3 contract test asserts exactly two byName overrides and the exact value of every property, and the absence of $, daily_bar, inst_flow, valuation, ticker and prometheus from its SQL; the panel 5 contract asserts exact override property sets and no panel options.
  - id: M4
    text: _ma5_pair rounds its 2- and 3-decimal formats half up regardless of the decimal context.
  - id: M5
    text: On a phone (402 px) and a desktop (1400 px) the public share shows all 9 rows and 4 columns of panel 5 with no sideways or inner scroll, and panel 3's five lines read as in v0.0.15 for the same data.
must_not:
  - id: N1
    text: Panel 3's text never differs from v0.0.15's for the same rows; no rounding pair's precision depends on another pair's collision.   # new tests red on: a mutant whose close_o/out_o fallback requires both 均線 pairs to collide (round_close_out_only; this mutant passes v0.0.15's tests: the gap found); one gating (close, ma5)'s 3-decimal tier on (ma5_prev, ma5) colliding (round_rebound_three_decimals; passes v0.0.15's tests); one dropping the 2-decimal tier of (close, ma5) (round_pullback_two_decimals)
  - id: N2
    text: The panel 3 contract test never accepts a broken style or source.   # red on six mutants applied to the dashboard: wrapText false; cellOptions {"type":"auto"}; threshold colour red; 整理（回檔） mapping removed; text matcher byRegexp; '/* valuation */' added to the SQL. Each passes v0.0.15's test.
  - id: N3
    text: No panel 5 column is held at Grafana's 150 px default minimum width, so the table never needs a sideways scroll at 402 px.   # red on the v0.0.15 dashboard (fieldConfig.defaults {}), and on a mutant adding custom.width 150 to the bull_rate override
  - id: N4
    text: 合計 and 整理 rate cells never carry 上漲日, 下跌日, 隔日上漲 or 隔日下跌, and no percentage, count or 樣本不足 cell changes.   # red on the v0.0.15 panel 5 SQL
  - id: N5
    text: A panel 5 hand case never passes when grafana_ro cannot read it or reads something different from the owner.   # red on a mutant that revokes SELECT on index_bar from grafana_ro after the hand-case loop, before the 29→30 boundary loops (passes v0.0.15's tests, whose boundary loops query as owner only)
  - id: N6
    text: _ma5_pair never shows 1.005 as 1.00 or 1.0005 as 1.000.   # red on v0.0.15 tests/test_sql.py (gives ("1.00","1.02") and ("1.000","1.002"))
  - id: N7
    text: Panels 3-5 never read a variable, $__timeFilter or a table other than index_bar; the dashboard has no template variables and never contains 預測, 買 or 賣.   # red on a mutant adding $__timeFilter(trade_date) to panel 5 and one adding 預測 to its description
interface:
  - panel 3 output columns item, text (5 rows), unchanged; panel 5 output columns signal, reading, bull_rate, bear_rate (9 rows)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5, N6, N7]
    command: Claude runs make test-all (Docker test-sql) outside the sandbox on the task branch, under the pyflakes 3.2.0 venv; each mutant proven applied and red (N1, N2, N5 also shown green under v0.0.15's tests); Claude runs v0.0.15's panel 3 SQL (tw-stock-demo 1016f1e) and the new SQL in Docker on the main fixture and every hand case as grafana_ro and diffs the outputs (must be identical), and does the same for panel 5 after stripping the four prefixes; Claude's independent Fraction implementation reproduces the three new hand cases and the samples rows
    intent: "Proves before release that the cleaned-up explanation gives exactly the same five lines as today's on every test case, that the rate table's numbers are unchanged apart from the shorter text, and that the strengthened tests catch every broken setting the review found."
  - id: E2
    kind: live
    proves: [M2, M5]
    command: after merge, pin bump and hub-deploy, Claude renders the public share at 402 px and 1400 px (Playwright screenshots, 0 page errors); panel 5's table container has scrollWidth <= clientWidth and scrollHeight <= clientHeight and shows 9 data rows and 4 headers; panel 3's five lines equal a grafana_ro read-only recomputation from stored TAIEX rows; the operator checks the phone view, pass or fail
    intent: "Shows on the friend's link, on a phone, that the whole signal table fits on screen with no sideways or inner scrolling, and that the explanation panel still reads the same."
```

## Worker environment

No network and no Docker; `psql`, `pg_ctl` and `initdb` may be missing, and then `tests/test_sql.py` skips its database
part. Worker gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`, plus running each
new hand case and the samples cases through the reference standalone and checking the literals above. Claude's verify
and land gate is `make test-all` with Docker `test-sql`, outside the sandbox; the old-versus-new SQL diff is Claude's.

## Review dispositions (rev 1 → rev 2, 2026-12-04)

Neon `tsd-v0016-spec-neon`, NEEDS FIXES, all taken after Claude checked each claim against `1016f1e`: (1) N5's mutant
moved after the hand-case loop (`compare_explanation` already queries as grafana_ro, so the rev 1 mutant failed
v0.0.15 too); (2) panel 5 h 16 → 18, height budget from Grafana's `TABLE` constants added to Context; (3) `fmt` selects
`FROM vals`, so zero rows keep all five lines; (4) `round_rebound_three_decimals` starts at 105.00 so (close, ma5) is the
only 3-decimal pair (Claude recomputed the literal from the reference); (5) asserts for the removed branch, all three
format-literal counts, exact panel 5 override sets and options, and the full banned-source list on panels 4 and 5;
(6) wording and line ranges.
