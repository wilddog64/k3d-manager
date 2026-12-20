# The t-rex usage test fails from the day after its fixed date

**Status:** LANDED — t-rex@416a762b on `v0.0.2`, 2026-12-20 (Claude); GitHub green on later commits that contain it (runs 50629073133 and 50642651000, Linux and macOS)
**Priority:** P2 (it blocks the v1.51.0 pull request)
**Severity:** Low (test only)
**Introduced by:** `6ec5e81e`
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Prior art:** none by file name; find-similar-docs has no credential on m4

## What happened

`test_nothing_but_numbers_leaves_a_session` starts the real program, which counts answers since midnight. The answers in
the test are dated 2026-12-19, so from 2026-12-20 the program answered "no data" with no model name, and the check of the
label failed (GitHub jobs 156212695090 and 156212678096, `test-python`, 1 failed, 5,249 passed).

No text from a session came out: the check for the marker words passed. But with nothing counted, it checked an empty answer.

## Fix

The answers are dated now, and the test demands one row with the state `ok`, the label `other` and the summed output, so it
can no longer pass or fail on an empty answer. Mutant: passing the model name through unchanged turns it red.
Made by Claude directly, as a small correction on the open release pull request.
