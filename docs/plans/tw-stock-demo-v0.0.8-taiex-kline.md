# tw-stock-demo v0.0.8 — TAIEX index K-line and turnover (加權指數), 10 stocks, code-labelled stock K-line

**Status:** LANDED — tw-stock-demo@17e92438 (auto: land 2026-12-01; verify pending); rev 3; intents V8-E1, V8-E2 approved by the operator 2026-12-01
**Intent approved:** operator, 2026-12-01
**Approval:** operator 2026-12-01 — "please write the TAIEX index spec" after a Taiwan market user read the stock K-line's
Y axis as wrong ("應該是三四萬點", should be 30-40 thousand points): the user expected the TAIEX index, which the demo does
not track. Out-of-band project: spec here, no `docs/ideas.md` row. Operator decisions 2026-12-01: OQ1 panel at the top,
full width ("as you recommended"); OQ2 TAIEX turnover included in v0.0.8; "can we have more than 5 stocks, like 10?" →
"Mixed sectors": add 2308 台達電, 3711 日月光投控, 2303 聯電, 2881 富邦金, 2412 中華電.
Everything the worker needs is in this file.
**Project / version:** OOB `tw-stock-demo`, `v0.0.8`
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.8` (created by Claude from `origin/main` at
`990497f2`, the v0.0.7 merge, same tree as `7746042`, before dispatch), landed onto `v0.0.8`.
**Risk:** medium. A new table and CSV in the load contract shared by both Jobs, two new upstream reports, twice the
stocks, two new panels and a moved dashboard layout.

## Why

The dashboard shows one stock at a time (default 2330, NT$1,740-2,590 on the hub, 2026-12-01). The axis is correct, but a
Taiwan viewer expects the weighted index (TAIEX, 發行量加權股價指數) first and read the stock chart as the index. The demo
tracks five stocks (`stockdemo/config.py:6`) and no index. This change loads daily TAIEX open/high/low/close and market
turnover into their own table, draws them as an index K-line in points with a turnover pane in 億元, puts the selected
code in the stock K-line's title, and widens the default stock list to 10.

### Proofs (external behaviour)

All probes from m4, read-only, `curl -A "tw-stock-demo/0.0.1 (educational demo)"`, 2026-12-02 02:17-02:30 UTC (10:17-10:30 Taipei, market open).

- **Proof A (TAIEX OHLC).** `GET https://www.twse.com.tw/rwd/zh/TAIEX/MI_5MINS_HIST?date=20261101&response=json` → 200:
  `{"stat":"OK","title":"115年11月 發行量加權股價指數歷史資料","date":"20261101","fields":["日期","開盤指數","最高指數","最低指數","收盤指數"],"data":[["115/11/02","45,034.53","45,156.17","44,399.10","44,920.14"], …]}`
  — 21 rows `115/11/02` … `115/11/30`, trading days only. `date=20261201` → one row `["115/12/01","41,118.57","42,291.20","41,118.57","41,540.04"]`
  (the current month holds the days so far). `date=20991201` → `{"stat":"查詢日期大於今日，請重新查詢!","total":0}` (no `data`).
- **Proof B (TAIEX turnover).** `GET https://www.twse.com.tw/rwd/zh/afterTrading/FMTQIK?date=20261101&response=json` → 200:
  `{"stat":"OK","date":"20261101","title":"115年11月市場成交資訊","hints":"單位：元、股","fields":["日期","成交股數","成交金額","成交筆數","發行量加權股價指數","漲跌點數"],"data":[["115/11/02","10,422,514,115","799,687,507,911","4,104,242","44,920.14","-291.69"], …]}`
  — same month-per-request shape; columns: shares traded, turnover in NT$, trade count, TAIEX close, change. `date=20261201`
  → `["115/12/01","12,604,360,605","1,042,833,122,430","4,524,685","41,540.04","420.49"]` plus a `notes` key.
  `date=20991201` → `{"stat":"查詢日期大於今日，請重新查詢!"}`.
- **Proof C (existing parsers fit).** `stockdemo/parse.py:6-12` `roc_date` turns `115/11/02` into 2026-11-02;
  `stockdemo/parse.py:15-26` `number` strips `,` and returns `Decimal` (or `None` for `--`, empty, `X…`).
- **Proof D (title shows the picker text).** Grafana `v12.4.15` uses `@grafana/scenes` `7.4.1` (`package.json` at the tag,
  read 2026-12-01 via the GitHub API). scenes `v7.4.1` `packages/scenes/src/components/VizPanel/VizPanelRenderer.tsx:116`:
  `const titleInterpolated = model.interpolate(title, undefined, 'text');` and
  `packages/scenes/src/variables/interpolation/formatRegistry.ts:317-325`: format `text` returns
  `variable.getValueText(fieldPath)`. The `code` variable's text is `__text` (`code || ' ' || name`), so
  `K-line ${code:text}` renders `K-line 2330 台積電`.
