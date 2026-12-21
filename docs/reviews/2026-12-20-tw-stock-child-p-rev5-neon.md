# Neon review: tw-stock-demo child P rev 5

**Status:** saved 2026-12-20; gemini-4-neon-high, blind, read only

**Verdict: READY WITH FIXES**

Reviewed `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md` (rev 5) against `wilddog64/tw-stock-demo` branch `v0.0.21` (`c85c340`), including `queries.json`, `kline-live.js`, `schema.sql`, `index_live.sql`, `roles.sql`, `tw-stock-taiex.json`, `tw-stock-taiex-live.json`, and the test suite.

---

### Blocking findings

1. **Test 17 can stay green under Mutant 13 (`Live date condition removed`) — guard masking and missing panel scope**
   - **Evidence:** `spec:122, 143`; `queries.json:2,4,5,6,7`.
   - **Problem:** Every `live`/`live_today` CTE in panels 1, 3, 4, 5, and 6 checks two predicates together:
     `trade_date=(now() AT TIME ZONE 'Asia/Taipei')::date` AND `trade_date>(SELECT coalesce(max(trade_date),'0001-01-01'::date) FROM index_bar WHERE code='TAIEX')`.
     Test 17 only says `"an index_live row of yesterday, and one for today when index_bar has today, change nothing."` If `index_bar` already contains `yesterday`, then `trade_date > max(index_bar.trade_date)` (`yesterday > yesterday` = false) masks removing `trade_date=(now() AT TIME ZONE 'Asia/Taipei')::date` (Mutant 13), so Test 17 stays green. Test 17 also does not name which panels it must check, even though panels 1, 3, 4, 5, and 6 each carry their own copy of the `live` CTE.
   - **Fix:** Specify in Test 17:
     1. For the `"yesterday"` case, `index_bar` must end at least two days before `now()` (e.g., `today - 2 days`) so `yesterday > max(index_bar.trade_date)` is true and **only** `trade_date=(now() AT TIME ZONE 'Asia/Taipei')::date` rejects the stale `index_live` row.
     2. For the `"today when index_bar has today"` case, pin `now()` to `today` and give `index_live` a different price from `index_bar` so **only** `trade_date > max(index_bar.trade_date)` rejects it.
     3. Assert panels 1, 3, 4, 5, and 6 all match the empty-`index_live` baseline in both cases.

2. **Test 15 has an over-broad hit-rate claim (`"Hit rates count one day less"`) and underspecified price data for Mutant 11**
   - **Evidence:** `spec:30, 120, 141`; `queries.json:4,6`; `test_sql.py:1399-1402`; `index_live.sql:11`.
   - **Problem (a) — Hit-rate count:** When day `k` is moved from `index_bar` to `index_live`, day `k-1`'s `next_close` becomes `NULL`. Only Table 5 `合計` (`total.n`) always drops by 1 (`k-2` vs `k-1`). For each individual signal's `bull_n`/`bear_n` (rows 1–6), `整理（回檔）`/`整理（反彈）` `stats.n` (rows 7–8), and Table 3 line 5 `hist.m`, the count drops by 1 **only** if day `k-1` had that exact reading/case, and is **unchanged (0 less)** otherwise. A worker asserting `n - 1` on every hit rate will write a failing test.
   - **Problem (b) — Mutant 11 and OHLC check:** Table 5 exposes only bucketed readings (`偏多`/`偏空`/`中性`), not raw KD/RSI values. `"at least 60 seeded days with changing prices"` lets a worker seed a monotonic or narrow series where neither yesterday's `rsv` nor removing the `13/14` Wilder weight crosses a bucket boundary on any of the 20 days, leaving Test 15 green under Mutant 11. In addition, `_n_seed_taiex` (`test_sql.py:1399-1402`) generates `close` up to `1299.9` while `high <= 1109`, violating `index_live`'s `CHECK (low > 0 AND low <= open AND open <= high AND low <= last AND last <= high)` (`index_live.sql:11`).
   - **Fix:** Update Test 15 (and clarify Fact F12) to:
     1. Seed from `taiex_mockup_20261214.json` (checked: 300 rows, 0 `index_live` OHLC check violations; across its last 20 days, Mutant 11a flips KD readings on 8 days and Mutant 11b flips RSI readings on 14 days), or require valid OHLC rows proven to cross KD and RSI thresholds.
     2. State the exact hit-rate check: Table 5 `合計` `n` is 1 less than the official `1..k` DB, and all hit-rate columns of Table 5 (and Table 3 line 5 `totals.total`) equal those of the DB holding only days `1..k-1`.

---

### Non-blocking findings

