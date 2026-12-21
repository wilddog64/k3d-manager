# Neon review: tw-stock-demo child Q rev 1 and child P rev 6

**Status:** saved 2026-12-20; gemini-4-neon-high, blind, read only

### Child Q rev 1 — `tw-stock-demo-v0.0.21-child-q-live-turnover.md`

**Verdict: READY WITH FIXES**

#### Blocking findings

1. **Test 7 (`test_index_live_value_table_and_grant`) can stay green under Mutant 6 (`Grant without the new table`)**
   - **Evidence:** `child-q spec:61, 68`; `sql/roles.sql:14, 16`; `sql/index_live.sql:18-22`; `tests/test_sql.py:1041-1052, 1550-1554`.
   - **Problem:** Every existing test in `tests/test_sql.py` executes both `sql/roles.sql` and `sql/index_live.sql` as `postgres`.
     - If Test 7 runs `index_live.sql` before `roles.sql` (matching `test_index_live_before_and_after_roles`), `roles.sql:14` (`GRANT SELECT ON ALL TABLES IN SCHEMA public TO grafana_ro`) grants read access to `index_live_value` even when Mutant 6 omits `index_live_value` from `index_live.sql:20`.
     - If Test 7 runs `roles.sql` before `index_live.sql` as the same role (`postgres`), `roles.sql:16` (`ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO grafana_ro`) automatically grants `SELECT` on `index_live_value` at `CREATE TABLE` time, also masking Mutant 6.
   - **Fix:** Specify in Test 7 that the grant assertion must run with `grafana_ro` created without default privileges for the role running `sql/index_live.sql` (for example, `CREATE ROLE grafana_ro LOGIN` directly before `sql/index_live.sql`, or running `roles.sql` as `postgres` and `sql/index_live.sql` as `stockdemo`, or `REVOKE SELECT ON index_live_value FROM grafana_ro` before the second run of `sql/index_live.sql`), so only `sql/index_live.sql`'s `GRANT SELECT` grants read access and Mutant 6 reliably turns Test 7 red.

#### Non-blocking findings

1. **Monotonicity across `build` container or pod restarts (`QV-N2`)**
   - **Evidence:** `child-q spec:40, 45, 99`; `deploy/demo-host/app/index-live.yaml:49`.
   - **Detail:** `ValueWriter` tracks `last_value` only in memory (unlike `Writer.load_day()` in `index_live.py:151-188`), and `load_value` uses a plain `ON CONFLICT DO UPDATE`. If `build` or the pod restarts mid-session and the exchange momentarily returns a lower turnover, Postgres would overwrite the higher stored value with the lower one.
   - **Fix:** Add `WHERE excluded.value >= index_live_value.value` to `load_value`'s `ON CONFLICT (code, trade_date) DO UPDATE` clause (and keep Test 8's update increasing).

2. **Anti-masking precision for Test 3 (Mutant 7) and Test 8 (Mutant 5)**
   - **Evidence:** `child-q spec:55, 62, 68`.
   - **Detail:**
     - In Test 3, testing `13:40:01` 1 s after `13:40:00` on the same `ValueWriter` lets the 30 s throttle mask the upper time-window check; testing Saturday outside `09:00–13:40` (or within 30 s of a prior ask) lets the time/throttle check mask Mutant 7 (`Window without the weekday check`).
     - In Test 8, using a fixed wall-clock sleep to wait for "more than 30 rounds" can execute fewer than 30 rounds under slow Docker `psql` invocations and miss Mutant 5 (`load_value` failure returned from `round`).
   - **Fix:** State in Test 3 that `13:40:01` and Saturday (at a time inside `09:00–13:40`, e.g., `10:00:00`) are tested on a fresh `ValueWriter` or after `>= 30 s` monotonic advance; state in Test 8 that `> 30` rounds is verified by counting `>= 31` actual rounds (e.g., via a `psql` wrapper, `>= 31` stderr error lines, or `>= 31` status/row updates).

3. **Small `index_live.py` details so Luna does not guess**
   - **Evidence:** `child-q spec:39-41`; `stockdemo/index_live.py:124, 149, 224-228`.
   - **Detail:**
     - State default parameter values for `ValueWriter(work="/work", clock=None, fetch=None, monotonic=None)` and `.astimezone(TZ)` conversion (matching `Writer.__init__`), so `ValueWriter()` works with no arguments in `__main__` and with UTC clocks in tests.
     - For `parse_value`: require ASCII digits only (`re.fullmatch(r"`0-9`{1,15}", tz)`, not `str.isdigit()` or default `\d` which accept Unicode digits like `'²'`/`'١'`) and check `isinstance(data.get("staticObj"), dict)` so missing `staticObj`/`tz` raises `ValueError` rather than `KeyError`/`TypeError`.
     - Clarify whether a different consecutive error type prints again (as in `Writer.log_refusal`, `index_live.py:224-228`) or stays suppressed until the next success, and confirm that an equal turnover (`value == last_value`) is allowed (updates `seen_at`) while strictly lower (`value < last_value`) is not written.

