# tw-stock-demo v0.0.21 child P — turnover chart and tables on the live page

**Status:** SPEC — rev 2, 2026-12-20 (Claude); Neon blind review of rev 1 (READY WITH FIXES, 3 blocking, all taken over: `docs/reviews/2026-12-20-tw-stock-child-p-neon.md`); operator intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; **builds on:** child K (the live page), child N (the views behind tables 3 and 5)
**Customer request:** the friend, 2026-12-20 17:38 PST: "這版怎沒有成交量及下面的表格?" (why does this version have no turnover and no tables below?)
**Approval:** operator, 2026-12-20: "let's get that done", to "Do you want me to write the plan to add the turnover chart (past days) and the tables to the live page before 12-31, as part of the free demo?"
**Depends on:** the price-label fix (`docs/bugs/2026-12-18-tw-stock-live-kline-price-label-covers-last-candle.md`) LANDED: both change `dashboards/tw-stock-taiex-live.json` and `tests/test_live_dashboard.py`
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo --branch v0.0.21`; **Verifier:** Claude
**Risk:** low (one dashboard file; no new data, no new job, no schema change)

## Goal

The live page (uid `tw-stock-taiex-live`) shows, below the live K-line, what the delayed TAIEX page already has: market turnover and the three tables. They use closing data and say so.

## Facts (Claude, 2026-12-20, tw-stock-demo `6193312`)

| # | Fact | Proof |
|---|---|---|
| F1 | The live page has one panel: id 1, 24 x 20 | `dashboards/tw-stock-taiex-live.json` |
| F2 | The delayed page has panels 2 (turnover), 3 (MA5 trend), 4 (last 10 days), 5 (six signals) | `dashboards/tw-stock-taiex.json` |
| F3 | Both pages use the data source `tw-stock-pg`, and the demo host already deploys both | `deploy/demo-host/app/kustomization.yaml` |
| F4 | Panels 3 and 5 read the views `taiex_ma5_case` and `taiex_signal`; panel 4 reads `index_bar`. None reads `index_live`, so none moves during the day | panel SQL |
| F5 | The live page refreshes every 5 s, the delayed one every minute. Median query times with 7,294 rows on `postgres:17-alpine`, 0.5 CPU, 512 MB (the live limits, `deploy/postgres.yaml:47`): K-line 10 ms, turnover 0.1 ms, table 3 2 ms, table 4 9 ms, table 5 18 ms. A full refresh is about 40 ms instead of 10 ms | measured on m4 with synthetic rows, not on the demo host |
| F6 | The live page's time picker is hidden and its range is `now-2y`, so the delayed turnover query with `$__timeFilter` would draw two years under a 60-day K-line | both files |
| F7 | `index_bar.value` can be null: the exchange's turnover page may fail for a month | `stockdemo/export.py:36-40`; rows from the history job have none either, `stockdemo/index_history_load.sh:46-47` |
| F8 | Today's official row, with its turnover, is loaded by the daily job at 20:30 Taipei | `deploy/jobs.yaml:8-9` |
| F9 | The delayed tables say 今收 (panel 3 query), 今天收盤 (panel 3 description) and 今日 (panel 5 query and column name). From 09:00 to 20:30 Taipei these words would stand for the previous trading day, under a K-line that shows today | Neon review; `jobs.yaml:8-9` |

## Change

### 1. `dashboards/tw-stock-taiex-live.json`

- Panel 1: only its height changes, `h` 20 to 14. Query and script stay as they are.
- New panels, all with the data source `tw-stock-pg`:

| id | Copied from delayed page | gridPos (x, y, w, h) | Title |
|---|---|---|---|
| 2 | panel 2 | 0, 14, 24, 6 | `成交金額（億元）— 收盤後更新` |
| 3 | panel 3 | 0, 20, 10, 14 | `均線趨勢 MA5 — 依最近收盤日` |
| 4 | panel 4 | 10, 20, 14, 14 | `近10個交易日 — 收盤資料` |
| 5 | panel 5 | 0, 34, 24, 18 | `多空訊號與過去準確率 — 依最近收盤日，僅供參考` |

  K-line and turnover together take the 20 rows the K-line has today.
- Every new panel has `datasource` `{"type":"grafana-postgresql-datasource","uid":"tw-stock-pg"}`, and one target with the same `datasource`, `rawQuery: true`, `format: "table"` and `refId: "A"`, as on the delayed page.
- Panel 4: `type`, `rawSql`, `fieldConfig`, `options` and `description` are equal to the delayed page's.
- Panels 3 and 5: the same, with only these word changes (the delayed page keeps its words). Panel 5 has no `options` key; leave it out.

| Panel | Where | Delayed page | Live page |
|---|---|---|---|
| 3 | `rawSql`, all three | `今收 ` | `最近收盤 ` |
| 3 | `description` | `今天收盤` | `當日收盤` |
| 5 | `rawSql` | `'今日'` | `'最近收盤'` |
| 5 | `fieldConfig`, `reading` column name | `今日` | `最近收盤` |

- Panel 2: `type`, `options` (the embedded `bars.js`) and `fieldConfig` are equal to the delayed page's. `description`: `市場成交金額，單位億元；上漲日紅色，下跌日綠色。今天的數字在台北時間 20:30 之後更新。` Its query has no time filter and returns the last 60 official days, oldest first:

```sql
WITH newest AS (SELECT trade_date,open,close,value FROM index_bar WHERE code='TAIEX' ORDER BY trade_date DESC LIMIT 60) SELECT to_char(trade_date,'YYYY-MM-DD') AS trade_date,CASE WHEN close>=open THEN value/100000000.0 END AS up_value,CASE WHEN close<open THEN value/100000000.0 END AS down_value FROM newest ORDER BY newest.trade_date
```

### 2. `CHANGELOG.md`

One line under the first `## v0.0.21 (unreleased)` heading (there are two).

