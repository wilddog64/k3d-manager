# tw-stock-demo v0.0.21 child N — panels 3 and 5 stay fast with the full history

**Status:** LANDED — tw-stock-demo@4bd20ace (auto: land 2026-12-17; verify pending); (intents approved 2026-12-16) — rev 3, 2026-12-16 (Claude); rev 2 folded Neon rev 1 (`docs/reviews/2026-12-16-tw-stock-child-l-rev2-n-rev1-neon.md`); rev 3 folds Neon rev 2 (`docs/reviews/2026-12-16-tw-stock-child-n-rev2-neon.md`: ready after fixes, 2 blockers, both re-checked by Claude); intents pending
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; **sibling:** child L (`docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md`) — L and N deploy together (enabling work for L: L's history alone slows these panels)
**Approval:** customer 2026-12-16 "用 b 好了" (panels 3 and 5 use the full history); operator 2026-12-16 "sounds good" to: a measured load-time target, the K-line chart opening on a recent window (already true: `now-6M`, F4), and the operator previewing before the customer is told
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (all evidence intents as listed in chat, verbatim from this spec)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21` (base: child L's landed head)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** medium (changes how two customer-approved panels compute their numbers; the numbers must not change)

## Goal

With history from 1999, panels 3 (均線趨勢 MA5) and 5 (多空訊號與過去準確率) show exactly the numbers the current SQL
would, and the dashboard opens in under 2 seconds on the demo VM.

## Facts

| # | Fact | Proof |
|---|---|---|
| F1 | Panels 3 and 5 of `dashboards/tw-stock-taiex.json` compute over **all** `TAIEX` rows on every refresh. Panels 1 and 4 also scan all rows in their CTEs but window their output; panel 2 filters by time | panel SQL at `960e1d5c` |
| F2 | Panel 3's CTEs: `base, windowed, s, latest, totals, hist, vals, fmt, lines`; `s` holds every per-day column the later CTEs read (`trade_date, close, n, ma5, out_close, out_date, ma5_prev, next_close, case_name`). Panel 5's: `base, rsvs, rec, allrows, sig, pairs, nums, total, today, output`; `pairs` is the last per-day CTE (`SELECT s.*, lead(close) … FROM sig s`), and `rec` is `WITH RECURSIVE` (KD seeded at `n=9`, RSI at `n=15`). Two places **after** `pairs` read `sig` directly: the `today` CTE and the final `SELECT`'s `今日` case (3 `FROM sig` in all) | panel SQL |
| F3 | Panel 5 took 2.1 s on m4 at 7,292 rows; the VM's Postgres has 500m CPU; `grafana_ro` has a 30 s timeout | Fable review 2026-12-16 |
| F4 | The dashboard already opens on `now-6M` (`tw-stock-taiex.json:5-8`, asserted by `tests/test_assets.py:334`) | code |
| F5 | `index_bar` has `PRIMARY KEY (code, trade_date)`: no date ties, so `n` is unique | `sql/schema.sql:5` |
| F6 | `sql/load.sql` has no `BEGIN`/`COMMIT` (so `REFRESH … CONCURRENTLY` may run at its end); it serves both `stock-demo-daily` and `stock-demo-backfill` (`deploy/jobs.yaml:43,93`) | code |
| F7 | Plain `REFRESH MATERIALIZED VIEW` takes an `ACCESS EXCLUSIVE` lock, blocking Grafana for the whole refresh; `CONCURRENTLY` needs a unique index and swaps without blocking readers. `GRANT … ON ALL TABLES` does not cover materialized views | PostgreSQL docs; Neon review |
| F8 | Existing tests pin today's panel SQL: `tests/test_assets.py:456` (`FROM index_bar` and `WITH RECURSIVE` in panel 5), `:481,487` (panel 3); `tests/test_sql.py:466` `replace_scorecard_rows` writes `index_bar` then runs panels 5 and 3 (`:889-934`); `:855-883` `constrained_ma5` rewrites a panel's SQL to add a date range and asserts one `FROM index_bar WHERE code = 'TAIEX'`; it serves panel 3 (`:860-868`) **and panel 4** (`:870-883`); `:1119` `DROP TABLE index_bar` (no `CASCADE`) in the index-live loader test | code |

## Change

1. `sql/schema.sql`: `CREATE MATERIALIZED VIEW IF NOT EXISTS taiex_ma5_case AS` panel 3's CTEs `base` through `s`,
   **moved verbatim**, selecting every column of `s`; and `taiex_signal AS` panel 5's CTEs `base` through `pairs`,
   verbatim, selecting every column of `pairs`. `CREATE UNIQUE INDEX IF NOT EXISTS` on `(n)` of each (F5).
2. `sql/roles.sql`: `GRANT SELECT ON taiex_ma5_case, taiex_signal TO grafana_ro` (explicit, F7). Nothing else.
3. Refresh with `REFRESH MATERIALIZED VIEW CONCURRENTLY` both views, outside any transaction, **one statement per
   call** (two statements in one `psql -c` form an implicit transaction and are refused): at the end of
   `sql/load.sql` (daily and backfill); in child L's loader once per run when it loaded at least one month (also on its
   failure paths). `index_live` writes never refresh.
4. Panels 3 and 5: their CTEs up to `s` / `pairs` become `s AS (SELECT * FROM taiex_ma5_case)` /
   `pairs AS (SELECT * FROM taiex_signal)`; in panel 5 the two later `FROM sig` (the `today` CTE and the final `SELECT`'s
   `今日` case) become `FROM pairs` (same rows and columns), and `WITH RECURSIVE` becomes `WITH`. Every other later CTE
   and the final `SELECT` are unchanged.

## Files

| File | Change |
|---|---|
| `sql/schema.sql`, `sql/roles.sql`, `sql/load.sql` | Change 1-3 |
| `dashboards/tw-stock-taiex.json` | panels 3 and 5 only (Change 4) |
| `stockdemo/index_history_load.sh` | the refresh (if child L has landed; otherwise child L carries it) |
| `tests/test_assets.py` | `:456,481,487`: assert the panels read the views, and move the `WITH RECURSIVE` / `lag(close,5)` checks to `sql/schema.sql` |
| `tests/test_sql.py` | `replace_scorecard_rows` refreshes both views after writing, **also when `rows` is empty** (`:468`); `constrained_ma5` for **panel 3 only**: replace `FROM taiex_ma5_case` with the view's defining SQL read from `sql/schema.sql`, then add the date range there as today — panel 4 keeps the helper unchanged (it still reads `index_bar`); `:1119` `DROP TABLE index_bar` → `DROP TABLE index_bar CASCADE`; new tests below |
| `CHANGELOG.md` | one line |

Any other existing test that needs a change: stop and report.

## Contract readers

| Contract | Readers and writers |
|---|---|
| `taiex_ma5_case`, `taiex_signal` (new) | writers: `schema.sql` (create), `load.sql` and child L's loader (refresh); readers: panels 3 and 5, `grafana_ro` |
| `index_bar` | writers: backfill/daily (`load.sql`), child L; all must refresh — no other writer exists (`pg_restore` rebuilds views itself) |
| panel 3/5 SQL text | `tests/test_assets.py:456,481,487`, `tests/test_sql.py:466,855-934` (F8) |
| `index_bar` drop | `tests/test_sql.py:1119` (views depend on it) |
| restore drill | `deploy.sh:202` reads `pg_tables`, unaffected by materialized views |

## What NOT to do

- No change to the formulas, thresholds, texts or any other panel; no change to `now-6M` (F4).
- No Python re-implementation of the recursion. No plain (blocking) `REFRESH`. No live cluster access.

## Tests (each by this name; real Postgres)

1. `test_panel3_numbers_identical_to_current_sql` — golden: fixtures of 0, 8, 60, 2,500 rows and a synthetic 7,300-row
   1999→ shape; the panel's output from the view equals today's SQL output (taken from `960e1d5c`), row for row.
2. `test_panel5_numbers_identical_to_current_sql` — same, including fewer than 9 and fewer than 15 rows (the seeds).
3. `test_views_refresh_after_daily_load` and `test_views_refresh_after_history_load` (also after a failed history run that loaded one month).
4. `test_refresh_concurrently_on_empty_and_full_table`.
4a. `test_refresh_does_not_block_open_reader`: a reader holds `SELECT … FROM taiex_signal` open in a transaction; the
   loader's refresh completes within 5 s and the reader then sees the old rows until it commits (kills the
   drop-`CONCURRENTLY` mutant, which blocks).
5. `test_grafana_ro_can_read_views_only`: select works; write and `REFRESH` are denied, run with
   `PGOPTIONS="-c default_transaction_read_only=off"` as `test_sql.py:541` does (positive control: `stockdemo` refreshes).
6. `test_panel_queries_fast_at_full_history`: all five panels at 7,300 rows (panels 1-2 with a 6-month time filter),
   `EXPLAIN (ANALYZE, FORMAT JSON)` planning + execution time, median of 5, each under 200 ms on m4.
7. Not a new test: the existing `test_dashboard_sql_against_postgres` (`test_sql.py:860-1000`) hand cases for panels 3, 4 and 5 keep passing with unchanged expected values.

## Acceptance

```yaml
must:
  - id: N-M1
    text: Panels 3 and 5 show exactly the numbers today's SQL gives, on any amount of history.
  - id: N-M2
    text: With the full history, the dashboard opens in under 2 seconds on the demo VM.
must_not:
  - id: N-N1
    text: A number in panel 3 or 5 differs from today's definition.   # tests 1, 2, 7; mutant: ma5 window 5 -> 6 in the view
  - id: N-N2
    text: A panel shows stale numbers after the daily or history load.   # test 3; mutants: drop the REFRESH in load.sql; drop it in the history loader
  - id: N-N3
    text: Grafana is blocked while the numbers refresh.   # tests 4, 4a; mutant: drop CONCURRENTLY
evidence:
  - id: N-E1
    proves: [N-M1, N-N1, N-N2, N-N3]
    kind: offline
    intent: "On my Mac, Claude shows that the two statistics panels give exactly the same numbers as today, now read from a table that is refreshed after each day's prices arrive without making the dashboard wait, and that they answer quickly even with 28 years of history."
    command: by Claude on m4 - make test-sql, python3 -m pytest -q tests/test_assets.py and make lint, shellcheck on the history loader, pre-fix red (tests 1-6 and 4a new; must_not tests fail on today's code or are stated invariants), the named mutants
  - id: N-E2
    proves: [N-M2]
    kind: live
    intent: "After the deploy, you open the dashboard yourself first: it loads in under 2 seconds with the full history, the price chart opens on recent months, and the two statistics panels look as before. Only then do we tell your friend it is ready."
    command: operator opens the dashboard on the demo VM and reports the page load time and each panel's query time from Grafana's query inspector (Claude has no read path to the VM's Grafana)
interface:
  - dashboards/tw-stock-taiex.json panels 3 and 5
  - materialized views taiex_ma5_case, taiex_signal
```

## Decisions

- Q1 (design): materialized views with a unique index and concurrent refresh — Neon's recommendation, and the proposal.
- Q2 (default K-line range): settled by F4 — already 6 months; nothing to change.
