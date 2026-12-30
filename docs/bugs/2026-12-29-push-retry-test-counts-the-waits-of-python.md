# The push retry test fails when Python itself waits for a child process

**Status:** LANDED — `7e89fe52` on `k3d-manager-v1.52.1`, 2026-12-30 (Claude; the test passes; its new control is red with the old replacement of `time.sleep`)
**Fix commit:** 7e89fe52
**Priority:** P3 (proposed; test only: a CI run can be red by chance, a new run repairs it)
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** not run — similarity search not available on the m4 (Keychain locked); search for the test name in `docs/bugs/` and `docs/issues/`: no hit
**Triage:** patch → v1.52.1 (operator, 2026-12-30: "yes" to "Should I repair the two flaky tests in v1.52.1 too?")
**Branch:** k3d-manager-v1.52.1

## What happened

CI on `5d888373` (branch `k3d-manager-v1.52.1`), job `test-python`, 2026-12-29: 1 failed, 6293 passed.
`scripts/tests/bin/test_dispatch_metrics.py::test_push_retries_and_stubs`, case 3 (HTTP 404), line 5540:
`assert [0.001, 0.002, … 0.032, …] == []`. The commit changes nothing in this test or in `bin/k3dm-dispatch-metrics`.

The test replaces `time.sleep` for the whole process and expects an exact list. `subprocess` uses the same function while it
waits for a child with a time limit, in steps of 0.001, 0.002, 0.004 and so on. If the child is not finished at the first look, these steps
are in the list. So the result depends on how fast the machine is.

## Fix options (for triage)

Count only the waits that the program itself asks for (5 s and more), or give the program its own `sleep` that the test replaces.
