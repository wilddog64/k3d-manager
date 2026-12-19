# Neon blind review — hub rollback `FETCH_HEAD` fix, rev 1 (2026-12-19)

Reviewer: `gemini-4-neon-medium`, dispatch `review-hub-rollback-neon`, read only. Summary by Claude; every finding was taken.

| # | Severity | Finding | Rev 2 |
|---|---|---|---|
| 1 | blocking | Test 2 is green on the current code: the newest tag's `old` is already B | Synthetic object with old A, new C |
| 2 | should | Test 3 catches mutant H-c only by its message on a fresh repo | Old local refs are put in place first |
| 3 | minor | The warning text also names the tag (`hub_promote.bats:888`) | "Error and warning messages" |
| 4 | minor | The wrapper would break the helper `_rollback_to` | Wrapper only around the command |
| note | out of scope | `Makefile:572` and `:1528` read `FETCH_HEAD` as well | Own bug doc |

Confirmed by the reviewer: order, pruning and zero tags behave; a promotion during the run, or two rollbacks at once, stop without a change; the new
refs collide with nothing and are not pushed.
