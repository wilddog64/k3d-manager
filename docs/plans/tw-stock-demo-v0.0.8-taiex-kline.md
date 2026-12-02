# tw-stock-demo v0.0.8 — TAIEX index K-line (加權指數) and a code-labelled stock K-line

**Status:** DRAFT — rev 1, in Fable blind review
**Intent approved:** pending
**Approval:** operator 2026-12-01 — "please write the TAIEX index spec" after a Taiwan market user read the stock K-line's
Y axis as wrong ("應該是三四萬點", should be 30-40 thousand points): the user expected the TAIEX index, which the demo does
not track. Out-of-band project: spec here, no `docs/ideas.md` row.
Everything the worker needs is in this file.
**Project / version:** OOB `tw-stock-demo`, `v0.0.8`
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.8` (created by Claude from `origin/main` at
`990497f2`, the v0.0.7 merge, before dispatch), landed onto `v0.0.8`.
**Risk:** medium. A new table and CSV in the load contract shared by both Jobs, a new upstream request, a new panel, and
a moved dashboard layout.

## Why

The dashboard shows one stock at a time (default 2330, NT$1,740-2,590 on the hub, 2026-12-01). The axis is correct, but a
Taiwan viewer expects the weighted index (TAIEX, 發行量加權股價指數) first and read the stock chart as the index. The demo
tracks five stocks (`stockdemo/config.py:6`) and no index. This change loads daily TAIEX open/high/low/close into its own
table, draws it as its own K-line in index points, and puts the selected code in the stock K-line's title.

### Proofs (external behaviour)

- **Proof A (TAIEX source).** Live read-only probe from m4, 2026-12-02 02:17 UTC, `curl -A "tw-stock-demo/0.0.1
  (educational demo)"`:
  `GET https://www.twse.com.tw/rwd/zh/TAIEX/MI_5MINS_HIST?date=20261101&response=json` → HTTP 200, 1495 bytes:
  `{"stat":"OK","title":"115年11月 發行量加權股價指數歷史資料","date":"20261101","fields":["日期","開盤指數","最高指數","最低指數","收盤指數"],"data":[["115/11/02","45,034.53","45,156.17","44,399.10","44,920.14"], …]}`
  — 21 rows, `115/11/02` … `115/11/30` (ROC dates with `/`, thousands separators, one row per trading day, no weekends).
  `date=20261201` → `"data":[["115/12/01","41,118.57","42,291.20","41,118.57","41,540.04"]],"total":1` (the current month
  holds the days so far). A future month, `date=20991201` → `{"stat":"查詢日期大於今日，請重新查詢!","total":0}` (no
  `data` key). The legacy path `https://www.twse.com.tw/indicesReport/MI_5MINS_HIST?response=json&date=20261101` returned
  the same body. One request returns one month, so the daily run reads the current month (re-upserting the days so far)
  and the backfill reads one request per month.
- **Proof B (existing parsers fit).** `stockdemo/parse.py:6-12` `roc_date` turns `115/11/02` into 2026-11-02 (strips `/`,
  7 digits, +1911); `stockdemo/parse.py:15-26` `number` strips `,` and returns `Decimal`. The STOCK_DAY fixture uses the
  same shapes (`tests/fixtures/README.md`).
- **Proof C (title shows the picker text).** Grafana `v12.4.15` uses `@grafana/scenes` `7.4.1` (`package.json` at the tag,
  read 2026-12-01 by Claude via the GitHub API). scenes `v7.4.1`
  `packages/scenes/src/components/VizPanel/VizPanelRenderer.tsx:116`:
  `const titleInterpolated = model.interpolate(title, undefined, 'text');`, and
  `packages/scenes/src/variables/interpolation/formatRegistry.ts:317-325`: format `text` returns
  `variable.getValueText(fieldPath)`, the option's display text. The `code` variable's text is `__text`
  (`code || ' ' || name`, `dashboards/tw-stock-demo.json` templating), so the title `K-line ${code:text}` renders
  `K-line 2330 台積電`.
- **Proof D (Grafana can read the new table).** `sql/roles.sql` grants `SELECT ON ALL TABLES IN SCHEMA public` and
  `ALTER DEFAULT PRIVILEGES … GRANT SELECT ON TABLES TO grafana_ro`; both Jobs run `schema.sql` before `roles.sql`
  (`deploy/jobs.yaml:43,93`), so `index_bar` exists before the grant runs.

### After this change

- A new full-width panel **TAIEX 加權指數** at the top: candles in index points (`41,540.04`, not NT$), Taiwan colours, MA5,
  MA10, MA20, MA60, independent of the code picker. The other panels keep their sizes and move down 8 rows.
