# Neon blind review — tw-stock-demo v0.0.13 and v0.0.14 specs (rev 1)

**Reviewer:** Neon (agy, gemini-4-neon-high, dispatch tsd-v013-v014-neon-review), 2026-12-04
**Brief:** `docs/plans/review-tw-stock-demo-v0.0.13-v0.0.14-specs.md`

### Verdicts

- **v0.0.13** ([tw-stock-demo-v0.0.13-volume-axis-readability.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.48.0/tsd-v013-v014-neon-review/docs/plans/tw-stock-demo-v0.0.13-volume-axis-readability.md)): **NEEDS FIXES**
- **v0.0.14** ([tw-stock-demo-v0.0.14-signal-scorecard.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.48.0/tsd-v013-v014-neon-review/docs/plans/tw-stock-demo-v0.0.14-signal-scorecard.md)): **NEEDS FIXES**

---

### v0.0.13 Findings

#### Blockers

1. **`niceCeil` table contradicts its own formula (`v0.0.13:63,74`).**
   - **Problem:** Line 74 states `niceCeil(5,432.1) = 5,450`. For `m = 5432.1`, `Math.floor(Math.log10(5432.1))` is `3`, so `step = 5 * 10 ** (3 - 1) = 500`, and `Math.ceil(5432.1 / 500) * 500` returns **`5,500`**, not `5,450` (verified in Node). Every other row in `:66-75` matches the formula. A worker implementing `:63` and testing `:74` will fail on `5,432.1`.
   - **Fix:** Change `:74` expected output from `5,450` to `5,500` (and keep a non-integer test case to prove decimals work).

2. **Missed contract readers will break existing tests (`v0.0.13:81-83,131-132,152-155`).**
   - **Problem:** Two existing test assertions against `0d19a7c` are omitted from the Files / Contract readers sections:
     - `tests/test_assets.py:251-252` asserts `panels[7]["description"] == PANEL_TAIPEI_DESCRIPTION` (in `for panel_id in (1, 7):`). Appending ` Volume in 張 (1 張 = 1,000 shares).` breaks it.
     - `tests/test_sql.py:149` looks up panel 7 by title: `next(p for p in panels if p.get("title") == "Volume")`. Renaming panel 7 to `"Volume (張)"` raises `StopIteration`, and `tests/test_sql.py:228-230` currently asserts `Decimal(1000 + index)` (shares) instead of `Decimal(1000 + index) / Decimal(1000)` (張).
   - **Fix:** List `tests/test_assets.py:251-252` and `tests/test_sql.py:149,225-230` in Contract readers and Files (update `test_sql.py:149` to match by `id == 7` or `"Volume (張)"`, and update `:228-230` to assert 張).

3. **E1's harness JSON diff cannot see `yAxis.max` and does not prove functions are unchanged (`v0.0.13:176,192`).**
   - **Problem:** `tests/test_echarts_scripts.py:22` serializes `{result, ...}` with `JSON.stringify`. In JS, `JSON.stringify` silently drops all function-valued properties — including `yAxis.max`, `tooltip.valueFormatter`, `xAxis.axisLabel.formatter`, and `yAxis.axisLabel.formatter`.
     - As written, `run_script` cannot inspect `yAxis.max` at all (so M1/N2/N3 require extending the Node harness in `tests/test_echarts_scripts.py:22`).
     - E1's claim "diffing the JSON so the only differences are `yAxis.splitNumber` and `yAxis.max`" is wrong: `yAxis.max` will not appear in the JSON diff of `result`, and any regression in `number()` or `dateLabel` outside the 3 fixed probe inputs (`1234.5`, `null`, `'not numeric'`) is invisible to a `result` JSON diff.
     - Also, `test_echarts_scripts.py:33` passes `close=[1, 2, 3]` rather than `up_volume` / `down_volume`, which would not exercise the `#f2495c` vs `#73bf69` colour branch at `bars.js:9`.
   - **Fix:** Specify extending `run_script` to probe `yAxis.max` (checking `typeof result.yAxis.max === 'function'` and calling it on the `niceCeil` table), run the E1 old-vs-new diff on a frame with both `up_volume` and `down_volume` spanning multiple years and single year, and compare `result` JSON (where only `yAxis.splitNumber` differs) plus formatter outputs across a broader input set (`0`, negative, `1234.5`, `93456`, `null`, `''`, `'bad'`) and `max` presence/outputs separately.

