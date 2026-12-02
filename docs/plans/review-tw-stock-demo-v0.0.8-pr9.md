# Blind diff review brief — tw-stock-demo v0.0.8 PR #9

**Status:** review brief, 2026-12-01
**Repo / branch:** `tw-stock-demo`, `v0.0.8` vs `main` (`990497f`), read only
**Intent approved:** operator, 2026-12-01
**Intent approval words:** "Neon for all (Recommended)" (Neon replaces Argon for PR reviews) and "do we need to unlock keychain in th session and have agy join force?" (unlocked so agy can review)
**Reviewer role:** blind, read-only; change no files

## What to review

`git diff main...HEAD` in this worktree (one commit, `17e9243`). Context: a Grafana dashboard of Taiwan stocks fed by a
daily exporter (Python, stdlib only) that writes CSVs loaded into Postgres with `sql/load.sql`. This change adds the
TAIEX index: TWSE `MI_5MINS_HIST` (daily OHLC per month, ROC dates like `115/11/02`, comma-separated numbers) and
`FMTQIK` (market shares, turnover in NT$, trades per day), merged by date into `index.csv` → table `index_bar`, and two
dashboard panels at the top. Default tickers grow from 5 to 10.

1. `stockdemo/parse.py` (`parse_taiex_hist`, `parse_fmtqik`), `stockdemo/export.py` (`_index_month`, `_dedupe_index`,
   `daily`, `backfill`), `stockdemo/config.py`.
2. `sql/schema.sql`, `sql/load.sql` (the `stage_index` block).
3. `dashboards/tw-stock-demo.json` (panels 8 and 9; every other panel moved down 12; panel 1 title).
4. `tests/` and `tests/fixtures/` (new fixtures captured from TWSE), `README.md`, `CHANGELOG.md`, docs.

## Files

| File | Change |
|---|---|
| everything in the diff | read only |
| `stockdemo/fetch.py`, `stockdemo/live.py`, `Makefile`, the CronJob/Job manifests that run the exporter | read only (callers and runners) |

## Questions

1. Correctness: any TWSE response shape (non-OK `stat`, missing `data`, `--` values, short rows, a future month, a day
   present in one report but not the other, the same day from two months) that crashes the exporter, changes its exit
   code, or writes a wrong or duplicate `index.csv` row? Does `load.sql` fail or lose data on reload?
2. Dashboard: does any panel query, unit, `gridPos` overlap or variable use break, or show index points as NT$?
3. Load on TWSE: is every TWSE request paced, and is the request count per daily run and per backfill bounded?
4. Tests: can any new test pass without the production change it covers? Do tests touch the network or a real database
   outside the `make test-sql` container? Which new behaviour has no test that would fail if it were removed?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should / nit), file:line,
problem, and a concrete fix. No praise.
