# Fable blind review — tw-stock-demo v0.0.13 and v0.0.14 specs (rev 1)

**Reviewer:** Fable (Claude agent, read-only), 2026-12-04
**Brief:** `docs/plans/review-tw-stock-demo-v0.0.13-v0.0.14-specs.md`

## Verdicts

- **v0.0.13 (volume axis): NEEDS FIXES** — one wrong table value and one unlisted test break that the worker cannot see; the rest is small.
- **v0.0.14 (signal scorecard): NEEDS FIXES** — two hand cases contradict the definitions, the example fixture never shows a hit rate for three of six signals, and N5's mutant is not red against N5.

Spec paths are under `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/`. "S13" is `tw-stock-demo-v0.0.13-volume-axis-readability.md`; "S14" is `tw-stock-demo-v0.0.14-signal-scorecard.md`. Repo claims were checked with `git show origin/main:<path>` at `0d19a7c`. Probe scripts are in `/private/tmp/claude-501/s/787329886008/scratchpad/fable-review/` (`probe.mjs`, `sweep.mjs`, `fx.py`).

## Blockers

1. **S13:74 — the `niceCeil` table is wrong for 5,432.1.**
   - The spec's own formula gives 5,500, not 5,450: `floor(log10(5432.1)) = 3`, so the step is 500 (Node confirms).
   - M1 ("matches the Change table for every row") cannot be met by the given code.
   - Fix: change the row to `5,432.1 → 5,500`. Every other row is right, and powers of ten from 1e-3 to 1e15 return themselves.

2. **S13:132, S13:155 — the title change breaks `tests/test_sql.py:149`, and the worker cannot see it.**
   - Line 149 finds the panel with `p.get("title") == "Volume"`; the new title `Volume (張)` raises `StopIteration`.
   - `tests/test_sql.py:228,230` assert `Decimal(up) == Decimal(1000 + index)`, which must become `/ 1000`.
   - The worker has no `psql`, so the test skips and the break first shows at Claude's gate.
   - Fix: in Contract readers and Files, name `tests/test_sql.py:149` (look up by `id == 7`) and `:220-230` (expect `Decimal(1000 + index) / 1000`).

3. **S14:125 — the "8 rows" hand case is wrong.**
   - By the spec's own table, with 8 rows `收盤 vs MA5` (n ≥ 5), `MA5 方向` (n ≥ 6) and `價量配合` (5 previous values) are ready.
   - On the example fixture they read 偏多, and the rate cells would be `樣本不足 (n=3)`, `(n=2)` and so on, not `(n=0)`.
   - Fix: use 4 rows for "every signal 資料不足, n=0", or keep 8 rows and list the expected reading per signal.

4. **S14:129 — the "61 rows" hand case never reaches the threshold, so M3 and N2 have no boundary test.**
   - With 61 rows the most a signal can count is 56 (rows 5–60), so the "except those with ≥ 60" clause is empty.
   - Fix: use 65 rows. On the example closes, signal 1 counts exactly 60 (30/30, shows percentages) and signal 3 counts 59 (shows 樣本不足).

5. **S14:119-123 — the 90-row example fixture never displays a hit rate for signals 4, 5 and 6.**
   - Counted days on that fixture: `價量配合` 41, `KD` 49, `RSI` 38 (41 depends on my assumed `value` series); signals 1–3 have 85, 70 and 84.
   - So hits and the bull/bear split for KD, RSI and 價量 are never compared; only their sum inside `樣本不足 (n=…)` is.
   - The N1 mutant is invisible for RSI, because the newest row reads 中性.
   - Fix: use about 220 rows (matching production) and require in the spec that every signal has `bull_n + bear_n ≥ 60`, `bull_n > 0` and `bear_n > 0`, with a non-中性 newest row for each signal in at least one fixture.

6. **S14:196 — the N5 mutant is not red against N5 as written.**
   - With `coalesce(value, 0)` on today's value, `0 > avg` is false, so the reading is 中性, which N5 allows.
   - The likelier real bug is different: Postgres `avg()` skips nulls, so a null among the previous five gives an average over four rows without any error.
   - Fix: reword N5 to "價量配合 reads 資料不足 whenever today's value or any of the 5 previous values is null (and that day is not counted)". Use two mutants: one dropping the today-null check, one dropping the previous-five check.
   - Also state at S14:121 where the fixture's null sits (for example row N−7), so history is affected but today is not.

## Should fix