4. **E2's `> 80%` bar-height gate fails on real 2330 data (`v0.0.13:197`).**
   - **Problem:** `niceCeil(m)` jumps its step size by 10× at every power of 10 (`10^k`), giving a minimum fill ratio of `2/3 ≈ 66.7%` just above any power of 10 (`niceCeil(100,001) = 150,000`). In the repo's own fixture (`tests/fixtures/twse_stock_day_2330_202611.json`, 2026-11-06), 2330's max volume was `110,714,587` shares = `110,715` 張 → `niceCeil(110715) = 150,000` → tallest bar is **73.8%** of the axis height, which fails E2's `above 80% of the plot height`.
   - **Fix:** Either relax E2's threshold to match `niceCeil`'s mathematical lower bound (`>= 65%`, or verify `max == niceCeil(dataMax)`), or tighten `niceCeil`'s step for `[1, 2) × 10^k` (e.g., step `1 × 10^(floor(log10 m) - 1)` when leading digit is 1, giving `110,715 → 120,000` = `92.3%`, minimum fill `83.3%`). Also note Playwright cannot read labels/heights from `<canvas>` DOM text directly; state how E2 checks them (screenshot inspection or reading the ECharts instance).

#### Should

5. **Fixed `max` risks colliding y-axis labels near the top tick (`v0.0.13:77,114-121`).**
   - **Problem:** With `max: (v) => niceCeil(v.max)` and `splitNumber: 4`, ECharts places a tick at the fixed `max` even when it is very close to the previous round tick: e.g., `m = 81,000` → `max = 85,000` with interval `20,000` produces ticks `0, 20k, 40k, 60k, 80k, 85k` (`5/85 ≈ 5.9%` of ~118 px plot height ≈ 7 px between 12 px labels), and TAIEX turnover `m = 6,100` 億 → `max = 6,500` produces `0, 2k, 4k, 6k, 6.5k` (~9 px gap). `bars.js:23` has no `hideOverlap: true` on `yAxis.axisLabel`.
   - **Fix:** Flag this collision risk under "Known look" when presenting `(a)` vs `(b)` to the operator, and if keeping `(a)`, consider adding `hideOverlap: true` to `yAxis.axisLabel` (noting that changes `yAxis.axisLabel` in M4).

6. **N3 should explicitly cover `-Infinity` (actual ECharts empty-data input) and `Infinity` (`v0.0.13:68,183`).**
   - **Problem:** Per `docs/tw-stock-demo/evidence/2026-12-04-v0.0.13-proof-echarts-axis-max.txt:8-9`, ECharts passes `{min: Infinity, max: -Infinity}` to `yAxis.max` when there is no data. The table at `:68` tests `0, -5, NaN, null`, omitting `-Infinity` and `Infinity`.
   - **Fix:** Add `-Infinity` and `Infinity` (and `undefined`) to the `niceCeil` table and N3 test so the exact ECharts empty-series input is covered.

7. **Assert `_disjoint(shared["panels"])` in `tests/test_assets.py` (`v0.0.13:85,131`).**
   - **Problem:** `tests/test_assets.py:227` calls `_disjoint(d["panels"])` on the main dashboard only; `test_taiex_share_dashboard_contract` (`:326-372`) neither checks share `gridPos` nor calls `_disjoint`.
   - **Fix:** Add both exact share `gridPos` assertions and `assert _disjoint(shared["panels"])` to `test_taiex_share_dashboard_contract`.

#### Nits