- **Proof E (Grafana can read the new table).** `sql/roles.sql` grants `SELECT ON ALL TABLES IN SCHEMA public` and
  `ALTER DEFAULT PRIVILEGES … GRANT SELECT ON TABLES TO grafana_ro`; both Jobs run `schema.sql` before `roles.sql`
  (`deploy/jobs.yaml:43,93`). Fable's scratch run (rev 1 review) read `index_bar` as `grafana_ro` after schema, roles, load.
- **Proof F (10 stocks).** `GET https://openapi.twse.com.tw/v1/exchangeReport/STOCK_DAY_ALL` (Date `1151201`) lists 2308
  台達電, 3711 日月光投控, 2303 聯電, 2881 富邦金, 2412 中華電 with prices and turnover. MIS
  `getStockInfo.jsp?ex_ch=tse_2330.tw|tse_2317.tw|tse_2454.tw|tse_0050.tw|otc_6488.tw|tse_2308.tw|tse_3711.tw|tse_2303.tw|tse_2881.tw|tse_2412.tw&json=1&delay=0`
  (02:29 UTC) → `rtcode "0000"`, 10 `msgArray` rows, one per code; several with `z "-"` (handled by v0.0.3 fallbacks).

### After this change

- At the top, full width: **TAIEX 加權指數** (candles in index points, `41,540.04`, Taiwan colours, MA5/10/20/60) and under it
  **TAIEX turnover (億元)** (bars, `10,428`, red on up days, green on down days). Neither follows the code picker. Every
  existing panel keeps its size and moves down 12 rows.
- The stock K-line title reads `K-line 2330 台積電`. The picker lists 10 stocks; the Valuation table has up to 10 rows (it
  scrolls; the separate P/B cut-off bug is unchanged). New codes show their names after the first daily run (the backfill
  writes the code as the name, as today).
