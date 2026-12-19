# Neon blind review — t-rex A1b-2b-1 rev 9 (2026-12-19)

Reviewer: `gemini-4-neon-medium`, dispatch `review-trex-rev9-neon`, read only. Summary by Claude; every finding was taken in rev 10.

Verdicts: 2b-1a NOT READY, 2b-1b and 2b-1c READY WITH FIXES.

| # | Severity | Finding | Rev 10 |
|---|---|---|---|
| 1 | blocking | `kill_remaining` could signal a reused process group: reap and status, and check and kill, were separate steps | Both under `pane.state`; test, R-a33 |
| 2 | blocking | Command threads can still send after the deadline | The connection is closed at the deadline; test, R-a32 |
| 3 | blocking | A slow hello still outlasts a short bound; the test missed R-a28 and slept | `stop` ends the accept thread's waits; stronger test, R-a34 |
| 4 | blocking | The expiry test did not cover `bye` | Two cases |
| 5 | blocking | 2b-1b used a function that only 2b-1c adds | Introduced in 2b-1b |
| 6 | blocking | Old 60 s text; a full queue was not proven | Text corrected; waits until the server takes no more requests |
| 7-12 | should | Test details (screen arrives, `expire()`, process alive before, wake without tick, `reader_done`, `creating` alone) | All in the test lists, R-a31 |
| 13 | should | Old text in conflict | Corrected in place |

Confirmed: `admit` is free of deadlock; Astra's B1, B2, S1 and S2 are closed.
