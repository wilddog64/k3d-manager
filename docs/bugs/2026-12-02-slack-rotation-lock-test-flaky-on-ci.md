# test_slack_rotation_lock_serializes_two_callers flakes on CI (two rotations instead of one)

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; test-only flake, the other run of the same commit passed)
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-02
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
