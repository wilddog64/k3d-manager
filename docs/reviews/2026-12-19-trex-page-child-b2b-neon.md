# Neon blind review — t-rex page child B2b, rev 1 (2026-12-19)

Reviewer: `gemini-4-neon-medium`, dispatch `review-trex-page-b2b-neon`, read only. Verdict: READY WITH FIXES, 6 findings marked blocking. Summary by Claude; all taken in rev 2.

| # | Severity | Finding | Rev 2 |
|---|---|---|---|
| 1 | blocking | A slow log in `_read_repo` would discard the repo's refs and CI; no retry while these are cached | Own step after the repo reads; BL-j |
| 2 | blocking | Job names are outside text and were not cleaned | `clean(name, 160)` |
| 3 | blocking | Mutants BL-a, BL-b, BL-g could stay green | Test 2 checks `clean_log` itself, fixed-length key, marker word |
| 4 | blocking | Failed review step and fields of the fixed sentences not defined | Table in change 5 |
| 5 | blocking | `version`/`slug` unchecked; file could be swapped between check and read | Plain path parts, `O_NOFOLLOW`, checks on the open file |
| 6 | blocking | An id that is no number makes `_ci` unknown | Guarded; `type(id) is int` |
| 7 | should | Private key without end line; other key kinds | First taken; others belong in `redact.py` |
| 8 | should | Counting and anchoring in `pick`; Go and jest | Defined; known limit |
| 9 | should | Old cache entries; `test_trex_steps.py` | Removed; default values |
