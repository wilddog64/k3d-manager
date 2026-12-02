# Blind spec review brief — tw-stock-demo v0.0.9a (PR #10 review fixes)

**Status:** review brief, 2026-12-02
**Repo / branch:** `tw-stock-demo`, `v0.0.9` (`cb0e274`), read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Let's do 0.0.9a first"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

The spec below (rev 1, inlined in full). The code it touches is in this worktree: `dashboards/tw-stock-demo.json`
(panel 10), `tests/test_assets.py` (`TREND_SQL`), `tests/test_sql.py` (`test_dashboard_sql_against_postgres`, trend part
from line 286), `tests/test_export.py` (`test_daily_taiex_month_merge_and_failure`, line 88), `stockdemo/export.py`
(`_index_month`, `daily`), `sql/schema.sql`. Read them; do not trust the spec's quotes.

## Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json`, `tests/test_assets.py`, `tests/test_sql.py`, `tests/test_export.py`, `stockdemo/export.py`, `sql/schema.sql` | read only |

## Questions

1. Does each new case prove what it claims? Check the LAG5 arithmetic (MA20 100.10 vs 100.00 five bars back vs 105.00
   six bars back) against the panel SQL's window and lag, and that the stray rows cannot break unrelated assertions.
2. Is each `must_not` red on cb0e274 as stated? Any case that would pass with the production change reverted?
3. Is the filter in Change 1 correct and complete (panel 11 reads `daily_bar` only)? Could the order assertion be
   flaky under Postgres collation for codes such as `2330`, `B25`, `UP`?
4. Anything to cut, or missing (a writer or reader of panel 10 not listed)?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.

---

## The spec (rev 1, inlined)

## tw-stock-demo v0.0.9a — PR #10 review fixes: keep index and stock data apart in the trend table, close three test gaps

