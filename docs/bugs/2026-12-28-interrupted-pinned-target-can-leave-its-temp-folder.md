# An interrupted appsets-reapply or platform-ops can leave its temporary folder

**Status:** OPEN — captured 2026-12-28
**Priority:** P3
**Introduced by:** 9c28e8d1
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-28
**Prior art:** none — names searched for cleanup, trap and appsets; the content search gave no result

## What happened

CI on `2d7b86bd` (run 52419556004, shard 1, Linux): `HD-E2 an interrupted appsets-reapply leaves no private ref and no folder` failed at line 169
of `scripts/tests/bin/hub_deploy_pinned_targets.bats`. That line checks that the temporary folder is empty; the check of the private ref
before it passed. CI on the commit before (`dcf1c9b6`) was green, and `2d7b86bd` changed documents only. So the failure depends on timing.

## Probable cause (read from the code, not proven)

`_cleanup` in the `Makefile` (lines 625 and 1619) starts with `trap - EXIT INT TERM HUP`: from then on a second signal ends the shell at once.
On an interrupt the shell can get two: one from the caller, one from `make`, which passes the signal on to its children. A second one that comes
after `update-ref -d` and before `rm -rf` is done leaves the folder. The folder holds a copy of the public code, no secret.

## Proposed fix

Ignore the signals during the cleanup: `trap - EXIT; trap '' INT TERM HUP`. Both targets.
Proof: a test that sends a second TERM while the cleanup runs (a stub `rm` that waits); red before the fix, green after it.

## Workaround

Delete `k3dm-appsets.*` or the platform-ops folder in the temporary directory by hand.

## Recurrence 2026-12-29

CI, pull request 179, commit `95a89561`, shard 1: `HD-E2 an interrupted appsets-reapply leaves no private ref and no folder` failed in one of two runs of the same commit; the other run passed.
