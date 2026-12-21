# Neon review brief: turnover and tables on the live page (tw-stock-demo v0.0.21 child P)

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review `docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md` blind, as a spec reviewer. The code it changes is in `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21`; read it there. Do not change any file.

Check, with file:line evidence:

1. Every fact in "Facts" against the code.
2. "Change": can a worker build it exactly as written? Would the copied panels show wrong or misleading numbers next to a live K-line, for example the words 今日 or 今收 in tables 3 and 5 during trading hours?
3. Each `must_not` and each mutant: does the named test go red?
4. Existing tests that would break and are not listed (`tests/test_assets.py`, `tests/test_demo_host*.py`, `tests/test_live_dashboard.py`, `tests/test_sql.py`).
5. Phone width: do the four new panels stack in a sensible order below 768 px?
6. Anything a worker would have to guess.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md`

## Answer

Answer with **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