#### Brief item 1 verification (fault isolation & contract readers)

- **Fault isolation:** `ValueWriter` runs in its own daemon thread with no shared state, locks, or files with `Writer` (`/work/value.csv` vs `row.csv`, `status.csv`, `day.json`); `load_value` runs after `load_status` with failures swallowed by `round()`, so a slow response, bad JSON, or corrupt `value.csv` cannot delay live prices or increment `failures` toward the 30-round exit (`index_live_load.sh:15-21, 78-96`).
- **Missing readers/writers:** None missed. `deploy/demo-host/app/kustomization.yaml:41-43` and `deploy/demo-host/app/index-live.yaml:47-49` already bundle and mount `index_live.py`, `index_live_load.sh`, and `index_live.sql`; `pg-backup.yaml` and `deploy/demo-host/deploy.sh:189-203` discover `index_live_value` dynamically via `pg_dump` / `pg_tables`; `mis.twse.com.tw:443` is already reached by `index_live.py:18`; no existing tests in `test_index_live.py` or `test_sql.py` break.

---

### Child P rev 6 — `tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md`

**Verdict: READY WITH FIXES**

#### Blocking findings

1. **Unlisted existing test breaks: `test_status_text_table` crashes with `KeyError: 'lineStyle'` on the new turnover bar series**
   - **Evidence:** `tests/test_live_dashboard.py:35`; `docs/plans/v0.0.21-child-p/kline-live.js:42`; `child-p spec:89-97`.
   - **Problem:** `test_status_text_table` checks `series`'lineStyle'`.get('opacity', 1)` across `for series in r`'series'`1:`. With `kline-live.js:42` appending `{name:'成交金額', type:'bar', ...}` as `r`'series'`7` (no `lineStyle` key; opacity is on `data`i`.itemStyle.opacity`), `test_status_text_table` raises `KeyError: 'lineStyle'`. `test_status_text_table` is omitted from `Existing tests that change (only these)`, and `spec:97` instructs the worker to stop and report if any other existing test must change.
   - **Fix:** Add `test_status_text_table` to `Existing tests that change`: check `lineStyle.opacity` on the MA line series (`r`'series'`1:-1`) and `data`0`'itemStyle'`'opacity'` on the bar series (`r`'series'`-1`).

2. **Contradiction in `test_narrow_rules`: `containLabel: true` was removed from `kline-live.js`, and `grid`0` has no `bottom`**
   - **Evidence:** `tests/test_live_dashboard.py:84-88`; `docs/plans/v0.0.21-child-p/kline-live.js:40`; `child-p spec:47, 92`.
   - **Problem:** `test_narrow_rules` asserts `option`'grid'`'containLabel'` is True and narrow`'grid'`'containLabel'` is True` (line 86) and `narrow`'grid'`'bottom'` > option`'grid'`'bottom'` (line 87). The saved `kline-live.js:40` (which `spec:47` forbids rewriting) removes `containLabel` from both grids (needed so stacked grids align on identical `left`/`right`) and puts `bottom` only on `grid`1`. Saying `"What they prove stays the same"` creates a contradiction for the worker.
   - **Fix:** Update the `Existing tests that change` row for `test_narrow_rules` to drop the `containLabel` assertion, assert instead that `grid`0` and `grid`1` share equal `left` (`>= 54`) and `right` (`>= 68`) at 1400 and 400 px, and assert `narrow`'grid'`1`'bottom'` > option`'grid'`1`'bottom'`.

3. **The two grids in `kline-live.js` overlap at small heights (`< 314 px` at 400 px width; `< 256 px` at 1400 px width)**
   - **Evidence:** `docs/plans/v0.0.21-child-p/kline-live.js:29-30, 40`; `child-p spec:128, 161`.
   - **Problem:** At `height = 438`, both widths fit cleanly with a 26 px gap (`1400 px`: grid 0 `y = 68..304`, grid 1 `y = 330..392`; `400 px`: grid 0 `y = 100..278`, grid 1 `y = 304..366`). However, `grid`0` clamps its height to `Math.max(80, height - top - under)` while `grid`1` stays pinned to `bottom` (`72` phone / `46` desktop) with fixed `height: 62`. Whenever `height < 314` on phone (e.g., reducing `gridPos.h` from 13 to 9 per `Decisions:161`) or `height < 256` on desktop, `grid`0`'s bottom extends below `grid`1`'s top:
     - `width = 400, height = 300`: grid 0 `100..180` vs grid 1 `166..228` (**14 px overlap**).
     - `width = 1400, height = 240`: grid 0 `68..148` vs grid 1 `132..194` (**16 px overlap**).
     - Even at `height = 314..330` (phone), the picked-day label (`position: 'start'`, ~17 px tall) collides with `grid`1`.
   - **Fix:** Update `docs/plans/v0.0.21-child-p/kline-live.js:30, 40` to size both grids from the available vertical space (`bottom = small ? 72 : 46`, `gap = 26`, `avail = Math.max(40, height - top - bottom - gap)`, `barH = Math.min(62, Math.floor(avail * 0.28))`, `kH = Math.max(20, avail - barH)`) so the two grids never overlap at small heights, and include a small-height case (e.g., `height = 280`) in Test 19 (`test_turnover_in_the_chart`).

4. **Test 18 (`test_live_turnover`) can stay green under Mutant 14 (`Live turnover without the date condition`) when applied to Panel 5**
   - **Evidence:** `child-p spec:125, 142`; `docs/plans/v0.0.21-child-p/queries.json:2, 6`.
   - **Problem:** Panel 1 (`queries.json:2`) and Panel 5 (`queries.json:6`, `step` CTE) each have their own `index_live_value` subquery filtered by `v.trade_date = ...`. Test 18 puts `"a row of another day is not used"` only under `panel 1:`, while the Panel 5 part only lists `尚未超過均量, 偏多, 偏空, 等待成交金額`. If a worker tests Panel 5's `等待成交金額` with an empty `index_live_value` table, removing `AND v.trade_date = live.trade_date` in Panel 5 leaves Test 18 green.
   - **Fix:** Specify in Test 18 that Panel 5 must also return `等待成交金額` when `index_live_value` contains a row for another day (and none for today).

#### Non-blocking findings

1. **Single-line `title.subtext` at 600–800 px width**
   - **Evidence:** `docs/plans/v0.0.21-child-p/kline-live.js:29, 37`.
   - **Detail:** At `width >= 600` (`small = false`), OHLC, `成交金額 ...（開盤到 HH:MM 累計）`, and `status` sit on one line (~750 px wide) and can clip on the right at 600–800 px widths. At 400 px (`small = true`) it wraps to 3 lines (~320 px wide, ~92 px total title height `< top = 100`), which fits cleanly.
   - **Fix:** Optional: raise the `small` threshold or wrap `turnover` onto a second line below ~850 px.

2. **Minor test / doc clarity**
   - **Evidence:** `child-p spec:110, 132-148`; `docs/plans/v0.0.21-child-p/kline-live.js:41`.
   - **Detail:** In Test 8 (`test_history_status_and_years`), `dateLabel` is on `xAxis`1`.axisLabel.formatter` (`xAxis`0` hides labels and has no formatter); noting `xAxis`1` saves a guess. In `Mutants`, numbering runs `1–8, 14, 15, 9–13` (cosmetic).

---

### Checklist summary (brief items 2–5)

- **Rev 5 findings (`2026-12-20-tw-stock-child-p-rev5-neon.md`):** All 5 solved — Blocking #1 (Test 17 two-day gap + all 5 panels + pinned `now()`), Blocking #2 (Test 15 mockup fixture + exact hit-rate parity), Non-blocking #1 (`n < 10` for KD, `n < 16` for RSI, documented in `Accepted limits`), Non-blocking #2 (`context.grafana`, `location.`, `history.` added to `BANNED`; verified clean in `kline.js`, `bars.js`, and `kline-live.js`), Non-blocking #3 (Tests 2, 11, 12, 16 clarified).
- **Child P SQL (`queries.json`) turnover & 價量配合:** `live_today.value` (`bigint`), `value_at` (`Asia/Taipei` `HH24:MI`), and Panel 5's `avg5`/`prev_values` (`n > p.n - 5`) and `readings`4` (`資料不足` / `等待成交金額` / `尚未超過均量` / `偏多` / `偏空` / `中性`) match `sql/schema.sql:16-17, 45` and `PT-N1` (between 13:30 and 20:30, `is_live` remains true so `（開盤到 HH:MM 累計）` stays shown until the 20:30 official row replaces it). Forbidden wording check (`今收`, `今日`, `今天收盤`, `即時`) passes cleanly across `queries.json` (`即時` appears only in panel 6).
- **Existing tests across `tests/`:** Audited `test_live_dashboard.py`, `test_echarts_scripts.py`, `test_assets.py`, `test_sql.py`, `test_demo_host.py`, and `test_index_live.py`. Aside from Child P Blocking #1 (`test_status_text_table`) and #2 (`test_narrow_rules`), no other existing test breaks.
- **`must_not` & mutants:**
  - Child Q: Mutants 1–5 and 7 turn their named tests red (with the Test 3/Test 8 precision notes); Mutant 6 can stay green under Test 7 (Child Q Blocking #1).
  - Child P: Mutants 1–13 and 15 turn their named tests red; Mutant 14 on Panel 5 can stay green under Test 18 (Child P Blocking #4).

---

### Completion report

- **Files changed:** None (read-only review; `git status -s` produced no output).
- **Tests / gates run:** Read-only review brief (`No containers, no full test run, no request to the exchange`); verified host with `hostname && uname -n` (`m4-air.local`) and `git status -s` (clean).
- **Shellcheck:** No `.sh` files touched.
- **Secrets / tests check:** No credentials, tokens, or secrets added; no tests deleted or weakened.

