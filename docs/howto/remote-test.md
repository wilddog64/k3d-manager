# M2 remote test runner

The remote test runner uses a dedicated clean clone at `~/.k3dm/remote-test-src`. After promoting code, move that clone to the promoted commit in detached mode. The key installer refuses a branch checkout or local changes.

On the M2, build the pinned test image with `make remote-test-image`, then install a dedicated Ed25519 public key with `make remote-test-key-install PUB=<file> [REPO=<path>] [FROM=<address>]`. The key is restricted to the forced command and cannot open a shell or forward connections. Keep the private key on the M4.

`make remote-test-off` disables new work. `make remote-test-off STOP=1` also stops the current job. `make remote-test-on` removes both switches. Jobs are refused while the Mac is on battery, free memory is below 25%, the E2E runner lock exists, Docker is unavailable, the pinned image is missing or mismatched, or another job holds the lock. The job runs in a sealed container with no network or host mounts, as user 10001, with a read-only root and bounded CPU, memory, process, input, output, and time limits.

The M2 does not unpack or inspect submitted jobs; the container validates the bundle and patch, then runs only the listed Python or bats files. Python files are eligible as before. A bats file runs on the M2 only when it appears in `scripts/etc/remote-test/bats-remote.list`; every other bats file runs on the M4. The list is copied from the captured set in `docs/assets/2026-12-27-bats-remote.list`. Add a file only after it passes in the container with no more skipped tests than on the M4.

## On the M4: run test files

    make remote-test FILES="scripts/tests/bin/test_a.py scripts/tests/bin/test_b.py" [FAULTS=<file.json>] [REF=<commit>] [PATCH=<file>] [LOCAL=1]
    make remote-test FILES="scripts/tests/bin/example.bats" [FAULTS=<file.json>] [REF=<commit>] [PATCH=<file>] [LOCAL=1]

The job is the commit (`HEAD` without `REF`) plus the patch. Changes that are not committed are not in it; put them in a patch: `git diff > change.diff`. Only Python test files or bats files below `scripts/tests` are accepted, at most 50. Bats files absent from `scripts/etc/remote-test/bats-remote.list` run on the M4; if the list cannot be read, all bats files run on the M4. A mixed eligible and unlisted bats request runs as a whole on the M4. `LOCAL=1` runs them on the M4.

`FAULTS=<file.json>` asks whether the tests notice a fault. The tests run once without a fault (the control, which must be green), then once for each fault in the file, always in a fresh copy:

    [{"name": "limit ignored", "expect": ["test_limit"],
      "edits": [{"file": "scripts/lib/x.py", "old": "if n > 60:", "new": "if False:"}]}]

`old` must occur exactly once in the file. `expect` names tests of which one must go red; `[]` accepts any. At most 60 faults, 10 edits each, 1 MiB. One line comes out for each fault as soon as it is known: `caught`, `WRONG TEST`, `NOT CAUGHT`, `NOT APPLIED`, `BAD PATH`, `TIMEOUT` (over 300 seconds) or `BROKEN RUN` (the test run itself broke, for example a syntax error). Only `caught` counts, and only `faults: <all> of <all> caught` passes. On the M2 the whole job has the usual limit of 900 seconds: split a long list.

The last line says what happened, and the exit code is 0 only for `passed`:

    remote-test: where=<m2|m4|m2,m4> status=<passed|failed|timeout|truncated|error> commit=<id> patch=<sha256|none> reason=<word>

While a job runs on the M2, the M4 checks that Docker answers. If an answer is slow, it prints `remote-test: the M2 does not answer for this job, waiting` and tries again. Three unanswered checks end the remote job; the M4 then runs the job once itself.

If Docker is still asleep when the M2 finishes clean-up, a detached cleaner keeps the runner lock and removes the leftover container when Docker answers again. Its 30 minute limit counts only time while the M2 is awake; new jobs run on the M4 while the cleaner holds the lock.

`where=m2,m4` means that the M2 had accepted the job but lost it, and the M4 ran it once more.

| Reason | Meaning |
|---|---|
| `ok`, `exit_nonzero`, `entry_rejected`, `timeout`, `output_truncated` | the result of the M2 |
| `local`, `local_only` | you asked for the M4; or a file is in `scripts/etc/remote-test/local-only.list` |
| `no_key`, `ssh_identity` | the key is missing or not readable; or `ssh` would offer another key too, or did not say within 5 s. No connection was made |
| `unreachable`, `m2_error`, `refused_<why>` | the M2 did not answer, answered something else, or refused (`battery`, `memory`, `busy`, `off`, ...); the tests ran on the M4 |
| `lost`, `m2_docker_failed` | the job stopped on the M2; the tests ran once more on the M4 |
| `nonce_mismatch`, `input_mismatch`, `bad_result`, `input_too_large` | the answer does not belong to this job or is not valid. Never a pass, and no second run |

Settings, all optional, in `~/.config/k3d-manager/remote-test.env`: `REMOTE_TEST_KEY` (`~/.ssh/k3dm_remote_test`), `REMOTE_TEST_HOST` (`m2jump`), `REMOTE_TEST_ACCEPT_SECS` (10; 1 to 60), `REMOTE_TEST_TIMEOUT` (900; 1 to 900). For `ssh_identity`, add a `Host` alias with this one `IdentityFile` to the ssh config and name it in `REMOTE_TEST_HOST`.

A remote result never replaces the test run of `land`. During a landing the command refuses to run.
