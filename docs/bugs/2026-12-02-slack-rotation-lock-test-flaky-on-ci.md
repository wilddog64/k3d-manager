# test_slack_rotation_lock_serializes_two_callers flakes on CI (two rotations instead of one)

**Status:** VERIFIED — CI green on `92eb07fa` (test-python passed in push run 47466805566 and pull_request run 47466813973); was LANDED — test-only fix in `scripts/tests/hermes/test_slack_sensors.py`, same commit as this status (operator, 2026-12-05: "go with your recommendation for both"); Priority raised to P1 (blocked two release PRs); VERIFIED once CI is green
**Priority:** P1 (raised 2026-12-05: red on the v1.47.0 and v1.48.0 release PRs; test-only)
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Prior art:** none above threshold (Pass 1 exact slug: no match; grep for rotation_lock / serializes_two_callers in docs/bugs and docs/issues: none; Pass 2 not run)

## What happened

PR #168 (v1.47.0 release), head `410160bd`, 2026-12-02 13:06 UTC: one of the two `test-python` runs failed
(job 143479529251), the other passed on the same commit.

```
scripts/tests/hermes/test_slack_sensors.py:964
>       assert len(rotations) == 1 and len(results) == 2
E       assert (2 == 1)
FAILED scripts/tests/hermes/test_slack_sensors.py::test_slack_rotation_lock_serializes_two_callers
1 failed, 3288 passed, 9 skipped
```

Two threads call `sensors.slack_app_config(..., may_rotate=True)` at once; the test expects the rotation lock to let
only one call `tooling.tokens.rotate`. On that run both rotated. The release diff does not touch
`scripts/lib/hermes/` Slack sensor code or this test. Locally (m4-air, macOS) it passed 8/8 in a row.

Timing hooks in the test use 3 s waits (`Barrier(2).wait(timeout=3)`, `release.wait(3)`, `join(3)`); a slow shared
runner breaking the barrier, or the second caller re-checking expiry from the shared input instead of the store after
the first rotation, would both give two rotations. Not diagnosed.

## Fix options (for triage)

1. `/diagnose`: loop the test under CPU load until red, then decide test (timeouts, barrier) vs real lock gap (the
   in-lock re-check must read the rotated expiry from the store, not the caller's state dict).

## Recurrence — 2026-12-05 (v1.48.0 release PR #169)

Run 47463321177 (`pull_request`, head `d289aeb2`), `test-python`: same assert, `assert (2 == 1)` at
`scripts/tests/hermes/test_slack_sensors.py:964`, 1 failed / 3507 passed; the `push` run on the same sha passed.
Second release PR blocked by it, so it is no longer P3-harmless.

Hypothesis (Claude, from reading the code, not yet proven red): the test's `Barrier(2)` only synchronises the first
read of the access token (`SLACK_CONFIG_SERVICE`). `slack_app_config` (`scripts/lib/hermes/sensors.py:~146` then
`:196-216`) reads the refresh token right after, outside the barrier, and keeps it as `refresh_before_lock`. On a slow
runner thread 1 can lock, rotate and write the new pair before thread 2 reads its refresh token; thread 2 then
records the *new* refresh as `refresh_before_lock`, finds it unchanged inside the lock, and rotates again. The lock
itself is sound (flock on separate open file descriptions). Fix direction: barrier on the refresh-token read instead
(both callers hold the old pair before either locks); prove red by delaying thread 2 between the two reads.

## Fix (Claude, 2026-12-05)

Proved: a probe that makes thread 2 read the refresh token only after thread 1 wrote `new-refresh` fails with the
exact CI assert, `assert (2 == 1)`, 3/3 on the pre-fix test and code. Fix, test-only: the barrier now waits after
each thread's first **refresh-token** read, so both callers hold the old pair before either locks; and main waits up
to 0.5 s (`overlapped`) before releasing the first rotation, so a missing lock lets the second caller rotate
concurrently and fail. Verify (m4, Python 3.13.6): 50/50 repeats; thread 2 slowed 0.5 s after the barrier still
passes; mutant flock removed → red 5/5 (old test: 2/5); mutant in-lock recheck disabled → red 5/5; whole file
97 passed; pyflakes clean.
