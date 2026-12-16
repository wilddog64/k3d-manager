### Blind Spec Review — tw-stock-demo v0.0.21 Child L (rev 2) and Child N (rev 1)

**Base verified (read-only):** `/Users/cliang/src/gitrepo/personal/tw-stock-demo` at `960e1d5c0a259b62db0ee1d1d76a89e765037121` (`origin/v0.0.21`).
**Machine:** `m4-air.local` (`hostname && uname -n`).
**Files changed:** none (read-only review; `git status --short` clean). Note: Docker socket is unavailable in this sandbox, so Postgres timing/grant checks are verified by static inspection against `sql/*.sql`, `dashboards/tw-stock-taiex.json`, and `tests/test_sql.py`.

---

## 1. Child L rev 2 (`docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md`)

### Blockers

1. **[blocker] Two-container handoff cannot detect a dead `fetch` container in Kubernetes** ([child-l:64-65](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L64-L65), [child-l:126](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L126), [index-live.yaml:13-51](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/deploy/demo-host/app/index-live.yaml#L13-L51))
   - The spec requires: *"if the fetcher exits without END, the loader exits non-zero after loading what is there"* (line 65; Test 14).
   - In Kubernetes, `fetch` and `load` have **separate PID namespaces** (`shareProcessNamespace` is not set in `index-live.yaml` or `index-history.yaml`), and `automountServiceAccountToken: false` means `load` cannot query the API. They share only `/work`.
   - If `fetch` is OOMKilled, SIGKILLed, or crashes on startup without writing `/work/END`, `load` has no way to observe `fetch`'s exit and will hang until `activeDeadlineSeconds: 3600` (1 hour). A host-PID check (`kill -0`) would pass local tests and hang in Kubernetes.
   - **Fix:** Specify a `/work`-based liveness mechanism — e.g., `fetch` updates `/work/alive` (mtime or epoch) on startup and every loop iteration, and `load` exits non-zero if no `/work/END`, no valid `month-*.csv`, and `/work/alive` is missing or stale for >120 s (well above `get_json` 20 s timeout + 5 s pace). Also bound `load`'s initial Postgres wait (e.g. 90 s, shorter than `fetch`'s 120 s wait for `have.csv`) so `load` does not wait forever if Postgres is down and `fetch` has already exited.

2. **[blocker] Direct contradiction between "oldest month always re-asked" and "nothing missing asks nothing" (Test 3)** ([child-l:42-44](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L42-L44), [child-l:53](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L53), [child-l:115](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L115))
   - Line 43 says: *"A month is present when it has at least one row, **except** the oldest month present, which is always asked again"*.
   - Line 53 & Test 3 (`test_nothing_missing_asks_nothing`) require: when nothing is missing, make **no request at all**, write `END`, exit 0.
   - Once `1999-01`..last-month are all loaded, `1999-01` is the oldest month present; under line 43 it would be re-asked every night forever, making Test 3 impossible.
   - **Fix:** Exempt `1999-01` from re-asking once `1999-01` is present (since `index-history` loads whole months atomically, `1999-01` can never be a partial backfill month — re-ask oldest only when `oldest > 1999-01`). Also clarify that "oldest month present" is computed over months in `[1999-01, last_month]` so a DB holding only the current month (e.g. `2026-12` from `daily`) does not treat `2026-12` as the oldest month to re-ask.

### Should-fix

3. **[should-fix] Manual `index-history-first` Job will not block `restore --to stockdemo`** ([child-l:69](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L69), [child-l:79-80](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L79-L80), [child-l:85](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L85), [deploy.sh:144-152](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/deploy/demo-host/deploy.sh#L144-L152), [pg-backup.yaml:20-22](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/deploy/demo-host/app/pg-backup.yaml#L20-L22))
   - Line 85 instructs starting the first run manually via `kubectl -n stock-demo create job --from=cronjob/stock-demo-index-history index-history-first`. Jobs created with `--from=cronjob` have **no `ownerReferences`** and its name does not match `stock-demo-index-history-*`.
   - Line 80 only says *"an active Job owned by it refuses the restore (`:151`)"*.
   - **Fix:** Require `spec.jobTemplate.metadata.labels: {app: stock-demo-index-history}` (matching `pg-backup.yaml:20-22`) AND check `$app == stock-demo-index-history || $name == stock-demo-index-history-* || $owner == stock-demo-index-history` in `deploy.sh:151`. Also note `deploy.sh:146` uses a 2-way `if/else` for `daily_patch`/`backup_patch` and needs a third `history_patch` flag (plus `test_demo_host.py:678,687,693,699` updates, which line 108 already permits).

4. **[should-fix] 23-row cap can falsely reject valid 1999–2018 TWSE months with make-up Saturdays** ([child-l:62](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L62))
   - TWSE traded on make-up Saturdays (補班日) through 2018. A 31-day month with 23 weekdays plus 1 cross-month make-up Saturday (e.g. a Saturday in March compensating for an April Tomb Sweeping bridge day, or January for February Lunar New Year) has **24 trading days**.
   - **Fix:** Raise the loader sanity cap from 23 to 31 (max calendar days in a month; distinct `trade_date`s inside the asked month cannot exceed 31).

5. **[should-fix] `/work/END` atomicity, format, and loader failure/exit semantics** ([child-l:52-53](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L52-L53), [child-l:60-65](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L60-L65))
   - Specify that `/work/END` is written via temp file + rename (`/work/END.part` → `/work/END`) with an explicit format (e.g. `exit_code=0 ok=... refused=... odd=... transport=...`) so `load` cannot read a half-written `END`.
   - Specify what `load` does on a valid-named `month-YYYY-MM.csv` whose SQL load fails (e.g. >cap rows or malformed CSV): exit non-zero (or move aside and record failure) rather than looping on the same file forever. Also clarify that *"no month file is left"* means no valid `month-YYYY-MM.csv` remains (so a refused unexpected filename does not block exit).

6. **[should-fix] Empty `index_bar` (`have.csv` with header only) vs "empty" file** ([child-l:40-41](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L40-L41), [child-l:116](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L116))
   - When `index_bar` has 0 `TAIEX` rows, `load` writes a header-only `have.csv` (`month,rows\n`). Clarify that 0-byte `have.csv` is rejected as empty, while header-only `month,rows\n` (0 data rows) is valid and fetches all months `1999-01..last_month`. Add a positive control for header-only `have.csv` in Test 4 (or Test 2).

7. **[should-fix] `parse_taiex_hist` interaction with "refused" vs "odd" and empty rows** ([child-l:47-50](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L47-L50), [parse.py:81-89](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/stockdemo/parse.py#L81-L89))
   - `parse_taiex_hist` returns `[]` both when `stat != "OK"` and when `data` is empty or all rows have missing prices. `index_history.py` must inspect `isinstance(data, dict)` and `data.get("stat") == "OK"` *before* calling `parse_taiex_hist`, and require **at least one** parsed row for **ok** (otherwise `all(...)` over `[]` is vacuously `True`).

### Nits

8. **[nit] `roc_date` whitespace wording** ([child-l:34](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L34), [parse.py:7](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/stockdemo/parse.py#L7)): `parse.py:7` uses `str(value).strip().replace("/", "")` (leading/trailing spaces only, which already handles `" 88/01/05"`). Saying "removing `/` and spaces" implies `.replace(" ", "")`, which would change 7/8-digit behavior for internal spaces. Match `parse.py:7` (`strip().replace("/", "")`).
9. **[nit] Test 6 strength** ([child-l:118](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L118)): Drive real `fetch.get_json` with a failing stub `opener` (asserting 1 call, 0 internal 1 s retries) rather than only mocking `get_json` and asserting a kwarg.
10. **[nit] Test 15 warmup precondition** ([child-l:127](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md#L127), [tw-stock-taiex.json:36](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/dashboards/tw-stock-taiex.json#L36)): Panel 1 masks `ma60` when `n < 60`. Test 15's recent baseline fixture must include ≥60 trading days before the queried window, or adding 1999–2010 rows will legitimately turn NULL `ma60` values non-NULL.
11. **[nit] Host-identifier scan on `deploy/demo-host/README.md`** ([test_demo_host.py:1000-1010](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/tests/test_demo_host.py#L1000-L1010)): Do not put `www.twse.com.tw` in `deploy/demo-host/README.md` (not in `allowed_hosts`); keep exchange hostnames in `docs/data-sources.md`.
12. **[nit] Schedule overlap with `pg-backup`** ([pg-backup.yaml:15](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/deploy/demo-host/app/pg-backup.yaml#L15)): `index-history` starts at 03:10 Taipei (deadline 04:10 Taipei) and `pg-backup` starts at 20:00 UTC = 04:00 Taipei. Safe for MVCC `pg_dump` alone, though worth noting once Child N adds `REFRESH` (resolved if Child N uses `CONCURRENTLY`).

---

## 2. Child N rev 1 (`docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md`)

### Blockers

1. **[blocker] `taiex_ma5_case` column list omits `out_close` and `out_date` required by Panel 3** ([child-n:27](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L27), [tw-stock-taiex.json:110](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/dashboards/tw-stock-taiex.json#L110))
   - Line 27 defines `taiex_ma5_case` as `(n, trade_date, close, ma5, ma5_prev, next_close, case_name)`.
   - Panel 3's `fmt` and `lines` CTEs (`tw-stock-taiex.json:110`) select `out_close` and `out_date` (`lag(close,5)` and `lag(trade_date,5)`) to render line 3 (`均線`: `移出的 FMMM/FMDD 收盤 out_o`). Without `out_close` and `out_date`, Panel 3's SQL cannot run.
   - **Fix:** Materialize all columns of Panel 3's `s` CTE (`trade_date, close, n, ma5, out_close, out_date, ma5_prev, next_close, case_name`), and for `taiex_signal` materialize Panel 5's `pairs` CTE (at minimum `n, trade_date, close, next_close, readings, case_name`).
   - *Correctness check once all columns are included:* Because `index_bar` has `PRIMARY KEY (code, trade_date)`, there are no date ties; `n` is strictly unique; `next_close` on the last row is `NULL` and recomputed on every refresh; `rec` seed (`n=9` for KD, `n=15` for RSI) and NULL `value` handling (`prev_values <> 5`) are preserved verbatim; 0-row and `<9`-row tables produce identical outputs.

2. **[blocker] Missing `## Files`, `## Contract readers`, and `## What NOT to do` — and breaks existing tests in `test_assets.py` and `test_sql.py`** ([child-n:24-46](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L24-L46), [test_assets.py:456](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/tests/test_assets.py#L456), [test_assets.py:481](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/tests/test_assets.py#L481), [test_assets.py:487](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/tests/test_assets.py#L487), [test_sql.py:855-934](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/tests/test_sql.py#L855-L934))
   - Child N has no `## Files`, `## Contract readers`, or `## What NOT to do` sections.
   - Moving panels 3 and 5 to read materialized views immediately breaks:
     - `tests/test_assets.py:456`: `assert "FROM index_bar" in sql and "WITH RECURSIVE" in sql` (Panel 5)
     - `tests/test_assets.py:481,487`: `assert "FROM index_bar" in sql` and `assert "lag(close,5)" in sql` (Panel 3)
     - `tests/test_sql.py:855-870`: `constrained_ma5` asserts `query.count("FROM index_bar WHERE code = 'TAIEX'") == 1` on `ma5_queries[3]`
     - `tests/test_sql.py:889-934`: `compare_scorecard` / `compare_explanation` call `replace_scorecard_rows` (which mutates `index_bar` directly without refreshing any materialized view) and immediately run `ma5_queries[5]` and `ma5_queries[3]`.
   - **Fix:** Add `## Files`, `## Contract readers`, and `## What NOT to do`. Specify updating `test_assets.py:456,481,487` to assert the view-backed panel SQL (and moving the `WITH RECURSIVE` / `lag(close,5)` checks to `sql/schema.sql`), and updating `test_sql.py` (`replace_scorecard_rows` refreshes both views; `constrained_ma5` cases for panel 3 use refreshed views) so all 28+ existing hand-cases and boundary tests stay active and unweakened.

3. **[blocker] Non-concurrent `REFRESH MATERIALIZED VIEW` takes `ACCESS EXCLUSIVE` and blocks Grafana reads** ([child-n:26-32](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L26-L32), [postgres.yaml:47](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/deploy/postgres.yaml#L47))
   - Plain `REFRESH MATERIALIZED VIEW taiex_signal` holds an `ACCESS EXCLUSIVE` lock for the entire refresh (2.1 s on m4; likely 5–15 s on the VM's 500m-CPU Postgres). Any Grafana query (or `pg_dump` at 04:00 Taipei) during refresh blocks, violating the `< 2 s` load target.
   - **Fix:** Add `CREATE UNIQUE INDEX IF NOT EXISTS taiex_ma5_case_n_idx ON taiex_ma5_case (n);` and `CREATE UNIQUE INDEX IF NOT EXISTS taiex_signal_n_idx ON taiex_signal (n);` in `sql/schema.sql`, and use `REFRESH MATERIALIZED VIEW CONCURRENTLY` in `sql/load.sql` and `stockdemo/index_history_load.sh` (outside any `BEGIN/COMMIT` block). Bonus: the unique index on `(n)` also makes `ORDER BY n DESC LIMIT 1` an instant backward index scan.

### Should-fix

4. **[should-fix] Refresh on partial/interrupted Child L runs** ([child-n:30-32](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L30-L32))
   - Clarify that `index_history_load.sh` refreshes both views **once at the end of the run whenever ≥1 month was loaded** (not after every single month, which would add ~11 min over 335 months), **including** when `fetch` exited non-zero or died mid-run — otherwise partial progress sits invisible in stale views until the next night.
   - All other `index_bar` writers are covered: `sql/load.sql` covers both `stock-demo-daily` and `stock-demo-backfill` (`deploy/jobs.yaml:43,93`), `pg_dump`/`pg_restore` dumps and refreshes matviews automatically, and `deploy.sh:202` restore-drill queries `pg_tables` (unaffected by `pg_matviews`).

5. **[should-fix] Grants nuance in `sql/roles.sql` and Test 4** ([child-n:29](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L29), [child-n:43](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L43), [roles.sql:14-15](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/sql/roles.sql#L14-L15))
   - In PostgreSQL, `GRANT SELECT ON ALL TABLES IN SCHEMA public` and `ALTER DEFAULT PRIVILEGES ... ON TABLES` **do not include materialized views**, so explicit `GRANT SELECT ON taiex_ma5_case, taiex_signal TO grafana_ro;` in `sql/roles.sql` is mandatory (good that line 29 includes it).
   - Extend Test 4 (`test_grafana_ro_can_read_views_only`) to also assert `grafana_ro` receives `permission denied` on `REFRESH MATERIALIZED VIEW taiex_ma5_case` (with `PGOPTIONS="-c default_transaction_read_only=off"`), paired with a positive control showing `stockdemo`/`postgres` can refresh.

6. **[should-fix] Measurability of Test 5 (`< 200 ms`) and `N-E2` (`< 2 s`)** ([child-n:20](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L20), [child-n:44](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L44), [child-n:66-70](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L66-L70))
   - **Test 5:** Specify (a) *which* panels are timed (all 5 panels of `tw-stock-taiex.json`, with `$__timeFilter` set to 6 months for panels 1–2 — note Fact F1 is slightly inaccurate: panels 1 and 4 scan all 7,300 rows in their CTEs before windowing the output, so timing all 5 is valuable); (b) *how* time is measured (Postgres `EXPLAIN (ANALYZE, FORMAT JSON)` Planning + Execution Time, not `subprocess.run(["psql", ...])` process-spawn overhead); and (c) that the 7,300-row synthetic fixture includes `value = NULL` for historical rows (matching Child L's `value = NULL`).
   - **`N-E2`:** Line 70 says *"and Claude reads panel query timings read-only"*, but deployer RBAC has no `pods/exec`/`port-forward` and Grafana anonymous is off. Change `N-E2` to have the operator report the browser DevTools / Grafana Query Inspector timings directly (total page-load wall time + per-panel `/api/ds/query` durations).

7. **[should-fix] Change #4 / Test 6 is already true on today's code (not pre-fix red)** ([child-n:34-35](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L34-L35), [child-n:45](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L45), [child-n:65](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L65), [tw-stock-taiex.json:5-8](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/dashboards/tw-stock-taiex.json#L5-L8), [test_assets.py:334](file:///Users/cliang/src/gitrepo/personal/tw-stock-demo/tests/test_assets.py#L334))
   - `dashboards/tw-stock-taiex.json:5-8` **already** has `"time": {"from": "now-6M", "to": "now"}`, and `tests/test_assets.py:334` already asserts it.
   - Line 65 claims `pre-fix red (tests 1-6 new)`, which is false for Test 6 if Q2 keeps `now-6M`. Note that Change #4 is a regression guard unless Q2 chooses another range (e.g. `now-1y`, which also requires updating `test_assets.py:334`).

8. **[should-fix] Add empty-DB `CONCURRENTLY` refresh test and `N-N2` mutant coverage for both loaders** ([child-n:42](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L42), [child-n:58-59](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L58-L59))
   - Test `REFRESH MATERIALIZED VIEW CONCURRENTLY` on both a 0-row `index_bar` and a populated one, and run the `N-N2` drop-`REFRESH` mutant on **both** `sql/load.sql` and `stockdemo/index_history_load.sh`.

### Open Questions (Q1 & Q2)

- **Q1 (materialized views vs plain tables):** **Recommend materialized views (with unique index on `n` + `REFRESH MATERIALIZED VIEW CONCURRENTLY`).** Keeps the recursive KD/RSI and MA5 SQL verbatim (zero Python/SQL drift), swaps atomically without blocking Grafana reads, works cleanly with `pg_dump`/`pg_restore`, and leaves `deploy.sh`'s `pg_tables` restore drill untouched.
- **Q2 (default K-line range):** Already `now-6M` in `dashboards/tw-stock-taiex.json:5-8` (and `test_assets.py:334`). Keep `now-6M` unless the customer asks for `now-1y` (no change needed if `now-6M`).

### Nits

9. **[nit] `N-E1` shell wording** ([child-n:65](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-tw-l2-n1-neon/docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md#L65)): `N-E1` says `in both shells where shell applies`; `index_history_load.sh` is POSIX `#!/bin/sh` run under `postgres:17-alpine`, so list `shellcheck stockdemo/index_history_load.sh` and `make lint` + `python3 -m pytest -q tests/test_assets.py` alongside `make test-sql`.

---

## Verdicts

- `docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md` (rev 2): **ready after fixes**
- `docs/plans/tw-stock-demo-v0.0.21-child-n-full-history-panel-speed.md` (rev 1): **not ready**

**Files changed:** none.

