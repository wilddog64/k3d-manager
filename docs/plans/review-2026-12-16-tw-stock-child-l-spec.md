# Blind spec review — tw-stock-demo v0.0.21 child L, full TAIEX history (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`) and Fable, each blind. Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that loading the full public history of the TAIEX index onto the demo VM is correct, polite to the exchange, safe for existing data, and fully tested, before anything is built.

Review `docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md` against the tw-stock-demo repo at branch `v0.0.21`
(`/Users/cliang/src/gitrepo/personal/tw-stock-demo`, read-only). Its consumer is child K
(`docs/plans/tw-stock-demo-v0.0.21-child-k-live-kline-dashboard.md`, needs 240 trading days before the first drawn day).

Report, each with file:line and severity (blocker / should-fix / nit):
1. Correctness: month selection, "missing" rule, row validation, resume after a stopped run, newest-first order, the
   first-month boundary (1999-01-05), and whether existing `index_bar` rows can ever be changed.
2. Load on the exchange: request pace, failure stop, what happens at every deploy and every night once complete.
3. Security and least privilege: which container holds the database password, network egress, job limits.
4. Tests: does each must_not go red on today's code; can any test pass while the bug or feature is absent; flaky timing.
5. Contract readers: every reader and writer of `index_bar`, the kustomization, `jobs.yaml`, and child K's need.
6. Anything in Files, What NOT to do or the Acceptance intents that is wrong or missing.

End with a one-line verdict: ready / ready after fixes / not ready.

## Files

- `docs/plans/tw-stock-demo-v0.0.21-child-l-index-history.md`
