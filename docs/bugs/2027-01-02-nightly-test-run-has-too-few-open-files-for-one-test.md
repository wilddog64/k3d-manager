# The nightly test run has too few open files for one test

**Status:** OPEN — captured 2027-01-02
**Priority:** P3 (proposed; only the nightly run, but its warning mail repeats and hides a real failure)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2027-01-02
**Prior art:** `docs/bugs/2026-12-23-papercut-pull-test-stops-its-helper-too-early.md`, `docs/bugs/2026-12-26-console-gate-split-replies-test-fails-on-a-busy-mac.md` (by hand) — the two other tests that are red in the same runs, other causes; for this test nothing found; `make find-similar-docs` not run

## What happened

The warning `OfflineSuiteFailing` is active since 2026-12-30 and repeats in the mailbox. The nightly `make test-all` on the hub (`com.k3d-manager.test-metrics`) had 3 red of 11,606 tests on 2027-01-02. One of them, `test_remote_test_host.py::test_two_at_once`, is red in each of the last four runs in the log, with `OSError: [Errno 24] Too many open files`. CI is green with the same test.

## Cause

`launchctl limit maxfiles` on the hub gives 256 as the soft limit (read 2027-01-02); a job of launchd starts with it. The template `scripts/etc/launchd/com.k3d-manager.test-metrics.plist.tmpl` sets no own limit. The test starts 20 times 10 processes and keeps their pipes. That these pipes reach the limit is concluded, not measured.

## Direction, not decided

Either the job gets a higher `SoftResourceLimits` / `NumberOfFiles`, or the test closes its pipes after each round. The second also helps every other small limit. The two other red tests fail by chance on a busy computer and keep the warning alive too, so all three belong in one batch.