- The stock K-line title reads `K-line 2330 台積電` (follows the picker).
- Backfill: 11 more TWSE requests (one per month, same 3 s pacing; about 33 s longer). Daily: one more request.
- A failed TAIEX request never fails a run: the run writes a header-only `index.csv` and its exit code is decided by the
  stock bars as today.

### Open questions (operator)

- **OQ1 — where the TAIEX panel goes.** Recommended: top, full width (`x 0, y 0, w 24, h 8`), every existing panel moved
  down 8 (sizes unchanged). Alternative: bottom, full width (`y 21`), no existing panel moves.
- **OQ2 — volume for the index.** Recommended: none in v0.0.8 (TWSE serves market turnover in a different report,
  `FMTQIK`; not probed). The TAIEX panel has candles and MAs only.

## Change 1 — parser (`stockdemo/parse.py`)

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
```

## Change 2 — exporter (`stockdemo/export.py`)

- `urls()` gains `"taiex": "https://www.twse.com.tw/rwd/zh/TAIEX/MI_5MINS_HIST"`; import `parse_taiex_hist`.
- New constant `INDEX_FIELDS="code trade_date open high low close source".split()`.
- `daily()`: inside the existing `if latest:` block, after the T86 `try`, add a `try` that requests
  `urls()["taiex"]+"?"+urlencode({"date": latest.strftime("%Y%m01"), "response": "json"})` and sets
  `index_rows=parse_taiex_hist(...)`; on any exception print `TAIEX: <e>` to stderr and keep `index_rows=[]`. Initialise
  `index_rows=[]` next to `vals=[]; flows=[]`. Always write `out/"index.csv"` with `INDEX_FIELDS`. The return value is
  unchanged (bars decide).
- `backfill()`: after the per-ticker loop, loop `for year,month in reversed(months_list)`, request
  `urls()["taiex"]+"?"+urlencode({"date": f"{year:04d}{month:02d}01", "response": "json"})` with the same pacing as
  STOCK_DAY (`if twse_calls: sleeper(3)` then `twse_calls += 1`, before each request), extend `index_rows` with
  `parse_taiex_hist(...)`; on an exception print `TAIEX {year}-{month}: <e>` and continue. No FinMind fallback. Always
  write `out/"index.csv"`. The return value is unchanged (`0 if rows else 2`, stock rows only).

## Change 3 — SQL (`sql/schema.sql`, `sql/load.sql`)

- `schema.sql`, new last line:
  `CREATE TABLE IF NOT EXISTS index_bar (code text NOT NULL, trade_date date NOT NULL, open numeric NOT NULL, high numeric NOT NULL, low numeric NOT NULL, close numeric NOT NULL, source text NOT NULL, PRIMARY KEY(code, trade_date));`
- `load.sql`, after the `inst_flow` upsert and before the ticker stage, three lines in the file's style:
  `CREATE TEMP TABLE stage_index (code text, trade_date date, open numeric, high numeric, low numeric, close numeric, source text);`,
  `\copy stage_index FROM 'index.csv' CSV HEADER`,
  `INSERT INTO index_bar SELECT * FROM stage_index ON CONFLICT(code,trade_date) DO UPDATE SET open=EXCLUDED.open,high=EXCLUDED.high,low=EXCLUDED.low,close=EXCLUDED.close,source=EXCLUDED.source;`
- `roles.sql`, `deploy/` and both Job commands are unchanged (Proof D).

## Change 4 — dashboard (`dashboards/tw-stock-demo.json`)

- **New panel, id 8, appended as the LAST element of `panels`** (array order matters: `tests/test_sql.py` and other
  readers find the stock K-line by type; see Change 5). Copy panel 1 and change only:
  - `"id": 8`, `"title": "TAIEX 加權指數"`;
  - `"description": "Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST. TAIEX in index points, not NT$; the code picker does not change it."`;
  - `rawSql` = panel 1's `rawSql` with `FROM daily_bar WHERE code = ${code:sqlstring}` replaced by
    `FROM index_bar WHERE code = 'TAIEX'` (nothing else differs);
  - `fieldConfig.defaults` = `{"unit": "locale", "decimals": 2}`; `fieldConfig.overrides` identical to panel 1 (MA colours);
  - `options` identical to panel 1;
  - `gridPos` = `{"x": 0, "y": 0, "w": 24, "h": 8}` (OQ1 recommended).
- **Every existing panel's `gridPos.y` + 8** (x, w, h unchanged): 1 → y 8, 7 → y 17, 2 → y 8, 3 → y 21, 4/5/6 → y 21.
- **Panel 1 title** `"K-line"` → `"K-line ${code:text}"`. No other panel 1 key changes.
- The `Low` annotation keeps `"filter": {"exclude": false, "ids": [1]}` (stock K-line only). Templating, uid, title,
  time and every other panel are unchanged. Keep the file's existing 2-space style; do not reformat.

## Change 5 — tests

- **`tests/fixtures/taiex_mi_5mins_hist_202611.json`** (new), exactly (first 3 rows of the Proof A capture):
  `{"stat":"OK","title":"115年11月 發行量加權股價指數歷史資料","date":"20261101","fields":["日期","開盤指數","最高指數","最低指數","收盤指數"],"data":[["115/11/02","45,034.53","45,156.17","44,399.10","44,920.14"],["115/11/03","44,481.59","44,614.64","43,191.58","43,307.54"],["115/11/04","43,449.45","43,741.54","41,855.82","42,948.91"]],"total":3}`
  and **`tests/fixtures/taiex_mi_5mins_hist_future.json`**: `{"stat":"查詢日期大於今日，請重新查詢!","total":0}`.
  Add both to `tests/fixtures/README.md` (endpoint, captured 2026-12-02 02:17 UTC on m4, first 3 rows kept, `total` set to 3).
- **`tests/test_parse.py`**: `test_taiex_hist` — 3 rows; first row `code "TAIEX"`, `trade_date 2026-11-02`, `open
  Decimal("45034.53")`, `close Decimal("44920.14")`, `source "twse"`; the future fixture, `{}`, `None` and `{"stat":"OK"}`
  return `[]`; a row with `"--"` in any price is dropped.
- **`tests/test_export.py`**:
  - `test_daily_headers_and_degrade`: add `"MI_5MINS_HIST"` → the 202611 fixture to `data`; `index.csv` in the exists list
    and header `code,trade_date,open,high,low,close,source`; with only the TAIEX URL raising, `daily()` still returns 0
    and `index.csv` has the header only; the existing all-offline case still returns 2.
  - New `test_daily_taiex_requests_latest_month`: the TAIEX URL has `date=20261101` for the STOCK_DAY_ALL fixture's latest
    date (2026-11-27) and `response=json`; `index.csv` holds the 3 fixture rows with `TAIEX`.
  - `test_backfill_throttle_and_otc_fallback`: `index.csv` exists with the header (the fake raises for TAIEX: proves a
    failed index month does not stop the run).
  - `test_backfill_eleven_months_are_consecutive_and_paced`: collect TAIEX `date` params; assert they equal the 11 expected
    `YYYYMM01` in order; `sleeps == [3]*21` (was `[3]*10`: 11 STOCK_DAY + 11 TAIEX TWSE requests, the first unpaced).
- **`tests/test_sql.py`**:
  - Both tests that write CSVs (`test_sql_upserts_are_idempotent`, `test_cronjob_load_without_optional_reader_password`)
    also write `index.csv` (2 rows: `TAIEX,2026-11-26,…` and `TAIEX,2026-11-27,…`, source `twse`); the idempotence count
    query adds `(SELECT count(*) FROM index_bar)` and the expected tuple becomes `(2,2,2,2,2)`; a reload with a changed
    close updates the row (upsert, not duplicate).
  - `test_dashboard_sql_against_postgres`: look up the stock K-line by `p.get("id") == 1` (not "first candlestick") in
    BOTH places, `:139` (`"kline"`) and `:240` (`long_kline_sql`), add
    `"taiex"` = panel 8's `rawSql`, insert 12 `index_bar` rows on the same `dates` with closes `40000 + 100*i`, and assert
    the TAIEX query returns 12 rows of 9 columns ordered by time, ma5 empty for the first 4 and equal to the 5-row mean on
    the 5th, and contains no `daily_bar` rows (a `2330` bar on a TAIEX date does not appear).
- **`tests/test_assets.py`**:
  - `expected_grid` (`test_dashboard_v004a_features`) gets the +8 `y` values and `8: {"x":0,"y":0,"w":24,"h":8}`;
    `_disjoint` still asserted.
  - `candle["title"] == "K-line ${code:text}"` (`:180`) and the title map at `:274` updated to match; add `8: "TAIEX 加權指數"`.
  - New `test_dashboard_v008_taiex`: panel 8 type `candlestick`; `rawSql == KLINE_V005_SQL.replace("FROM daily_bar WHERE
    code = ${code:sqlstring}", "FROM index_bar WHERE code = 'TAIEX'")` (new constant `TAIEX_SQL`, written as that
    expression); `"${code" not in` its rawSql; `fieldConfig.defaults == {"unit": "locale", "decimals": 2}`; no `NT$`
    anywhere in panel 8; `options == panels[1]["options"]`; overrides equal panel 1's; description exact; panel 8 is the
    last element of `d["panels"]`; the `Low` annotation filter is still `{"exclude": false, "ids": [1]}`; panel 1 `rawSql`
    still `KLINE_V005_SQL`.

