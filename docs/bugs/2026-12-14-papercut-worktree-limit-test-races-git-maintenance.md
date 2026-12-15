# The worktree limit test sometimes fails: git deletes its folders

**Status:** LANDED in the same commit as this file (2026-12-14)
**Priority:** P3
**Introduced by:** 9be208c4
**Should have been caught by:** review
**Introducing change reviewed:** yes (Claude, at landing)
**Prior art:** none by name (`ls docs/bugs`, 2026-12-14); similarity search not available on this Mac

## Symptom

`test_read_side_never_creates_or_chmods` failed in 1 of 8 runs on m4 (2026-12-14): with 201 worktree entries `checkout_roots` gave a set where `None` (refuse) is expected. Luna saw it once too.

## Cause (proven on m4, git 2.56.1)

The product is right: 150 of 150 refusals when nothing touches the folder. The test's `git commit` starts git's automatic maintenance in the background. It removes worktree entries that point nowhere, and the test's entries are empty folders. At the test's speed they were deleted in 72 of 80 rounds, mostly just after the check; with `maintenance.auto=false` in 0 of 80.

## Fix

`_repo` in `scripts/tests/bin/test_papercut.py` turns `maintenance.auto` off in the scratch repository. Test only. 15 of 15 runs pass after it.
