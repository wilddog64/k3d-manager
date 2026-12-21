# Neon review brief: test lock on m4 (shared budget, part 1), rev 1

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review `docs/plans/shared-budget-limits-part-1-test-lock.md` as a spec reviewer. You have read-only access to this
repository. Do not change any file and do not read `docs/reviews/`. The operator's policy answers in
`docs/plans/shared-budget-limits.md` are decided. Only part 1 is under review. Give file:line evidence for:

1. Every row of "Facts".
2. The order of work in change 1: can two commands run at the same time, can a command start after a timeout, can a
   nested call wait for its parent, can a stale value pass? Think of a holder that ends between two steps.
3. Signals: wrapper, `run_limited`, `xargs`, `exec`, a Ctrl-C at the terminal and a `git push` that is stopped.
4. Change 3 in the real `land` code under `set -euo pipefail`, bash 3.2 and bash 5: exit codes, the pipe to `tee`, the
   log file, the ledger event, `K3DM_SKIP_FAST_GATE` and `--no-test`.
5. Which existing tests would break or touch the real lock folder?
6. Each `must_not`: is its test red without the protection and on its mutant? Can each test run on macOS and Linux CI?
7. Anything a worker would have to guess, and any part that is more than this goal needs.

## Files

- `docs/plans/shared-budget-limits-part-1-test-lock.md`

## Answer

Answer with **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