**Status:** DRAFT rev 1 — awaiting Neon blind review and operator intent approval; not dispatched
**Parent:** [`tw-stock-demo-v0.0.9-ma20-trend.md`](tw-stock-demo-v0.0.9-ma20-trend.md) (landed `fe7eadc`) and [`tw-stock-demo-v0.0.9-taiex-parser-bad-row.md`](tw-stock-demo-v0.0.9-taiex-parser-bad-row.md) (landed `6195957`). Everything you need is in this file.
**Source:** Neon blind review of PR #10, 2026-12-02 (`tsd-v009-pr10-review`): findings 1, 2, 3, 4, 5. Claude confirmed findings 3 and 5 by mutants on the PR head `cb0e274` (each mutant passes every current test).
**Approval:** operator, 2026-12-02 — "Let's do 0.0.9a first" (fix before the PR #10 merge, as v0.0.8a did for PR #9)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.9` (`cb0e274`)
**Risk:** low. One `WHERE` clause on each side of a `UNION ALL` in panel 10; the rest is tests.
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-02

### Intent lines

1. **For:** the operator and the people given a hub Grafana login, plus anyone shown screenshots (as in the parent specs).
2. **Must never:** let index data leak into a stock's trend (or the reverse), or let the tests pass with the MA20 rule,
   the stock names or the TAIEX error log broken.
3. **Done when:** each of those breakages fails a test.

### Change 1 — panel 10 SQL (`dashboards/tw-stock-demo.json`) and its test copy (`tests/test_assets.py`)

In panel 10's `rawSql`, the first CTE today is:

```sql
WITH b AS (SELECT code, trade_date, close FROM daily_bar UNION ALL SELECT code, trade_date, close FROM index_bar), m AS (
```

Make it, matching how panels 8 and 9 read `index_bar` (`code = 'TAIEX'`):

```sql
WITH b AS (SELECT code, trade_date, close FROM daily_bar WHERE code <> 'TAIEX' UNION ALL SELECT code, trade_date, close FROM index_bar WHERE code = 'TAIEX'), m AS (
```

Make the identical change in `TREND_SQL` in `tests/test_assets.py` (line 5). Nothing else in the dashboard changes:
panel 11, panels 1-9, layout, mappings and formatting stay byte-identical (edit the string in place; do not reformat the
JSON file).

### Change 2 — trend cases (`tests/test_sql.py::test_dashboard_sql_against_postgres`)

1. **Lag case.** Add to `trend_cases` (line 287):
   `"LAG5": [100, 100, 100, 100, 200] + [100] * 24 + [102]` (30 closes). MA20 at the last bar is 100.10; five bars
   earlier it is 100.00 (rising); six bars earlier it is 105.00. With the 5-bar rule the signal is `偏多`; a 6-bar lag
   would give `整理`. Assert `trend_by_code["LAG5"][3:] == ["100.10", "均線上", "往上", "偏多"]`, and add `"LAG5":"偏多"` to
   the tile loop at line 327.
2. **Names.** Just before `trend_rows = query_rows(sql_queries["trend"])` (line 311), insert a ticker row
   `('UP', '上漲測試', 'tse')`. Assert `trend_by_code["UP"][0] == "UP 上漲測試"` and `trend_by_code["DN1"][0] == "DN1"`
   (no ticker row, bare code).
3. **Order.** Assert the stock rows after TAIEX are in code order:
   `codes = [r[0].split()[0] for r in trend_rows[1:]]` and `codes == sorted(codes)`.
4. **Index and stocks kept apart.** Also just before the trend query, insert one stray row into each table, dated after
   every other trend date: `daily_bar` `('TAIEX','2027-01-15',1,1,1,1,1,1,1,'twse')` and `index_bar`
   `('UP','2027-01-15',1,1,1,1,1,1,1,'twse')` (use the column lists the test already uses for those tables). The existing
   assertions must still hold: TAIEX's row has date `2026-12-31` and signal `偏多` (line 325), and UP's date is the last
   trend date (line 317).
5. **Tile substitution.** In the tile loop (line 328), add `assert "$" not in tile_sql` after the `replace`.

### Change 3 — TAIEX error log (`tests/test_export.py`)

Add `test_daily_taiex_unreadable_month_is_logged` beside `test_daily_taiex_month_merge_and_failure` (line 88), using
that test's setup (fixtures, fake `get_json` by URL, the same `daily` call and month) and `capsys`:

1. `MI_5MINS_HIST` returns the fixture with one extra unreadable row appended (`["合計"] + data[0][1:]`), `FMTQIK` the
   clean fixture: `index.csv` has the same rows as with the clean fixtures.
2. `MI_5MINS_HIST` returns the fixture with `data` replaced by `[["合計"] + data[0][1:], None]`: `daily` returns the same
   value as when `MI_5MINS_HIST` raises (`0`), `index.csv` is header-only, and stderr contains
   `TAIEX: all 2 rows unreadable` on a line starting `TAIEX 2026-11:`.
3. `FMTQIK` returns `data` = `[["合計"] + fmtqik_data[0][1:], None]`, `MI_5MINS_HIST` the clean fixture: `index.csv` has
   the TAIEX rows with empty `volume`, `value`, `trades`, and stderr contains `FMTQIK: all 2 rows unreadable` on a line
   starting `FMTQIK 2026-11:`.

### What NOT to do

- No change to `stockdemo/`, `sql/`, `deploy/`, fixtures, panel 11, panels 1-9, `README.md`, `docs/` or `CHANGELOG.md`.
  If a new test fails against the production code, stop and report it; do not change production beyond Change 1.
- Do not reformat `dashboards/tw-stock-demo.json`; change only the one string.
- Do not weaken or delete any existing assertion.
- No network; `make test-sql` runs Postgres in the pinned container only.

### Files

| File | Change |
|---|---|
| `dashboards/tw-stock-demo.json` | panel 10 `rawSql`, first CTE only (Change 1) |
| `tests/test_assets.py` | `TREND_SQL` constant, same edit (Change 1) |
| `tests/test_sql.py` | Change 2 |
| `tests/test_export.py` | Change 3 |

### Contract readers

- Panel 10 SQL: read by Grafana on the hub (datasource `grafana_ro`, read-only) and by `tests/test_assets.py`
  (`TREND_SQL` equality) and `tests/test_sql.py` (`sql_queries["trend"]`, run against Postgres). Output columns and order
  unchanged.
- `export._index_month` log lines (`stockdemo/export.py:35`, `:39`): read by the operator in the backfill and daily pod
  logs, and by parser spec E2. Unchanged; Change 3 only tests them.

### My fill-ins (beyond the operator's words; operator: keep or cut)

1. **The stray-row test uses a future date (2027-01-15)** so that a leak changes each code's latest row; a same-date
   leak would only show as a changed average, which is harder to assert exactly.
2. **Neon finding 1 is hardening, not a live bug:** on the hub, 2026-12-02, `daily_bar` has 0 TAIEX rows and the loader
   never writes one there. The filter costs one clause and matches panels 8 and 9.
3. **No CHANGELOG line from the worker;** Claude adds "trend table reads TAIEX only from index_bar" at merge if wanted.

### Acceptance

```yaml
must:
  - id: M1
    text: "a 30-bar series whose MA20 rises against 5 bars earlier but not against 6 bars earlier shows 偏多 in the table and the tile"
  - id: M2
    text: "a stock with a ticker name shows 'code name' and one without shows the bare code; stock rows after TAIEX are in code order"
  - id: M3
    text: "a TAIEX row in daily_bar and a stock-code row in index_bar do not change any trend row"
  - id: M4
    text: "daily() logs 'TAIEX <yyyy-mm>: TAIEX: all N rows unreadable' and 'FMTQIK <yyyy-mm>: FMTQIK: all N rows unreadable' for fully unreadable months, keeps good rows when one row is unreadable, and its return value is unchanged"
  - id: M5
    text: "the tile SQL has no unsubstituted $ after the code substitution; panels 1-9, panel 11, stockdemo/, sql/, deploy/ unchanged"
must_not:
  - id: N1
    text: "the MA20 direction compares with 6 bars earlier instead of 5 and the tests pass"
    red_on_prefix: "mutant lag(ma20, 5) → lag(ma20, 6) in panel 10 and TREND_SQL on cb0e274: every current test green (Claude, 2026-12-02); the new LAG5 case red"
  - id: N2
    text: "the ticker-name join is dropped from panel 10 and the tests pass"
    red_on_prefix: "mutant replacing the name CASE with s.code on cb0e274: current tests green (Claude, 2026-12-02); the new name assertion red"
  - id: N3
    text: "the secondary ORDER BY s.code is dropped and the tests pass"
    red_on_prefix: "mutant on cb0e274: current tests green (Claude, 2026-12-02); the new order assertion red (insert the stray rows and LAG5 so that more than two stock codes exist, as today)"
  - id: N4
    text: "index rows mix into a stock's trend, or stock rows into TAIEX's"
    red_on_prefix: "cb0e274 panel 10 has no filters: with the stray rows inserted, TAIEX's and UP's latest date become 2027-01-15, the line 317 and 325 assertions fail"
  - id: N5
    text: "a fully unreadable TWSE month stops appearing in the daily log and the tests pass"
    red_on_prefix: "invariant on cb0e274 (behaviour correct today); pinned by the new export test — lint-clean mutant replacing the TAIEX print in _index_month with `del e; ohlc=[]` passes make test-all on cb0e274 (Claude, 2026-12-02; removing the print alone fails pyflakes on unused `e`, which proves nothing) and fails only the new test"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4, N5]
    kind: offline
    command: "Claude on m4 in the pyflakes 3.2.0 venv: make test-all green; the five mutants above each green on cb0e274's tests and red on the new tests; git diff shows the one CTE string in the dashboard and TREND_SQL, panels 1-9 and 11 byte-identical, no change under stockdemo/ sql/ deploy/"
    intent: "The tests now fail if the MA20 direction looks back a different number of bars, the stock names or their order disappear from the trend table, a fully unreadable TWSE month stops appearing in the backfill log, or index data mixes into a stock's trend."
interface:
  - "dashboard panel 10 rawSql (first CTE); tests/test_assets.py TREND_SQL; make test-all (lint, pytest, make test-sql in postgres:17-alpine)"
```

### Worker environment

- Repo tw-stock-demo, task branch from `v0.0.9`. No network. `make lint` and `make test` run offline; `make test-sql`
  needs docker and may be unavailable in the sandbox: say so, and Claude runs it.

### Worker definition of done

- Changes 1-3 only, in the four files listed; `make lint` and `make test` green (and `make test-sql` if docker is
  available).
- Last message: the diff summary, the exact test commands and their pass/fail counts, and anything you could not run.
