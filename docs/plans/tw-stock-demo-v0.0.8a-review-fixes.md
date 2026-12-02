# tw-stock-demo v0.0.8a — PR #9 review fixes: run the TAIEX panel SQL, pin COALESCE and panel 9 colours

**Status:** LANDED — tw-stock-demo@e1770a16 (auto: land 2026-12-01; verify pending); Neon review APPROVE WITH NITS (3 nits applied)
**Parent:** [`tw-stock-demo-v0.0.8-taiex-kline.md`](tw-stock-demo-v0.0.8-taiex-kline.md) (landed `17e9243` on `v0.0.8`). Everything you need is in this file.
**Source:** [`docs/issues/2026-12-01-tw-stock-demo-pr9-neon-review.md`](../issues/2026-12-01-tw-stock-demo-pr9-neon-review.md) findings 1, 2, 3, 7, 8
**Approval:** operator, 2026-12-01 — "so we do (b) and fix P3 at v0.0.9?" (test fixes before the PR #9 merge; finding 4 goes to v0.0.9)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.8` (`17e9243`)
**Risk:** low (tests only; no production file changes)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-01
**Intent approved:** operator, 2026-12-01
**Intent approval words:** "approved" (rev 2 intent E1 as shown ~20:45 PST)

## Changes (tests only)

1. **`tests/test_sql.py::test_dashboard_sql_against_postgres`** (finding 1). Add two entries to `sql_queries`:
   `"taiex"` = the `rawSql` of the panel with `id == 8`, `"taiex_turnover"` = the `rawSql` of the panel with `id == 9`
   (look panels up by id, as the existing `"kline"` entry does). They go through the same substitution loop. After the
   existing `daily_bar` / `ticker` / `valuation` inserts, insert into `index_bar`
   (`code,trade_date,open,high,low,close,volume,value,trades,source`):

   | trade_date | open | high | low | close | volume | value | trades |
   |---|---|---|---|---|---|---|---|
   | 2026-11-03 | 100 | 112 | 99 | 110 | 1 | 800000000000 | 1 |
   | 2026-11-04 | 110 | 111 | 99 | 100 | 1 | 500000000000 | 1 |
   | 2026-11-05 | 100 | 101 | 99 | 100 | 1 | 300000000000 | 1 |
   | 2026-11-06 | 100 | 106 | 99 | 105 | NULL | NULL | NULL |

   all with `code='TAIEX'`, `source='twse'`. Assert:
   - `taiex` returns exactly 4 rows, each with the same column count as `kline` rows (9), dates ascending, and the close
     column (`row[4]`) equal to `["110","100","100","105"]` (compare with `Decimal(row[4]) == Decimal(x)` so numeric
     formatting does not matter).
   - `taiex_turnover` returns exactly 4 rows `[time, up_value, down_value]`, in date order:
     11-03 up `8000`, down empty; 11-04 up empty, down `5000`; 11-05 (flat, `close >= open`) up `3000`, down empty;
     11-06 both empty (NULL value). Compare numbers with `Decimal(x) == Decimal("8000")` etc.; empty means `""` in psql
     `-At` output.
2. **`tests/test_sql.py::test_sql_upserts_are_idempotent`** (finding 2). At `:60-61`, select
   `(SELECT count(*) FROM index_bar),close,volume,value,trades` for `2026-11-27` and assert `"2,40150,200,2000000000,20"`.
3. **`tests/test_assets.py::test_dashboard_v008_taiex`** (finding 3). Add (`_overrides_by_name`, `:44`, maps each
   matcher name to its `properties` list; do not change the helper):
   `assert _overrides_by_name(panels[9]) == {"up_value": [{"id": "color", "value": {"mode": "fixed", "fixedColor": "red"}}], "down_value": [{"id": "color", "value": {"mode": "fixed", "fixedColor": "green"}}]}`
4. **`tests/test_export.py::test_daily_taiex_month_merge_and_failure`** (finding 7). Add a case where every
   `MI_5MINS_HIST` URL raises `OSError("offline")` (FMTQIK answers the 202611 fixture): `ex.daily(tmp_path, sleeper=…)`
   returns 0, `index.csv` is header-only, and `bars.csv` still has its data rows.
5. **`tests/test_parse.py::test_taiex_hist_and_fmtqik`** (finding 8). Remove its two local imports
   (`from datetime import date`, `from decimal import Decimal`); both are imported at module level (`tests/test_parse.py:1-2`).

## Files

| File | Change |
|---|---|
| `tests/test_sql.py` | two dashboard queries + `index_bar` seed + assertions; reload assertion widened |
| `tests/test_assets.py` | panel 9 overrides assertion |
| `tests/test_export.py` | MI_5MINS_HIST-fails case |
| `tests/test_parse.py` | drop two duplicate local imports |

## What NOT to do

- No change to `stockdemo/`, `sql/`, `dashboards/`, fixtures, docs or CHANGELOG. If a new test fails against the
  production code, stop and report it; do not "fix" production.
- Do not reformat `dashboards/tw-stock-demo.json` (finding 9 is deferred) and do not change `_dedupe_index` (finding 5
  rejected) or `_index_month` pacing (finding 6 deferred).
- No network; `make test-sql` runs Postgres in the pinned container only.

## Acceptance

```yaml
must:
  - id: M1
    text: "make test-sql executes the panel 8 and panel 9 SQL against Postgres and asserts their rows (4 TAIEX bars; turnover split up/down/flat/NULL)"
  - id: M2
    text: "the OHLC-only reload test asserts volume, value and trades are all kept"
  - id: M3
    text: "test_dashboard_v008_taiex asserts panel 9 colours up_value red and down_value green"
  - id: M4
    text: "daily() with MI_5MINS_HIST failing returns 0 with a header-only index.csv"
  - id: M5
    text: "test_taiex_hist_and_fmtqik has no local date/Decimal imports (module-level imports at tests/test_parse.py:1-2 are used)"
must_not:
  - id: N1
    text: "panel 8 or panel 9 SQL that errors or returns wrong rows passes make test-sql"
    red_on_prefix: "mutant on 17e9243: panel 9 rawSql 'close >= open' → 'close > open' in both dashboard and test_assets' expected string — old test-sql green, new red (11-05 flat row)"
  - id: N2
    text: "dropping COALESCE on volume alone, or on trades alone, in sql/load.sql passes the tests"
    red_on_prefix: "two mutants on 17e9243, one column each: old tests green, new reload assertion red"
  - id: N3
    text: "swapping panel 9's red/green overrides passes the tests"
    red_on_prefix: "mutant on 17e9243 swapping fixedColor values: old tests green, new assertion red"
  - id: N4
    text: "a TAIEX OHLC failure in daily() changes the exit code or leaves partial index rows"
    red_on_prefix: "invariant on 17e9243 (behaviour already correct); new case pins it — mutant in _index_month that returns turnover-only rows when ohlc is empty passes every pre-fix test and fails only the new case"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4]
    kind: offline
    intent: "the tests now catch a broken TAIEX panel query, a lost turnover column on reload and swapped up/down colours, each of which used to pass; the full gate (lint, unit tests, Postgres tests) stays green with no production change"
interface:
  - "make test-all (lint, REQUIRE_PROMTOOL=1 pytest, make test-sql in postgres:17-alpine@sha256:f9cf3e1f…)"
```

## Worker environment

- Repo tw-stock-demo, task branch from `v0.0.8`. No network. `make test` runs offline; `make test-sql` needs docker and
  may be unavailable in the sandbox — say so; Claude runs it.
