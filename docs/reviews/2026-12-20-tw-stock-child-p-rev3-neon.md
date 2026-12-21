# Neon review: tw-stock-demo child P rev 3

**Status:** saved 2026-12-20; gemini-4-neon-high, blind, read only

**Verdict: READY WITH FIXES**

Read-only blind review of `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md` (rev 3) against `/Users/cliang/src/gitrepo/personal/tw-stock-demo` (`v0.0.21`) and the saved files in `docs/plans/v0.0.21-child-p/`.

---

### Blocking findings

1. **Test 4 asks for a non-null first `MA240` with only 200 warmup rows (contradicts `kline-live.js`)**
   - **Evidence:** `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md#L106` specifies: `300 rows, in_range from row 200: 100 dates; first MA240 value correct from the rows before.` In `kline-live.js#L12-L16`, `first = Math.max(0, inRange.indexOf(true))` (`200`) and `ma(240)` returns `null` whenever `i + 1 < 240`. At `i = 200`, `i + 1 = 201 < 240`, so `MA240` is `null` for drawn indices `0..38` and only becomes non-null at drawn index `39` (`i = 239`). A worker asserting `ma240[0]` is a number will fail against the real script.
   - **Fix:** Either change Test 4 to `340 rows, in_range from row 240` (or `339 rows, in_range from row 239`) so 100 dates are drawn and `MA240[0]` is non-null from the preceding rows, OR explicitly state that `MA240[0..38]` are `None` and assert the first non-null `MA240` at drawn index `39` (`i = 239`) equals the average of rows `0..239`.

2. **Test 13 does not name which panels to run, so Mutant 7 (`${day}` without `:sqlstring`) can escape**
   - **Evidence:** `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md#L119` and `L129#L129`; `queries.json#L2-L7` uses `${day:sqlstring}` in five panels (Panel 1 once; Panels 3, 4, 5, 6 twice each). Test 13 only mentions Panel 6's string (`這一天之前沒有資料`) and does not specify which panels are executed for `' OR 1=1 --`. If the worker runs only Panel 6 (or Panels 3–6, skipping Panel 1), Mutant 7 in Panel 1 (or any skipped panel) will not turn Test 13 red.
   - **Fix:** State explicitly in Test 13 that: (a) Sunday checks Panel 6 and tables 3–5 equal Friday's output; (b) day before all data checks Panel 6 returns `這一天之前沒有資料` and Panels 3–5 run without error; (c) `' OR 1=1 --` (quoted as `''' OR 1=1 --'`, substituting only `${day:sqlstring}`) runs **all five panels that read `day` (panels 1, 3, 4, 5, 6)** with no error.

3. **Change 3 and Test 9 do not enforce `count=1` or test the exact allowed string in `bars.js`**
   - **Evidence:** `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md#L63`, `L113#L113`, `L128#L128`.
   - If the worker implements Change 3 with `source.replace(ALLOWED, "")` (missing `, 1`) and tests "a second call" in Test 9 with a different call (e.g., `var-code`), Test 9 passes while **two identical copies** of `ALLOWED` are silently permitted. Likewise, if the `bars.js` case uses a different `locationService` snippet instead of `ALLOWED`, it fails to prove `bars.js` is denied the exception.
   - **Fix:** In Change 3 specify removing **at most one** occurrence (`.replace(ALLOWED, "", 1)`, only for `kline-live.js`). In Test 9 specify that "a second call" tests **both** a second identical copy of `ALLOWED` and a second call with another parameter (e.g., `var-code`), and "`locationService` in `bars.js`" tests the **exact `ALLOWED` text** with filename `"bars.js"`.

---

### Non-blocking findings

