**Verdict: READY WITH FIXES**

Reviewed `docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md` against `/Users/cliang/src/gitrepo/personal/tw-stock-demo` (`v0.0.21` @ `6193312`). The overall layout, data-source choices, 60-day turnover SQL, and phone-width stacking are sound, but there are **3 blocking issues** (including a direct `PT-N1` violation from verbatim-copied `今日`/`今收` labels) and **6 non-blocking issues** to fix before dispatch.

---

### Blocking findings

#### B1. Verbatim-copied panels 3 and 5 display `今收` / `今日` / `今天收盤` during trading hours — violates `PT-N1`
- **Evidence:**
  - Panel 3 `rawSql` (`tw-stock-demo/dashboards/tw-stock-taiex.json:103`) outputs `今收 '||close_o` in all three branches (`上升`/`下降`/`持平`) without showing the bar's `trade_date`.
  - Panel 3 `description` (`tw-stock-demo/dashboards/tw-stock-taiex.json:93`) says `均線升降只看今天收盤與5個交易日前移出的收盤誰高。`.
  - Panel 5 `fieldConfig` (`tw-stock-demo/dashboards/tw-stock-taiex.json:459-461`) sets the `reading` column `displayName` to `"今日"`.
  - Panel 5 `rawSql` (`tw-stock-demo/dashboards/tw-stock-taiex.json:431`) outputs `'今日'` in rows 7–8 (`整理（回檔）`/`整理（反彈）`) when the latest official row matches that case.
  - Because `stock-demo-daily` loads today's official row into `index_bar` and refreshes the views at 20:30 Taipei (`tw-stock-demo/deploy/jobs.yaml:8-9`), for **11.5 hours every trading day (09:00–20:30 Taipei)** — both during trading hours AND after 13:33 when panel 1 already shows `已收盤 <today>` from `index_live` — panels 3 and 5 will label *yesterday's* (or Friday's) official close as `今收` and `今日` right beneath today's K-line.
  - `Change` §1 and Test 2 (`test_live_tables_equal_the_delayed_page`) require verbatim equality of `rawSql`, `fieldConfig`, and `description` with `tw-stock-taiex.json`, while Test 3 only checks panel *titles* for `即時`.
- **Fix:**
  1. Keep `dashboards/tw-stock-taiex.json` untouched (avoids breaking `tw-stock-demo/tests/test_assets.py:446` and `tw-stock-demo/tests/test_assets.py:478`), and replace the misleading words in `dashboards/tw-stock-taiex-live.json` only:
     - Panel 3 `rawSql`: expose `trade_date` in `fmt` (already a column of `taiex_ma5_case`, `tw-stock-demo/sql/schema.sql:7-8`) and replace `'今收 '` with `to_char(trade_date,'FMMM/FMDD')||' 收盤 '` (or `'最近收盤 '`); in Panel 3 `description`, replace `今天收盤` with `當日收盤`.
     - Panel 5 `fieldConfig`: rename `reading` column `displayName` from `"今日"` to `"最近收盤"` (4 CJK chars, same width as `隔日上漲`/`隔日下跌`, still fits 352 px).
     - Panel 5 `rawSql`: replace `THEN '今日'` with `THEN '最近收盤'` (or `THEN '符合'`).
  2. Update Test 2 so panel 4 asserts verbatim equality with the delayed page, while panels 3 and 5 assert structural/config equality modulo those explicit wording changes, and add a `test_sql.py` check verifying live panels 3, 4, and 5 produce the exact same computed numbers/signals as the delayed panels on the same seeded database.
  3. Update Test 3 (`test_closing_panels_say_so`) to assert that none of panels 2–5 (`title`, `rawSql`, `fieldConfig`, and `description` — excluding panel 2's `今天的數字在台北時間 20:30 之後更新。`) contains `即時`, `今收`, `今日`, or `今天收盤`. Add a mutant putting `今日` or `今收` back in panel 3 or 5.

#### B2. `PT-N2` ("The live K-line's query or script changes") has no query guard and no mutant
- **Evidence:**
  - `PT-E1` claims to prove `PT-N2`.
  - Panel 1's script (`getOption`) is guarded by an existing test (`tw-stock-demo/tests/test_live_dashboard.py:59-62`), which is already green on pre-fix `6193312`.
  - **No test** in `test_live_dashboard.py`, `test_assets.py`, or `test_sql.py` pins panel 1's `rawSql`. The 4 tests calling `_live_dashboard_rows` (`tw-stock-demo/tests/test_sql.py:1605-1653`) only seed 1 row and test live/official/weekend/lost status; mutating panel 1's `rawSql` (e.g., `LIMIT 300` → `LIMIT 60`, breaking MA120/MA240) leaves every test in `PT-E1` green.
  - `Mutants` lists zero mutants for `PT-N2`.
- **Fix:** Add an explicit regression guard in `tests/test_live_dashboard.py` pinning panel 1's `rawSql` (exact string or canonical constant, noted as an invariant) alongside the existing `getOption` test, and add a `PT-N2` mutant (e.g., changing panel 1's `LIMIT 300` to `LIMIT 60` or editing `getOption`) mapped to that test.

#### B3. Panel/target Grafana metadata and Panel 2's `description`/`fieldConfig`/`options` are underspecified and untested
- **Evidence:**
  - `Change` §1 says "all with the data source `tw-stock-pg`" without specifying the required Grafana object shape `{"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}` on **both** each panel and each `targets[0]`, nor `targets[0]` fields `rawQuery: true`, `format: "table"`, `refId: "A"` (which `tw-stock-demo/tests/test_assets.py:239` and `tw-stock-demo/tests/test_assets.py:345-347` enforce on the other dashboards; omitting `format: "table"` or `rawQuery: true` breaks Grafana PostgreSQL table/ECharts rendering).
  - None of Tests 1–4 asserts:
    - Panel 2's `description` (`市場成交金額，單位億元；上漲日紅色，下跌日綠色。今天的數字在台北時間 20:30 之後更新。`) — dropping it passes all 6 tests.
    - Panel 2's `fieldConfig` (`{"defaults": {}, "overrides": []}`) or `options.renderer` / `options.editorMode` (Test 4 checks only `getOption`).
    - `datasource`, `targets[0].datasource`, `rawQuery`, `format`, or `refId` on panels 2–5.
- **Fix:**
  1. Specify the exact `datasource` and `targets[0]` fields (`rawQuery: true`, `format: "table"`, `datasource`, `refId: "A"`) in `Change` §1.
  2. Assert `datasource` and `targets[0]` metadata on all 5 panels in Test 1, and assert Panel 2's exact `description`, `fieldConfig`, and full `options` (`renderer`, `editorMode`, `getOption`) in Test 4 (or Test 3 for `description`).

---

### Non-blocking findings

1. **Test 6 positive control omits Panel 5 and lacks seed preconditions (SHOULD FIX)**
   - Test 6 asserts panels 3, 4, and 5 do not move with `index_live`, but its Control checks only panels 3 and 4. With >= 6 seeded rows, adding a new official row + refreshing both views also changes panel 5 (at minimum `total.n` in the `合計` row increments, and a contrasting close flips `收盤 vs MA5`).
   - Also, Test 6 needs two explicit preconditions so a worker does not write a vacuous/failing test:
     1. Seed **at least 6** official rows ending *before* Taipei-today and refresh both materialized views before the baseline snapshot (with < 5 rows, adding 1 row keeps `n < 6` and panel 3 stays `'資料不足'`).
     2. Insert `index_live` for **Taipei-today** (strictly newer than `max(index_bar.trade_date)`), so a panel-1-style `live_today` mutant (`trade_date = (now() AT TIME ZONE 'Asia/Taipei')::date AND trade_date > max(index_bar.trade_date)`, `tw-stock-demo/dashboards/tw-stock-taiex-live.json:37`) is guaranteed to be caught by Mutant 3.
   - **Fix:** Update Test 6 to require >= 6 official rows before Taipei-today, Taipei-today for `index_live`, and assert all three panels (3, 4, and 5) change in the Control.

2. **Test 5 should require the *newest* 60 of 65 rows and numeric `億元` scaling (SHOULD FIX)**
   - Saying "65 official rows give 60, oldest first" lets a worker check only `len == 60` and `dates == sorted(dates)`, which would not catch `ORDER BY trade_date ASC LIMIT 60` (returning days 1..60 instead of 6..65).
   - **Fix:** Specify that days 1..5 are excluded, returned dates are days 6..65 ascending, and `up_value`/`down_value` equal `value / 100000000.0` (with the opposite column null).

3. **`CHANGELOG.md` has two `## v0.0.21 (unreleased)` headings (SHOULD FIX)**
   - `tw-stock-demo/CHANGELOG.md:10` and `tw-stock-demo/CHANGELOG.md:116` both have `## v0.0.21 (unreleased)`. Change §2 says only "One line under v0.0.21."
   - **Fix:** State "One line under the first `## v0.0.21 (unreleased)` heading" (matching `docs/bugs/2026-12-18-tw-stock-live-kline-price-label-covers-last-candle.md:33`).

4. **Panel 5 has no `"options"` key in `tw-stock-taiex.json` (SHOULD FIX)**
   - `tw-stock-demo/dashboards/tw-stock-taiex.json:418-527` omits `"options"` on panel 5 (also noted by `tw-stock-demo/tests/test_assets.py:449`). Test 2 lists `options` unconditionally; a literal `panel["options"]` will raise `KeyError`.
   - **Fix:** Note `.get("options")` in Test 2 and specify omitting `"options"` on panel 5.

5. **F7 line-number citation off by 3 lines (NIT)**
   - F7 cites `stockdemo/export.py:39-42`, but lines 41–42 are blank; the FMTQIK error handler and null fallback are at `tw-stock-demo/stockdemo/export.py:36-40` (and historical rows are also inserted with `NULL` turnover at `tw-stock-demo/stockdemo/index_history_load.sh:46-47`).
   - **Fix:** Update F7 proof to `stockdemo/export.py:36-40` (and optionally `stockdemo/index_history_load.sh:46-47`).

6. **Dashboard-level `description` and 5 s refresh / connection pool note (NIT)**
   - `tw-stock-demo/dashboards/tw-stock-taiex-live.json:4` still says `"TAIEX daily K-line with live data from the demo host."` (no mention of turnover/tables or "not investment advice", unlike `tw-stock-demo/dashboards/tw-stock-taiex.json:4`). Clarify whether to leave it unchanged or update it.
   - Operational note (not a blocker): `grafana_ro` has `CONNECTION LIMIT 5` (`tw-stock-demo/sql/roles.sql:8`) and datasource `maxOpenConns: 4` (`tw-stock-demo/deploy/demo-host/bootstrap.sh:324`). Five panels refreshing every 5 s will queue the 5th query behind the 4-conn pool (~40 ms total DB time per F5, fine for 1–2 viewers, worth watching during live check `PT-E2`).

---

### Checklist summary (Brief items 1–6)

1. **Facts F1–F8:**
   - **F1** (`tw-stock-demo/dashboards/tw-stock-taiex-live.json:25-61`): verified (`id: 1`, `24 x 20`).
   - **F2** (`tw-stock-demo/dashboards/tw-stock-taiex.json:53-527`): verified (panels 2–5).
   - **F3** (`tw-stock-demo/deploy/demo-host/app/kustomization.yaml:25-39`, `tw-stock-demo/deploy/demo-host/app/grafana.yaml:77-86`): verified.
   - **F4** (`tw-stock-demo/dashboards/tw-stock-taiex.json:103`, `tw-stock-demo/dashboards/tw-stock-taiex.json:231`, `tw-stock-demo/dashboards/tw-stock-taiex.json:431`, `tw-stock-demo/sql/schema.sql:7-52`): verified.
   - **F5** (`tw-stock-demo/dashboards/tw-stock-taiex-live.json:9`, `tw-stock-demo/dashboards/tw-stock-taiex.json:9`, `tw-stock-demo/deploy/postgres.yaml:47`): refresh intervals and `500m`/`512Mi` limits verified; synthetic timings accepted as self-disclosed.
   - **F6** (`tw-stock-demo/dashboards/tw-stock-taiex-live.json:5-15`, `tw-stock-demo/dashboards/echarts/kline-live.js:11`, `tw-stock-demo/dashboards/tw-stock-taiex.json:66`): verified.
   - **F7** (`tw-stock-demo/stockdemo/export.py:36-40`): true; line range `39-42` should be `36-40` (nit #5).
   - **F8** (`tw-stock-demo/deploy/jobs.yaml:8-9`): verified (`30 12 * * 1-5` `Etc/UTC` = 20:30 Taipei).
2. **Change & misleading text:** See **B1** (`今日`/`今收`/`今天收盤`) and **B3** (missing target/panel metadata and untested Panel 2 fields).
3. **`must_not` & Mutants 1–5:**
   - Mutant 1 (`$__timeFilter` in panel 2) → Test 4 (and Test 5) red.
   - Mutant 2 (`LIMIT 60` without outer `ORDER BY`) → Test 5 red.
   - Mutant 3 (panel 4 reads `index_live`) → Test 2 red; Test 6 red *provided* `index_live` uses Taipei-today > `max(index_bar.trade_date)` (non-blocking #1).
   - Mutant 4 (title without `收盤`) → Test 3 red.
   - Mutant 5 (panel 5 `description` dropped) → Test 2 red.
   - **Gaps:** `PT-N1` misses `今日`/`今收` inside panels 3 & 5 (**B1**) and panel 2's `description` (**B3**); `PT-N2` has no `rawSql` guard or mutant (**B2**).
4. **Existing tests checked (none break if `tw-stock-taiex.json` stays untouched):**
   - `tw-stock-demo/tests/test_assets.py`: reads only `tw-stock-demo.json` and `tw-stock-taiex.json`; none breaks. (`test_tables_fit_phone_or_freeze_first_column` at lines 394–422 does not inspect `tw-stock-taiex-live.json`.)
   - `tests/test_demo_host*.py` (`tw-stock-demo/tests/test_demo_host.py:49`, `tw-stock-demo/tests/test_demo_host.py:154-157`): only verifies ConfigMap presence and mount path; none breaks.
   - `tw-stock-demo/tests/test_live_dashboard.py:59-94`: looks up panel `id == 1` and dashboard settings; none breaks (nor will `test_price_label_has_room_beside_the_plot` once the dependency lands).
   - `tw-stock-demo/tests/test_sql.py:1583-1653`: `_live_dashboard_rows` reads `panels[0]`, which stays panel 1; none breaks.
5. **Phone width (< 768 px):** Grafana stacks panels by `(gridPos.y, gridPos.x)` — `(0,0) → (14,0) → (20,0) → (20,10) → (34,0)` — matching panel order `1 → 2 → 3 → 4 → 5` (Live K-line → Turnover → MA5 summary → Last 10 days with frozen `Date` column → Six signals). Order and table configs are sensible for phone width (and `bars.js` margin mismatch is already documented under "Accepted limits").
6. **Worker guesses:** Covered in **B1**, **B3**, and non-blocking #1–#4, #6.

---

### Completion Report

- **Machine verified:** `m4-air.local` (`hostname && uname -n`)
- **Files modified:** None (read-only review; `git status --short` is empty)
- **Rules gates / tests run:** None required by the read-only review brief (`docs/plans/review-2026-12-20-tw-stock-child-p.md`)
- **Shellcheck:** N/A (no `.sh` files touched)
- **Secrets / credentials check:** Confirmed no credential, token, or secret added or changed (zero files modified)
- **Tests integrity check:** Confirmed no test was deleted or weakened
