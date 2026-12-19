# Neon blind re-check — t-rex A1b-2b-1 rev 10 (2026-12-19)

Reviewer: `gemini-4-neon-medium`, dispatch `review-trex-rev10-neon`, read only. Summary by Claude; every finding was taken in rev 11.

Verdicts: 2b-1a READY WITH FIXES, 2b-1b READY, 2b-1c READY. Rev 9 findings closed; the kill step is safe against a reused process group.

| # | Severity | Finding | Rev 11 |
|---|---|---|---|
| 1 | blocking | A changed handshake function breaks callers outside the files table | New function beside the old one |
| 2 | blocking | The slow-hello test let R-a28 through and waited for something it cannot see | Two unit tests; a simpler integration test |
| 3 | blocking | The test for late commands passed because the process ends anyway | Unit test in a living process |
| 4 | should | The connection was not closed when only the writer is late | Closed on either wait |
| 5 | nit | Old lines | Corrected |