1. **Accepted-limits claim for non-date `var-day` does not match the SQL**
   - **Evidence:** `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md#L69` says `If day is not a date, the tables show the newest day or say there is no data.` In `queries.json#L4-L7`, `as_of` uses plain string comparison `(${day:sqlstring}='' OR to_char(trade_date,'YYYY-MM-DD')<=${day:sqlstring})`. Non-date strings that sort inside the dataset (e.g., `'2026'`, `'2025-foo'`, `'2026-12-1'`) select an arbitrary middle trading day (`2025-12-31`, `2026-12-09`) rather than the newest day or no data, and `' OR 1=1 --` resolves differently by collation (`NULL` in `C` vs newest day in `en_US.UTF-8`).
   - **Fix:** Either guard `as_of` in `queries.json` panels 3–6 with `(${day:sqlstring} !~ '^\d{4}-\d{2}-\d{2}$' OR to_char(trade_date,'YYYY-MM-DD')<=${day:sqlstring})` so any non-`YYYY-MM-DD` string deterministically falls back to the newest day, OR soften line 69 to say non-date strings do not error.

2. **Test 3 can pass vacuously on pre-fix code**
   - **Evidence:** `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md#L105` vs pre-fix `tw-stock-taiex-live.json#L22-L62` (which only has panel `1`). A filter loop `for p in panels: if p["id"] in (2,3,4,5,6): ...` iterates zero times and passes on pre-fix code instead of failing `PT-N1`.
   - **Fix:** Specify that Test 3 asserts all five panel ids `{2, 3, 4, 5, 6}` exist before checking their text fields.

3. **`pickedLine` label omits the year on multi-year ranges**
   - **Evidence:** `kline-live.js#L26-L28` adds the year to `xAxis` (`YY/MM/DD`) and high/low markers (`YYYY/M/D`) when `spansYears` is true, but `kline-live.js#L34` hardcodes `formatter:picked.slice(5).replace('-','/')` (`MM/DD` only).
   - **Fix:** Use `spansYears ? picked.slice(2).replace(/-/g,'/') : picked.slice(5).replace('-','/')` (optional UI polish).

4. **Small worker hints to avoid avoidable trial-and-error**
   - **Evidence:**
     - `test_live_dashboard.py#L14` computes `axisSample` from `r.yAxis` (asserted by `test_narrow_rules` at `L88#L88`); after unwrapping `{version: 2}` to `option`, `axisSample` must read the unwrapped `option.yAxis`, and Test 8 must evaluate `xAxis.axisLabel.formatter` inside Node (since `JSON.stringify` drops functions).
     - `test_sql.py#L1396-L1404` (`_n_seed_taiex`) inserts consecutive calendar days (`DATE '1999-01-05' + i`), including Saturdays and Sundays; Test 13 ("a Sunday gives the Friday before") needs weekday-only dates rather than `_n_seed_taiex` as-is.
     - Test 10 (`spec L115-L116#L115-L116`) checks "up to 239 rows before it" while the section header says "at least 40 official days"; seeding ≥250 days in Test 10 exercises the actual 239-row warmup cap.
   - **Fix:** Add one-line notes under "Existing tests that change" and Tests 8/10/13.

---

### Checklist summary (items 1–5)

