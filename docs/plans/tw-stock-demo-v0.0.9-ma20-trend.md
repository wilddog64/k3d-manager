# tw-stock-demo v0.0.9 — MA20 trend signal (均線趨勢): table for all stocks and TAIEX, tile for the selected stock

**Status:** LANDED — tw-stock-demo@fe7eadcd (auto: land 2026-12-02; verify pending); rev 2; intents V9-E1, V9-E2 approved by the operator 2026-12-01; Fable re-review of rev 2 APPROVE WITH NITS (applied); dispatch gates met 2026-12-02 (v0.0.8 merged `c3c07968`; Change 3 date filled; branch `v0.0.9` created at the merge)
**Intent approved:** operator, 2026-12-01
**Approval:** operator 2026-12-01 — shared a Taiwan explainer of the moving-average rule ("均線就像是一條小路": price above a
rising MA → 股票可能會漲; price below a falling MA → 股票可能會跌) and asked "do you think we can achieve these two"; answered
"yes, please" to Claude's proposal: MA20 (月線) as the road, a trend table for all stocks plus TAIEX and a tile for the
selected stock, in v0.0.9 (v0.0.8 stays as specced).
Everything the worker needs is in this file.
**Project / version:** OOB `tw-stock-demo`, `v0.0.9`
**Depends on:** v0.0.8 (`docs/plans/tw-stock-demo-v0.0.8-taiex-kline.md`) merged: `index_bar` and panels 8/9 exist.
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.9` (created by Claude from `origin/main` at the
v0.0.8 merge, before dispatch), landed onto `v0.0.9`.
**Risk:** low. Two new read-only panels and their tests; no loader, SQL schema or deploy change.

## Why

The explainer's two rules are a classic Taiwan rule of thumb. Both can be computed from stored closes with the same
window functions the MA lines use; no new upstream request.

| Price vs MA20 | MA20 direction (today vs 5 trading days earlier) | Signal |
|---|---|---|
| above (`close > ma20`) | up (`ma20 > ma20 5 bars earlier`) | 偏多 (may rise) |
| below (`close < ma20`) | down (`ma20 < ma20 5 bars earlier`) | 偏空 (may fall) |
| anything else (incl. equal, flat) | | 整理 (no clear trend) |
| fewer than 25 bars | | 資料不足 (not enough data) |

25 bars: MA20 needs 20, and the MA20 five bars earlier needs 20 bars at that row, so the latest row must be the 25th or
later (same "full windows only" rule as v0.0.5's MA lines). Five trading days (one trading week) smooths day-to-day noise
in the MA's direction.

### Proofs

- **Proof A (the SQL).** Claude ran `TREND_SQL` (Change 1, verbatim) on `postgres:17-alpine@sha256:f9cf3e1f…` (the image
  `make test-sql` uses), m4, 2026-12-02 02:40 UTC, with tables reduced to the columns it reads and crafted series:
  `UP` rising 30 bars, `2330` falling 30, `MIX` rising 29 then 50, `NEW` 24 bars, `B25` 25 bars, `TAIEX` rising 30 in
  `index_bar`. Output, in order:
  `TAIEX 加權指數 | 2026-01-31 | 43000 | 42050.00 | 均線上 | 往上 | 偏多`;
  `2330 台積電 | 2026-01-31 | 170 | 179.50 | 均線下 | 往下 | 偏空`;
  `B25 | 2026-01-26 | 125 | 115.50 | 均線上 | 往上 | 偏多`;
  `MIX | 2026-01-31 | 50 | 116.50 | 均線下 | 往上 | 整理`;
  `NEW | 2026-01-25 | 124 | | | | 資料不足`; `UP | 2026-01-31 | 130 | 120.50 | 均線上 | 往上 | 偏多`.
  Rev 2 series re-run by Fable on the same image, 2026-12-01, with v0.0.8's test rows present: `MIXUP 150 | 112.00 |
  均線上 | 往下 | 整理`; `EQ` and `EQD` `貼近均線 | 整理` (往上 / 往下); `TAIEX 加權指數 2026-12-31 偏多` (first row); every named
  mutant changes the named row.
- **Proof B (coloured table cell).** Grafana `v12.4.15`, read 2026-12-01 by Claude via the GitHub API:
  `packages/grafana-schema/src/common/common.gen.ts:732-738` `TableCellDisplayMode.ColorBackground = 'color-background'`;
  `:1057-1059` `TableFieldOptions.cellOptions: TableCellOptions`. So a field override property
  `{"id": "custom.cellOptions", "value": {"type": "color-background"}}` with value mappings colours the Signal cell.
- **Proof C (stat shows a text field).** Same tag, `packages/grafana-data/src/field/fieldDisplay.ts:150-159`: with
  `reduceOptions.fields` empty the stat panel matches numeric fields only; with a value it uses
  `FieldMatcherID.byRegexp`. So `"fields": "/^signal$/"` makes the tile show the text signal; value mappings colour it.

### After this change

- **均線趨勢 (MA20)** table, full width under the existing panels: one row per stock plus TAIEX first, columns Code, Date,
  Close, MA20, Price vs MA20 (均線上 / 均線下 / 貼近均線), MA20 direction (往上 / 往下 / 持平), Signal (偏多 red, 偏空 green,
  整理 gray, 資料不足 no colour, as a coloured cell). Price vs MA20 compares the close with the unrounded MA20, so a row can
  read Close 100.00 / MA20 100.00 with 均線上 (documented). A code dropped from `STOCKDEMO_TICKERS` keeps its stored bars and
  still shows a (stale) row; its Date gives it away. Sortable by any column (Grafana default).
- **均線趨勢 ${code:text}** tile next to the Valuation table: the selected stock's signal, background coloured the same way.
- The descriptions say the rule, the 25-bar minimum and "Demo, not investment advice".

## Change 1 — dashboard (`dashboards/tw-stock-demo.json`)

Hand-edit as in v0.0.8 (no `json.load`/`json.dump` round trip; non-ASCII literal; 2-space style). Append, after the
current last panel (9):

**Panel 10 — table**

- `"id": 10`, `"title": "均線趨勢 (MA20)"`, `"type": "table"`, datasource `{"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}`.
- `"description": "Rule of thumb on the 20-day moving average (月線): price above a rising MA20 = 偏多 (may rise); price below a falling MA20 = 偏空 (may fall); anything else = 整理. MA20 direction compares today's MA20 with 5 trading days earlier; a signal needs 25 bars. Demo, not investment advice."`
- `targets`: `[{"rawQuery": true, "format": "table", "rawSql": TREND_SQL}]` where `TREND_SQL` is exactly:

  `WITH b AS (SELECT code, trade_date, close FROM daily_bar UNION ALL SELECT code, trade_date, close FROM index_bar), m AS (SELECT code, trade_date, close, avg(close) OVER (PARTITION BY code ORDER BY trade_date ROWS BETWEEN 19 PRECEDING AND CURRENT ROW) AS ma20, row_number() OVER (PARTITION BY code ORDER BY trade_date) AS n FROM b), s AS (SELECT code, trade_date, close, ma20, n, lag(ma20, 5) OVER (PARTITION BY code ORDER BY trade_date) AS ma20_prev, row_number() OVER (PARTITION BY code ORDER BY trade_date DESC) AS latest FROM m) SELECT CASE WHEN s.code = 'TAIEX' THEN 'TAIEX 加權指數' ELSE s.code || CASE WHEN t.name IS NOT NULL AND t.name <> s.code THEN ' ' || t.name ELSE '' END END AS code, to_char(s.trade_date, 'YYYY-MM-DD') AS trade_date, s.close, CASE WHEN s.n >= 25 THEN round(s.ma20, 2) END AS ma20, CASE WHEN s.n < 25 THEN NULL WHEN s.close > s.ma20 THEN '均線上' WHEN s.close < s.ma20 THEN '均線下' ELSE '貼近均線' END AS position, CASE WHEN s.n < 25 THEN NULL WHEN s.ma20 > s.ma20_prev THEN '往上' WHEN s.ma20 < s.ma20_prev THEN '往下' ELSE '持平' END AS ma20_direction, CASE WHEN s.n < 25 THEN '資料不足' WHEN s.close > s.ma20 AND s.ma20 > s.ma20_prev THEN '偏多' WHEN s.close < s.ma20 AND s.ma20 < s.ma20_prev THEN '偏空' ELSE '整理' END AS signal FROM s LEFT JOIN ticker t ON t.code = s.code WHERE s.latest = 1 ORDER BY (s.code <> 'TAIEX'), s.code`

- `"fieldConfig"` (placed between `targets` and `gridPos`, like panel 3) exactly `TREND_FIELD_CONFIG`:

  ```json
  {"defaults": {},
   "overrides": [
    {"matcher": {"id": "byName", "options": "code"}, "properties": [{"id": "displayName", "value": "Code"}]},
    {"matcher": {"id": "byName", "options": "trade_date"}, "properties": [{"id": "displayName", "value": "Date"}]},
    {"matcher": {"id": "byName", "options": "close"}, "properties": [{"id": "displayName", "value": "Close"}, {"id": "decimals", "value": 2}]},
    {"matcher": {"id": "byName", "options": "ma20"}, "properties": [{"id": "displayName", "value": "MA20"}, {"id": "decimals", "value": 2}]},
    {"matcher": {"id": "byName", "options": "position"}, "properties": [{"id": "displayName", "value": "Price vs MA20"}]},
    {"matcher": {"id": "byName", "options": "ma20_direction"}, "properties": [{"id": "displayName", "value": "MA20 direction"}]},
    {"matcher": {"id": "byName", "options": "signal"}, "properties": [{"id": "displayName", "value": "Signal"}, {"id": "custom.cellOptions", "value": {"type": "color-background"}}, {"id": "mappings", "value": SIGNAL_MAPPINGS}]}
   ]}
  ```

  where `SIGNAL_MAPPINGS` is exactly
  `[{"type": "value", "options": {"偏多": {"color": "red", "index": 0}, "偏空": {"color": "green", "index": 1}, "整理": {"color": "gray", "index": 2}, "資料不足": {"color": "transparent", "index": 3}}}]`
  (Taiwan convention: red = up, green = down, as the K-line). `transparent`, not `text`: with `color-background` the
  mapping colour is the cell or tile background, and `text` resolves to the theme text colour (a bright block in the dark
  theme; Grafana v12.4.15 `packages/grafana-data/src/themes/createVisualizationColors.ts:108-110`), while a colour with
  alpha < 0.3 gives no background and normal text (`packages/grafana-ui/src/utils/colors.ts:121-128`). Keep the entry: an
  unmapped string would fall back to the base threshold colour. No unit on any column (Close mixes NT$ stocks and TAIEX
  points).
- `"gridPos": {"x": 0, "y": 33, "w": 24, "h": 13}` (below Valuation, which ends at y 33 after v0.0.8; 13 rows fit a header
  plus 11 rows without scrolling).

**Panel 11 — tile**

- `"id": 11`, `"title": "均線趨勢 ${code:text}"`, `"type": "stat"`, same datasource.
- `"description": "The selected stock's MA20 signal: 偏多 = price above a rising MA20, 偏空 = price below a falling MA20, otherwise 整理; needs 25 bars. Demo, not investment advice."`
- `targets`: `[{"rawQuery": true, "format": "table", "rawSql": TREND_TILE_SQL}]`, exactly:

  `WITH m AS (SELECT trade_date, close, avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 19 PRECEDING AND CURRENT ROW) AS ma20, row_number() OVER (ORDER BY trade_date) AS n FROM daily_bar WHERE code = ${code:sqlstring}), s AS (SELECT close, ma20, n, lag(ma20, 5) OVER (ORDER BY trade_date) AS ma20_prev, row_number() OVER (ORDER BY trade_date DESC) AS latest FROM m) SELECT CASE WHEN n < 25 THEN '資料不足' WHEN close > ma20 AND ma20 > ma20_prev THEN '偏多' WHEN close < ma20 AND ma20 < ma20_prev THEN '偏空' ELSE '整理' END AS signal FROM s WHERE latest = 1`

- `"fieldConfig": {"defaults": {"mappings": SIGNAL_MAPPINGS}, "overrides": []}`.
- `"options": {"reduceOptions": {"values": false, "calcs": ["lastNotNull"], "fields": "/^signal$/"}, "textMode": "value", "colorMode": "background", "graphMode": "none", "justifyMode": "center"}`.
- `"gridPos": {"x": 8, "y": 30, "w": 16, "h": 3}` (the free strip right of Valuation, under the three live tiles).

No other panel, the annotation, templating, uid or title changes.

## Change 2 — tests

- **`tests/test_assets.py`**:
  - Module constants `TREND_SQL`, `TREND_TILE_SQL`, `SIGNAL_MAPPINGS`, `TREND_FIELD_CONFIG` written as literals (Change 1).
  - New `test_dashboard_v009_trend`: panel 10 type `table`, `rawSql == TREND_SQL`, `fieldConfig == TREND_FIELD_CONFIG`,
    gridPos, title and description exact; panel 11 type `stat`, `rawSql == TREND_TILE_SQL`, `fieldConfig ==
    {"defaults": {"mappings": SIGNAL_MAPPINGS}, "overrides": []}`, `options` exact (in particular `reduceOptions.fields ==
    "/^signal$/"`), gridPos, title and description exact; panels 10 and 11 are the last two elements of `d["panels"]`;
    both descriptions contain `not investment advice`; `"unit"` appears nowhere in panels 10/11 `fieldConfig`.
  - v0.0.8's assertion in `test_dashboard_v008_taiex` that panels 8 and 9 are the last two elements of `d["panels"]`
    becomes `[p["id"] for p in d["panels"]][-4:] == [8, 9, 10, 11]` (the only edit inside `test_dashboard_v008_taiex`).
  - `expected_grid` gets `10` and `11`; `_disjoint` still asserted. The postgres-panel id set gains 10 and 11. The title
    map gains `10: "均線趨勢 (MA20)"`, `11: "均線趨勢 ${code:text}"`.
- **`tests/test_sql.py`** `test_dashboard_sql_against_postgres`: add `"trend"` (panel 10, by id) and `"trend_tile"`
  (panel 11, by id; taken from the raw panel SQL and substituted per code with `.replace("${code:sqlstring}", "'<CODE>'")`,
  as `long_kline_sql` does, NOT through the existing loop that substitutes `'2330'`). A new section that runs AFTER every
  existing assertion of the test, on dates `2026-12-01` + i (i = 1..30, later than every existing row), inserts into
  `daily_bar`: `UP` (30 rising, 101..130), `DN1` (30 falling), `MIX` (29 rising then a close of 50: below a rising MA),
  `MIXUP` (29 falling 129..101 then a close of 150: above a falling MA), `NEW` (24 rising), `B25` (25 rising, 101..125),
  `FLAT` (30 bars all 100), `EQ` (10 bars of 50 then 20 of 100: close equals a rising MA), `EQD` (10 bars of 150 then 20
  of 100: close equals a falling MA); and 30 strictly rising `TAIEX` rows into `index_bar` on the same dates (after
  v0.0.8's TAIEX rows, so they are the latest). Assert, on the rows for those codes:
  - TAIEX is the first row of the whole result and its code text is `TAIEX 加權指數`;
  - signals `UP 偏多`, `DN1 偏空`, `MIX 整理` (`均線下`, `往上`), `MIXUP 整理` (`均線上`, `往下`, ma20 `112.00`), `NEW
    資料不足` with empty ma20, position and direction, `B25 偏多` with ma20 `115.50`, `均線上`, `往上`, `FLAT 整理` with
    `貼近均線` and `持平`, `EQ 整理` (`貼近均線`, `往上`), `EQD 整理` (`貼近均線`, `往下`); TAIEX `偏多` with Date
    `2026-12-31`;
  - each Date is that code's latest date; `UP`'s ma20 equals the mean of its last 20 closes;
  - `trend_tile` returns exactly one row: `UP 偏多`, `DN1 偏空`, `NEW 資料不足`, `B25 偏多`, `MIX 整理`, `MIXUP 整理`,
    `EQ 整理`, `EQD 整理`; an unknown code returns no rows.
  Existing assertions for the K-line, Volume, Valuation, picker and TAIEX queries stay unchanged.

## Change 3 — docs

- `docs/data-model.md`: dashboard rows for `均線趨勢 (MA20)` (all stocks plus TAIEX; the rule, 25-bar minimum; the comparison
  uses the unrounded MA20; a code removed from `STOCKDEMO_TICKERS` keeps a stale row) and the tile.
- `README.md:10` feature list: add "MA20 trend signal (均線趨勢) table and tile".
- `CHANGELOG.md`: date `## v0.0.8 (unreleased)` as `## v0.0.8 (2026-12-02)` (the v0.0.8 merge date, PR #9 `c3c07968`)
  into this line of the spec at dispatch (the worker has no network); new top `## v0.0.9 (unreleased)`, one bullet: "MA20
  trend signal (均線趨勢): price above a rising MA20 = 偏多, below a falling MA20 = 偏空; a table for all stocks and TAIEX,
  and a tile for the selected stock."

## What NOT to Do

- Touch only the files in `## Files`. No change to `stockdemo/`, `sql/`, `deploy/`, panels 1-9, the annotation or
  templating. k3d-manager files are out of scope.
- Do not add a unit to any trend column; do not swap the colours (red = 偏多, green = 偏空).
- Do not compute the signal in Python or store it; it is a dashboard query over stored closes.
- No network in tests. Do not commit; Claude commits and lands.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | panels 10, 11 (Change 1) |
| `tests/test_assets.py`, `tests/test_sql.py` | Change 2 |
| `docs/data-model.md`, `README.md`, `CHANGELOG.md` | Change 3 |

## Contract readers

Grep of tw-stock-demo at the v0.0.8 merge for `postgres_panels`, `expected_grid`, `title`, `"type": "table"`, `"type":
"stat"`, and of k3d-manager for dashboard references:

- **Panels array (writer the dashboard file):** `tests/test_assets.py` postgres-panel id set, `expected_grid`,
  `_disjoint`, title map (all updated), and v0.0.8's "panels 8 and 9 are last" assertion in `test_dashboard_v008_taiex`
  (→ last four are 8, 9, 10, 11); `tests/test_sql.py` looks panels up by id (v0.0.8) or by title (`Volume`,
  `Valuation`; unchanged titles); `tests/test_promql.py` reads Prometheus panels 4-6 only (unchanged); `live_tile_problems`
  in `tests/test_assets.py` checks Prometheus panels only (panel 11 is Postgres).
- **Tables read:** `daily_bar`, `index_bar`, `ticker` (read only; `grafana_ro` already has SELECT).
- **Dashboard ConfigMap:** generated from the file; the byte-compare test stays true. k3d-manager: ApplicationSet pin bumped
  by Claude after merge.

## Acceptance

```yaml
must:
  - id: V9-M1
    text: panel 10 lists every stock plus TAIEX (first) with Close, MA20, price vs MA20, MA20 direction and a signal 偏多 / 偏空 / 整理 / 資料不足 computed from MA20 and MA20 five bars earlier, needing 25 bars
  - id: V9-M2
    text: panel 11 shows the selected stock's signal as text with the same rule
  - id: V9-M3
    text: the signal is coloured red for 偏多, green for 偏空, gray for 整理 in both panels; no unit on any trend column; both descriptions say the rule and "not investment advice"
  - id: V9-M4
    text: panels 1-9, the annotation, templating and every loader/SQL/deploy file are unchanged
must_not:
  - id: V9-N1
    text: a stock with fewer than 25 bars gets a 偏多/偏空/整理 signal, or one with 25 bars gets 資料不足
  - id: V9-N2
    text: price above a falling MA20 or below a rising MA20, or equal to it, is shown as 偏多 or 偏空
  - id: V9-N3
    text: the MA20 direction compares with a different lag than 5 bars, or MA20 uses a different window than 20
  - id: V9-N4
    text: TAIEX is missing or not first, or a stock row shows TAIEX data
  - id: V9-N5
    text: 偏多 is green or 偏空 is red, or the tile shows no text because reduceOptions.fields does not select signal
evidence:
  - id: V9-E1
    proves: [V9-M1, V9-M2, V9-M3, V9-M4, V9-N1, V9-N2, V9-N3, V9-N4, V9-N5]
    kind: offline
    command: >-
      Claude on m4 in the pyflakes 3.2.0 venv, PYTHONDONTWRITEBYTECODE=1: make test-all green. Red on the v0.0.8 merge (no
      panels 10/11). Mutants, each making a named test fail: in TREND_SQL the signal `n < 25` → `n < 20` (NEW) and → `n <
      26` (B25), the ma20 column `n >= 25` → `n >= 26` (B25 ma20); the tile `n < 25` → `n < 26` (B25 tile) (N1); lag 5 →
      lag 1 (N3, MIX); ROWS 19 → 9 (N3, UP ma20); signal `close > ma20` → `close >= ma20` (N2, EQ) and `close < ma20` →
      `close <= ma20` (N2, EQD), position `close > ma20` → `>=` (FLAT); signal `AND ma20 > ma20_prev` dropped (N2, MIXUP),
      `AND ma20 < ma20_prev` dropped (N2, MIX); the same two drops in the tile (MIXUP, MIX tile); the index_bar UNION removed (N4); ORDER BY (code <> 'TAIEX') removed (N4); red/green swapped in SIGNAL_MAPPINGS (N5);
      reduceOptions.fields removed (N5); git diff of stockdemo/, sql/, deploy/ empty and panels 1-9 byte-identical (M4)
    intent: >-
      The tests fail if the trend signal fires without enough history or withholds it with enough, calls a mixed
      picture 偏多 or 偏空, uses a different moving average or lookback, drops or misplaces TAIEX, shows the Taiwan colours
      the wrong way round, or leaves the tile blank.
  - id: V9-E2
    proves: [V9-M1, V9-M2, V9-M3]
    kind: live
    command: >-
      After the operator merges the v0.0.9 PR, Claude bumps the pin and the operator runs make hub-deploy. Claude,
      read-only over ssh m5-air.local: the dashboard ConfigMap panels 10/11 match Change 1; TREND_SQL run as grafana_ro in
      stock-demo-pg-0 returns 11 rows (TAIEX + 10 stocks) with no 資料不足 (each code has about 11 months). Operator
      screenshot of https://grafana.3ai-talk.org/d/tw-stock-demo: the 均線趨勢 table with coloured signals and the tile for
      2330 matching its table row
    intent: >-
      On the hub, the dashboard shows each stock's and the index's MA20 trend as 偏多 / 偏空 / 整理 in Taiwan colours, and
      the tile for the selected stock agrees with its row in the table.
interface:
  - dashboard panels 10, 11; tests/test_assets.py TREND_SQL, TREND_TILE_SQL, SIGNAL_MAPPINGS, TREND_FIELD_CONFIG
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` result (say whether pyflakes is installed in
your sandbox; a lint failure only because pyflakes is missing is not a stop condition, and do not try to install it),
`make test-sql` if docker is available (say if it is not). No network in tests. Do not commit; list the changed files in
your last message.

## Review dispositions (Fable blind review, rev 1 → rev 2, 2026-12-01)

Verdict NEEDS FIXES; TREND_SQL and TREND_TILE_SQL re-run verbatim on the pinned image matched Proof A row for row; layout
free and disjoint; Proofs B/C hold.
1. Blocker, v0.0.8 asserts panels 8/9 are last: **replaced** by "last four are 8, 9, 10, 11", listed in Contract readers.
2. `AND ma20 > ma20_prev` drop not killed by MIX: **added `MIXUP`** (above a falling MA; verified 整理, mutant 偏多).
3. `>=` signal mutant survived FLAT: **added `EQ` and `EQD`**; each mutant names its occurrence.
4. Tile boundary/mixed untested: **tile asserted** for B25, MIX, MIXUP, EQ, EQD.
5. `text` colour = bright background: **`transparent`** (verified by Claude at v12.4.15 `createVisualizationColors.ts:108-110`, `colors.ts:121-128`).
6. TAIEX rows collide with v0.0.8's: **dates fixed after every existing row, section runs last, TAIEX signal and Date asserted**.
7. Tile substitution: **per-code from the raw SQL**, as `long_kline_sql`.
8. Ambiguous `n >= 26`: **each threshold occurrence named**; B25 ma20/position/direction asserted.
9. Unrounded comparison: **accepted and documented**.
10. Stale dropped codes / ticker-only codes: **documented**.
11. CHANGELOG date: **Claude writes the literal date at dispatch**.
12. Panel 10 height: **13**.

## Review dispositions (Fable re-review, rev 2 → rev 3, 2026-12-01)

Verdict APPROVE WITH NITS; all 12 rev 1 findings confirmed fixed; every named mutant (plus the unlisted tile `>=`/`<=`)
killed by its named series on the pinned image.
- N1 `<DATE>` placeholder: **dispatch gate in Status** (Claude fills the v0.0.8 merge date first).
- N2 "only v0.0.8 test edit": **reworded** to "the only edit inside `test_dashboard_v008_taiex`".
- N3 Proof A predates the rev 2 series: **rev 2 re-run line added**.

## Live check (Claude, 2026-12-02 ~23:45Z, read-only over ssh m5-air.local)

Hub on `deploy/hub` `b1f95032` (tw-stock-demo pin `3866f608`, v0.0.9b, includes v0.0.9); ArgoCD `hub-tw-stock-demo`
sync Succeeded after the `stock-demo-backfill` hook (succeeded 1).

- `index_bar` TAIEX: 200 rows, 11 months, max(trade_date) 2026-12-02 = `daily_bar` max (not lower than pre-deploy 200/11).
- Backfill hook export log: 11 lines, 0 starting `TAIEX ` or `FMTQIK `. The first daily CronJob pod log after the
  deploy is still to read (next run 2026-12-03 07:30Z).
- TREND_SQL: 11 rows (TAIEX 加權指數 first + 10 stocks), all dated 2026-12-02, no 資料不足. Signals: 偏多 2454;
  偏空 2303, 2317, 2881; 整理 the rest. Run as the pod's `POSTGRES_USER`, not `grafana_ro` (the spec's wording); the
  query is read-only either way.
- Deployed ConfigMap: panel 10 `table` "均線趨勢 (MA20)" at {x 0, y 33, w 24, h 13} with the signal override; panel 11
  `stat` "均線趨勢 ${code:text}" at {x 8, y 30, w 16, h 3}.
- Still open: the operator's look at the table and tile colours in Grafana; 5 codes show no name (2303, 2308, 2412, 2881,
  3711): that is the v0.0.8 names check (V8-E2), waiting on the 2026-12-03 07:30Z run.

**Operator screenshot (2026-12-02, Grafana on the hub, code 0050, last 6 months):** the 均線趨勢 (MA20) table shows 11
rows with Signal cells coloured as specified (偏多 red: 2454; 偏空 green: 2303, 2317, 2881; 整理 gray), values matching
Claude's TREND_SQL run; the 均線趨勢 0050 tile shows 整理 on gray. The stock K-line panel's ma5/ma10/ma20/ma60 are drawn as
solid lines without per-day points. The TAIEX panel (panel 8) is not in this screenshot.
