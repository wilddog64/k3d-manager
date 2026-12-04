# tw-stock-demo PR #16 (v0.0.14 scorecard) — blind Neon reviews and dispositions

**Date:** 2026-12-04
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/16 (head `c30a056`)
**Reviews:** `tsd-pr16-neon-review` (gemini-4-neon-high, on `e736a48`, NEEDS FIXES), then `tsd-pr16-delta-neon`
(gemini-4-neon-medium, on `c30a056`, APPROVE WITH NITS). Spec review of the fix child: `tsd-v0014a-spec-neon` (APPROVE WITH NITS).

## Full review on e736a48

| # | Finding | Disposition |
|---|---|---|
| 1 | Flat-next-close, RSI 0/0 and oversold-cutoff rules have no failing test (mutants survive) | Confirmed by Claude (4 mutants green on `e736a48`); fixed in v0.0.14a `c30a056`, 11 mutants red |
| 2 | `docs/data-model.md` table pipe and section order | Fixed in v0.0.14a |
| 3 | RSI 100 → 50 mutant survives | Not taken: equivalent on the panel output (100 and 50 both read 中性; `ag`/`al` unchanged). Neon's spec review agreed |
| 4 | JSON indentation, unused SQL columns | Not taken: cosmetic; changing the SQL would reopen its verification |
| 5 | `byName` matcher; literal row-4 assert; `getcontext()` at import | First two fixed in v0.0.14a; the third left as test hygiene |

## Delta review on c30a056

| # | Nit | Disposition |
|---|---|---|
| 1 | Double blank line at `docs/data-model.md:68-69` | Answered, not fixed: cosmetic. Rides with the next tw-stock-demo change |
| 2 | The plateau literal asserts the reference, not `actual` | Answered: `compare_scorecard` asserts `actual == reference` cell by cell first, so the SQL is pinned. Tidy with the next change |
| 3 | Duplicate `rows = scorecard_fixture()` at `tests/test_sql.py:158` | Answered, not fixed: no behaviour change. Tidy with the next change |

Verification of `c30a056` (Claude, outside the sandbox):
- `make test-all` passed: lint, 53 unit tests and 5 Docker SQL tests.
- The dashboard and SQL are byte-identical to `e736a48`.
- All 11 Acceptance mutants went red.
- Earlier, on `e736a48`: N1–N6 (7 mutants) red, and Claude's independent Fraction implementation matched the panel on
  226 cases.
