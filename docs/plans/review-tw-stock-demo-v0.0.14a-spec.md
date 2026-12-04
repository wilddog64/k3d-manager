# Blind spec review brief — tw-stock-demo v0.0.14a (PR #16 review test fixes)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; low risk, Neon alone)
**Repo / branch:** k3d-manager `k3d-manager-v1.48.0` (spec), tw-stock-demo `v0.0.14` @ `e736a48` (code), read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "please don't allow merge until review complete" (fix the PR #16 review findings before merge; the spec's E1 intent goes to the operator in parallel)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.14a-review-fixes.md`; tw-stock-demo `tests/test_sql.py`, `tests/test_assets.py`, `dashboards/tw-stock-taiex.json`, `docs/data-model.md` at `e736a48` (checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo`) | read only |

## Questions

1. Will each new case (`plateau`, `all_flat`, `decline`) make its named mutant red? Work the numbers through the SQL:
   KD, RSI and the baseline.
2. The spec says the RSI 100 → 50 mutant is equivalent on the output. Is it? If not, give a case that tells them apart.
3. Is any other rule in panel 5's SQL still untestable after these cases? Name one more mutant that survives, if any.
4. Are the Files, What NOT to do and Acceptance complete and consistent?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