1. **Saved script & queries:**
   - **Past day / no future leakage:** Verified causal. In `schema.sql#L7-L51`, every column of `taiex_ma5_case` and `taiex_signal` uses only `PRECEDING`/`CURRENT ROW`/`lag`/forward recursion except `next_close` (`lead(close)`), which `queries.json#L4` and `L6#L6` null out via `CASE WHEN t.trade_date<as_of.d THEN t.next_close END` and filter `t.trade_date<=as_of.d`. Panel 4 (`queries.json:5#L5`) uses only `4 PRECEDING`, `row_number`, and `lag(ma5, 1)` filtered by `trade_date<=(SELECT d FROM as_of)`.
   - **Non-trading day / before all data:** Sunday resolves to Friday via `max(trade_date) ... <= ${day:sqlstring}`; before all data yields `as_of.d = NULL`, returning `'這一天之前沒有資料'` (panel 6), `'資料不足'`/`'需至少 6 個交易日'` (panel 3), 0 rows (panel 4), and `'0 多 / 0 空 / 0 中性'` + `'資料不足'`/`'樣本不足 (n=0)'` (panel 5) with no errors or divide-by-zero.
   - **Empty range:** Query 1 `span` produces `(NULL, NULL, NULL)` -> 0 rows -> `kline-live.js:4#L4` returns `{}` before touching `context.panel.chart`. Query 2 returns 0 rows -> `bars.js:7#L7` returns `{}`.
   - **Year boundary:** `kline-live.js:26-28#L26-L28` handles `spansYears` on xAxis and both markers (see Non-blocking 3 for `pickedLine`).
   - **Live row for today:** Panel 1 includes `live_today` when `trade_date > max(index_bar.trade_date)`; panels 2–6 read only `index_bar` / views, so today's live row never leaks into turnover or closing tables. Clicking the newest candle sets `var-day: ''` when `display !== 'history'`.
   - **Connected-but-lost status:** Both cases (stale `index_live` row for today, and no `index_live` row yet during trading hours) have `span.last_day = p.newest`, so `display = state.d = 'lost'`, `dimmed = true`, orange subtext, and the expected `連線中斷` text (`kline-live.js:13,21,36#L13-L36`, `index_live.sql:33-58#L33-L58`); past ranges show `display = 'history'` and full opacity.
   - **Junk / hostile `var-day`:** `${day:sqlstring}` prevents SQL injection; `dates.includes(picked)` (`kline-live.js:34#L34`) never renders non-matching strings into ECharts. See Non-blocking 1 regarding line 69's wording.

2. **"Existing tests that change":** Complete — no other existing test in `tests/` breaks. Checked all references across `tests/`: `test_assets.py` only reads `tw-stock-demo.json` and `tw-stock-taiex.json`; `test_demo_host.py#L49` only checks ConfigMap presence; `test_echarts_scripts.py:126-132#L126-L132` runs `kline-live.js` on empty frames (returns `{}` before `context.panel.chart`) and checks `BANNED`/`BANNED_WORDS` (listed); `test_live_dashboard.py` (`run`, `test_dashboard_settings`) and `test_sql.py#L1583-L1653` (`_live_dashboard_rows`, line `1615`) are all listed.

3. **`must_not` and mutants (1–9):**
   - Mutants 1, 2 (both table 3 `hist.m` and table 5 `total.n` are always printed in the output even when `< 30`, as long as the middle day has `n >= 6`), 3, 4, 5, 8, 9 all turn their named tests red (note Blocking 1 on Test 4's row count and Non-blocking 2 on Test 3 pre-fix check).
   - Mutant 6 is caught by Test 9, **provided** Blocking 3 is applied so identical duplicates cannot bypass `.replace`.
   - Mutant 7 can escape Test 13 unless Blocking 2 is applied to cover all five panels using `${day:sqlstring}`.

4. **`locationService` allowed form:** Tight — exact text `context.grafana.locationService.partial({'var-day': display !== 'history' && i === dates.length - 1 ? '' : dates[i]}, true)` restricts to `partial` (no path change), a single fixed query key `'var-day'`, `replace=true` (no history growth), and values strictly from Postgres-formatted `dates[i]` or `''`. Tight once Blocking 3 (`count=1` and `kline-live.js`-only enforcement) is fixed.

5. **Worker guesswork:** Blocking 1, Blocking 2, Blocking 3, and Non-blocking 4 above.

---

### Completion report

- **Machine verified:** `m4-air.local` (`hostname && uname -n`)
- **Files modified:** None (read-only review; `git status --short` clean; `memory-bank/` untouched)
- **Gates / tests:** Per the review brief (`Read only. Do not start containers or a full test run.`), no containers, test suites, or shellcheck runs were executed; no `.sh` files were touched.
- **Security / test integrity:** No credentials, tokens, or secrets added or present in any changed file (no files changed); no tests deleted or weakened.