1. **Panel 5 `live_row` gates KD and RSI behind `n < 16` instead of `n < 9` (KD) / `n < 15` (RSI)**
   - **Evidence:** `queries.json:6` vs `schema.sql:46-47`.
   - **Detail:** For `n >= 16` (always true in production with ~7,000 rows and in Test 15 at `n >= 41`), every live reading in Panels 3, 4, and 5 (except `價量配合` = `收盤後更新`) matches `taiex_ma5_case` and `taiex_signal` exactly. For `n` in `9..15` (KD) and `n = 15` (RSI), `live_row` returns `'資料不足'` where `taiex_signal` returns a real reading (for `n = 10..15`, `p.k` and `p.d` are already non-null in `taiex_signal`, so `k1`/`d1` are computed and discarded only by `n < 16`).
   - **Fix:** Document the `n >= 16` assumption in `Accepted limits` (or lower KD's live gate to `n < 10`, and optionally initialize `n = 9` KD / `n = 15` RSI if parity on tiny histories is desired).

2. **Address-change guard (`PT-N3`) can be tightened around `context.grafana`, `location.`, and `history.`**
   - **Evidence:** `test_echarts_scripts.py:11-12`; `kline-live.js:31`; `spec:76-78, 185`.
   - **Detail:** The one allowed string `context.grafana.locationService.partial({'var-day': display !== 'history' && i === dates.length - 1 ? '' : dates`i`}, true)` matches `kline-live.js:31` verbatim, locks down the key (`'var-day'`), method (`partial`), replace flag (`true`), and value expression, and `replace(ALLOWED, "", 1)` scoped only to `kline-live.js` prevents reuse or a second `locationService` call. However, `BANNED` currently does not include `context.grafana` (which appears nowhere else in `kline.js`, `bars.js`, or `kline-live.js`), `location.`, or `history.` — so `context.grafana`'locationService'`, bare `location.href = ...`, or `history.pushState(...)` would bypass `window.` and `locationService`.
   - **Fix:** Add `"context.grafana"`, `"location."`, and `"history."` to `BANNED` after stripping `ALLOWED` once in `kline-live.js` (`'history'` as a string literal does not match `"history."`).

3. **Small spec clarifications so Luna does not have to guess**
   - **Test 2 (`spec:102`):** Clarify `"all six panels' queries (1–6) equal the saved queries.json"` (the current sentence immediately follows `"panels 3, 4, 5:"` and could be read as omitting panels 1 and 6).
   - **Test 12 (`spec:117`):** Name `"tables 3, 4 and 5"` explicitly (panel 6 intentionally differs: `（點選的日期）` vs `（最近收盤日）`).
   - **Test 11 (`spec:116`) & Test 16 (`spec:121`):** State that `now()` in the panel queries must be pinned to the `index_live` row's Taipei date (otherwise `trade_date=(now() AT TIME ZONE 'Asia/Taipei')::date` filters `index_live` out before the `index_bar` guard is tested in Test 11).
   - **Post-close wording (13:30–20:30 Taipei, `queries.json:4,5,7`):** Between `13:30` and `20:30` when `index_live_display` is `'closed'` and `index_bar` lacks today, Panel 6 says `已收盤，等待官方資料` while Panel 4 still appends `盤中` and Panel 3 still says `現價`. This obeys `PT-N1` (pre-official values are not presented as final) and matches `spec:69-70`; noting here only in case the friend flags `盤中` after 13:30.

---

### Checklist summary (brief items 1–5)

1. **`queries.json` & `kline-live.js`:** Live formulas in Panels 3, 4, and 5 match `schema.sql` for all `n >= 16` (see Non-blocking #1 for `n < 16`). Past days clear `next_close` on `as_of.d` and filter `<= as_of.d` so no later prices leak; non-trading days snap cleanly to the prior trading day via `to_char(d,'YYYY-MM-DD') <= ${day:sqlstring}`; empty range returns 0 rows (`span` NULLs -> `{}` in JS); year boundary adds year to axis, both markers, and picked-day label; connected-but-lost dims Panel 1 (except `history`) and shows `連線中斷，最後更新 <time>` in Panel 6; junk/hostile `var-day` (including SQLi `' OR 1=1 --` and out-of-range dates like `2026-02-30` because comparison is text, not `::date` cast) neither errors nor injects into SQL or JS (`dates.includes(picked)`).
2. **Existing tests that change:** Checked `test_live_dashboard.py`, `test_echarts_scripts.py`, `test_assets.py`, `test_sql.py`, `test_demo_host.py`, and `test_index_live.py`. No other existing test is broken beyond the five listed in `spec:89-96`.
3. **`must_not` & mutants:** Mutants 1–10 and 12 turn their named tests red. Mutants 11 and 13 have specification gaps that allow the named tests to stay green (Blocking #1 and #2).
4. **Allowed `locationService` form:** Tight for `locationService` itself; see Non-blocking #2 to also close `context.grafana`, `location.`, and `history.`.
5. **Worker guesses:** Covered in Blocking #1–#2 and Non-blocking #3.

---

### Files changed

- None (read-only review; `git status -s` clean).

