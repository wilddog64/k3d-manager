# tw-stock-demo v0.0.14 — 多空訊號 (TAIEX): six signals and how often each was right

**Status:** LIVE-VERIFIED (2026-12-04, merge `0f22a5e7` via deploy/hub `962d8bcc`: share render + 28/28 cells match independent recompute) — was LANDED — tw-stock-demo@e736a484 (auto: land 2026-12-03; verify pending); v0.0.13 merged (`62cbd112`); branch `v0.0.14` cut from it 2026-12-04; dispatch approved by operator 2026-12-04 ("go ahad to start v0.0.14"); Neon + Fable reviews folded in; intents approved
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (operator, 2026-12-04, approving the I1–I3 intent lines of both v0.0.13 and v0.0.14 rev 2 sent that day)
**Approval:** operator, 2026-12-04:
- "sounds good" — its own release after v0.0.13.
- "let's start with default" — six signals, TAIEX first, must work in the external share link.
- After both reviews:
  - "Each side ≥ 30 days" — replaces "60 trading days";
  - "4 columns, rules in hover";
  - "Baseline in the 合計 row".
- One default changed: KD and RSI move from the collector to SQL. See Deviation.

**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.14` cut from `main` after v0.0.13 merges (this spec assumes
v0.0.13's layout: share panels 3 and 4 at `y: 15, h: 11`)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude.
**Risk:** medium (one long SQL query with recursion; the friend reads the result as advice, so wording matters)
**Source:** friend, relayed 2026-12-04: "要預測下一根K線走勢的多空, 只要 price 跟 MA5 就可以, 還是要提供更多的判斷依據"

## Intent lines (for the operator)

- **I1.** On the TAIEX link the friend uses, a new table lists six common signals. Each one says whether today reads 偏多,
  偏空 or 中性, and how often, in the stored history, a 偏多 day was followed by a higher close (and a 偏空 day by a lower
  one), with the number of days counted. The first row gives the market's own share of up and down days, to compare
  against.
- **I2.** The table never claims to predict. The visible headers say 過去, and the title says 僅供參考. A rate shows only
  when that side has at least 30 days; otherwise it says 樣本不足. When today's data is missing it says 資料不足.
- **I3.** Nothing else on the TAIEX dashboard changes, and the main stock dashboard is not touched.

## Position agreed with the operator (2026-12-04)

No indicator reliably predicts the next candle; daily direction is close to random. The panel shows a **reading of the
current trend from several signals plus each signal's past hit rate next to the market's own up-day share**, never a
single forecast. A signal near the baseline is shown as it is.

## Deviation from the defaults (Claude, for the operator)

The default put KD and RSI in the collector, but the collector is stateless:
- `daily()` (`stockdemo/export.py:52`) fetches the day's stock bars and the current month's TAIEX rows, plus the
  previous month on days 1–7 (`:76-79`).
- It writes CSVs and never reads Postgres; `sql/load.sql` only upserts.

So it cannot continue a running K, D or RSI without a database read and a new table. A `WITH RECURSIVE` query in the
panel computes them over the stored TAIEX rows instead: about 220 rows from the 11-month backfill (`deploy/jobs.yaml:85`).
That needs no change to the schema, loader or CronJob.

## Context (inlined; the worker cannot read other specs)

**Data.** `index_bar` holds the TAIEX rows (`code = 'TAIEX'`):
- `open`, `high`, `low` and `close` are present on every row (index points, `numeric`).
- `value` is market turnover in NT$ (`bigint`, **nullable**). It can lag the index bar by one daily run
  (`docs/data-model.md:57`).
- `volume` is nullable and not used.

**The share dashboard** is `dashboards/tw-stock-taiex.json` (uid `tw-stock-taiex`), shared externally as a Grafana public
dashboard. It has no template variables and its time range is `now-6M`. Panels after v0.0.13:
- 1 K-line `{0, 0, 24, 9}`;
- 2 turnover `{0, 9, 24, 6}`;
- 3 `均線趨勢 MA5 (加權指數)` stat `{0, 15, 8, 11}`;
- 4 `近10個交易日` table `{8, 15, 16, 11}`.

Panels 3 and 4 compute over all stored rows (no `$__timeFilter`). Panel 4's `signal` column colours cells with a
`custom.cellOptions` `color-background` override plus value mappings, the pattern to copy.

`tests/test_assets.py` `test_taiex_share_dashboard_contract` (`:326-372`) pins:
- the panel ids;
- the datasource `{"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}` on both panel and target;
- `refId: "A"`;
- the description;
- panels 3 and 4 by list position (`:363-364`).

`tests/test_sql.py` `test_dashboard_sql_against_postgres` runs the panel SQL against a real Postgres. `sql/roles.sql`
creates the read-only `grafana_ro` role (`default_transaction_read_only = on`, `statement_timeout = 30s`).

## Change

### 1. New panel 5 on the share dashboard, appended last in `panels`

- **Panel:**
  - `id: 5`, `type: "table"`, `title: "多空訊號與過去準確率 (加權指數) — 僅供參考"`.
  - `gridPos: {x 0, y 26, w 24, h 10}`.
  - Datasource and target as the other panels, with `refId: "A"`, `rawQuery: true`, `format: "table"` and the
    `rawSql` below.
- **`description`** (shown on hover), exactly:
  `過去統計，不代表未來走勢；僅供示範，非投資建議。訊號：收盤 vs MA5（收盤在5日均線上/下）；MA5 vs MA20（5日均線在20日均線上/下）；MA5 方向（5日均線往上/往下）；價量配合（漲/跌且成交金額大於前5日均額）；KD (9,3,3)（K>D且K<80 偏多，K<D且K>20 偏空）；RSI (14)（50–70 偏多，30–50 偏空）。過去準確率 = 該訊號出現後，下一個交易日收盤真的上漲（偏多）或下跌（偏空）的比例，n = 計入天數，每邊至少 30 天才顯示。合計列的上漲日／下跌日是同期大盤本身的漲跌比例，可作比較基準。Past statistics, not a forecast. Demo, not investment advice.`
- **Columns:** four, in this order: `signal`, `reading`, `bull_rate`, `bear_rate`. Display names are set by
  `fieldConfig.overrides`: `訊號`, `今日`, `過去偏多準確率`, `過去偏空準確率`.
- **`reading` colours:** the `reading` override adds:
  - `{"id": "custom.cellOptions", "value": {"type": "color-background"}}`;
  - value mappings `偏多` red, `偏空` green, `中性` gray and `資料不足` transparent, as on panel 3;
  - `{"id": "thresholds", "value": {"mode": "absolute", "steps": [{"color": "transparent", "value": null}]}}`, so the
    unmapped 合計 text (`2 多 / 1 空 / 3 中性`) gets no red or green.
- **Neutral word:** 中性 is used, not panel 3's 整理. Panel 3 is a combined trend verdict, whereas each row here is a
  single signal that can be neither bullish nor bearish (KD and RSI in the middle band). The description defines it.
- **Dashboard `description`** becomes:
  `TAIEX daily K-line, turnover, an MA5 trend signal and six signals with past hit rates. Delayed data; demo, not investment advice.`

### 2. The query: a 合計 row first, then one row per signal

**Scope and arithmetic:**
- Use only `index_bar WHERE code = 'TAIEX'`, ordered by `trade_date`, with rows numbered `n = 1, 2, …`.
- No `$__timeFilter`, no variables, no other table.
- **All arithmetic is `numeric`** (no `float`/`double precision`). Compare unrounded values; round only for display.

| # | `signal` | Ready when | 偏多 when | 偏空 when | otherwise |
|---|---|---|---|---|---|
| 1 | `收盤 vs MA5` | n ≥ 5 | close > ma5 | close < ma5 | 中性 |
| 2 | `MA5 vs MA20` | n ≥ 20 | ma5 > ma20 | ma5 < ma20 | 中性 |
| 3 | `MA5 方向` | n ≥ 6 | ma5 > previous row's ma5 | ma5 < previous row's ma5 | 中性 |
| 4 | `價量配合` | n ≥ 6, today's `value` not null, and rows n−5…n−1 all have non-null `value` (`count(value)` over exactly those 5 rows = 5) | close > previous close and value > avg5 | close < previous close and value > avg5 | 中性 (unchanged close, or turnover at or below avg5) |
| 5 | `KD (9,3,3)` | n ≥ 9 | K > D and K < 80 | K < D and K > 20 | 中性 |
| 6 | `RSI (14)` | n ≥ 15 | 50 < RSI ≤ 70 | 30 ≤ RSI < 50 | 中性 (above 70, below 30, or exactly 50) |

A signal that is not ready reads `資料不足`. A day that reads `資料不足` is never counted in a hit rate.

**Definitions:**
- **Averages:** `ma5` is `avg(close)` over the current row and the 4 rows before it; `ma20` likewise over 19. `avg5` is
  `avg(value)` over rows n−5…n−1, not including today.
- **KD:**
  - "9 rows" means the current row and the 8 before it.
  - `RSV = (close − min low) / (max high − min low) × 100`, or `50` when max high = min low.
  - On row 9: `K = (2 × 50 + RSV) / 3` and `D = (2 × 50 + K) / 3`.
  - On each later row: `K = (2 × K_prev + RSV) / 3` and `D = (2 × D_prev + K) / 3`.
- **RSI (Wilder, 14):**
  - `change = close − previous close`; `gain = max(change, 0)`; `loss = max(−change, 0)`.
  - On row 15, `avg_gain` and `avg_loss` are the plain means over rows 2–15.
  - On each later row, `avg = (avg_prev × 13 + today) / 14`.
  - `RSI = 100 − 100 / (1 + avg_gain / avg_loss)`. It is `100` when `avg_loss = 0` and `avg_gain > 0`, and `50` when
    both are 0.
- **Recursion:** it must return correct rows for any row count, including fewer than 9 or 15 rows and zero rows. Seed
  with a `LEFT JOIN` onto all rows, or start the recursion at `n = 1`.

**Hit rates** (per signal, over rows that have a next row):
- `bull_n` = the days that read 偏多. A hit is a day whose next row's close is greater than its own.
- `bear_n` = the days that read 偏空. A hit is a day whose next close is less than its own.
- An unchanged next close is a miss for both sides. The newest row is never counted.
- **Per side:** when `bull_n ≥ 30`, `bull_rate = '<pct>% (n=<bull_n>)'`; otherwise `'樣本不足 (n=<bull_n>)'`. `bear_rate`
  works the same way.
- **Rounding:** `pct = round(100.0 * hits / n)`. Postgres `round(numeric)` rounds halves away from zero, so 52.5 → 53.

**合計 row** (first):
- `signal = '合計'`.
- `reading = '<a> 多 / <b> 空 / <c> 中性'` from today's six readings. A `資料不足` counts in none of them.
- **Baseline over all rows that have a next row (`N` of them):**
  - `bull_rate = '上漲日 <pct>% (n=N)'`, the share of days whose next close was higher;
  - `bear_rate = '下跌日 <pct>% (n=N)'`, the share whose next close was lower;
  - both are `'樣本不足 (n=N)'` when `N < 30`.
- **Row order:** the signal rows follow in table order 1–6, using an explicit sort key.
- **Zero TAIEX rows:** the query returns 7 rows:
  - 合計 `0 多 / 0 空 / 0 中性`, baseline `樣本不足 (n=0)`;
  - each signal `資料不足`, both rates `樣本不足 (n=0)`.

Today's reading comes from the newest row (`max(n)`).

### 3. Tests

- **`tests/test_sql.py`, a new test:**
  - **Python reference:** written in the test file from the definitions above, not from the SQL. It uses `Decimal` with
    28-digit precision and rounds percentages with `ROUND_HALF_UP`. Fixture closes, highs and lows are rounded to
    2 decimals before insert.
  - **Main fixture:** a deterministic generator of about 220 rows. The worker picks its parameters, and the test asserts
    that the fixture:
    - shows both rates as percentages (each side ≥ 30) for every signal;
    - has a non-中性 newest-row reading for each signal, in this fixture or a second one;
    - has at least one displayed rate that is exactly x.5 before rounding;
    - has no compared value within 1e-6 of a threshold, apart from the deliberate exact cases below.

    It then compares every cell of panel 5's output with the reference.
  - **Run as `grafana_ro`:** run the panel 5 query once as `grafana_ro`, after `sql/roles.sql`, and once as the owner,
    and check the outputs are identical.
  - **Hand cases**, each against the reference and spot-checked by literal values:
    - 0 rows: the zero-row output above.
    - 4 rows: every signal `資料不足`; rates `樣本不足 (n=0)`; baseline `樣本不足 (n=3)`.
    - 8 rows: signals 1, 3 and 4 ready; 2, 5 and 6 `資料不足`.
    - Per-side boundary: on growing prefixes of the main fixture, the prefix where signal 1's `bull_n` goes from 29 to 30
      shows `樣本不足 (n=29)`, then a percentage with `n=30`.
    - Flat stretch: at least 15 rising rows, then at least 9 rows with `high = low = close` constant.
      - RSV = 50 pulls K below D, so the newest row's KD reads `偏空`.
      - A NULL RSV would read `中性`.
    - All rising closes: RSI = 100, reading `中性`.
    - Turnover nulls:
      - The newest row's `value` null: `價量配合` reads `資料不足` and the other five are unchanged.
      - A null at row N−7: that day and rows N−6…N−2 read `資料不足` for `價量配合` and are not counted.
- **`tests/test_assets.py`:**
  - `test_taiex_share_dashboard_contract`:
    - ids `[1, 2, 3, 4, 5]`;
    - the new dashboard description;
    - `_disjoint(shared["panels"])`;
    - panels 3 and 4 still at list positions 2 and 3.
  - A new test pins panel 5:
    - type, title, description, `gridPos`, datasource, `rawQuery: true`, `format: "table"`;
    - the four display-name overrides, the `reading` cellOptions, mappings and thresholds;
    - its SQL has `FROM index_bar` and `WITH RECURSIVE`;
    - its SQL has no `$`, `daily_bar`, `inst_flow`, `valuation` or `ticker`.
  - `預測` appears nowhere in `tw-stock-taiex.json`.

### 4. Docs

- `CHANGELOG.md`: a `## v0.0.14 (unreleased)` line.
- `docs/data-model.md`: add a `## Share dashboard (dashboards/tw-stock-taiex.json)` section after the main panel table
  (`:47-68`), with one row each for panels 1–5. Panel 5 cites the definitions and the per-side 30-day rule.
- `docs/operations.md:41`: "its four panels" becomes "its five panels".
- `README.md:6`: the TAIEX-only dashboard "adds a faster MA5 trend signal and six signals with past hit rates for
  external sharing".

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex.json` | panel 5 appended; dashboard description |
| `tests/test_sql.py` | scorecard test: reference, fixture properties, `grafana_ro` run, hand cases |
| `tests/test_assets.py` | share contract (ids, description, `_disjoint`, positions); panel 5 contract; no `預測` |
| `CHANGELOG.md`, `docs/data-model.md`, `docs/operations.md`, `README.md` | as above |

## What NOT to do

- Do not touch `dashboards/tw-stock-demo.json`, the echarts scripts, share panels 1–4, `sql/`, `stockdemo/` or `deploy/`.
- Do not add a dashboard variable, a `$__timeFilter`, or any table other than `index_bar`.
- Do not use `預測` or any wording that claims a forecast. Do not tune thresholds or fixture choices to make rates look
  better.
- Do not edit the frozen run spec. Report any needed change to an unlisted file.

## Contract readers

- **`tw-stock-taiex.json` panels and description.**
  - Writer: this change.
  - Readers:
    - **Grafana public dashboard:** server-side queries through `tw-stock-pg` as `grafana_ro`.
    - **`tests/test_assets.py:326-372`:**
      - ids `[1, 2, 3, 4]` become `[1, 2, 3, 4, 5]`;
      - the description string changes;
      - `:363-364` index panels by position, kept by appending panel 5 last.
    - **`tests/test_sql.py:155-156`:** reads share panels 3 and 4 by id, unchanged.
    - **`kustomization.yaml:21-33`:** the dashboard ConfigMap carries the whole file, no change.
    - **`docs/operations.md:41`:** says "four panels", becomes five.
- **Read-only role.** `sql/roles.sql` grants SELECT on the tables. `index_bar` is already read by panels 1–4, so no
  grant changes.
- **Hub pin.**
  - The pin is `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (`targetRevision`) in k3d-manager, a full
    40-hex SHA per `scripts/tests/plugins/argocd_tw_stock_demo.bats:11`.
  - After the PR merges, Claude bumps it to the full merge SHA on the open release branch, and the operator runs
    `make hub-deploy`.

## Acceptance

```yaml
must:
  - id: M1
    text: Share panel 5 is appended last with the title, description, gridPos, four columns, display names, cellOptions, mappings and thresholds above; the dashboard description is updated; panels 1-4 are byte-identical to v0.0.13; no panels overlap.
  - id: M2
    text: For the main fixture and every hand case, each cell of panel 5's output equals the test's Decimal reference built from the definitions (readings, KD, RSI, counts, per-side display strings, the 合計 row with its baseline, row order, ROUND_HALF_UP), and the output is identical when run as grafana_ro.
  - id: M3
    text: Each side's rate shows only when that side has at least 30 counted days; otherwise it reads 樣本不足 (n=<that side's count>); zero rows give the defined 7-row output.
must_not:
  - id: N1
    text: The newest row is never counted in a hit rate or the baseline.   # red on a mutant that counts it (next close taken as its own close)
  - id: N2
    text: A side's rate is never shown with fewer than 30 counted days on that side.   # red on a mutant with threshold 0
  - id: N3
    text: Panel 5 never reads a dashboard variable, $__timeFilter or a table other than index_bar.   # red on a mutant adding $__timeFilter(trade_date)
  - id: N4
    text: The share dashboard never contains 預測.   # red on a mutant title "多空預測"
  - id: N5
    text: 價量配合 reads 資料不足, and is not counted, whenever today's value or any of the 5 previous values is null.   # red on two mutants - dropping the today-null check, and replacing count(value) = 5 with avg over the non-null rows
  - id: N6
    text: A NULL RSV is never treated as anything but 50 on a flat 9-row range.   # red on a mutant dropping the high = low case (division by zero guarded to NULL)
interface:
  - tw-stock-taiex.json panel 5 (new) and dashboard description; panel 5 rawSql output columns signal, reading, bull_rate, bear_rate
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5, N6]
    command: Claude runs make test-all (Docker test-sql) outside the sandbox; the N1-N6 mutants, each proven applied and red; and Claude's own independent implementation of the definitions (Fraction-exact, written separately from the worker's reference) on the main fixture and hand cases, matching panel 5's output cell for cell
    intent: "Proves before release that each signal, KD, RSI, every hit rate and the market baseline are computed exactly as defined, checked by a second implementation written separately."
  - id: E2
    kind: live
    proves: [M1, M3]
    command: after merge, pin bump and hub-deploy, Claude renders the friend's public share at 402 px and 1400 px (Playwright screenshots, 0 console errors) showing panel 5 with 7 rows and 4 columns, no 預測, and the 合計 cell neither red nor green; Claude reads all TAIEX rows read-only on the hub (psql as grafana_ro) and its independent implementation reproduces today's readings, the counts and the baseline shown; the operator checks the phone view, pass or fail
    intent: "Shows on the friend's link, at phone width, the six signals with today's reading, their past hit rates and the market baseline, matching an independent recomputation from the stored data."
```

## Worker environment

No network and no Docker. `psql`, `pg_ctl` and `initdb` may be missing, and then `tests/test_sql.py` skips. Worker gate:
`make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`. Claude's verify and land gate is
`make test-all` with Docker `test-sql`, run outside the sandbox. The SQL test is therefore checked there even if it
skipped for the worker.

## Review dispositions (rev 1 → rev 2, 2026-12-04)

Reviews: `docs/reviews/2026-12-04-tw-stock-demo-v0.0.13-v0.0.14-specs-fable.md` (F) and `…-neon.md` (N).

| # | Finding | Disposition |
|---|---|---|
| F3, N1 | the 8-row hand case contradicts the readiness table | Fixed: 4-row all-資料不足 case; 8-row case lists the ready signals |
| F4, N1 | the 61-row case can never reach the threshold | Fixed: per-side boundary on growing prefixes (29 → 30) |
| F5, N8 | the 90-row fixture never shows rates for 4, 5, 6 | Fixed: about 220 rows; the test asserts both sides ≥ 30 for every signal, a non-中性 newest row, and an x.5 case |
| F6, N7 | the N5 mutant is not red against N5; `avg()` skips nulls | Fixed: N5 reworded, two mutants; `count(value) = 5` readiness; null placed at N−7 |
| F11, N2 | rounding and integer division | Fixed: `round(100.0 * hits / n)`, half away from zero; reference uses `ROUND_HALF_UP` |
| F12, N3 | the arithmetic type is unstated | Fixed: `numeric` in SQL, `Decimal` reference, fixtures at 2 decimals, a 1e-6 margin from thresholds |
| F13, N4, N15 | no baseline; the combined gate can print `100% (n=1)` | Fixed (operator's choice): per-side ≥ 30; baseline in the 合計 row |
| F14, N5 | I2 wording not visible; English-only disclaimer | Fixed: headers say 過去, the title says 僅供參考, Chinese description; 中性 vs 整理 explained |
| F10, N6 | table colours need `custom.cellOptions`; 合計 would be green | Fixed: exact overrides including a transparent threshold; E2 checks the 合計 cell |
| N11, F (open Q2) | five columns overflow at 402 px | Fixed (operator's choice): four columns, rules in the description; `h: 10` |
| F15, N10 | `data-model.md` has no MA5 rows; `operations.md:41` missed | Fixed: a new share-dashboard section; `operations.md:41` listed |
| F16, N16 | the Deviation's sentence about `daily()` | Fixed: wording |
| F17, N9, N17 | zero rows, `價量配合` readiness, KD window, mid-history nulls, panel order | Fixed: each stated |
| N12 | a flat-stretch NULL RSV is unobservable | Fixed: rising rows then flat rows, so KD reads 偏空 only with RSV = 50 (N6) |
| N13 | E2 cannot recompute from 6-month panel data | Fixed: E2 reads all TAIEX rows read-only as `grafana_ro` |
| N14 | run as `grafana_ro`; `rawQuery`/`format`; `_disjoint` | Fixed |
| N18 | the 合計 count sums to 5 when turnover lags | Accepted: 資料不足 counts in none, by definition; the description says so implicitly (the counts are today's readings) |
| N19 | 中性 vs 整理 | Fixed: explained in Change §1 |
| N20 | the pin needs a full 40-hex SHA | Fixed: stated |
