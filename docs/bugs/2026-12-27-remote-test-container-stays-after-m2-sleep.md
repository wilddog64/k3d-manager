# After the M2 has slept, the container of a lost test job goes on running

**Status:** LANDED — d20b25ac, 2026-12-27; live check SL-E2 waits for the operator's update of the M2
**Intent approved:** standing approval, 2026-12-27
**Intent approval words:** code and tests in a branch, one commit undoes it; no live system is touched before the operator updates the M2; no new choice about access, secrets, money or data; repairs a recorded bug. The live check keeps the operator's approval of SL-E2 ("yes", 2026-12-27)
**Priority:** P3 (proposed)
**Waiting on:** live check — since 2026-12-27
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

## Change

**Implementer:** Luna · **Verifier:** Claude. Only the program outside the container; the image stays as it is, so the operator needs no new image.

1. `scripts/lib/remote_test/serve.py`, `_Job._remove()`: when the last `_sweep()` fails, note it in `self.left_over = True` (besides the cause `docker_failed`, as today).
2. `_serve()`: after `job.finish()`, when `left_over` is true or the first sweep of `_serve` failed, start the cleaner **before** the lock is closed: `subprocess.Popen([sys.executable, "-I", <bin/k3dm-remote-test-host>, "clean"], pass_fds=(lock,), start_new_session=True, stdin, stdout and stderr on /dev/null, env=_environment(config))`, with the number of the lock descriptor as its one argument. A cleaner that cannot start changes neither the final line nor the exit code.
   - The final line is written first, so the M4 waits for nothing. No descriptor of the ssh connection may reach the cleaner, or the connection stays open.
   - The cleaner holds the same `flock` through the descriptor it got. So a new job is `busy` until it ends, and the M4 runs that job itself.
3. `clean` in `scripts/lib/remote_test/host.py` (hidden from the help, not in the Makefile) calls `serve.clean_up(config, fd)`: it checks that the descriptor is the lock file (`fstat` against `lstat` of `lock`), then `_sweep()` every 10 seconds until it returns true or 30 minutes are over. `time.monotonic()` stands still while a Mac sleeps, so the 30 minutes count only awake time; say so in a comment. It ends at once after success. `off` with `STOP=1` does not stop it: it only removes containers of the runner.
4. The two times are fields of `Config`, so that a test can shorten them. No option on the command line and no variable changes them.
5. `docs/howto/remote-test.md`: two sentences on what happens after a sleep.

## Contract readers

- The lock file `~/.k3dm/remote-test/lock`: writer and reader `_lock()` in `serve.py`; new holder: the cleaner. `client.py` handles the answer `busy` already (it runs the job on the M4).
- `bin/k3dm-remote-test-host`: called by the forced command of the ssh key (`serve`) and by the Makefile (`key-install`, `off`, `on`, `image-build`); unchanged for them. The ssh key allows only `serve`, so `clean` cannot be called from the M4.

## Files

| File | Change |
|---|---|
| `scripts/lib/remote_test/serve.py` | the cleaner and its start |
| `scripts/lib/remote_test/host.py` | the hidden command `clean` |
| `scripts/tests/bin/test_remote_test_host.py` | tests K1 to K6 |
| `docs/howto/remote-test.md` | the two sentences |

## Tests

With the stand-in for Docker that the file has; its plan gets a way to fail `ps` and `rm` until a file appears ("Docker sleeps until the file is there"). Exactly these tests:

| Test | Red when |
|---|---|
| K1 Docker sleeps during the job and its clean-up: the final line `docker_failed` comes and the connection closes while Docker still sleeps; when Docker is back, the container is gone within a few tries and the cleaner ends | there is no cleaner, or it keeps the connection open |
| K2 while the cleaner works, a new job is `busy`; after it a job runs | the lock is not handed on, or never let go |
| K3 Docker never comes back: the cleaner ends after its time, and the lock is free | there is no limit |
| K4 after a normal job, a failed test and a stopped job no cleaner is started; control: K1 sees its start | it starts always |
| K5 `clean` with a descriptor that is not the lock file ends with an error and calls Docker not once | the check is gone |
| K6 the cleaner cannot start (no such program): final line and exit code as today | the error reaches the answer |

## Acceptance

```yaml
must:
  - id: LC-1
    text: A container that could not be removed because Docker did not answer is removed soon after Docker answers again, without a new job.
must_not:
  - id: LC-N1
    text: The cleaner delays the final line or keeps the connection to the M4 open.
  - id: LC-N2
    text: A new job starts while the cleaner still works, or the lock stays held after it.
  - id: LC-N3
    text: The cleaner runs on without a limit, or is started after a job that cleaned up.
  - id: LC-N4
    text: The cleaner touches a container that does not carry the label of the runner.
evidence:
  - id: LC-E1
    kind: offline
    proves: [LC-1, LC-N1, LC-N2, LC-N3, LC-N4]
    intent: "With a stand-in for Docker that sleeps during a job: the M4 gets its answer at once, and the left container is removed as soon as Docker is awake again."
    command: python3 -m pytest -q scripts/tests/bin/test_remote_test_host.py
  - id: SL-E2
    kind: live
    proves: [LC-1, LC-N1]
    intent: "After the next update of my M2, I put it to sleep once during a job: within about a minute the M4 says so and runs the job itself, and nothing is left on the M2 after I wake it."
```

Do NOT commit. Do NOT change a file outside the table, the image, `entry.py` or the time limits of a job. Do NOT weaken or delete a test that exists. No real `docker`, `ssh` or `launchctl` in a test.
