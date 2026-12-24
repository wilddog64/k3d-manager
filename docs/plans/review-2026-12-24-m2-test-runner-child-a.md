# Review brief: M2 test runner, child A (rev 3)

**Status:** READY for review, 2026-12-24 (second round: rev 3, after NOT READY for rev 2)
**Intent approved:** standing approval, 2026-12-24
**Intent approval words:** a read-only review of a plan; no live system; no choice about access, secrets, money or data loss
**Role:** blind, read-only review of a plan before it is built. Change no file. Run no test suite, no Docker command and no ssh.

Read `docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md` and the parts of its parent `docs/plans/v1.51.0-console-mac-test-runner.md` that it names: the result grammar, Transport, "Lost job",
"Capture results" (C1 to C8) and "What NOT to do". The code it runs is written by a model, on the operator's personal Mac.

Answer, each finding with the step or test number, a concrete order of events, what happens, what should happen, and blocking or not:

1. Which order of events leaves a container, a lock, a FIFO or a background process behind, or removes a container or lock of another job? Take the two steps "lock is stale" and "take the lock", two connections at the same moment, `kill -9`, and a silent loss of the network (capture C7).
2. Which run that did not pass can end as `status=passed`?
3. Can steps 2 to 6 be written as described with the standard library of Python 3.9 on macOS? Where can the program hang, or end without the cleanup: the threads, `Popen`, `flock`, signals during `docker rm`, `os._exit` with unwritten output?
4. Which `must_not` has no test that is red when the rule is broken?
5. Does the code of today still fit the plan (`scripts/k3d-manager`, `scripts/plugins/e2e_remote.sh`, `scripts/lib/help/utils.sh`, `Makefile`, `.github/workflows/ci.yml`)?
6. What is more than one light test job at a time needs? Name what can be left out without losing a safety rule.

End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `docs/plans/v1.51.0-console-mac-test-runner-child-a-m2-job-server.md` (read only)
