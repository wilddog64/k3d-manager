# Review brief: M2 test runner child C, bats files and planted faults (plan, rev 3: parts C1 and C2)

**Status:** READY for review, 2026-12-27
**Intent approval words:** a read-only review of a plan; no live system; no choice about access, secrets, money or data loss
**Intent approved:** standing approval, 2026-12-27
**Role:** blind, read-only review of a plan before it is built. Change no file. Run no test suite, no Docker command, no kubectl and no ssh.

This is a second look: check first that rev 3 really cures the BLOCKING findings of `docs/reviews/2026-12-27-m2-runner-child-c-rev2-neon.md`, then look for new faults.

Read `docs/plans/v1.51.0-console-mac-test-runner-child-c-bats-and-faults.md`, its parts `docs/plans/v1.51.0-console-mac-test-runner-child-c1-bats.md` and `docs/plans/v1.51.0-console-mac-test-runner-child-c2-faults.md`, its parent `docs/plans/v1.51.0-console-mac-test-runner.md`, the captures `docs/assets/2026-12-27-bats-in-container-cc1-cc2.txt` and
`docs/assets/2026-12-27-bats-remote.list`, and the code as it is today: `bin/k3dm-remote-test`, everything in `scripts/lib/remote_test/`, everything in `scripts/etc/remote-test/`, the `remote-test` parts of `Makefile`, and
`scripts/tests/bin/test_remote_test_*.py`.

For each finding: the section or test number, a concrete order of events, what happens, what should happen, BLOCKING or NOT BLOCKING.

1. How can a job end as `passed` although a fault was not caught, not applied, ran too long, or the control was not green? Follow the exit code from the test through `entry.py`, the container, `serve.py` and the client to the last line.
2. The code under test is not trusted. What can a planted fault, a fault's name, a patch or a test do to the copy of the tree, to the other tree that runs at the same time, to `faults.py` or to the status line?
3. An old image with a new client, a new image with an old client, a clone on the M2 that is older than the client: which mix gives a wrong answer in place of a clear refusal?
4. Does the promise "a job without faults is byte for byte version 1" fit bats files, which an old image refuses? What does the person see then?
5. The fallback on the M4 runs the same faults in the folder that `run_here` makes. Does it leave anything behind, run twice, or run on files of the person? What does Ctrl-C do in the middle of a fault?
6. Can C1 be built, landed and used alone, before C2 exists? What breaks when the M2 has the image of C1 and the client is the one of C2?
7. Do the named files, functions and limits fit the code of today? Name each one that does not.
8. Which `must_not` has no test that is red when the rule is broken?
9. Is each part one piece of work for one worker, complete without reading the author's mind? What can still be left out?

Give one verdict for each part, then end with one line for both: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `docs/plans/v1.51.0-console-mac-test-runner-child-c-bats-and-faults.md` (read only)
