# tw-stock-demo v0.0.14 — 多空訊號評分表 (TAIEX): six signals and how often each was right

**Status:** DRAFT rev 1 — spec written 2026-12-04 from the stub; Neon + Fable blind reviews pending; intents not yet sent
**Approval:** operator, 2026-12-04 — "sounds good" (its own release after v0.0.13); "let's start with default" (signals
close vs MA5, MA5 vs MA20, MA5 slope, turnover vs 5-day average, KD, RSI; TAIEX first; 60 trading days before a hit
rate; must work in the external share link). One default changed, see Deviation.
**Repo / branch:** `wilddog64/tw-stock-demo`, branch `v0.0.14` cut from `main` after v0.0.13 merges (this spec assumes
v0.0.13's layout: share panels 3 and 4 at `y: 15, h: 11`)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude.
**Risk:** medium (one long SQL query with recursion; the friend reads the result as advice, so wording matters)
**Source:** friend, relayed 2026-12-04: "要預測下一根K線走勢的多空, 只要 price 跟 MA5 就可以, 還是要提供更多的判斷依據"

## Intent lines (for the operator)

- **I1.** On the TAIEX link the friend uses, a new table lists six common signals. Each one says whether today reads
  偏多, 偏空 or 中性, and how often that reading was followed by an up (or down) day in the stored history, with the
  number of days counted.
- **I2.** The table never claims to predict. It says 過去準確率, not 預測. It shows 樣本不足 instead of a percentage when
  a signal has fewer than 60 days to count, and 資料不足 when today's data is missing.
- **I3.** Nothing else on the TAIEX dashboard changes, and the main stock dashboard is not touched.

## Position agreed with the operator (2026-12-04)

No indicator reliably predicts the next candle; daily direction is close to random. The panel shows a **reading of the
current trend from several signals plus each signal's past hit rate**, never a single forecast. A signal near 50% is
shown as it is. The dashboard keeps its "delayed data for demonstration" title.

## Deviation from the defaults (Claude, for the operator)

The default put KD and RSI in the collector. The collector is stateless. In daily mode it fetches only the day's bars,
writes CSVs and never reads Postgres (`stockdemo/export.py:52` `daily()`; `sql/load.sql` only upserts). It cannot
continue a running K, D or RSI without a database read and a new table. A `WITH RECURSIVE` query in the panel computes
them over the stored TAIEX rows instead: about 220 rows from the 11-month backfill (`deploy/jobs.yaml:85`). That needs
no schema, loader or CronJob change.

## Context (inlined; the worker cannot read other specs)

**Data.** `index_bar` holds TAIEX rows with `code = 'TAIEX'`. Every row has `open`, `high`, `low` and `close` (index
points, numeric). `value` is market turnover in NT$ (bigint, **nullable**; it can lag the index bar by one daily run,
`docs/data-model.md:57`). `volume` is nullable and is not used.

**The share dashboard** (`dashboards/tw-stock-taiex.json`, uid `tw-stock-taiex`) is shared externally as a Grafana
public dashboard. It has no template variables (`templating.list` is empty) and its time range is `now-6M`. Panels
after v0.0.13:
- 1, K-line `{0, 0, 24, 9}`;
- 2, turnover `{0, 9, 24, 6}`;
- 3, `均線趨勢 MA5 (加權指數)` stat `{0, 15, 8, 11}`;
- 4, `近10個交易日` table `{8, 15, 16, 11}`.

Panels 3 and 4 compute over all stored rows (no `$__timeFilter`), with `round(ma5, 2)` and `n >= 6` gating.
`tests/test_assets.py` `test_taiex_share_dashboard_contract` pins the dashboard: panel ids, datasource
`{"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}` on panel and target, `refId: "A"`, and the
description. `tests/test_sql.py` `test_dashboard_sql_against_postgres` runs panel SQL against a real Postgres.

## Change

### 1. New panel 5 on the share dashboard

- `id: 5`, `type: "table"`, `title: "多空訊號評分表 (加權指數)"`, `gridPos: {x 0, y 26, w 24, h 9}`.
- Datasource and target as the other panels (`refId: "A"`, `format: "table"`, `rawSql` below).
- `description`: `Six common signals on the TAIEX daily bars. 今日 is today's reading; 偏多準確率 is how often a 偏多 day was followed by a higher close the next trading day, over all stored days (n = days counted); 偏空準確率 likewise for a lower close. A past hit rate is not a forecast. Demo, not investment advice.`
- Columns, in this order, with display names set by `fieldConfig.overrides`:

  | Column | Display name |
  |---|---|
  | `signal` | `訊號` |
  | `reading` | `今日` |
  | `rule` | `條件` |
  | `bull_rate` | `偏多準確率` |
  | `bear_rate` | `偏空準確率` |

  `reading` gets value mappings: `偏多` red, `偏空` green, `中性` gray, `資料不足` transparent (the same colours as
  panel 3).
- The dashboard `description` becomes `TAIEX daily K-line, turnover, an MA5 trend signal and a six-signal scorecard with past hit rates. Delayed data; demo, not investment advice.`

### 2. The query: one row per signal, plus a summary row first

All over `index_bar WHERE code = 'TAIEX'`, ordered by `trade_date`. Number the rows `n = 1, 2, …`. No `$__timeFilter`,
no variables, no other table. Compare unrounded numerics; round only for display.

| # | `signal` | Ready from row | 偏多 when | 偏空 when | otherwise | `rule` text |
|---|---|---|---|---|---|---|
| 1 | `收盤 vs MA5` | n ≥ 5 | close > ma5 | close < ma5 | 中性 | `收盤在5日均線上/下` |
| 2 | `MA5 vs MA20` | n ≥ 20 | ma5 > ma20 | ma5 < ma20 | 中性 | `5日均線在20日均線上/下` |
| 3 | `MA5 方向` | n ≥ 6 | ma5 > ma5 of the previous row | ma5 < previous | 中性 | `5日均線往上/往下` |
| 4 | `價量配合` | today's value not null and the 5 previous rows' value all not null | close > previous close and value > avg(previous 5 values) | close < previous close and value > avg(previous 5 values) | 中性 (a move on below-average turnover is not confirmed) | `漲/跌且成交金額大於前5日均額` |
| 5 | `KD (9,3,3)` | n ≥ 9 | K > D and K < 80 | K < D and K > 20 | 中性 | `K>D且K<80 / K<D且K>20` |
| 6 | `RSI (14)` | n ≥ 15 | 50 < RSI ≤ 70 | 30 ≤ RSI < 50 | 中性 (above 70 overheated, below 30 oversold, exactly 50) | `RSI 50–70 / 30–50` |

Before its "ready" row, a signal reads `資料不足`.

**Definitions:**
- `ma5` is `avg(close)` over the current and 4 preceding rows. `ma20` likewise over 19 preceding rows.
- **KD:** `RSV = (close − min(low, 9 rows)) / (max(high, 9 rows) − min(low, 9 rows)) × 100`, or `50` when the
  9-row high equals the low. On row 9: `K = (2 × 50 + RSV) / 3` and `D = (2 × 50 + K) / 3`. On each later row:
  `K = (2 × K_prev + RSV) / 3` and `D = (2 × D_prev + K) / 3`. This is the Taiwan convention, seeded at 50.
- **RSI (Wilder, 14):** `change = close − previous close`; `gain = max(change, 0)`, `loss = max(−change, 0)`. On row 15,
  `avg_gain` and `avg_loss` are the plain means over rows 2–15. On each later row,
  `avg = (avg_prev × 13 + today) / 14`. `RSI = 100 − 100 / (1 + avg_gain / avg_loss)`. It is `100` when `avg_loss = 0`
  and `avg_gain > 0`, and `50` when both are 0.

**Hit rates** (per signal, over all rows that have a next row):
- `bull_n` = the days that read 偏多. A day is a hit when the next row's close is greater than its own.
- `bear_n` = the days that read 偏空. A day is a hit when the next row's close is less than its own.
- An unchanged next close is a miss for both sides. The newest row is never counted, because it has no next row.
- Display: when `bull_n + bear_n ≥ 60`, `bull_rate = '<round(100 × hits / bull_n)>% (n=<bull_n>)'`, or `'— (n=0)'` when
  `bull_n = 0`; `bear_rate` likewise. When `bull_n + bear_n < 60`, both are `'樣本不足 (n=<bull_n + bear_n>)'`.

**Summary row** (first row):
- `signal = '合計'`, `reading = '<a> 多 / <b> 空 / <c> 中性'` from today's six readings (a `資料不足` counts in none),
  `rule = ''`, `bull_rate = ''`, `bear_rate = ''`.
- Rows then follow in the table's order 1–6, using an explicit sort key, not row order.

Today's reading comes from the newest row (`max(n)`).

### 3. Tests

- **`tests/test_sql.py`, a new test:**
  - Load a deterministic TAIEX fixture of 90 rows into `index_bar`. Closes should move both ways with runs, for
    example `40000 + 400·sin(n/6) + 15·n`, with `high = close + 80`, `low = close − 80`, `open = previous close`, and
    `value` varying, with one null in the last 10 rows but not the newest.
  - Run the panel 5 SQL and compare every cell to a **Python reference implementation written in the test file from
    the definitions above, not from the SQL.**
  - Hand cases:
    - 8 rows: every signal row reads `資料不足` and both rates are `樣本不足 (n=0)`.
    - A flat stretch where the 9-row high equals the low: RSV = 50.
    - All rising closes: RSI = 100, reading `中性`.
    - Newest row's `value` null: `價量配合` reads `資料不足` and the other five are unaffected.
    - 61 rows: every signal row shows `樣本不足` except those with `bull_n + bear_n ≥ 60`.
- **`tests/test_assets.py`:**
  - `test_taiex_share_dashboard_contract`: ids `[1, 2, 3, 4, 5]`, the new dashboard description.
  - A new test pins panel 5: type, title, description, `gridPos`, datasource, overrides, mappings, and that its SQL
    has `FROM index_bar`, `WITH RECURSIVE`, and no `$__timeFilter`, `$`, `daily_bar` or `inst_flow`.
  - No `預測` anywhere in `tw-stock-taiex.json`.

### 4. Docs

- `CHANGELOG.md`: a `## v0.0.14 (unreleased)` line.
- `docs/data-model.md`: a row for the scorecard panel next to the MA5 rows.
- `README.md:6`: the TAIEX-only dashboard "adds a faster MA5 trend signal and a six-signal scorecard with past hit rates
  for external sharing".

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex.json` | panel 5; dashboard description |
| `tests/test_sql.py` | scorecard test with a Python reference and hand cases |
| `tests/test_assets.py` | share contract (ids, description), panel 5 contract, no `預測` |
| `CHANGELOG.md`, `docs/data-model.md`, `README.md` | as above |

## What NOT to do

- Do not touch `dashboards/tw-stock-demo.json`, the echarts scripts, share panels 1–4, `sql/`, `stockdemo/` or
  `deploy/`.
- Do not add a dashboard variable, a `$__timeFilter`, or any table other than `index_bar`. The public share has no
  variables.
- Do not use the word `預測` or words claiming a forecast. Do not tune thresholds to make hit rates look better.
- Do not edit the frozen run spec. Report any needed change to an unlisted file.

## Contract readers

- **`tw-stock-taiex.json` panels and description.**
  - Writer: this change.
  - Readers:
    - Grafana public dashboard (server-side queries through the `tw-stock-pg` datasource as the read-only role);
    - `tests/test_assets.py:326-372` (`test_taiex_share_dashboard_contract`: ids `[1, 2, 3, 4]` become
      `[1, 2, 3, 4, 5]`, and the description string);
    - `tests/test_sql.py:155-156` (reads share panels 3 and 4 by id, unchanged);
    - `kustomization.yaml` (the dashboard ConfigMap carries the whole file; no change).
- **Read-only role.** `sql/roles.sql` grants SELECT on the tables. `index_bar` is already read by panels 1–4, so no
  grant changes.
- **Hub pin.** `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` (`targetRevision`) in k3d-manager. After the
  PR merges, Claude bumps it to the merge commit on the open release branch, and the operator runs `make hub-deploy`.

## Acceptance

```yaml
must:
  - id: M1
    text: Share panel 5 exists with the title, description, gridPos, columns, display names and mappings above; the dashboard description is updated; panels 1-4 are byte-identical to v0.0.13.
  - id: M2
    text: For every fixture and hand case, each cell of panel 5's SQL output equals the test file's Python reference built from the definitions (readings, KD, RSI, hit counts, display strings, summary row, row order).
  - id: M3
    text: A hit rate shows only when bull_n + bear_n >= 60; otherwise both rate cells read 樣本不足 (n=<count>).
must_not:
  - id: N1
    text: The newest row is never counted in a hit rate.   # red on a mutant that counts it (next close taken as its own close, counted as a miss)
  - id: N2
    text: A hit rate is never shown below 60 counted days.   # red on a mutant with threshold 0
  - id: N3
    text: Panel 5 never reads a dashboard variable, $__timeFilter or a table other than index_bar.   # red on a mutant adding $__timeFilter(trade_date)
  - id: N4
    text: The share dashboard never contains 預測.   # red on a mutant title "多空預測"
  - id: N5
    text: 價量配合 never reads 偏多 or 偏空 when today's turnover is null.   # red on a mutant using coalesce(value, 0)
interface:
  - tw-stock-taiex.json panel 5 (new) and dashboard description; panel 5 rawSql output columns signal, reading, rule, bull_rate, bear_rate
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: Claude runs make test-all (Docker test-sql) outside the sandbox; the N1-N5 mutants, each proven applied and red; and Claude's own independent Python implementation of the definitions (not the worker's) on the fixture, matching panel 5's output cell for cell
    intent: "Proves before release that each signal, KD, RSI and every hit rate are computed exactly as defined, checked by a second implementation written separately."
  - id: E2
    kind: live
    proves: [M1, M3]
    command: after merge, pin bump and hub-deploy, Claude renders the friend's public share at 402 px and 1400 px (Playwright), 0 console errors, panel 5 showing 7 rows with no 預測; Claude recomputes today's six readings from the share's own query results and they match; the operator checks the phone view, pass or fail
    intent: "Shows on the friend's link, at phone width, the six signals with today's reading and their past hit rates, matching an independent recomputation."
```

## Worker environment

No network and no Docker. `psql`, `pg_ctl` and `initdb` may be missing, in which case `tests/test_sql.py` skips. Worker
gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`. Claude's verify and land gate is
`make test-all` with Docker `test-sql`, outside the sandbox, so the SQL test runs there even if it skipped for the
worker.

## Open for the reviewers

- Is `bull_n + bear_n ≥ 60` the right reading of "60 trading days before a hit rate", or should each side need its own
  minimum?
- Is a 7-row table at `h: 9` readable at 402 px with five columns, or should `條件` be dropped on the share and kept only
  in the description?