7. **S13:197 — E2's "tallest bar above 80% of the plot height" fails on correct code.**
   - The rule's worst case is 66.7% (100,001 → 150,000). It is below 80% whenever the data max leads with 1.00–1.19 or 1.50–1.59.
   - That is about 3% of uniformly spread values and about 10% on a log spread, per panel.
   - Fix: assert bar height / plot height ≈ `dataMax / niceCeil(dataMax)` (±3%) and ≥ 0.66. Soften I1's "near the top" (S13:14-15) or state the floor.

8. **S13:116-121 — "Known look" is incomplete: ECharts often hides the top label.**
   - In ECharts 5.6.0, when the fitted-max tick is close to the previous tick, the max label is dropped.
   - At a 116 px plot it is hidden for tops of 10, 55, 65, 85 and 100 (×10^k); at 88 px also 45 and 90. That is 5–7 of 19 buckets.
   - Example: 81,000 → axis to 85,000, labels 0 / 20,000 / 40,000 / 60,000 / 80,000, top unlabelled.
   - Label count stays between 4 and 6, so E2's "at least 4" holds.
   - Fix: put this in the operator's option text. It is an argument for option (b), which always labels the top.

9. **S13:176, S13:192 — the E1/M4 JSON diff does not prove "nothing else changed".**
   - The harness at `tests/test_echarts_scripts.py:22` uses `JSON.stringify(result)`, which drops functions.
   - So `yAxis.max` never appears in the diff, and changes to `number()` or `dateLabel` are invisible to it. Only the three probe values (`axisFormat(1234.5)`, null, 'not numeric') cover the formatters.
   - `niceCeil` is a `const` inside the script, so no test can reach it today.
   - Fix: specify the harness additions: `axisMax: inputs.map(m => result.yAxis.max({min: 0, max: m}))` and `typeof result.yAxis.max`. State that M4 is the JSON diff (only `yAxis.splitNumber` differs) plus identical `labels`, `axisFormat` and `tooltipFormat` outputs old against new. Add `tests/test_echarts_scripts.py:15-23` to Contract readers.

10. **S14:72-73 — the colour spec for `reading` is not implementable as written, and the summary row will likely show green.**
    - Panel 3 is a stat with `colorMode: background`; a table needs `custom.cellOptions`, as share panel 4's `signal` override has.
    - The 合計 string (`2 多 / 1 空 / 3 中性`) has no mapping. With `color-background`, Grafana gives unmapped strings the base threshold colour, default green, which is the 偏空 colour. This is from my memory of Grafana's display processor, not checked against the hub version.
    - Fix: give the exact override JSON (displayName, `custom.cellOptions`, mappings). Add a regex mapping for the summary to transparent, or set the base threshold to transparent. Add "合計 cell is not red or green" to E2.

11. **S14:106 — rounding and division are underspecified.**
    - `100 * hits / bull_n` on integers truncates in Postgres.
    - Postgres `round()` rounds half away from zero; Python `round()` rounds half to even. They differ at x.5 (1/8, 3/8, 5/8…).
    - Fix: specify `round(100.0 * hits / bull_n)` half-up, and require the reference to use `Decimal` with `ROUND_HALF_UP`.

12. **S14:79, S14:119-123 — the number types for SQL and reference are not stated.**
    - A float reference and numeric SQL can decide exact ties differently (close = ma5, K = D, RSI = 50/70/30).
    - Fix: state that SQL uses numeric throughout, fixture closes are rounded to 2 decimals before insert, and the reference uses `Decimal` or `Fraction`. Avoid fixtures within 1e-9 of a threshold, apart from the deliberate flat case, which is exact in both (K = D = 50, RSI = 50).

13. **S14:102-107 — no baseline, so a hit rate can look like skill.**
    - Over an 11-month rising market, the share of up days may be about 55–60%, and every trend signal's 偏多 rate will sit near it.
    - `bull_n + bear_n ≥ 60` also lets one side print something like `67% (n=3)`.
    - Fix: put the baseline in the summary row's empty rate cells: `上漲日 <x>% (n=<all counted days>)` and `下跌日 <y>% (n=…)`. Require a per-side minimum (for example `bull_n ≥ 30`, else `樣本不足 (n=<bull_n>)` for that side).
    - This answers the spec's first open question: each side should have its own minimum.

