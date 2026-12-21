# tw-stock-demo v0.0.21 child P — turnover chart and tables on the live page

**Status:** SPEC — rev 1, 2026-12-20 (Claude); Neon blind review and operator intents pending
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
| F7 | `index_bar.value` can be null: the exchange's turnover page may fail for a month | `stockdemo/export.py:39-42` |
| F8 | Today's official row, with its turnover, is loaded by the daily job at 20:30 Taipei | `deploy/jobs.yaml:8-9` |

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
- Panels 3, 4 and 5: `type`, `rawSql`, `fieldConfig`, `options` (when present) and `description` are equal to the delayed page's.
- Panel 2: `type`, `options` (the embedded `bars.js`) and `fieldConfig` are equal to the delayed page's. `description`: `市場成交金額，單位億元；上漲日紅色，下跌日綠色。今天的數字在台北時間 20:30 之後更新。` Its query has no time filter and returns the last 60 official days, oldest first:

```sql
WITH newest AS (SELECT trade_date,open,close,value FROM index_bar WHERE code='TAIEX' ORDER BY trade_date DESC LIMIT 60) SELECT to_char(trade_date,'YYYY-MM-DD') AS trade_date,CASE WHEN close>=open THEN value/100000000.0 END AS up_value,CASE WHEN close<open THEN value/100000000.0 END AS down_value FROM newest ORDER BY newest.trade_date
```

### 2. `CHANGELOG.md`

One line under v0.0.21.

Accepted limits: the bars and the candles use the same day scale but not the same pixel margins, as on the delayed page. During the day the K-line has one more day (today) than the bars.

## Tests (each by this name)

`tests/test_live_dashboard.py`:
1. `test_live_page_has_turnover_and_tables_below` — ids 1 to 5 in this order, types, gridPos of the table above, no two panels overlap, panel 1 is 24 x 14.
2. `test_live_tables_equal_the_delayed_page` — for panels 3, 4 and 5: `type`, `rawSql`, `fieldConfig`, `options` and `description` equal to the delayed page's.
3. `test_closing_panels_say_so` — the four titles exactly as above; none contains `即時`.
4. `test_live_turnover_runs_bars_script` — panel 2's `getOption` equals `dashboards/echarts/bars.js` (trailing newline ignored, as the existing asset test does); `$__timeFilter` is not in its query.

`tests/test_sql.py` (real Postgres; queries read from the dashboard file):
5. `test_live_turnover_last_60_official_days` — 65 official rows give 60, oldest first; an up day, a down day, an equal day (counts as up) and a null `value` (both columns null); a row in `index_live` for a newer day does not appear.
6. `test_live_tables_do_not_move_with_the_live_price` — output of panels 3, 4 and 5 is the same before and after an `index_live` row for today is inserted and changed. Control: a new official row plus the two view refreshes changes panels 3 and 4.

Any existing test that needs a change: stop and report. (`_live_dashboard_rows` reads `panels[0]`, which stays the K-line.)

## Mutants (Claude, one at a time; each must turn a named test red)

1. Panel 2 with the delayed query (`$__timeFilter`). (4)
2. `LIMIT 60` without the outer order by date. (5)
3. Panel 4 reading `index_live` as well. (2, 6)
4. A title without `收盤`. (3)
5. Panel 5's description dropped. (2)

## Before landing (Claude)

Draw the page at 1400 and 400 px and look at it: K-line still readable at 14 rows, tables readable at phone width.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-taiex-live.json` | Change 1 |
| `CHANGELOG.md` | Change 2 |
| `tests/test_live_dashboard.py` | tests 1-4 |
| `tests/test_sql.py` | tests 5-6 |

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
