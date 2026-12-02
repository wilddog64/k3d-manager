# tw-stock-demo v0.0.6 B — test gates that cannot pass silently: lint needs pyflakes, promtool can be required, MA20/MA60 are tested

**Status:** VERIFIED — tw-stock-demo@760f1813 (land 2026-12-01; offline verified by Claude: lint red on pre-B base without and with pyflakes, REQUIRE_PROMTOOL red on pre-B base, 7/7 MA window mutants killed, make test-all green in the pyflakes 3.2.0 venv; ladder mark offline_tested; no live evidence by design)
**Fixes:** P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-lint-passes-without-pyflakes.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-lint-passes-without-pyflakes.md),
P3 [`docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-query-tests-skip-silently-without-tools.md`](../tw-stock-demo/bugs/2026-11-30-tw-stock-demo-query-tests-skip-silently-without-tools.md),
P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-test-sql-never-fills-ma20-ma60.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-test-sql-never-fills-ma20-ma60.md).
Triage: operator 2026-12-01 "As proposed" (v0.0.6 dispatch B).
**Intent approved:** operator, 2026-12-01
**Approval:** operator 2026-12-01 — "go ahead to start and complete review and intents".
Everything the worker needs is in this file.
**Project / version:** OOB `tw-stock-demo`, `v0.0.6`
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.6` **after spec A
(`tw-stock-demo-v0.0.6a-runtime-and-dashboard.md`) has landed** (both edit `tests/test_sql.py` and `CHANGELOG.md`),
landed onto `v0.0.6`.
**Risk:** low. Makefile, two unused imports, two tests, docs. No runtime manifest, dashboard or SQL change.

## Why

1. `make lint` (`Makefile:4-5`) falls back to `py_compile` when pyflakes is missing, so on m4 (no pyflakes, 2026-12-01)
   it exits 0 while pyflakes 3.2.0 reports `tests/test_export.py:5:1: 'pytest' imported but unused` and
   `stockdemo/export.py:1:1: 'os' imported but unused` (Fable review of PR #6, `docs/issues/2026-12-01-tw-stock-demo-pr6-fable-review.md`).
2. `tests/test_promql.py:11-13` skips when `promtool` is absent and has no switch to make that a failure (`REQUIRE_PSQL`
   exists for the SQL tests, `tests/test_sql.py:15,88,130`). The repo has no CI, so a machine without promtool reports
   green while running none of the live-tile PromQL.
3. `test_dashboard_sql_against_postgres` (`tests/test_sql.py:125`) uses 13 rows for 2330, so MA20/MA60 are only ever
   asserted empty. Mutants `n >= 61`, `58 PRECEDING` on ma60 or `CASE WHEN n >= 20 THEN ma10` pass `make test-sql`
   (Fable review, finding 2). The deployed SQL is correct (checked live 2026-12-01: ma5 from row 5, ma60 from row 60).

## Change 1 — remove the unused imports

- `tests/test_export.py:5`: delete `import pytest` (nothing in the file uses it; confirm with pyflakes).
- `stockdemo/export.py:1`: drop `os` from `import argparse, csv, datetime as dt, os, sys, time, urllib.parse` (no `os.`
  use in the file). No other change to `stockdemo/`.

## Change 2 — `make lint` fails without pyflakes (`Makefile`)

`lint:` becomes: if `python3 -m pyflakes --version` succeeds, run `python3 -m pyflakes stockdemo tests`; otherwise print
`make lint: pyflakes is not installed (python3 -m pip install pyflakes==3.2.0)` to stderr and exit 1. No `py_compile`
fallback.

## Change 3 — `REQUIRE_PROMTOOL=1` and `make test-all`

- `tests/test_promql.py` (`:11-13`): when `promtool` is not on PATH and `os.environ.get("REQUIRE_PROMTOOL") == "1"`,
  `pytest.fail("REQUIRE_PROMTOOL=1 but promtool not installed")`; otherwise skip as today.
- `Makefile`: add `test-all` (and to `.PHONY`): runs
  first `$(MAKE) lint` (cheapest), then `REQUIRE_PROMTOOL=1 python3 -m pytest -q -rs tests`, then `$(MAKE) test-sql`,
  one recipe line each, stopping at the first failure.

## Change 4 — MA20/MA60 tested on real windows (`tests/test_sql.py`)

In `test_dashboard_sql_against_postgres`, keep every existing assertion and add a long-history case:
- Insert 65 `daily_bar` rows for code `2454` on consecutive weekdays from `2026-06-01` with exactly
  `closes = [100 + (i * 7) % 13 + i // 4 for i in range(65)]` (integers), open = close, high = close + 2,
  low = close - 1, volume/value/trades any positive integers, source `twse`.
- Take the K-line SQL from the dashboard, not from `sql_queries` (the loop at `:143-150` has already replaced it with the
  `'2330'` text): `next(p for p in panels if p.get("type") == "candlestick")["targets"][0]["rawSql"].replace("${code:sqlstring}", "'2454'")`,
  then `assert "$" not in` it (it has no `$__timeFilter`). Do not derive it by replacing `'2330'`.
- Compare each MA cell with an independent average computed in Python from `closes` using a tolerance:
  `abs(Decimal(cell) - expected) < Decimal("0.000001")`. Exact equality is wrong here: Postgres `avg(numeric)` prints 16
  decimal places (row 60 ma60 = `112.8666666666666667`) while `Decimal` division gives 28 digits (Fable, measured in the
  pinned image). The smallest mutant difference is about 0.1, so the tolerance loses nothing. Assert:
  ma20 is empty on rows 1-19, equals avg(closes[0:20]) on row 20 and avg(closes[1:21]) on row 21; ma60 is empty on
  rows 1-59, equals avg(closes[0:60]) on row 60 and avg(closes[1:61]) on row 61; ma10 on row 20 equals avg(closes[10:20])
  and ma5 on row 20 equals avg(closes[15:20]). Row count 65.
- 2454 has no ticker row and no other effect on the existing 2330 assertions (each query filters by code).

## Change 5 — docs

- `docs/development.md:6`: replace with `make lint     # pyflakes (required; fails if not installed)` and add after it
  `make test-all # tests with REQUIRE_PROMTOOL=1, lint, then make test-sql (docker)`.
- `docs/development.md` table: the `test_promql.py` row appends "; `REQUIRE_PROMTOOL=1` makes a missing promtool a
  failure"; the `test_sql.py` row appends "; MA windows checked on 65 rows".
- `CHANGELOG.md` `## v0.0.6 (unreleased)` (created by spec A): add a second bullet "`make lint` requires pyflakes;
  `make test-all` runs every gate with promtool and Postgres required; MA20/MA60 tested on full windows."
- `README.md` is out of scope (it mentions `make test` only).

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change `dashboards/`, `deploy/`, `sql/`, or any production logic in `stockdemo/` (only the `os` import).
- Do not change or weaken any existing assertion; do not relax the 2330 13-row expectations.
- Do not make plain `make test` fail when promtool or Postgres is missing (only `REQUIRE_*` / `test-all` do).
- Do not install pyflakes from the Makefile or add a network step to `lint`.
- No network in tests. Do not commit; Claude commits and lands.

## Files

| File | Change |
|---|---|
| `tests/test_export.py` | `:5` unused import removed (Change 1) |
| `stockdemo/export.py` | `:1` `os` removed from the import line (Change 1) |
| `Makefile` | `lint` without fallback; `test-all` (Changes 2, 3) |
| `tests/test_promql.py` | `REQUIRE_PROMTOOL` (Change 3) |
| `tests/test_sql.py` | 2454 long-window case (Change 4) |
| `docs/development.md` | lint, test-all, table rows (Change 5) |
| `CHANGELOG.md` | v0.0.6 line (Change 5) |

## Contract readers

Grep of tw-stock-demo at `de51e5c` for `lint`, `pyflakes`, `py_compile`, `REQUIRE_`, `promtool`, `test-sql`, and of
k3d-manager `scripts/`, `bin/`, `Makefile` for `tw-stock-demo` make targets, 2026-12-01:

- **`make lint` (writer `Makefile:4-5`):** readers `docs/development.md:6` (edited); Claude's land gate. k3d-manager: none.
- **`REQUIRE_PROMTOOL` (new env var):** reader `tests/test_promql.py` (edited); writer `Makefile` `test-all` (new). No
  existing reader.
- **`make test-sql`:** also read by `docs/operations.md:50` (unchanged, still true).
- **`REQUIRE_PSQL`:** unchanged (readers `tests/test_sql.py:15,88,91,130`; writer `Makefile:9`).
- **K-line SQL:** read-only in the test; writer `dashboards/tw-stock-demo.json` unchanged.

## Acceptance

```yaml
must:
  - id: V6B-M1
    text: pyflakes reports nothing on stockdemo and tests (the two unused imports are gone; no behaviour change)
  - id: V6B-M2
    text: make lint exits non-zero with an install hint when pyflakes is missing, and runs pyflakes when it is present
  - id: V6B-M3
    text: with REQUIRE_PROMTOOL=1 and no promtool on PATH, test_promql fails; without the variable it still skips; make test-all runs tests with REQUIRE_PROMTOOL=1, lint and test-sql
  - id: V6B-M4
    text: make test-sql checks ma20 and ma60 null-then-correct (within 0.000001 of an independent average) on a 65-row history (rows 19/20/21 and 59/60/61) plus ma10/ma5 on row 20, against independent averages; all existing assertions unchanged
must_not:
  - id: V6B-N1
    text: make lint exits 0 on a machine without pyflakes (red on the pre-B base — de51e5c plus spec A, which touches neither Makefile nor test_promql.py — on m4)
  - id: V6B-N2
    text: REQUIRE_PROMTOOL=1 with promtool absent passes (red on the pre-B base — it skips)
  - id: V6B-N3
    text: a K-line SQL with a wrong long window (n >= 61, 58 or 60 PRECEDING on ma60, 18 or 20 PRECEDING on ma20, n >= 19, CASE WHEN n >= 20 THEN ma10) passes make test-sql (invariant guard; the de51e5c SQL is correct, so this is shown by mutants, not by red on pre-fix)
evidence:
  - id: V6B-E1
    proves: [V6B-M1, V6B-M2, V6B-N1]
    kind: offline
    command: >-
      Claude on m4: make lint without pyflakes installed exits non-zero with the hint (and exits 0 on the pre-B base —
      red on pre-fix); then in a throwaway venv (python3 -m venv; pip install pyflakes==3.2.0 pytest pyyaml; activated so
      python3 resolves to it), make lint exits 0 on the change and exits 1 on the pre-B base naming both imports. make
      test green. The lint fail path is checked by hand, not by an automated test (low risk, accepted)
    intent: >-
      Lint can no longer report clean when its checker is missing, and the two unused imports it would have found are
      removed.
  - id: V6B-E2
    proves: [V6B-M3, V6B-N2]
    kind: offline
    command: >-
      Claude on m4 with promtool removed from PATH (env PATH="$(printf %s "$PATH" | tr ':' '\n' | grep -vx
      "$HOME/.local/bin" | paste -sd: -)" REQUIRE_PROMTOOL=1 python3 -m pytest -q tests/test_promql.py): fails with the
      message (skips on the pre-B base — red on pre-fix); without the variable it skips; with promtool on PATH it passes
      (python3 -m pytest -v tests/test_promql.py shows PASSED). In the E1 venv, make test-all runs all three stages and
      the -rs list has no promtool skip line. The REQUIRE_PROMTOOL fail path is checked by hand (accepted)
    intent: >-
      There is one command that runs every test gate and fails if the PromQL checker is missing, instead of quietly
      skipping those tests.
  - id: V6B-E3
    proves: [V6B-M4, V6B-N3]
    kind: offline
    command: >-
      make test-sql (docker, REQUIRE_PSQL=1) green. Mutants on panel 1's SQL in a scratch copy of the repo (the test
      reads root/dashboards/tw-stock-demo.json and make test-sql mounts $(CURDIR)), each making make test-sql fail:
      n >= 61 for ma60; 58 and 60 PRECEDING for ma60; 18 and 20 PRECEDING for ma20; n >= 19 for ma20;
      CASE WHEN n >= 20 THEN ma10 END AS ma20. The existing 2330 assertions still pass unchanged
    intent: >-
      The Postgres test now catches a wrong 20-day or 60-day moving average, not only a wrong 5- or 10-day one.
interface:
  - Makefile targets lint (pyflakes required) and test-all; env REQUIRE_PROMTOOL=1 read by tests/test_promql.py
```

No live evidence: nothing deployed changes.

## Land gate (Claude, m4)

The E1 venv (pyflakes==3.2.0, pytest, pyyaml) is used for the land gate: `make test-all` inside it. m4's global Python
gets no pyflakes install.

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` result (say whether pyflakes is
installed in your sandbox), `make test-sql` if docker is available (say if it is not). No network in tests. Do not
commit; list the changed files in your last message.

## Review dispositions (Fable blind review, rev 1 → rev 2, 2026-12-01)

1. Blocker, exact Decimal equality on ma60 fails against correct SQL (16 vs 28 digits, measured in the pinned image):
   **tolerance 0.000001** in Change 4, M4, E3.
2. Fixture formula ambiguous (float `i / 4`, start index): **exact integer list** and the other columns stated.
3. Mutant coverage OK; **added** 60 PRECEDING and 20 PRECEDING to N3/E3.
4. Original K-line SQL no longer in `sql_queries`: **take it from `panels`**, exact expression given.
5. `test-all` cannot go green on m4 without pyflakes: **venv contents stated** in E1/E2 and a Land gate section; lint
   first in `test-all`.
6. Makefile otherwise fine; **E2 says** "no promtool skip line" plus a `-v` run.
7. PATH command **given** in E2.
8. Redness **restated** against the pre-B base; scratch copy of the **repo**, not the dashboard.
9. CHANGELOG **second bullet**; branch `v0.0.6` is created by Claude before A (already in the header).
10. `docs/development.md:6`; **added** reader `docs/operations.md:50`; README out of scope.
11. Intent line pending operator approval; fail paths by hand, **stated** as accepted.
