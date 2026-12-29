# Review brief: M2 test runner child B (code)

**Status:** READY for review, 2026-12-24
**Kind:** read-only review. Change no file. Run no docker, no ssh, no `make` target.
**Intent approved:** standing approval, 2026-12-24
**Intent approval words:** a read-only review of code; no live system; no choice about access, secrets, money or data loss
**Read:** the code on the branch `task/v1.52.0/m2-runner-b-luna`, for example with `git show task/v1.52.0/m2-runner-b-luna:scripts/lib/remote_test/client.py`

## Files

Read these files of that branch. This task changes none of them.

| File | What |
|---|---|
| `scripts/lib/remote_test/protocol.py` | settings, package, parser, decision table |
| `scripts/lib/remote_test/client.py` | ssh, threads, end of a child process, local run, signals |
| `bin/k3dm-remote-test` | the program file |
| `Makefile` | the target `remote-test` |
| `bin/k3dm-codex-dispatch` | one line in `land_env` |
| `scripts/tests/bin/test_remote_test_protocol.py`, `scripts/tests/bin/test_remote_test_client.py` | the tests |
| `docs/howto/remote-test.md` | the M4 half |

The specs are `docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md` (rev 4) and its parent `docs/plans/v1.51.0-console-mac-test-runner.md`. The other side is `scripts/lib/remote_test/serve.py`, already landed.

## What it is for

A Mac sends Python test files to another Mac and reads whether they passed. If the other Mac cannot do it, the tests run on the first Mac. Python is `/usr/bin/python3` 3.9.6.

## Questions

1. Find an answer of the other side, or an order of events, that gives `status=passed` although the tests did not pass there for exactly the bytes sent.
2. Find an order of events (threads, signals, full pipes, a dead network, a child that ignores SIGTERM or leaves a process behind) that blocks the client for ever, leaves a process or a folder, or runs a job a second time when the table says no.
3. Can job bytes leave before `accepted`, or can `ssh` use a key, an agent, a forwarding or a connection that the plan forbids? Can a value of the settings file, `FILES`, `REF` or `PATCH` run a command or add an option?
4. Can the local run use anything of the tested tree as its guard, change the invoking repo, or report `passed` when the tests failed?
5. Which rule of the spec has no test, or a test that stays green when the rule is broken? Name the change to the code that no test would catch.
6. What is more than the problem needs? Where do the howto and the code differ?

For each finding: file and line, the order of events, what happens, what should happen, and BLOCKING or NOT BLOCKING. End with `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.