8. **Source citation omits TPEx (`v0.0.13:37-39`).** `daily_bar.volume` is indeed shares from all four sources, including TPEx `TradingShares` (`stockdemo/parse.py:124`, confirmed in `tests/fixtures/tpex_daily_close.json` for `6488`), not just TWSE and FinMind. Add `parse.py:124` (`TradingShares`) and `parse.py:134` (`Trading_Volume`).
9. **Floating-point precision for `m < 1` (`v0.0.13:63`).** For all `m >= 1`, `5 * 10 ** (k - 1)` is exact in IEEE-754 binary64; for `m < 1` (e.g. `0.3`, `0.035`), `niceCeil(0.3)` returns `0.30000000000000004` and `niceCeil(0.035)` returns `0.04`. Harmless for integer-formatted 張 and 億元, worth noting if sub-1 張 odd-lot stocks ever appear.
10. **Exact `test_assets.py` lines and `docs/data-model.md:59` title (`v0.0.13:107-108,158`).** Panels 10/11 `gridPos` are at `tests/test_assets.py:314,319`; `docs/data-model.md:59` also lists the panel title as `Volume` (update to `Volume (張)`).
11. **Hub pin-bump note (`v0.0.13:160-163`).** `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` is exact, but `scripts/tests/plugins/argocd_tw_stock_demo.bats:11` requires a full 40-hex-character SHA (`[0-9a-f]{40}`), not the 7-char `0d19a7c` shown in the spec text.

