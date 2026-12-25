# Review brief: M2 test runner child B, the M4 client (plan, rev 3)

**Status:** READY for review, 2026-12-24
**Intent approved:** standing approval, 2026-12-24
**Intent approval words:** a read-only review of a plan; no live system; no choice about access, secrets, money or data loss
**Role:** blind, read-only review of a plan before it is built. Change no file. Run no test suite, no Docker command and no ssh.

Read `docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md`, its parent `docs/plans/v1.51.0-console-mac-test-runner.md`, and child A as it is built: `scripts/lib/remote_test/serve.py`, `scripts/etc/remote-test/entry.py`.

For each finding: the section or test number, a concrete order of events, what happens, what should happen, BLOCKING or NOT BLOCKING.

1. Which order of events reports `passed` for a run that did not pass, or runs a job twice when it must not, or not at all when it must?
2. Where can the client hang or leave a process, a temporary folder or an open connection? Take the `ssh` pipes, the thread that writes stdin, a full stderr pipe, Ctrl+C, and `ssh` that stays alive after the deadline.
3. Does each status line that `serve.py` can write have exactly one row in the client's table? Name the lines and ends (exit codes) that have none.
4. Does the code of today still fit: `bin/k3dm-codex-dispatch` (`land_env`), `scripts/tests/tripwire.sh`, the `Makefile`, the names of files and lines?
5. Which `must_not` has no test that is red when the rule is broken?
6. What can be left out for one helper command, without losing a safety rule? The plan is long; name modules, tests or reasons that can be merged.

End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `docs/plans/v1.51.0-console-mac-test-runner-child-b-m4-client.md` (read only)