Accepted limits: the bars and the candles use the same day scale but not the same pixel margins, as on the delayed page. Grafana may use 4 database connections, so the fifth query of a refresh waits a few ms (`bootstrap.sh:324`). During the day the K-line has one more day (today) than the bars.

## Tests (each by this name)

`tests/test_live_dashboard.py`:
1. `test_live_page_has_turnover_and_tables_below` — ids 1 to 5 in this order, types, gridPos of the table above, no two panels overlap, panel 1 is 24 x 14; `datasource` and the target fields of Change 1 on every panel.
2. `test_live_tables_equal_the_delayed_page` — for panels 3, 4 and 5: `type`, `rawSql`, `fieldConfig`, `.get("options")` and `description` equal to the delayed page's after applying exactly the word changes of Change 1; each word to change is found in the delayed page first.
3. `test_closing_panels_say_so` — the four titles exactly as above; titles, queries, `fieldConfig` and descriptions of panels 2 to 5 contain none of `即時`, `今收`, `今日`, `今天收盤`; panel 2's description exactly as above.
4. `test_live_turnover_runs_bars_script` — panel 2's `getOption` equals `dashboards/echarts/bars.js` (trailing newline ignored, as the existing asset test does); the whole `options` and `fieldConfig` equal the delayed panel 2's; `$__timeFilter` is not in its query.
5. `test_live_kline_query_is_unchanged` — panel 1's `rawSql` equals the text at `6193312`, written out in the test. It passes on today's code; mutant 6 proves it.

`tests/test_sql.py` (real Postgres; queries read from the dashboard file):
6. `test_live_turnover_last_60_official_days` — 65 official rows give exactly days 6 to 65, oldest first; values are `value / 100000000`, the other column null; an up day, a down day, an equal day (counts as up) and a null `value` (both columns null); a row in `index_live` for a newer day does not appear.
7. `test_live_tables_do_not_move_with_the_live_price` — at least 6 official rows before today (Taipei) and both views refreshed; output of panels 3, 4 and 5 is the same before and after an `index_live` row for today is inserted and changed. Control: a new official row plus the two view refreshes changes all three.
8. `test_live_tables_show_the_delayed_numbers` — on the same rows, panels 3, 4 and 5 give the delayed page's output after the word changes.

Any existing test that needs a change: stop and report. (`_live_dashboard_rows` reads `panels[0]`, which stays the K-line.)

## Mutants (Claude, one at a time; each must turn a named test red)

1. Panel 2 with the delayed query (`$__timeFilter`). (4)
2. `LIMIT 60` with `ORDER BY trade_date` ascending inside (the oldest 60). (6)
3. Panel 4 reading `index_live` as well. (2, 7)
4. A title without `收盤`. (3)
5. `今日` put back in panel 5's column name. (2, 3)
6. Panel 1's query with `LIMIT 60`. (5)
7. Panel 3's target without `format`. (1)

## Before landing (Claude)

Draw the page at 1400 and 400 px and look at it: K-line still readable at 14 rows, tables readable at phone width.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex-live.json` | Change 1 |
| `CHANGELOG.md` | Change 2 |
| `tests/test_live_dashboard.py` | tests 1-5 |
| `tests/test_sql.py` | tests 6-8 |

## Contract readers

| Contract | Readers and writers |
|---|---|
| uid `tw-stock-taiex-live`, panel 1 | `tests/test_live_dashboard.py`, `tests/test_sql.py` (`_live_dashboard_rows`), `deploy/demo-host/app/kustomization.yaml`; unchanged except the height |
| `taiex_ma5_case`, `taiex_signal` | writers: `sql/schema.sql`, `sql/load.sql`, `stockdemo/index_history_load.sh`; new readers: live panels 3 and 5, as `grafana_ro` (grant exists, `sql/roles.sql:15`) |
| `index_bar` | writers unchanged; new readers: live panels 2 and 4 |

## What NOT to do

- No change to `dashboards/tw-stock-taiex.json`, `dashboards/tw-stock-demo.json`, `kline.js`, `bars.js`, `kline-live.js`, any SQL file, or `deploy/`.
- No live turnover for today: no source for it is proven. No minute bars, no futures (contract talk).
- No live cluster access. Leave the changes uncommitted.

## Acceptance

```yaml
must:
  - id: PT-M1
    text: The live page shows turnover for the last 60 official days and the three tables below the live K-line.
  - id: PT-M2
    text: The three tables show the same numbers as the delayed page.
must_not:
  - id: PT-N1
    text: Closing data is presented as live data.
  - id: PT-N2
    text: The live K-line's query or script changes.
evidence:
  - id: PT-E1
    proves: [PT-M1, PT-M2, PT-N1, PT-N2]
    mode: offline
    intent: Tests show that the live page has the turnover chart and the three tables, with the same numbers as the delayed page and titles that say they use closing data. I also look at a drawn page at computer and phone width before it lands.
    command: python3 -m pytest -q tests/test_live_dashboard.py tests/test_echarts_scripts.py tests/test_assets.py && make test-sql
  - id: PT-E2
    proves: [PT-M1, PT-M2]
    mode: live
    intent: After the update you open the live page on your Mac and phone, compare one table with the delayed page, and your friend confirms that this is what was missing.
interface:
  - "Grafana dashboard uid tw-stock-taiex-live on the demo host"
```