#### Direct answers to v0.0.13 brief questions (Q1–Q3)
- **Q1:** `bars.js:21,23`, panel ids/SQL/`gridPos`, and `test_assets.py:284-302,346-355` match `0d19a7c`. `daily_bar.volume` is shares from all four sources (including TPEx `parse.py:124`). The new `gridPos` table is completely overlap-free and panel 2 (`{16, 14, 8, 15}`) aligns exactly with K-line (`y: 14`) and Volume (`y: 23, h: 6` → bottom `29`). Missed test references: `tests/test_assets.py:251-252` and `tests/test_sql.py:149,225-230`.
- **Q2:** `niceCeil(5,432.1)` is **`5,500`**, not `5,450` (Blocker #1); all other table rows are right. The `null` fallback is right for ECharts 5.6.0 per `scaleRawExtentInfo.js:133-141` (`evidence:15-22`), though `-Infinity` (actual empty-data `v.max`) should be in the test table.
- **Q3:** N1 (`bars.js:23` `splitNumber: 2`), N2 (no `yAxis.max`), and N4 (panel 7 SQL selects `volume`) are genuinely red on `0d19a7c`; the N3 mutant (returning `0` for `m <= 0`) is meaningful. E1's harness JSON diff does **not** prove "nothing else changed" and cannot show `yAxis.max` because `JSON.stringify` drops functions (Blocker #3).

---

### v0.0.14 Findings

#### Blockers

1. **Two hand cases are mathematically impossible / contradict the signal definitions (`v0.0.14:125,129`).**
   - **Problem (line 125):** `"8 rows: every signal row reads 資料不足 and both rates are 樣本不足 (n=0)."` False against `:83-86`:
     - Signal 1 (`收盤 vs MA5`, ready `n >= 5`) is ready on rows 5–8 (up to 3 counted rows, non-`資料不足` today).
     - Signal 3 (`MA5 方向`, ready `n >= 6`) and Signal 4 (`價量配合`, ready `n >= 6`) are ready on rows 6–8 (up to 2 counted rows).
     - Only signals 2, 5, and 6 read `資料不足` / `n=0` on 8 rows.
   - **Problem (line 129):** `"61 rows: every signal row shows 樣本不足 except those with bull_n + bear_n >= 60."` Vacuous/impossible: the newest row (`n = 61`) is excluded, and the earliest ready row of any signal is `n = 5`, leaving at most `60 - 5 + 1 = 56 < 60` countable rows! Zero signals can ever reach 60 on 61 rows, so the 59→60 boundary is never tested.
   - **Fix:**
     - Change the all-`資料不足` hand case (`:125`) to **4 rows** (`n <= 4`).
     - Replace the 61-row hand case (`:129`) with boundary cases at **64 rows** (strictly rising/alternating so Signal 1 has `bull_n + bear_n = 59` → `樣本不足 (n=59)`) and **65 rows** (Signal 1 reaches `60` → percentage shown; or adjust if moving to per-side gating per Blocker #4).

2. **Hit-rate rounding rule is ambiguous and disagrees between PostgreSQL and Python (`v0.0.14:106`).**
   - **Problem:** `round(100 × hits / bull_n)` does not specify:
     - **Halfway tie-breaking:** PostgreSQL `round(numeric)` rounds **half away from zero** (`round(52.5) = 53`), whereas Python's `round(float)` rounds **half to even** (`round(52.5) = 52`). Every even denominator hitting `.5%` (e.g., `21/40 = 52.5%`, `25/40 = 62.5%`, `101/200 = 50.5%`) will fail the cell-for-cell SQL-vs-Python assertion!
     - **SQL integer division:** In Postgres, `100 * hits / bull_n` on `bigint` counts truncates to integer unless multiplied by `100.0` (or cast to `numeric`).
   - **Fix:** Specify exact numeric division and **round half away from zero**: SQL `round(100.0 * hits / n)::int` and Python `Decimal(100 * hits) / Decimal(n)` quantized with `ROUND_HALF_UP`.

3. **Recursive KD / RSI arithmetic type is unspecified (`v0.0.14:79,94-100`).**
   - **Problem:** Line 79 says "Compare unrounded numerics; round only for display", which reads like Postgres `numeric`. However, in `WITH RECURSIVE`, Postgres `numeric` division (`/ 3` and `/ 14`) uses 16–20 decimal places per step, Python `Decimal` defaults to 28 significant digits, and IEEE-754 `double precision` / Python `float` uses 53-bit binary64. Two implementations using different types can diverge by `1e-16` and flip strict boundary comparisons (`K > D`, `K < 80`, `K > 20`, `RSI > 50`, `RSI <= 70`, `RSI >= 30`). Also, `100 - 100 / (1 + avg_gain / avg_loss)` vs `100 * avg_gain / (avg_gain + avg_loss)` can differ by 1 ULP in float.
   - **Fix:** Pin the arithmetic type and exact expression for both SQL and Python reference — e.g. `double precision` in Postgres recursive CTE matching Python `float` with the exact stated formulas (or explicit `numeric` scale), and pin the fixture close values to 2 decimal places (`round(..., 2)`) before inserting into Postgres so SQL and Python start from identical inputs.

4. **Combined `bull_n + bear_n >= 60` gate can display misleading `100% (n=1)` hit rates and overloads `n=` (`v0.0.14:18-19,106-107,221-222`).**
   - **Problem:** Under `bull_n + bear_n >= 60`, a signal with `bull_n = 59, bear_n = 1` displays `bear_rate = "100% (n=1)"` (or `"0% (n=1)"`). For a non-technical reader, `100% (n=1)` looks like a strong signal and defeats the purpose of the 60-day floor. It also gives `n=` two incompatible meanings in the same column: `bull_n` (or `bear_n`) when `>= 60`, versus `bull_n + bear_n` when `< 60`.
   - **Fix:** Gate each side independently (e.g., `bull_n >= 60` for `bull_rate`, `bear_n >= 60` for `bear_rate` — or if the operator wants faster coverage for selective signals like `價量配合` on 11 months of data, per-side `>= 30` with operator sign-off). Per-side gating guarantees `n=` always means that column's own sample size, never prints a small-sample percentage, and eliminates the redundant `'— (n=0)'` branch (`n=0` naturally renders `'樣本不足 (n=0)'`).

5. **Visible table contradicts Intent I2 (`過去準確率`) and hides the non-forecast disclaimer in an English hover tooltip (`v0.0.14:18,59-70`).**
   - **Problem:** Intent I2 promises: `"It says 過去準確率, not 預測."` Yet in Change #1 (`:59,69-70`), the panel title is `多空訊號評分表 (加權指數)` and the column headers are `偏多準確率` and `偏空準確率` — the word `過去` (or `歷史`) never appears anywhere in the visible table! The only "past hit rate / not a forecast" disclaimer is in English inside the collapsed `description` tooltip (`:61`), which phone users rarely tap.
   - **Fix:** Rename the column display names to `過去偏多準確率` / `過去偏空準確率` (or `歷史偏多命中率` / `歷史偏空命中率`, and consider `多空訊號與過去命中率 (加權指數)` for the title), and include a concise Traditional Chinese disclaimer in the panel description (e.g. `過去命中率不代表未來走勢，僅供示範非投資建議。`).

6. **`reading` override is missing `custom.cellOptions: {"type": "color-background"}` (`v0.0.14:72-73`).**
   - **Problem:** In Grafana `table` panels, value mappings alone do not colour cell backgrounds unless `{"id": "custom.cellOptions", "value": {"type": "color-background"}}` is also set on the column override (compare `tw-stock-taiex.json:277-280` and `tests/test_assets.py:8`). Panel 3 (`tw-stock-taiex.json:100`) is a `stat` panel (using `colorMode: "background"`), not a `table` panel.
   - **Fix:** Explicitly require `{"id": "custom.cellOptions", "value": {"type": "color-background"}}` in the `reading` column override and pin it in `tests/test_assets.py`.

7. **N5 wording does not match its named mutant (`v0.0.14:196`).**
   - **Problem:** N5 reads: `價量配合 never reads 偏多 or 偏空 when today's turnover is null. # red on a mutant using coalesce(value, 0)`. When today's `value` is `NULL`, `coalesce(value, 0)` evaluates to `0`, which is `< avg(previous 5 values)` (positive turnovers), so the mutated query returns **`中性`**, NOT `偏多` or `偏空`. A test asserting only N5's text (`reading not in ("偏多", "偏空")`) would let the `coalesce(value, 0)` mutant pass!
   - **Fix:** Strengthen N5 to: `價量配合 reads 資料不足 (never 偏多, 偏空 or 中性) when today's or any of the 5 previous rows' turnover is null. # red on a mutant using coalesce(value, 0)`.

8. **90-row fixture leaves 3 of 6 signals in `樣本不足`, never testing their formatted hit rates (`v0.0.14:119-121`).**
   - **Problem:** Running the spec's example formula `40000 + 400*sin(n/6) + 15*n` for 90 rows produces `s1: 85`, `s2: 70`, `s3: 84`, **`s4 (價量配合): 40`**, **`s5 (KD): 49`**, **`s6 (RSI): 38`** non-neutral days (with `s4`/`s5`/`s6` all `< 60`). Half the signals never emit a percentage string on a 90-row fixture!
   - **Fix:** Use a deterministic fixture of **~200–220 rows** (matching the real 11-month backfill) and verify that every signal exercises both `bull_rate` and `bear_rate` percentages (including at least one `.5%` rounding case and at least one non-`中性` reading on the newest row so N1 is guaranteed to catch counting the newest row).

#### Should

9. **`價量配合` ready rule lacks explicit `n >= 6` and "5 immediately preceding rows" precision (`v0.0.14:86`).**
   - **Problem:** "today's value not null and the 5 previous rows' value all not null" is ambiguous on rows `n = 2..5` if implemented with `bool_and(value IS NOT NULL) OVER (ROWS BETWEEN 5 PRECEDING AND 1 PRECEDING)` (which returns `TRUE` when only 1–4 preceding rows exist!). It also needs to state explicitly that "previous 5 rows" means rows `n−5..n−1` by `trade_date`, not the last 5 non-null rows (and note the test fixture at `:121` "one null in the last 10 rows" must place that null at `n <= N-6` if today is meant to be ready, or at `N-5..N-1` if testing that a prior null makes today `資料不足`).
   - **Fix:** Specify: ready when `n >= 6`, `value IS NOT NULL`, and `count(value) OVER (ORDER BY trade_date ROWS BETWEEN 5 PRECEDING AND 1 PRECEDING) = 5` (all 5 immediately preceding trading-day rows non-null). Also clarify `otherwise` parenthetical: "at or below average turnover, or unchanged close".

10. **Missed / wrong doc contract readers (`v0.0.14:139,161-174`).**
    - **Problem:**
      - `v0.0.14:139` says `docs/data-model.md: a row for the scorecard panel next to the MA5 rows.` **False:** `docs/data-model.md:47-68` documents `dashboards/tw-stock-demo.json` (MA20) only and has **no MA5 rows** and no `tw-stock-taiex.json` section at all.
      - `docs/operations.md:41` states `"its four panels query only index_bar rows with code 'TAIEX'"` — becomes **five** panels in v0.0.14, missed in Files and Contract readers.
    - **Fix:** In `docs/data-model.md`, add a subsection for `dashboards/tw-stock-taiex.json` (or document panel 5 explicitly there rather than referencing nonexistent MA5 rows), and add `docs/operations.md:41` ("four panels" → "five panels") to Files and Contract readers.

11. **Five columns at 402 px phone width will push hit rates off-screen (`v0.0.14:59,64-70,223-224` — Open Question 2).**
    - **Problem:** `條件` contains 14-char Chinese strings (`漲/跌且成交金額大於前5日均額`, ~190 px) and the summary row `今日` (`0 多 / 0 空 / 0 中性`) is ~110 px. Five columns total ~610 px inside a ~370 px phone table, forcing horizontal scroll that hides `偏多準確率` / `偏空準確率` (just like the known Valuation table phone-width bug). `h: 9` (~334 px) fits 7 unwrapped rows tightly (~313 px); any wrapping will introduce vertical scroll too.
    - **Fix:** Drop the `條件` column from the table and put the six concise rules in the panel `description` (4 columns: `訊號`, `今日`, `過去偏多準確率`, `過去偏空準確率` fit cleanly at 402 px), and consider `h: 10` for breathing room.

12. **Flat-stretch hand case (`RSV = 50`) is unobservable if flat through the last row (`v0.0.14:126`).**
    - **Problem:** Panel 5 does not output `RSV`, `K`, or `D`. If a flat stretch (`high == low`) starts from row 1 and ends at the newest row, a broken SQL returning `NULL` (instead of `50`) for `RSV` causes `K` and `D` to be `NULL`, which still falls through `ELSE '中性'` and passes!
    - **Fix:** Require non-flat rows *before* and/or *after* the flat stretch (e.g., rising rows pushing `K > D` above 50 followed by flat rows where `RSV = 50` pulls `K` below `D` → `偏空`, or a non-flat bounce afterward where `NULL` poisons recursion to `中性` while `RSV = 50` recovers to `偏多`).

13. **E2 cannot accurately recompute recursive RSI or hit rates from the share's own 6-month panel queries (`v0.0.14:208`).**
    - **Problem:** Panels 1 and 2 on `tw-stock-taiex.json` filter by `$__timeFilter` (`now-6M`), whereas Panel 5 computes recursive KD/RSI and hit rates from `n = 1` over all 11 months of `index_bar`. Recomputing Wilder RSI from a 6-month slice differs slightly from the 11-month seed (can flip a reading near 30/50/70), and hit rates cannot be checked at all from 6-month panel responses.
    - **Fix:** In E2, recompute today's readings and hit rates from the full `index_bar WHERE code = 'TAIEX'` table (read-only `psql` on `stock-demo-pg-0`) and compare against what the public share renders.

14. **Run panel 5 SQL as `grafana_ro` in `tests/test_sql.py` and tighten `test_assets.py` checks (`v0.0.14:132-133,171-172`).**
    - **Problem:** `test_sql.py`'s new test should verify panel 5 executes as `grafana_ro` (from `sql/roles.sql`: `default_transaction_read_only = on`, no `TEMP`, `statement_timeout = 30s`), not only as superuser `postgres`. Also, `test_assets.py` does not check `rawQuery: true`, `format: "table"`, `_disjoint(shared["panels"])`, or absence of `valuation`/`ticker` on share panels (missing `format: "table"` triggers Grafana's `db has no time column` warning).
    - **Fix:** Execute the panel 5 query as `grafana_ro` at least once in the new `test_sql.py` test, and assert `rawQuery is True`, `format == "table"`, `_disjoint(shared["panels"])`, and absence of `daily_bar`, `inst_flow`, `valuation`, `ticker` in `test_assets.py`.

15. **Add base-rate context to avoid misleading bull-market hit rates (`v0.0.14:61`, Q5).**
    - **Problem:** Over an 11-month bull run where TAIEX rises ~55–58% of all days, any mostly-`偏多` indicator will show ~56% `偏多準確率` purely from market drift, which a non-technical reader may misread as predictive edge.
    - **Fix:** Add a brief note in the panel description (in Traditional Chinese and English) that during an up-trending period, overall up-day share is already above 50%, so a rate near 55% is close to the market baseline rather than predictive power.

#### Nits

16. **Deviation imprecision (`v0.0.14:30`, Q7).** The Deviation's conclusion is **correct**: `stockdemo/export.py:52` (`daily()`) never reads Postgres, `deploy/jobs.yaml:33-39` has no DB access/driver, `sql/load.sql` only upserts, and `deploy/jobs.yaml:85` passes `--months 11`. Minor correction: for TAIEX specifically, `export.py:76-79` fetches the current month (and previous month on days 1–7) — 1–2 months of bars, not literally "only the day's bars" (still insufficient to continue seeded K/D/RSI).
17. **Empty-table and `LEFT JOIN` edge case (`v0.0.14:114`).** State expected output when `index_bar` has 0 TAIEX rows, and note in implementation guidance that joining a recursive CTE seeded at `n = 9`/`n = 15` must use `LEFT JOIN` (or start recursion at `n = 1`) so `< 9`-row tables still return 7 rows rather than 0 rows.
18. **Summary row count when `價量配合` lags (`v0.0.14:110`).** Because `index_bar.value` can lag by one daily run (`docs/data-model.md:57`), the summary row will routinely read e.g. `3 多 / 1 空 / 1 中性` (summing to 5 instead of 6). Consider noting whether `資料不足` should stay omitted or show e.g. `(+1 待補)` so the reader doesn't wonder where the 6th signal went.
19. **Panel 3 vs Panel 5 neutral label (`v0.0.14:72-73`).** Note that panel 3 maps `整理` (gray) whereas panel 5 maps `中性` (gray) — same colours, different neutral word.
20. **Hub pin-bump note (`v0.0.14:173-174`).** Same as v0.0.13 nit #11: `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` is exact; pin must be the full 40-char merge SHA per `scripts/tests/plugins/argocd_tw_stock_demo.bats:11`.

#### Direct answers to v0.0.14 brief questions (Q4–Q9)
- **Q4:** Not yet unambiguous enough for identical output across two implementations: halfway rounding (`Postgres round(numeric)` half-away-from-zero vs Python `round()` half-to-even, Blocker #2), recursive KD/RSI arithmetic type (`numeric` vs `double precision`/`float`, Blocker #3), `價量配合` `n >= 6` / 5-immediately-preceding-rows rule (Should #9), and empty-table behavior (Nit #17). All other signal formulas and ties (`K = D`, `K = 20/80`, `RSI = 30/50/70`, `close = ma5`, `ma5 = ma20`, `value <= avg5`) are well-specified.
- **Q5:** Next-row pairing, excluding the newest row, and counting unchanged closes as misses are sound and conservative. The combined `bull_n + bear_n >= 60` gate is **not** sound: it can show `100% (n=1)` on the rare side and makes a signal look better than it is (Blocker #4). Market-drift base rate should also be noted in the description (Should #15).
- **Q6:** Yes — one `WITH RECURSIVE` `SELECT` runs cleanly under `grafana_ro` (`sql/roles.sql`: no `TEMP` privilege needed, ~1–5 ms on 220 rows, well under `statement_timeout = 30s`), and Grafana 12 public dashboards support table panels with value mappings and `WITH RECURSIVE` Postgres queries (panel 4 already proves this pattern live), provided `datasource` is explicit on panel and target, `rawQuery: true` + `format: "table"` are set, `custom.cellOptions: {type: "color-background"}` is included (Blocker #6), and no template variables are used.
- **Q7:** Yes, the Deviation is sound; `export.py:52` is stateless and never reads Postgres (with the minor wording nit that TAIEX daily fetches 1–2 months at `export.py:76-79`, Nit #16).
- **Q8:** N1–N4 are red on their named mutants (once the 90-row fixture ensures a non-`中性` newest row for N1 and boundary coverage for N2); **N5's text does not match its `coalesce(value, 0)` mutant** (Blocker #7). Both E1 and E2 carry clear operator-facing `intent` strings. For a non-technical Chinese reader, the visible table does **not** actually say `過去準確率` (contradicting I2) and hides the non-forecast disclaimer in an English tooltip (Blocker #5).
- **Q9 (Both):** Missed readers: `tests/test_assets.py:251-252` and `tests/test_sql.py:149,225-230` in v0.0.13; `docs/operations.md:41` and nonexistent "MA5 rows" in `docs/data-model.md` in v0.0.14. Hub pin-bump path/line (`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`) is right in both, noting it requires a full 40-char SHA per `scripts/tests/plugins/argocd_tw_stock_demo.bats:11`.

---

### Files Changed

None — blind, read-only review (`git status --short` is clean).
