# Blind diff review brief — tw-stock-demo v0.0.9 PR #10

**Status:** review brief, 2026-12-02
**Repo / branch:** `tw-stock-demo`, `v0.0.9` vs `main` (`c3c07968`), read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Let's get first dispatched and write spec for second. Be sure to have fable and neon review" (PR review by Neon, as for PR #9)
**Reviewer role:** blind, read-only; change no files

## What to review

`git diff main...HEAD` in this worktree (three commits). Context: a Grafana dashboard of Taiwan stocks and the TAIEX
index, fed by a daily exporter (Python, stdlib only) that writes CSVs loaded into Postgres (`daily_bar`, `index_bar`,
`ticker`). Viewers log in to Grafana; the datasource is a read-only Postgres role.

1. `dashboards/tw-stock-demo.json`: new panels 10 (table "均線趨勢 (MA20)", SQL over `daily_bar` UNION `index_bar`) and 11
   (stat tile for the selected `${code}`). Rule: MA20 = average of the last 20 closes; direction = MA20 vs MA20 five bars
   earlier; signal 偏多 when close > MA20 and MA20 rising, 偏空 when close < MA20 and MA20 falling, 整理 otherwise,
   資料不足 under 25 bars. Colours: 偏多 red, 偏空 green (Taiwan convention).
2. `stockdemo/parse.py`: new `_dated_rows`, used by `parse_taiex_hist` and `parse_fmtqik`. A row is unreadable if it is
   not a list, is empty, or its first cell is not a ROC date; unreadable rows are skipped; a month where every row is
   unreadable raises `ValueError` so `stockdemo/export.py::_index_month` logs it; `data: null` returns empty; non-list
   `data` raises.
3. `tests/test_assets.py`, `tests/test_sql.py`, `tests/test_parse.py`, `README.md`, `docs/data-model.md`, `CHANGELOG.md`.

## Files

| File | Change |
|---|---|
| everything in the diff | read only |
| `stockdemo/export.py`, `sql/schema.sql`, `sql/load.sql`, `Makefile` | read only (callers, schema, gate) |

## Questions

1. Correctness of the SQL: off-by-one in the 25-bar threshold, the 20-row window or the 5-bar lag; NULL handling for
   `ma20_prev`; a code present in `daily_bar` and `index_bar`; ties (`close = ma20`); ordering (TAIEX first); does the
   tile's `${code:sqlstring}` behave for every picker value?
2. Dashboard: `gridPos` overlap with panels 1-9, units on text columns, value mappings and colours, the stat tile's
   `reduceOptions` selecting the text field, descriptions stating the rule and "not investment advice".
3. Parser: any TWSE response shape that still drops good rows, now raises where it did not before without reason, or is
   silently lost; is `_index_month`'s log line still produced for a fully unreadable month?
4. Tests: can any new test pass without the production change it covers? Which new behaviour has no failing test if
   removed? Any test touching the network or a real database outside the `make test-sql` container?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, problem, and a concrete fix. No praise.
