# Bug: hub_promote.bats TTY driver's fixed 10 s deadline fails test 34 under load

**Status:** LANDED — `bcbb265d` on `k3d-manager-v1.52.1`, 2027-01-01 (Luna; Claude repaired one test; PT-E1 passed). Opened again 2027-01-01 (operator: "yes"), closed as won't fix from 2026-12-27
**Branch:** `k3d-manager-v1.52.1`
**Intent approval words:** "yes" to "Do you approve the check PT-E1, so that Luna can repair the promote test in `scripts/tests/bin/hub_promote.bats` (checks-1dc78c3fac)?" (checks-1dc78c3fac); before, "approved" to the same question with the wrong code checks-4d89f1eb73
**Intent approved:** operator, 2027-01-01
**Priority:** P3
**Classified:** P3 by gemini-4-argon-medium, 2026-11-25 — Test-only 10s wall-clock timeout in the BATS TTY driver causes flaky test failures under heavy CPU load
**Triage:** patch → v1.52.1 — operator, 2027-01-01 ("yes" to "Do you want me to open the promote test bug again and repair it in v1.52.1?"); before: close, 2026-12-27
**Introduced by:** `aa1196ed` (v1.43.15, `_run_promoter_tty` with `deadline = time.time() + 10`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-11-11-hub-promote-non-tty-tests-hang-when-stdin-is-a-terminal.md` and `docs/bugs/2026-11-11-hub-promote-tty-test-hangs-on-interactive-stdin.md` — read, different root cause (those were a hang from an inherited TTY, fixed; this is a wall-clock budget); `make find-similar-docs` returned nothing on the M4.
**Detected by:** Claude, 2026-11-22, m4-air, during the remote-promote-2b land
**Severity:** test-only. A land or CI run can go red with no code defect.

## What happened

`hub_promote.bats` test 34, "G regression: non-TTY promoter test completes when suite stdin is a terminal", failed once in the
2b land (`land-test.2.log`, status not 0 at line 869). The same test passed in the earlier land attempt (`land-test.1.log`),
in three full-suite runs by Claude the same day, and five times in isolation (2–3 s each, load average about 2.3).

## Root cause (named, not yet proven by reproduction)

Test 34 runs a nested `bats -f 'N2: non-TTY'` under `script` with `alarm 60`. N2 calls `_run_promoter_tty`, whose pty driver gives the
promoter a fixed wall-clock budget of 10 s (`deadline = time.time() + 10`) before it gives up. Under land load (several suites
plus background daemons) the nested promoter can run past 10 s, and the driver's give-up path fails N2, so test 34 fails. The
failure output showed only the nested setup's harmless "cloned an empty repository" warning, so the exact exit path is not
captured.

## Seen again, 2027-01-01

Test 57 ("N2: rollback fails closed when the tag old SHA is absent locally") failed once in a land, which was refused. The exit code was right and the last line of the output was missing, as when the driver stops reading after 10 seconds. Alone it passed 6 of 6, and in three whole runs. Tried and not the cause on macOS: the driver does not lose the last line when the program ends first (0 of 100). It cost one land, so a ceiling of 60 seconds is proposed again.

## Measured, 2027-01-01 (m4-air, macOS, the driver taken out of the file, with a stand-in program)

| Program | Driver | Result |
|---|---|---|
| ends after 1 s | today | exit 7, last line there |
| ends after 12 s | today | no end: stopped by hand after more than 3 minutes |
| ends after 3 s, limit set to 1 s | today | no end: stopped after 50 s |
| ends after 12 s | sketch of the repair | exit 7, last line there, 12 s |
| ends after 3 s, limit set to 1 s | sketch of the repair | exit 124 and the reason, 1 s |

So a program that needs more than 10 seconds makes the driver wait without an end on macOS: nobody reads the terminal, the program cannot end, and the driver waits for it. **Not proven:** that this limit caused the lost line of 2027-01-01; that run did end. After the repair a run cannot pass the limit without a reason in its output, so the next failure, if any, names its cause.

## Change

Only `scripts/tests/bin/hub_promote.bats`; the promote program stays as it is.

1. `_run_promoter_tty`: the limit is 60 seconds by a monotonic clock; `PROMOTER_TTY_LIMIT` (seconds) changes it for a test.
2. The driver reads until the program has ended, and then reads what is left in the terminal, for at most 5 seconds.
3. At the limit it kills the process group of the program, collects it, adds the line `promoter tty driver: no end after <N> s, stopped` to the output and ends with 124. It never waits without a limit.
4. The answer after `Type 'promote' to continue:` and the move of `MOVE_HUB_SHA` before it stay exactly as they are.
5. Test "G regression": the outer `alarm 60` becomes `alarm 120` in both branches, so that the inner limit speaks first.

## Tests

New, in the same file. Each puts a stand-in in the place of `$WORK/bin/k3dm-hub-promote`, after a check that `$WORK` is below `$BATS_TEST_TMPDIR`:

| Test | Red when |
|---|---|
| T1 a program that prints its last line after 12 s and ends with 7: last line there, status 7 | the code before (no end: prove it with `BATS_TEST_TIMEOUT=40`); limit back at 10 s |
| T2 a program that never ends, with a child that holds the terminal, limit 2 s: status 124, the reason, back in less than 15 s, both processes gone | the code before; no kill of the group; no reason line |
| T3 a program that prints 200 lines and ends at once with 0: line 200 there, no reason line (positive control for T2) | the read after the end is gone (on Linux; on macOS the system keeps the program until all is read) |

## Contract readers

`_run_promoter_tty` is called only in `scripts/tests/bin/hub_promote.bats`. `PROMOTER_TTY_LIMIT` is new and read only there. Nothing outside the tests runs this code.

## Acceptance

```yaml
must:
  - a promote test whose program needs more than 10 seconds still gets its whole output and its exit code
  - a program that never ends is stopped at the limit, and the output says so
  - all tests of the file that were green before are green, under bash 5 and bash 3.2
must_not:
  - the driver waits without a limit, or leaves a process behind
  - a stop at the limit looks like a normal end of the promote program
  - bin/k3dm-hub-promote is changed
evidence:
  - id: PT-E1
    kind: offline
    proves: all must and must_not; each test red on the code before or with the planted mistake of its row
    intent: The promote test gives a slow Mac 60 seconds instead of 10, and when it stops a program it says why. The promote command itself does not change.
interface:
  - PROMOTER_TTY_LIMIT, seconds, only in this test file
```

## Files

`scripts/tests/bin/hub_promote.bats`

## Rules for the worker

- Read the whole of `_run_promoter_tty` and the test "G regression" first. Keep LF line endings; no other change in the file.
- Run the new tests and the whole file under bash 5, and the new tests with a PATH whose first `bash` is `/bin/bash` 3.2. `BATS_SHELL` does not do this.
- Commit message: `test(hub-promote): a slow promote test gets 60 seconds and says why it stops`. Report the commit.

## What not to do

- Do NOT change `bin/k3dm-hub-promote`, `memory-bank/` or any other file.
- Do NOT retry or skip a test that fails.
- Do NOT create a pull request, and do NOT skip hooks (`--no-verify`).

## Result of PT-E1, 2027-01-01

Built by Luna, checked by Claude: the whole file under bash 5, the four new tests also under bash 3.2. On the driver before, three of them are red and the control is green. Planted mistakes, all red: limit back at 10 s, only the leader killed, no reason line, a stop that ends with 0, a blocking wait before the read.

Found in the check: the first version still hung when the program printed without end at the limit; now a fourth test holds that. The helper process in T2 ended by itself when its terminal closed, so the missing kill of the group was not seen; now it ignores that signal.

In the closed environment of the worker, the driver before did not hang on a slow program but lost its last line, as in the failed land of 2027-01-01. So the limit is the likely cause of that failure; it is not proven for that run.