14. **S14:18 against S14:69-70 — I2 promises wording the Change does not deliver.**
    - I2 says the table "says 過去準確率"; the display names are `偏多準確率` and `偏空準確率`.
    - The only disclaimer is the English panel description, which is a hover tooltip and effectively invisible on a phone.
    - Fix: rename the columns `過去偏多準確率` / `過去偏空準確率` (or `偏多後隔日上漲比例`). Put a visible Chinese line such as `過去統計，僅供參考，非投資建議` in the summary row's `rule` cell.
    - The scorecard uses 中性 while panels 3 and 4 on the same dashboard use 整理; pick one or say why.

15. **S14:139 — `docs/data-model.md` has no MA5 signal rows.**
    - Its panel table (`:54-67`) covers only the main dashboard; the share dashboard is not described there.
    - Fix: say "add a `## Share dashboard (dashboards/tw-stock-taiex.json)` section with rows for panels 1–5", or name the exact line to append after.

16. **S14:30-31 — the Deviation's conclusion is right, one sentence is wrong.**
    - `daily()` (`stockdemo/export.py:52`) does not fetch "only the day's bars" for the index: `:76-79` fetch the whole current month of TAIEX, and the previous month too when `latest.day <= 7`.
    - It never reads Postgres, and `sql/load.sql` only upserts, so the collector is stateless and cannot continue a running K, D or RSI.
    - Fix: reword to "fetches the day's stock bars and the current month's TAIEX rows".

17. **S14:76-114 — remaining ambiguities for two independent implementations.**
    - **Zero TAIEX rows:** output is undefined (7 rows of 資料不足, or none). State it and add a hand case.
    - **`價量配合` readiness:** say `n ≥ 6` explicitly; "previous 5 rows" means rows n−5 to n−1, excluding today.
    - **KD window:** "9 rows" means the current row and the 8 before it.
    - **Mid-history null values:** say such a day reads 資料不足 and is in neither `bull_n` nor `bear_n`.
    - **Panel order:** say panel 5 is appended last. `tests/test_assets.py:363-364` index `shared["panels"][2]` and `[3]` by position.

## Nits

18. **S13:37-38** — "every source" omits TPEx: `parse_tpex` reads `TradingShares` (`stockdemo/parse.py:124`), also shares. The line refs `parse.py:41,51` are correct, and FinMind is at `:134`.

19. **S13:63, S13:77** — for a data max under 10 the step is fractional, and `number()` prints 0 decimals.
    - A max of 7.3 gives ticks 0, 2, 4, 6, 7.5, with the top labelled "8". A max of 1.2 gives labels "0 0 1 1 1 2".
    - All-zero data falls back to 0–1.2 with repeated labels.
    - This is unrealistic for 張 or 億元 on these tickers. Either add `minInterval: 1` or record it as accepted.

20. **S13:183** — the N3 mutant is meaningful, but only through the unit table. In the script, m ≤ 0 or non-finite happens only with all-zero or all-null columns, since `bars.js:7` returns `{}` for no dates. The evidence file probes `data: []`, not all-null; all-null reaches the callback as ±Infinity and returns `null`, so the fallback is right.

21. **S13:143-163** — Contract readers omit `kustomization.yaml:21-33` (the dashboard ConfigMaps, no change), which S14 lists.

## Checked and correct

**S13**
- `bars.js:21,23`; panel ids, current `gridPos` and SQL.
- Test refs `test_assets.py:54-62, 224-230, 255, 273, 284-302, 309-323, 346-355` and `test_echarts_scripts.py:11-12, 30-40`.
- The new `gridPos` table has no overlap on either dashboard. Main panel 2 at `{16, 14, 8, 15}` ends at y 29, level with panel 1 (14–23) plus panel 7 (23–29).
- ECharts line refs `scaleRawExtentInfo.js:80-89, 133-141`, and the proof table's extents and ticks, reproduce.
- N1, N2 and N4 are red on `0d19a7c`.
- `niceCeil` and the new yAxis text contain no banned name.

**S14**
- `export.py:52`, `deploy/jobs.yaml:85`, `data-model.md:57`, `test_assets.py:326-372`, `test_sql.py:155-156`.
- `sql/roles.sql` grants SELECT on all tables; read-only default, 30 s timeout.
- A `WITH RECURSIVE` over about 220 rows is a plain SELECT, so it runs in a read-only transaction; numeric scale does not grow through the `/3` and `/14` recursions.
- I know of no public-dashboard limit on table panels, value mappings or CTE queries; variables are the limit, and there are none.

**Both**
- The hub pin `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` is `0d19a7c`, and the bump-then-`make hub-deploy` note matches the repo rules.

**Second open question in S14** (five columns at 402 px): not tested. `條件` is the longest column, so dropping it on the share is the safer default.
