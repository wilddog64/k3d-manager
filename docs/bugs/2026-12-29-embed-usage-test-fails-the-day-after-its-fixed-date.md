# The embedding usage test fails from the day after its fixed date

**Status:** LANDED — `e2fc8c5d` on `k3d-manager-v1.52.0`, 2026-12-29 (Claude); 8 of 8 tests in the file pass on macOS, CI green on `7c28b998`, all jobs (run 52523464477)
**Fix commit:** e2fc8c5d
**Priority:** P2 (test only, but every CI run of the release branch is red)
**Introduced by:** `2b7e12bc`
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-12-20-trex-usage-test-fails-the-day-after-its-fixed-date.md (0.748) — read, same kind of fault in another test; docs/bugs/2026-12-17-legacy-open-history-test-date-bombed.md (0.701) — read, same kind

## What happened

`test_record_today_and_atomic_multi_process_additions` starts two processes that count with the real clock, then reads the
count of the fixed day 2026-12-28. From 2026-12-29 00:00 Pacific that day is empty: `assert 0 == 400`. Seen in CI run
52516187887 (`test-python`, commit `fce2dd30`) and on m4, 2026-12-29 04:42 PST (1 failed, 7 passed).

The counter itself is correct. No production code changed.

## Fix

The two processes get the same fixed time as the reader (`record` already takes `now`). Planted fault: a count that
overwrites instead of adding turns the test red. Made by Claude directly, as the correction of 2026-12-20 was.

## For triage

Third test of this kind in December 2026. Option: run the Python tests once with the clock some days ahead before a
release, so that such a test fails before its date and not after it.
