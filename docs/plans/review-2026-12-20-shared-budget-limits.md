# Neon review brief: shared-budget limits, rev 2

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review `docs/plans/shared-budget-limits.md` blind, as a spec reviewer. You have read-only access to this repository. The
adversary-checks files it names are not in this repository: mark claims about them "not checked". Do not change any
file. The operator's policy answers at the top are decided; do not reopen them. Give file:line evidence for:

1. Every fact in "Facts" that this repository can prove.
2. The lock: `fcntl.flock` and who inherits its file descriptor, a holder that is killed, children that outlive the
   wrapper, the process group and `run_limited`'s `setsid`, signals, `K3DM_TEST_LOCK_HELD` that leaks into a process
   which outlives the lock, and two callers that start at the same moment.
3. Callers: every place in this repository that runs the fast gate or a land test. Can a land or a push deadlock with
   the land lock or with its own parent? Does the wait break a timeout around it?
4. Bash 3.2 and bash 5, macOS and the Linux CI runner: does CI behave as before?
5. The session-start block: can any process text reach the output that may hold a secret, can the hook become slow or
   fail, and does the ancestor and session match work with real macOS `ps` output?
6. Each `must_not`: does a named test go red without the protection, and on the named mutant? Can every test run without
   touching the real state folder?
7. Agreement with `docs/plans/process-size-check.md` (child A) on the GitHub floor, exit 3 and the report.
8. Size: is this one dispatch or should it be split, and where?
9. Anything a worker would have to guess.

## Files

- `docs/plans/shared-budget-limits.md`

## Answer

Answer with **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