## Change 6 — docs

- `docs/data-sources.md`: a table row for `TWSE MI_5MINS_HIST` (URL with `date=YYYYMM01&response=json`, "TAIEX daily
  open/high/low/close, one month per request", website JSON); the backfill request count at `:37` becomes 55 TWSE
  requests (44 STOCK_DAY + 11 MI_5MINS_HIST, about 3 minutes with 3 s pacing).
- `docs/data-model.md`: `index_bar` table row; `index.csv` in the CSV section; a `TAIEX 加權指數` dashboard row
  (`index_bar`, index points, independent of the picker); K-line row notes the title shows the selected code.
- `CHANGELOG.md`: `## v0.0.7 (unreleased)` → `## v0.0.7 (2026-12-01)`; new top `## v0.0.8 (unreleased)` with one bullet:
  "TAIEX (加權指數) K-line in index points above the stock panels; the stock K-line title shows the selected code."

## What NOT to Do

- Touch only the files in `## Files`. k3d-manager files are out of scope.
- Do not put TAIEX in `daily_bar`, `ticker`, the code picker or `STOCKDEMO_TICKERS`; do not give panel 8 a NT$ unit or a
  `${code…}` variable.
- Do not let a TAIEX failure change either run's exit code, and do not add a FinMind fallback for TAIEX.
- Do not change `deploy/`, `sql/roles.sql`, `stockdemo/live.py`, the metrics, the uid, panel sizes (only `y`), the Low
  annotation filter, or panel 1's query.
- No network in tests (the autouse `no_network` fixture stays). Do not commit; Claude commits and lands.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | `parse_taiex_hist` (Change 1) |
| `stockdemo/export.py` | TAIEX URL, `INDEX_FIELDS`, daily + backfill `index.csv` (Change 2) |
| `sql/schema.sql` | `index_bar` (Change 3) |
| `sql/load.sql` | `stage_index` + upsert (Change 3) |
| `dashboards/tw-stock-demo.json` | panel 8, `y` + 8, panel 1 title (Change 4) |
| `tests/fixtures/taiex_mi_5mins_hist_202611.json`, `tests/fixtures/taiex_mi_5mins_hist_future.json`, `tests/fixtures/README.md` | fixtures (Change 5) |
| `tests/test_parse.py`, `tests/test_export.py`, `tests/test_sql.py`, `tests/test_assets.py` | Change 5 |
| `docs/data-sources.md`, `docs/data-model.md`, `CHANGELOG.md` | Change 6 |

## Contract readers

Grep of tw-stock-demo at `7746042` for `load.sql`, `index.csv`, `\copy`, `candlestick`, `gridPos`, `"K-line"`,
`STOCK_DAY`, `sleeps`, and of k3d-manager `scripts/`, `bin/` for `tw-stock-demo` panel/table references, 2026-12-01:

- **CSV set read by `sql/load.sql` (writers `stockdemo/export.py` daily + backfill):** readers — both Jobs' load
  container (`deploy/jobs.yaml:43,93`, run `load.sql` from `/work`; a missing `index.csv` would fail `\copy` and the run,
  hence "always write it"); `tests/test_sql.py:13` and `:84` write their own CSVs (must add `index.csv`).
- **Tables (writer `sql/schema.sql`):** `index_bar` new; reader Grafana via `grafana_ro` (Proof D); `tests/test_sql.py`.
- **Upstream request count / pacing:** `tests/test_export.py:61` (`sleeps == [3]*10` → `[3]*21`), `:24` (fake raises for
  unknown URLs: TAIEX failure path); `docs/data-sources.md:37` (count).
- **Panel order / lookup by type:** `tests/test_sql.py:139` and `:240` (`next(... type == "candlestick")` → by id 1);
  `tests/test_assets.py:72` (`any(... candlestick)`, still true), `:177-180` (panels by id).
- **Layout:** `tests/test_assets.py:242-245` `expected_grid` (updated), `_disjoint` (still true).
- **Panel 1 title:** `tests/test_assets.py:180,274` (updated). `tests/test_sql.py` finds Volume and Valuation by title
  (unchanged titles).
- **Dashboard ConfigMap:** `kustomization.yaml` generates it from the file; `tests/test_assets.py:120` byte-compares (still
  true); the app ConfigMap carrying `schema.sql`/`load.sql` is byte-compared at `:101` (still true, generated from the files). k3d-manager: ApplicationSet pin `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` bumped by Claude after
  merge; no other reader.

## Acceptance

```yaml
must:
  - id: V8-M1
    text: daily and backfill write index.csv (code,trade_date,open,high,low,close,source) with TAIEX rows parsed from TWSE MI_5MINS_HIST (daily the latest bar's month; backfill each of the requested months, 3 s paced like STOCK_DAY)
  - id: V8-M2
    text: load.sql upserts index.csv into a new index_bar table idempotently; schema creates it if missing
  - id: V8-M3
    text: a new panel 8 "TAIEX 加權指數" draws index_bar TAIEX as candles with MA5/10/20/60 in index points (unit locale, 2 decimals), independent of the code picker, full width at the top; existing panels keep their sizes and move down 8
  - id: V8-M4
    text: the stock K-line title is "K-line ${code:text}"; its query, the Low annotation filter (panel 1 only) and every other panel's content are unchanged
must_not:
  - id: V8-N1
    text: a TAIEX request failure changes the exit code of daily or backfill, or leaves index.csv missing (red on 7746042, which writes no index.csv)
  - id: V8-N2
    text: the TAIEX panel follows the code picker, reads daily_bar, or shows NT$ (red on 7746042, which has no panel 8)
  - id: V8-N3
    text: TAIEX rows land in daily_bar or ticker, or a reload duplicates index_bar rows
  - id: V8-N4
    text: a non-OK TWSE body, a missing data key, or a row with a non-numeric price produces index rows
  - id: V8-N5
    text: backfill requests the TAIEX months unpaced, out of order, or a different month set than STOCK_DAY
evidence:
  - id: V8-E1
    proves: [V8-M1, V8-M2, V8-M3, V8-M4, V8-N1, V8-N2, V8-N3, V8-N4, V8-N5]
    kind: offline
    command: >-
      Claude on m4 in the pyflakes 3.2.0 venv, PYTHONDONTWRITEBYTECODE=1: make test-all (lint, tests with
      REQUIRE_PROMTOOL=1, test-sql in docker) green. Red on 7746042: the new parse/export/assets/sql tests fail there.
      Mutants, each making a named test fail: TAIEX except re-raises (N1); index.csv not written on failure (N1); panel 8
      rawSql uses ${code:sqlstring} or daily_bar (N2); panel 8 unit currency:financial:NT$ (N2); load.sql inserts
      stage_index into daily_bar (N3); ON CONFLICT DO NOTHING replaced by plain INSERT (N3); stat check removed (N4);
      None-price filter removed (N4); backfill TAIEX sleeper removed (N5); TAIEX months not reversed (N5); panel 8 moved
      first in the panels array without the test_sql id lookup (stock K-line test would read TAIEX)
    intent: >-
      The tests fail if a TAIEX outage can break the daily or backfill run, if the index chart shows a stock or NT$
      prices, if index data leaks into the stock tables or duplicates on reload, if a bad TWSE answer becomes chart
      data, or if the backfill stops pacing its TWSE requests.
  - id: V8-E2
    proves: [V8-M1, V8-M2, V8-M3, V8-M4]
    kind: live
    command: >-
      After the operator merges the v0.0.8 PR, Claude bumps the pin and the operator runs make hub-deploy (the sync runs
      the backfill hook). Claude, read-only over ssh m5-air.local: psql in stock-demo-pg-0 — SELECT count(*), min(trade_date),
      max(trade_date), min(low), max(high) FROM index_bar WHERE code='TAIEX' shows about 11 months of rows with values in
      the tens of thousands, 0 weekend rows, and 0 TAIEX rows in daily_bar/ticker; the dashboard ConfigMap has panel 8 as
      in Change 4. Operator screenshot of https://grafana.3ai-talk.org/d/tw-stock-demo: TAIEX 加權指數 at the top with
      values around 40,000, and the stock K-line titled "K-line 2330 台積電"
    intent: >-
      On the hub, the dashboard opens with the TAIEX index chart in points (around 40,000) above the stock charts, and the
      stock chart's title names the selected stock.
interface:
  - stockdemo/parse.py parse_taiex_hist; stockdemo/export.py INDEX_FIELDS, index.csv; sql index_bar; dashboard panel 8
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` result (say whether pyflakes is installed in
your sandbox; a lint failure only because pyflakes is missing is not a stop condition, and do not try to install it),
`make test-sql` if docker is available (say if it is not). No network in tests. Do not commit; list the changed files in
your last message.
