# tw-stock-demo PR #6 (v0.0.5) — Fable blind review

**Date:** 2026-12-01 · **Reviewer:** Fable (blind, read-only) · **Head:** `585ca91` · **Verdict:** APPROVE WITH NITS

Diff `origin/main...v0.0.5` (3 commits: `1b0082b` 11-month backfill, `5103ff4` dashboard polish, `585ca91` backfill
`backoffLimit: 0`). Commands: `make test` 31 passed / 3 skipped; `make lint` exit 0 via the `py_compile` fallback;
`pyflakes` 3.2.0 in pinned `python:3.13-slim` exit 1; `make test-sql` 3 passed / 0 skipped; ad-hoc MA check in pinned
`postgres:17-alpine` (70 bars × 2 codes vs an independent `LIMIT N` average): 0 mismatches; `kubectl kustomize .` renders.

## Findings

1. **should-fix** — `make lint` is clean only because pyflakes is absent on m4: `tests/test_export.py:5` adds an unused
   `import pytest` (new); `stockdemo/export.py:1` unused `os` (pre-existing).
2. **should-fix** — `tests/test_sql.py:195` uses a 13-row fixture, so MA20/MA60 never become non-null in Postgres; a
   `n >= 61` or `58 PRECEDING` mutant passes `make test-sql` and is caught only by the exact-string pin in
   `tests/test_assets.py`.
3. **nit** — neutral colour maps exact `0` only; ±0.004 renders "0.00%" in red/green (`dashboards/tw-stock-demo.json:351`).
4. **nit** — backfill month list uses the pod's UTC date (`stockdemo/export.py:62`, pre-existing); `tests/test_export.py:72`
   mirrors the algorithm and would pass on main.
5. **nit** — `docs/operations.md:9` does not say the deployed Job passes `--months 11`.
6. **nit** — PR body test counts out of date (head gives 31 / 3). Fixed in the PR body by Claude.

## Checked and correct

K-line SQL (first MA value at bars 5/10/20/60, 9 columns, deterministic `row_number()` on the `(code, trade_date)` key);
all Postgres targets `rawQuery`/`format: table`; `unit: locale` only on Volume and net flows; Job manifest (`--months "11"`
string, `backoffLimit: 0`, hooks, pins, securityContext unchanged); ConfigMap name/key unchanged; docs match code.

## Disposition

Operator merged PR #6 (`de51e5c`, 2026-12-01) without fixes; findings 1–2 captured as P3: `docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-lint-passes-without-pyflakes.md`, `docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-test-sql-never-fills-ma20-ma60.md`. Nits 3–5 left for v0.0.6 grooming.
