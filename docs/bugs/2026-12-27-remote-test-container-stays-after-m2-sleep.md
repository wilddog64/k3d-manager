# After the M2 has slept, the container of a lost test job goes on running

**Status:** OPEN — captured 2026-12-27 by Claude in the live check SL-E2
**Priority:** P3 (proposed)
**Waiting on:** spec — since 2026-12-27
**Introduced by:** `4624d677` (the repair for a sleeping M2); before it the job did not end at all
**Should have been caught by:** offline test (the stand-in for Docker never came back after it stopped answering)
**Introducing change reviewed:** unknown
**Branch:** `k3d-manager-v1.52.0`
**Prior art:** `docs/bugs/2026-12-27-remote-test-waits-while-m2-is-half-asleep.md` (exact topic) — its live check found this; the first half of that repair works

## What happened (SL-E2, 2026-12-27, all times PST)

| Time | Seen |
|---|---|
| 19:33:57 | job starts on the M2 (a test that only waits 780 seconds) |
| 19:34:48 | the M2 goes to sleep (`pmset -g log`: "Software Sleep", DarkWake) |
| 19:35:56 | M4: "the M2 does not answer for this job, waiting" |
| 19:36:31 | M4: "the M2 gave no result (m2_docker_failed), the tests run here"; passed at 19:36:33 |
| 19:38:14 | the operator wakes the M2 |
| 19:38:37 to 19:41:57 | container `k3dm-rt-d0a46e266e55d79e` still runs, with its test; the program of the job on the M2 is gone |
| 19:47:57 | the container is gone: its test ended after its 780 seconds |

So the first half of the intent holds ("the M4 says so and runs the job itself"), the second does not ("nothing is left on the M2 after I wake it").

## Cause

`_Job._remove()` in `scripts/lib/remote_test/serve.py` calls `docker rm -f` once and then `_sweep()`, each with a limit of 10 seconds. Docker is still asleep then, both calls time out, and the program ends. The container has `--rm`, but it goes only when its test ends. Nothing in the container limits its time: the limit is in the program that is gone.

## Effect

The container is sealed as always (no network, no mounts, 2 cores, 2 GB). It uses the M2 until its test ends, and a test that hangs would run until the next job, whose first step is the sweep. Workaround: start any job, or `make remote-test-off` and on again.

## Fix idea

1. When the sweep fails, the program leaves a small detached cleaner that holds the lock and tries the sweep every 10 seconds, for at most 30 minutes; it sleeps and wakes with the M2. A new job is refused as `busy` for that time, and the M4 runs it itself.
2. The entry program in the container ends itself after the time limit of a job, so that a container never outlives it by much, whatever happens outside.
