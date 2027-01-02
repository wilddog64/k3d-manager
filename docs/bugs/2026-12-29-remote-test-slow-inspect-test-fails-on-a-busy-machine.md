# The test "one slow inspect, then good answers" fails when the machine is busy

**Status:** LANDED — `7e89fe52` on `k3d-manager-v1.52.1`, 2026-12-30 (Claude; 79 of 79 tests in the file pass; with a stand-in that starts 0.3 s slower the old tests fail 2 of 2, the new ones pass 2 of 2)
**Fix commit:** 7e89fe52
**Priority:** P3 (proposed; test only: a CI run can be red by chance, a new run repairs it)
**Introduced by:** `f6700fb7` (v1.52.0)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-12-29-push-retry-test-counts-the-waits-of-python.md` — the same day, the same kind (a result that depends on the speed of the machine), other test; similarity search not available on the m4 (Keychain locked)
**Triage:** patch → v1.52.1 (operator, 2026-12-30: "yes" to "Should I repair the two flaky tests in v1.52.1 too?")
**Branch:** k3d-manager-v1.52.1

## What happened

CI on `7bd4616d` (branch `k3d-manager-v1.52.1`), job `test-python`, 2026-12-29: 1 failed, 6331 passed.
`scripts/tests/bin/test_remote_test_host.py::test_one_slow_inspect_then_good_answers_passes`, line 297: `assert 2 == 1`. The message
"the M2 does not answer for this job, waiting" came twice. No commit of v1.52.1 changes this test or `scripts/lib/remote_test/serve.py`.

The test gives each `inspect` 0.15 s (`health_timeout=0.15`). The first answer is slow on purpose (0.25 s), the next ones have no delay. But
each is a new process of the stand-in program; on a busy machine its start alone can take more than 0.15 s. Then a good answer counts as a missed one.
`test_misses_reset_after_good_inspect` (line 301) has the same limits and an exact count, so it can fail in the same way.

## Fix options (for triage)

Larger distance between "slow" and the limit (for example limit 2 s, slow answer 3 s), or a clock that the test moves by itself. Together
with the push retry test: two of three CI runs of this day were red by such tests.