- Backfill requests: 9 listed stocks × 11 months `STOCK_DAY` + 11 `MI_5MINS_HIST` + 11 `FMTQIK` = 121 TWSE requests at
  3 s pacing (about 6 minutes; the Job's deadline is 30 minutes), plus 11 FinMind for 6488. Daily: up to 5 requests to
  `www.twse.com.tw` (T86, then MI_5MINS_HIST and FMTQIK for the latest month, and for the previous month during the first
  7 days of a month), each after the first 3 s apart.
- A failed TAIEX request never fails a run and never erases stored turnover: the run's exit code is decided by the stock
  bars as today; `index.csv` is always written (header only if nothing parsed).

### Known limit

- The daily CronJob runs at 15:30 Taipei (`deploy/jobs.yaml:8-9`). Same-day publication of the TAIEX rows by then is not
  proven (the probes ran at 10:30). A day missed inside a month is filled by the next daily run (it re-reads the month).
  The previous-month request during days 1-7 covers the month boundary. V8-E2 checks `max(trade_date)` after a daily run.
  If FMTQIK is not yet published at 15:30, that day shows on panel 8 with no panel 9 bar until the next daily run
  (COALESCE keeps it safe).
- The backfill grows from 44 proven TWSE requests to 121 (about 6 minutes of sync time on every ArgoCD sync). Worst case if
  TWSE stops answering: `fetch.get_json` waits up to 41 s per failing request (20 s timeout, one retry, 1 s pause), so
  121 × 41 s ≈ 83 min, past the Job's `activeDeadlineSeconds: 1800`: the Job is killed with nothing loaded and the Sync
  hook fails. A TWSE refusal is also hidden for stocks (they fall back to FinMind). V8-E2 checks the sources and the
  backfill log.

## Change 1 — parsers (`stockdemo/parse.py`)

Add, after `parse_stock_day`:

```python
def parse_taiex_hist(data):
    if not isinstance(data, dict) or data.get("stat") != "OK": return []
    rows=[]
    for r in data.get("data", []):
        if len(r) >= 5:
            prices=[number(x) for x in r[1:5]]
            if all(x is not None for x in prices):
                rows.append(dict(code="TAIEX", trade_date=roc_date(r[0]), open=prices[0], high=prices[1], low=prices[2], close=prices[3], source="twse"))
    return rows


def parse_fmtqik(data):
    if not isinstance(data, dict) or data.get("stat") != "OK": return {}
    out={}
    for r in data.get("data", []):
        if len(r) >= 4:
            vol, val, trades = (number(x) for x in r[1:4])
            if None not in (vol, val, trades):
                out[roc_date(r[0])]=dict(volume=int(vol), value=int(val), trades=int(trades))
    return out
```

## Change 2 — exporter (`stockdemo/export.py`)

- `urls()` gains `"taiex": "https://www.twse.com.tw/rwd/zh/TAIEX/MI_5MINS_HIST"` and
  `"turnover": "https://www.twse.com.tw/rwd/zh/afterTrading/FMTQIK"`; import `parse_taiex_hist`, `parse_fmtqik`.
- New constant `INDEX_FIELDS="code trade_date open high low close volume value trades source".split()`.
- New helper `_index_month(year, month, pace)`: requests `urls()["taiex"]+"?"+urlencode({"date": f"{year:04d}{month:02d}01", "response": "json"})`
  and `urls()["turnover"]+"?"+` the same query, calling `pace()` before each request. Each request has its own `try`; on
  an exception print `TAIEX {year}-{month}: <e>` / `FMTQIK {year}-{month}: <e>` to stderr and treat it as empty. Returns
  the OHLC rows, each merged with its date's turnover (`volume`, `value`, `trades`) when present, else those three keys
  set to `None` (written as empty CSV fields). Turnover dates without an OHLC row are dropped.
- `daily(out, sleeper=time.sleep)`: initialise `index_rows=[]` next to `vals=[]; flows=[]`. Inside the existing `if latest:`
  block, after the T86 `try`: if `latest.day <= 7`, first `_index_month` for the previous month, then `_index_month` for
  `latest`'s month; `pace` calls `sleeper(3)` (every request here follows the T86 request, so each is paced). Rows for
  Before `_write`, dedupe `index_rows` by `trade_date`, last wins (an upstream response for the wrong month would
  otherwise put the same `(code, trade_date)` twice in `index.csv`, and Postgres rejects that upsert, failing the whole
  load). Always write `out/"index.csv"` with `INDEX_FIELDS`. The return value is unchanged (bars decide). `main()` keeps
  calling `daily(a.out)`; note: the `sleeper=time.sleep` default is bound at definition time, so patching `time.sleep`
  does not affect it (pass a sleeper in tests).
- `backfill()`: after the per-ticker loop, `for year,month in reversed(months_list)`: `_index_month(year, month, pace)`
  where `pace` does `if twse_calls: sleeper(3)` then `twse_calls += 1` (same counter as STOCK_DAY; use `nonlocal` or a
  one-element list). Dedupe `index_rows` by `trade_date` (last wins) before `_write`, as in `daily()`. Always write
  `out/"index.csv"`. The return value is unchanged (`0 if rows else 2`, stock rows only).
  No FinMind fallback for TAIEX.

## Change 3 — SQL (`sql/schema.sql`, `sql/load.sql`)

- `schema.sql`, new last line:
  `CREATE TABLE IF NOT EXISTS index_bar (code text NOT NULL, trade_date date NOT NULL, open numeric NOT NULL, high numeric NOT NULL, low numeric NOT NULL, close numeric NOT NULL, volume bigint, value bigint, trades bigint, source text NOT NULL, PRIMARY KEY(code, trade_date));`
  (turnover columns nullable: FMTQIK can fail while MI_5MINS_HIST succeeds).
- `load.sql`, appended at the END of the file, after the ticker upsert (so stock data and names never depend on the index
  stage), in the file's style:
  `CREATE TEMP TABLE stage_index (code text, trade_date date, open numeric, high numeric, low numeric, close numeric, volume bigint, value bigint, trades bigint, source text);`,
  `\copy stage_index FROM 'index.csv' CSV HEADER`,
  `INSERT INTO index_bar SELECT * FROM stage_index ON CONFLICT(code,trade_date) DO UPDATE SET open=EXCLUDED.open,high=EXCLUDED.high,low=EXCLUDED.low,close=EXCLUDED.close,volume=COALESCE(EXCLUDED.volume,index_bar.volume),value=COALESCE(EXCLUDED.value,index_bar.value),trades=COALESCE(EXCLUDED.trades,index_bar.trades),source=EXCLUDED.source;`
  (a later run whose FMTQIK failed keeps the stored turnover).
- `roles.sql`, `deploy/` and both Job commands are unchanged (Proof E).

## Change 4 — 10 stocks (`stockdemo/config.py`)

Default `STOCKDEMO_TICKERS` becomes
`2330:tse,2317:tse,2454:tse,0050:tse,6488:otc,2308:tse,3711:tse,2303:tse,2881:tse,2412:tse` (the five existing codes
first, unchanged order). Nothing else in `config.py` changes. `deploy/` sets no `STOCKDEMO_TICKERS`, so the default is
what the hub runs.

## Change 5 — dashboard (`dashboards/tw-stock-demo.json`)

Edit the file by hand (text inserts and value edits). Do NOT round-trip it through `json.load`/`json.dump`: that is not
byte-stable here (the inline `"mappings": [{…}]` at `dashboards/tw-stock-demo.json:428` would expand). Write non-ASCII
literally (`加權指數`, `億元`), never as `\u` escapes; keep the 2-space style.

- **Panel 8, appended after the current last panel** (array order matters: Change 6 moves `tests/test_sql.py` to id
  lookups, and panel 8 must not come before panel 1). Copy panel 1 and change only: `"id": 8`, `"title": "TAIEX 加權指數"`,
  `"description": "Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST. TAIEX in index points, not NT$; the code picker does not change it."`,
  `rawSql` = panel 1's with `FROM daily_bar WHERE code = ${code:sqlstring}` replaced by `FROM index_bar WHERE code = 'TAIEX'`
  (nothing else differs), `fieldConfig.defaults` = `{"unit": "locale", "decimals": 2}` (overrides identical to panel 1),
  `options` identical to panel 1, `gridPos` = `{"x": 0, "y": 0, "w": 24, "h": 8}`.
- **Panel 9, appended after panel 8.** Copy panel 7 and change only: `"id": 9`, `"title": "TAIEX turnover (億元)"`,
  `"description": "Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST. Market turnover in 億元 (100 million NT$); red on up days, green on down days."`,
  `rawSql` = `SELECT trade_date AS time, CASE WHEN close >= open THEN value / 100000000.0 END AS up_value, CASE WHEN close < open THEN value / 100000000.0 END AS down_value FROM index_bar WHERE code = 'TAIEX' ORDER BY trade_date`,
  `fieldConfig.defaults` = panel 7's plus `"decimals": 0` (unit stays `locale`), overrides = panel 7's with matcher
  options `up_value` / `down_value` (colours red / green unchanged), `gridPos` = `{"x": 0, "y": 8, "w": 24, "h": 4}`.
- **Every existing panel's `gridPos.y` + 12** (x, w, h unchanged): 1 → 12, 7 → 21, 2 → 12, 3 → 25, 4 → 25, 5 → 25, 6 → 25.
- **Panel 1 title** `"K-line"` → `"K-line ${code:text}"`. No other panel 1 key changes.
- The `Low` annotation keeps `"filter": {"exclude": false, "ids": [1]}`. Templating, uid, title, time and every other
  panel's content are unchanged.

## Change 6 — tests

- **Fixtures (new)**, exactly, from the Proof A/B captures (first 3 rows; `total` set to 3 where present):
  - `tests/fixtures/taiex_mi_5mins_hist_202611.json`:
    `{"stat":"OK","title":"115年11月 發行量加權股價指數歷史資料","date":"20261101","fields":["日期","開盤指數","最高指數","最低指數","收盤指數"],"data":[["115/11/02","45,034.53","45,156.17","44,399.10","44,920.14"],["115/11/03","44,481.59","44,614.64","43,191.58","43,307.54"],["115/11/04","43,449.45","43,741.54","41,855.82","42,948.91"]],"total":3}`
  - `tests/fixtures/taiex_mi_5mins_hist_future.json`: `{"stat":"查詢日期大於今日，請重新查詢!","total":0}`
  - `tests/fixtures/twse_fmtqik_202611.json`:
    `{"stat":"OK","date":"20261101","title":"115年11月市場成交資訊","hints":"單位：元、股","fields":["日期","成交股數","成交金額","成交筆數","發行量加權股價指數","漲跌點數"],"data":[["115/11/02","10,422,514,115","799,687,507,911","4,104,242","44,920.14","-291.69"],["115/11/03","15,218,510,001","1,002,035,660,990","7,682,883","43,307.54","-1,612.60"],["115/11/04","15,601,136,570","1,176,930,442,854","7,098,597","42,948.91","-358.63"]]}`
  - Add the three to `tests/fixtures/README.md` (endpoint, captured 2026-12-02 ~02:20 UTC on m4, first 3 rows kept).
- **`tests/test_parse.py`**:
  - `test_taiex_hist`: 3 rows; first `code "TAIEX"`, `trade_date 2026-11-02`, `open Decimal("45034.53")`, `close
    Decimal("44920.14")`, `source "twse"`. Return `[]` for: the future fixture; `{}`; `None`; `{"stat":"OK"}`; **the 202611
    fixture with `stat` set to `"FAIL"`** (valid rows, non-OK stat). A row with `"--"` in any price and a row with 4
    elements are dropped (the other rows kept).
  - `test_fmtqik`: 3 dates; 2026-11-02 → `volume 10422514115, value 799687507911, trades 4104242` (ints). `{}` for the future
    body, `None`, and the fixture with `stat "FAIL"`; a row with `"--"` turnover and a 3-element row are dropped.
- **`tests/test_export.py`**:
  - `test_daily_headers_and_degrade`: add `"MI_5MINS_HIST"` and `"FMTQIK"` fixtures to `data`; call `daily(tmp_path,
    sleeper=lambda s: None)` here and in the `daily()` calls at `:20` and `:45` (else each sleeps about 6 s); `index.csv` in the exists list with header `code,trade_date,open,high,low,close,volume,value,trades,source`;
    with only the two TAIEX URLs raising, `daily()` still returns 0 and `index.csv` is header-only; the all-offline case
    still returns 2.
  - New `test_daily_taiex_latest_month_and_turnover`: STOCK_DAY_ALL fixture (latest 2026-11-27, day > 7) → exactly one
    MI_5MINS_HIST and one FMTQIK request, both `date=20261101` and `response=json`; `index.csv` has the 3 dates with
    OHLC and turnover (2026-11-02 value `799687507911`); sleeps are `[3, 3]`; `bars.csv` and `tickers.csv` contain no
    `TAIEX`. With FMTQIK raising, `index.csv` keeps the 3 OHLC rows with empty volume/value/trades. Merge by date: with an
    FMTQIK body lacking 2026-11-03 and carrying an extra 2026-11-05, `index.csv` has 3 rows, 2026-11-03 with empty
    turnover, the other two with their own values, and no 2026-11-05 row.
  - New `test_daily_taiex_previous_month_early_in_month`: a STOCK_DAY_ALL fake whose rows are dated `1151207` (latest
    2026-12-07, the boundary) → TAIEX/FMTQIK requests for `20261101` then `20261201`, in that order; sleeps `[3, 3, 3, 3]`.
    The same fake dated `1151208` → one month only (`20261201`), sleeps `[3, 3]`. When both months return the same 202611
    fixtures, `index.csv` has exactly 3 data rows (dedupe).
  - `test_daily_ticker_names`: add the two TAIEX fixtures to its `data` (its fake would otherwise raise `StopIteration`).
  - `test_backfill_throttle_and_otc_fallback`: `index.csv` exists with the header (the fake raises for TAIEX).
  - New `test_backfill_exit_code_ignores_taiex` (`monkeypatch.setenv("STOCKDEMO_TICKERS","2330:tse")`, `months=1`,
    `sleeper=lambda s: None`): STOCK_DAY returns `twse_stock_day_2330_202611.json`, TAIEX/FMTQIK raise →
    `backfill()` returns 0 and `index.csv` is header-only; converse: STOCK_DAY returns `{"data":[]}`, TAIEX/FMTQIK return
    the fixtures → returns 2 and `index.csv` has rows.
  - `test_backfill_eleven_months_are_consecutive_and_paced`: collect MI_5MINS_HIST and FMTQIK `date` params; each equals
    the 11 expected `YYYYMM01` in order; `sleeps == [3]*32` (was `[3]*10`: 11 STOCK_DAY + 11 + 11 TWSE requests, the first
    unpaced).
  - New `test_default_tickers_are_ten` (in `tests/test_live.py` next to `:76`, `monkeypatch.delenv("STOCKDEMO_TICKERS", raising=False)`): `tickers()` equals the 10 pairs
    of Change 4 in order.
- **`tests/test_sql.py`**:
  - `test_sql_upserts_are_idempotent` and `test_cronjob_load_without_optional_reader_password` also write `index.csv`
    (header of `INDEX_FIELDS`; rows `TAIEX,2026-11-26,…,volume,value,trades,twse` and `TAIEX,2026-11-27,…`); the count
    query adds `(SELECT count(*) FROM index_bar)` and the tuple becomes `(2,2,2,2,2)`. Then reload with a changed close
    for 2026-11-27 and empty volume/value/trades: `count(*)` stays 2, `close` is the new value, and `value` is still the
    first load's value (COALESCE).
  - Next to the existing reader checks (`:63` area): `SELECT count(*) FROM index_bar` as `grafana_ro` returns 2.
  - `test_dashboard_sql_against_postgres`: look up the stock K-line by `p.get("id") == 1` in BOTH places, `:139` (`"kline"`)
    and `:240` (`long_kline_sql`); add `"taiex"` (panel 8) and `"turnover"` (panel 9). Insert 12 `index_bar` rows on the
    same `dates` (closes `40000 + 100*i`, open `close - 1` except one down day with open `close + 1`, value
    `1000000000000 + i`), plus a `2330` `daily_bar` row already present on those dates. Assert: TAIEX returns 12 rows of 9
    columns ordered by time, ma5 empty for the first 4 and the 5-row mean on the 5th, values in the 40000s (no
    `daily_bar` row leaks); turnover returns 12 rows, the down day has `up_value` empty and `down_value` = value / 1e8,
    the others the reverse.
- **`tests/test_assets.py`**:
  - `expected_grid` (`:242`) gets the +12 `y` values and `8: {"x":0,"y":0,"w":24,"h":8}`, `9: {"x":0,"y":8,"w":24,"h":4}`;
    `_disjoint` still asserted.
  - `:255` `{panel["id"] for panel in postgres_panels} == {1, 7, 2, 3}` → `{1, 7, 2, 3, 8, 9}` (the loop below then
    covers panels 8 and 9).
  - `candle["title"] == "K-line ${code:text}"` (`:180`); the `:274` title map iterates `(1, 7, 2, 3, 8, 9)` with
    `1: "K-line ${code:text}"`, `8: "TAIEX 加權指數"`, `9: "TAIEX turnover (億元)"`.
  - New `test_dashboard_v008_taiex`: panel 8 type `candlestick`, `rawSql == TAIEX_SQL` (new constant, written as
    `KLINE_V005_SQL.replace("FROM daily_bar WHERE code = ${code:sqlstring}", "FROM index_bar WHERE code = 'TAIEX'")`);
    panel 9 `rawSql == TURNOVER_SQL` (new constant, the literal from Change 5); `"${code"` in neither; panel 8
    `fieldConfig.defaults == {"unit": "locale", "decimals": 2}`; no `NT$` in `panels[8]["fieldConfig"]` or
    `panels[9]["fieldConfig"]` (the description mentions NT$ on purpose); panel 8 `options` and overrides equal panel 1's;
    panel 9 type `timeseries` and `fieldConfig.defaults == {"custom": {"drawStyle": "bars", "fillOpacity": 80}, "unit":
    "locale", "decimals": 0}`; panel 9 overrides map `up_value` → red, `down_value` → green; both descriptions exact; panels 8 and 9 are the last two
    elements of `d["panels"]` in that order; the `Low` filter is still `{"exclude": false, "ids": [1]}`; panel 1 `rawSql`
    still `KLINE_V005_SQL`.

## Change 7 — docs

- `docs/data-sources.md`: rows for `TWSE MI_5MINS_HIST` and `TWSE FMTQIK` (URLs with `date=YYYYMM01&response=json`, one
  month per request, website JSON); `:3` says fixtures were captured 2026-11-30 and 2026-12-02; `:37` becomes 121 TWSE
  requests (99 STOCK_DAY for 9 listed stocks + 11 MI_5MINS_HIST + 11 FMTQIK, about 6 minutes) and 11 FinMind.
- `docs/data-model.md`: `index_bar` row; `index.csv` in the CSV section; dashboard rows for `TAIEX 加權指數` and `TAIEX
  turnover (億元)`; the K-line row notes the title shows the selected code; the turnover bar can lag the index bar by one
  daily run (Known limit).
- `docs/architecture.md:38-44`: daily also reads MI_5MINS_HIST and FMTQIK (and the previous month during days 1-7) and
  writes `index.csv`; backfill also reads both per month.
- `docs/operations.md:30` and `README.md:23`: the new 10-code default. `README.md:10`: the feature list adds the TAIEX
  K-line and turnover.
- `CHANGELOG.md`: `## v0.0.7 (unreleased)` → `## v0.0.7 (2026-12-01)`; new top `## v0.0.8 (unreleased)` with one bullet:
  "TAIEX (加權指數) K-line in index points and market turnover in 億元 above the stock panels; the stock K-line title
  shows the selected code; 10 stocks by default (adds 2308, 3711, 2303, 2881, 2412)."

## What NOT to Do

- Touch only the files in `## Files`. k3d-manager files are out of scope.
- Do not put TAIEX in `daily_bar`, `ticker`, the code picker or `STOCKDEMO_TICKERS`; do not give panels 8 or 9 a NT$ unit
  or a `${code…}` variable.
- Do not let a TAIEX or FMTQIK failure change either run's exit code, and do not add a FinMind fallback for TAIEX.
- Do not change `deploy/`, `sql/roles.sql`, `stockdemo/live.py`, the metrics, the uid, panel sizes (only `y`), the Low
  annotation filter, or panel 1's query.
- No network in tests (the autouse `no_network` fixture stays). Do not commit; Claude commits and lands.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | `parse_taiex_hist`, `parse_fmtqik` (Change 1) |
| `stockdemo/export.py` | URLs, `INDEX_FIELDS`, `_index_month`, daily + backfill `index.csv`, daily `sleeper` (Change 2) |
| `sql/schema.sql`, `sql/load.sql` | `index_bar`, `stage_index` + upsert (Change 3) |
| `stockdemo/config.py` | 10-code default (Change 4) |
| `dashboards/tw-stock-demo.json` | panels 8, 9, `y` + 12, panel 1 title (Change 5) |
| `tests/fixtures/taiex_mi_5mins_hist_202611.json`, `tests/fixtures/taiex_mi_5mins_hist_future.json`, `tests/fixtures/twse_fmtqik_202611.json`, `tests/fixtures/README.md` | fixtures (Change 6) |
| `tests/test_parse.py`, `tests/test_export.py`, `tests/test_live.py`, `tests/test_sql.py`, `tests/test_assets.py` | Change 6 |
| `docs/data-sources.md`, `docs/data-model.md`, `docs/architecture.md`, `docs/operations.md`, `README.md`, `CHANGELOG.md` | Change 7 |

## Contract readers

Grep of tw-stock-demo at `7746042` for `load.sql`, `index.csv`, `\copy`, `candlestick`, `gridPos`, `"K-line"`,
`STOCK_DAY`, `sleeps`, `STOCKDEMO_TICKERS`, `postgres_panels`, `daily(`, and of k3d-manager `scripts/`, `bin/` for
tw-stock-demo panel/table references, 2026-12-01:

- **CSV set read by `sql/load.sql` (writers `stockdemo/export.py` daily + backfill):** both Jobs' load container
  (`deploy/jobs.yaml:43,93`; a missing `index.csv` or a duplicate `(code, trade_date)` in it fails the load, hence
  "always write it" and the dedupe; the index stage runs last so the other upserts are already done);
  `tests/test_sql.py:13` and `:84` write their own CSVs (add `index.csv`).
- **Tables (writer `sql/schema.sql`):** `index_bar` new; reader Grafana via `grafana_ro` (Proof E); `tests/test_sql.py`.
- **`daily()` signature:** `stockdemo/export.py` `main()` (unchanged call); `tests/test_export.py:15,20,22,45` (pass a
  no-op or recording sleeper where requests are made, else the tests sleep 6-12 s).
- **Upstream request count / pacing:** `tests/test_export.py:84` (`sleeps == [3]*10` → `[3]*32`), `:31` (fake raises for
  unknown URLs: TAIEX failure path), `:44` (`next(...)` fake: add fixtures); `docs/data-sources.md:37`.
- **Default tickers (writer `stockdemo/config.py:6`):** exporter and poller (`stockdemo/live.py` MIS URL, Proof F);
  `tests/test_live.py:76-77` (env set, unchanged); `tests/test_parse.py:19,52` and `tests/test_promql.py` (fixtures hold
  only the old codes; results unchanged); `docs/operations.md:30`, `README.md:23`.
- **Panel order / lookup by type:** `tests/test_sql.py:139` and `:240` (→ by id 1); `tests/test_assets.py:72` (`any`,
  still true), `:177-180` (by id), `:246` (`d["panels"][:2]`, unaffected with 8/9 last).
- **Postgres panel set:** `tests/test_assets.py:255` (→ add 8, 9).
- **Layout:** `tests/test_assets.py:242-245` `expected_grid` (updated), `_disjoint` (still true).
- **Panel 1 title:** `tests/test_assets.py:180,274` (updated); `tests/test_sql.py` finds Volume and Valuation by title
  (unchanged).
- **ConfigMaps:** dashboard byte-compare `tests/test_assets.py:120`, app ConfigMap (`schema.sql`, `load.sql`) `:101`; both
  generated from the files (still true; the app ConfigMap is hash-suffixed, so code and SQL roll out together).
  k3d-manager: ApplicationSet pin `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` bumped by Claude after merge.

## Acceptance

```yaml
must:
  - id: V8-M1
    text: daily and backfill write index.csv (code,trade_date,open,high,low,close,volume,value,trades,source) with TAIEX OHLC from MI_5MINS_HIST merged with FMTQIK turnover by date; daily reads the latest bar's month (and the previous month when latest.day <= 7); backfill reads each requested month; every TWSE request after the first is 3 s paced
  - id: V8-M2
    text: load.sql upserts index.csv into a new index_bar table idempotently; a reload with empty turnover keeps the stored turnover; grafana_ro can read it
  - id: V8-M3
    text: panels 8 (TAIEX candles, MA5/10/20/60, locale 2 decimals) and 9 (turnover in 億元, red up / green down) read index_bar only, are independent of the code picker, and sit full width at the top; existing panels keep their sizes and move down 12
  - id: V8-M4
    text: the stock K-line title is "K-line ${code:text}"; its query, the Low annotation filter and every other existing panel's content are unchanged
  - id: V8-M5
    text: the default ticker list is the 10 codes of Change 4, existing five first
must_not:
  - id: V8-N1
    text: a TAIEX or FMTQIK failure changes the exit code of daily or backfill, leaves index.csv missing, or writes a duplicate date into it (red on 7746042, which writes no index.csv)
  - id: V8-N2
    text: a TAIEX panel follows the code picker, reads daily_bar, or has a NT$ unit (red on 7746042, which has no panels 8/9)
  - id: V8-N3
    text: TAIEX rows land in daily_bar, ticker, bars.csv or tickers.csv; a reload duplicates index_bar rows, fails to update OHLC, or erases stored turnover
  - id: V8-N4
    text: a non-OK TWSE body, a missing data key, a short row, or a non-numeric value produces index or turnover rows
  - id: V8-N5
    text: TAIEX/FMTQIK requests are unpaced, out of order, a different month set than STOCK_DAY in backfill, or miss the previous month early in a month in daily
  - id: V8-N6
    text: the default ticker list is not the 10 codes in the given order (red on 7746042, which has 5)
evidence:
  - id: V8-E1
    proves: [V8-M1, V8-M2, V8-M3, V8-M4, V8-M5, V8-N1, V8-N2, V8-N3, V8-N4, V8-N5, V8-N6]
    kind: offline
    command: >-
      Claude on m4 in the pyflakes 3.2.0 venv, PYTHONDONTWRITEBYTECODE=1: make test-all (lint, tests with
      REQUIRE_PROMTOOL=1, test-sql in docker) green. Red on 7746042: the new parse/export/live/assets/sql tests fail there.
      Mutants, each making a named test fail: TAIEX except re-raises (N1); index.csv not written on failure (N1); backfill
      returns 2 when index rows are empty (N1); panel 8 rawSql uses ${code:sqlstring} or daily_bar (N2); panel 9 unit
      currency:financial:NT$ (N2); load.sql inserts stage_index into daily_bar (N3); plain INSERT without ON CONFLICT (N3,
      second load PK violation); DO NOTHING instead of DO UPDATE (N3, changed close not applied); COALESCE removed (N3,
      turnover erased); index rows appended to bars in daily (N3); stat check removed (N4); len guard removed (N4);
      None filter removed in either parser (N4); TAIEX pace removed in backfill or daily (N5); months not reversed (N5);
      previous-month request removed (N5); boundary `latest.day <= 7` changed to `< 7` or `<= 3` (N5); dedupe removed
      (N1); positional instead of by-date merge (M1); one new code dropped from the default (N6); the test_sql id lookup reverted
      with panel 8 moved first (stock K-line test reads TAIEX)
    intent: >-
      The tests fail if a TAIEX outage can break the daily or backfill run or wipe stored turnover, if the index charts
      show a stock or NT$ prices, if index data leaks into the stock tables or duplicates on reload, if a bad TWSE answer
      becomes chart data, if the TWSE requests stop being paced or skip a month, or if the stock list is not the agreed 10.
  - id: V8-E2
    proves: [V8-M1, V8-M2, V8-M3, V8-M4, V8-M5]
    kind: live
    command: >-
      After the operator merges the v0.0.8 PR, Claude bumps the pin and the operator runs make hub-deploy (the sync runs
      the backfill hook). Claude, read-only over ssh m5-air.local, psql in stock-demo-pg-0: index_bar TAIEX has about 11
      months of rows, closes in the tens of thousands, value non-null on most rows, 0 weekend rows; 0 TAIEX rows in
      daily_bar and ticker; daily_bar has 10 codes; SELECT code, source, count(*) FROM daily_bar GROUP BY 1,2 shows
      every tse code with source twse only and about 11 months of rows (no silent FinMind fallback); the backfill
      export log has no `TWSE <code>`, `TAIEX` or `FMTQIK` error lines; the dashboard ConfigMap panels 8/9 match Change 5. After the next
      weekday 15:30 Taipei daily run: max(trade_date) in index_bar equals max(trade_date) in daily_bar, and the five new
      codes have names in ticker. Operator screenshot of https://grafana.3ai-talk.org/d/tw-stock-demo: TAIEX 加權指數 and
      TAIEX turnover at the top (around 40,000 points, about 10,000 億), the stock K-line titled "K-line 2330 台積電", and 10
      codes in the picker
    intent: >-
      On the hub, the dashboard opens with the TAIEX index chart in points and its market turnover above the stock charts,
      the stock chart's title names the selected stock, the picker offers 10 stocks, and the daily job keeps the index
      current.
interface:
  - stockdemo/parse.py parse_taiex_hist, parse_fmtqik; stockdemo/export.py INDEX_FIELDS, index.csv, daily(out, sleeper); sql index_bar; stockdemo/config.py default; dashboard panels 8, 9
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` result (say whether pyflakes is installed in
your sandbox; a lint failure only because pyflakes is missing is not a stop condition, and do not try to install it),
`make test-sql` if docker is available (say if it is not). No network in tests. Do not commit; list the changed files in
your last message.

## Review dispositions (Fable blind review, rev 1 → rev 2, 2026-12-01)

Verdict NEEDS FIXES. Fable applied rev 1 in a scratch copy: 34 passed / 3 skipped, `make test-sql` 3 passed (with fixes 1-2).
1. Blocker, "no NT$ anywhere in panel 8" vs the description: **assertion scoped to `fieldConfig`**, description kept.
2. Missed reader `tests/test_assets.py:255` (postgres panel set): **added** (and the `:274` tuple spelled out).
3. Stat-check mutant survived: **added** a valid-rows `stat "FAIL"` case and a short-row case.
4. No backfill exit-code test: **added** `test_backfill_exit_code_ignores_taiex` both ways.
5. Stale docs outside Files: **added** `docs/architecture.md`, `README.md`, `docs/data-sources.md:3`.
6. Month boundary: **daily also reads the previous month when `latest.day <= 7`**, tested; Known limit + E2 `max(trade_date)` check.
7. TAIEX in `bars.csv`: **asserted absent** from `bars.csv` and `tickers.csv`.
8. Mutant wording: **split** into plain INSERT, DO NOTHING and COALESCE mutants with the asserting test.
9. Reader grant untested: **added** `grafana_ro` count on `index_bar`.
10. Line refs: **corrected** (`test_export.py:84`, `:31`).
11. Reformat trap: **hand-edit instruction** with the `:428` example.
12. `test_daily_ticker_names` StopIteration: **fixtures added** to its `data`.
13. OQs: **resolved** in the Approval line (top placement; turnover in).
14. Daily pacing: **3 s between daily TWSE requests** (now up to 5), via `daily(out, sleeper)`.
Scope added by the operator after rev 1: FMTQIK turnover (panel 9, Change 1-3) and 10 stocks (Change 4).

## Review dispositions (Fable re-review, rev 2 → rev 3, 2026-12-01)

Verdict APPROVE WITH NITS; all 14 rev 1 findings confirmed fixed. Fable checked Changes 1, 2 and 4 in a scratch copy
(config alone 31 passed / 3 skipped; daily sleeps `[3, 3]` and `[3, 3, 3, 3]`; backfill 32 sleeps; every listed mutant
traced to a killing test).
1. Duplicate date in `index.csv` fails the load (`ON CONFLICT DO UPDATE command cannot affect row a second time`):
   **dedupe by date in daily and backfill**, tested; **index stage moved to the end of `load.sql`**.
2. `test_backfill_exit_code_ignores_taiex` would sleep minutes and hit FinMind: **tickers, months, sleeper stated**;
   sleepers for the `:20` and `:45` daily calls.
3. 121-request backfill unproven, throttle hidden, 83-min timeout worst case: **Known limit + V8-E2 source/log checks**.
4. Panel 9 shape: **type and `fieldConfig.defaults` asserted**.
5. Merge by date: **missing/extra FMTQIK date case**.
6. Boundary: **day 7 and day 8 cases**.
7. **`delenv`** in the default-tickers test.
8. **Note** on the definition-time `sleeper` default.
9. Turnover lag: **Known limit + data-model note**.
