# tw-stock-demo `make test-sql` never makes MA20 or MA60 non-null, so a wrong window passes

**Status:** VERIFIED — tw-stock-demo v0.0.6 (merge 1e06eaa8, landed 760f1813; offline verified by Claude, ladder mark offline_tested; test-only change, no live evidence by design)
**Priority:** P3 (proposed; Argon classifies)
**Introduced by:** tw-stock-demo `5103ff4`
**Should have been caught by:** review
**Introducing change reviewed:** yes (Fable)
**Triage:** patch → tw-stock-demo v0.0.6, dispatch B (test gates) — operator, 2026-12-01 ("As proposed")
**Branch:** tw-stock-demo `v0.0.6`
**Prior art:** none above threshold (ls of docs/tw-stock-demo/bugs/) — none

## What happened

Fable blind review of PR #6 (`docs/issues/2026-12-01-tw-stock-demo-pr6-fable-review.md`, finding 2), 2026-12-01: the
K-line Postgres test (`tests/test_sql.py:195`) uses 13 rows, so it only asserts MA20/MA60 are empty. Mutants such as
`n >= 61`, `58 PRECEDING` on ma60 or `CASE WHEN n >= 20 THEN ma10` pass `make test-sql`; only the exact-string SQL pin in
`tests/test_assets.py` catches them, and that pin changes with any SQL edit. The deployed SQL itself was checked correct
(70 bars × 2 codes, 0 mismatches against an independent average).

## Fix options (for triage)

A fixture of at least 61 rows asserting rows 19/20 and 59/60 go from null to the independent average.
