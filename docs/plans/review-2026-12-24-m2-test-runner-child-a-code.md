# Review brief: M2 test runner child A (code)

**Status:** READY for review, 2026-12-24
**Kind:** read-only review. Change no file. Run no docker, no ssh, no `make` target.
**Intent approved:** standing approval, 2026-12-24
**Intent approval words:** a read-only review of code; no live system; no choice about access, secrets, money or data loss
**Read:** the code on the branch `task/v1.52.0/m2-runner-a-luna`, for example with `git show task/v1.52.0/m2-runner-a-luna:scripts/lib/remote_test/serve.py`

## Files

Read these files of that branch. This task changes none of them.

| File | What |
|---|---|
| `scripts/lib/remote_test/serve.py` | the forced command: refusals, lock, sweep, job, result line |
| `scripts/lib/remote_test/host.py` | key install, off, on, image build, `main` |
| `bin/k3dm-remote-test-host` | the program file |
| `scripts/etc/remote-test/entry.py`, `scripts/etc/remote-test/Dockerfile` | the container |
| `Makefile` | the four `remote-test-*` targets |
| `scripts/tests/bin/test_remote_test_host.py`, `scripts/tests/bin/test_remote_test_keys.py`, `scripts/tests/bin/test_remote_test_entry.py` | the tests |

The specs are `docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md` (rev 4) and its parent `docs/plans/v1.51.0-console-mac-test-runner.md`.

## What it is for

A laptop in daily use runs test jobs for another machine. The job is code written by a model. The SSH key of the other machine can start only this program. Python on that laptop is `/usr/bin/python3` 3.9.6; the container has Python 3.12.

## Questions

1. Find an order of events (threads, signals, two connections, `kill -9`, a dead network, a slow or failing docker) that leaves a container, a held lock or a process, or that removes the container of another running job.
2. Find a run that did not fully pass but ends with `status=passed`, or a result line that breaks the parent's grammar or precedence.
3. Can a client that holds the key do anything but start this program: with its command, its environment, its stdin, or a changed `authorized_keys` line? Can the key installer damage or loosen the file?
4. Can a bundle leave its folder, run something other than the listed tests, or end as passed although it was rejected?
5. Which rule of the spec has no test, or a test that stays green when the rule is broken? Name the change to the code that no test would catch.
6. What is more than the problem needs?

For each finding: file and line, the order of events, what happens, what should happen, and BLOCKING or NOT BLOCKING. End with `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.
