# Review: M2 test runner child C, rev 2 (Neon, 2026-12-27)

**Verdict:** NOT READY. **Settled:** rev 3 splits the plan into C1 and C2, leaves out uncommitted work and parallel faults; F1 to F15 are answered there, F16 falls away.

### Blind Review: `docs/plans/v1.51.0-console-mac-test-runner-child-c-bats-and-faults.md` (rev 2)

Reviewed against the parent spec, captures `CC1`/`CC2`, `docs/assets/2026-12-27-bats-remote.list`, `bin/k3dm-remote-test`, `scripts/lib/remote_test/*`, `scripts/etc/remote-test/*`, `Makefile`, `scripts/tests/tripwire.sh`, and `scripts/tests/bin/test_remote_test_*.py`.

---

#### 1. False `passed` paths (faults, control, exit codes)

- **F1 — Section 2 & Test 3 (BLOCKING): Undefined failure parsing and non-zero exit with zero red tests.**
  - *Order of events:* A fault job runs with `"expect": []`. During a fault run, the runner hits an infrastructure failure (e.g., OOM kill `rc=137`, fork failure under `--pids-limit 512` from two parallel bats runs, `bats` parse error, or `pytest` collection/internal error `rc=2/3/5`), so the process exits non-zero with **no** failing test names in TAP/pytest output.
  - *What happens:* The spec does not define how red test names are extracted from `bats --formatter tap` or `pytest -q`, nor how `rc != 0` with zero parsed failing tests is classified. A naive `rc != 0` check counts a runner crash or resource exhaustion as `caught`, allowing the job to exit `0` (`passed`). Similarly, TAP `not ok ... # TODO` is not a failure, and `pytest` exit `5` ("no tests collected") is not a caught fault.
  - *What should happen:* Specify the exact parser contract for both `bats --formatter tap` (strict `^not ok [0-9]+ ` excluding `# TODO` / `# skip`) and `pytest` (e.g., `--tb=no` or `FAILED ` summary lines), and require **both** `rc != 0` (excluding `pytest` 2/3/4/5 and signal kills like 137) **and** at least one parsed red test name to count as `caught`. Otherwise classify as an error / not caught (exit 1).

- **F2 — Section 2 & Test 3 (BLOCKING): Missing schema guards on `edits` and `expect` (`edits: []`, `old == new`, `old == ""`, `expect: [""]`).**
  - *Order of events:* A `faults.json` entry has `"edits": []`, or `{"old": "x", "new": "x"}`, or `{"old": "", "new": "x"}` on an empty file (`"".count("") == 1`), or `"expect": [""]`.
  - *What happens:* `old == ""` matches an empty file once; `expect: [""]` matches every test name (`"" in name` is always `True`), defeating `WRONG TEST`; a no-op edit (`old == new` or `edits: []`) paired with a flaky test can report `caught`. Also, for multi-edit faults (up to 10 edits), the spec does not say whether all edits are validated before applying or whether a failure on edit 2 rolls back edit 1 without running tests.
  - *What should happen:* Reject `edits` with `< 1` or `> 10` items, empty `old`, `old == new`, and empty or non-string items in `expect` (exit 64 in `entry.py`, exit 2 on client). Specify that all edits in a fault are validated/applied atomically (if any edit fails `count != 1`, restore/discard the tree and report `NOT APPLIED` without running tests).

- **F3 — Section 2 (NOT BLOCKING): Per-fault raw test output vs. 8 MiB `MAX_OUTPUT` cap.**
  - *Order of events:* A job runs 60 faults against a large test file (e.g., 100+ tests) and `faults.py` echoes raw TAP/pytest output for every fault.
  - *What happens:* Output exceeds `serve.py`'s `MAX_OUTPUT = 8388608` bytes, causing `serve.py` to kill the container and return `status=truncated rc=137`.
  - *What should happen:* State explicitly that `faults.py` captures per-fault stdout/stderr and prints only the one-line summary per fault (and optionally control failure output on `control: not green`), keeping output bounded well below 8 MiB.

---

#### 2. Untrusted code under test (tree isolation, parallel runs, fault names, status line)

- **F4 — Section 2 vs. Test 4 (BLOCKING): "Restore changed files" contradicts Test 4 and leaks state across faults.**
  - *Order of events:* Section 2 says "a fresh copy of the changed files ... and the files put back. At most two faults at the same time, each in a tree of its own." Fault 1 runs a test that writes a new file, modifies an unedited file, or leaves a `chmod 000` file or symlink in its tree. Fault 2 reuses that worker tree.
  - *What happens:* Restoring only the edited files leaves Fault 1's writes in the tree, poisoning Fault 2 and failing Test 4 ("also ... after a test that writes into the tree").
  - *What should happen:* Each fault must run in a freshly unpacked or freshly copied tree (from a pristine read-only copy or `src.tar`), and the entire fault directory must be deleted after the fault finishes (`rmtree` with write-bit fixup if a test made files read-only). At 72 MB per tree (CC2), pristine + 2 active trees is ~216 MB, well within the 768 MB `/work` tmpfs.

- **F5 — Section 2 (BLOCKING): Parallel faults share `HOME=/tmp/home`, `TMPDIR=/tmp`, and UID `10001`.**
  - *Order of events:* Two faults run concurrently in the same container (both as UID `10001:10001`). Both tests write temp files to `$HOME` or `$TMPDIR`, or a test in Fault A writes to `/work/src` (the pristine source) or kills sibling processes of UID 10001.
  - *What happens:* Fault A and Fault B collide on `$HOME` and `$TMPDIR`; if `/work/src` is writable by UID 10001, a test can poison the pristine tree for all remaining faults; if Fault A sends a signal to Fault B's process, Fault B exits non-zero and can be miscounted as `caught`.
  - *What should happen:* Give each fault its own isolated `HOME` and `TMPDIR` subdirectories (deleted after each fault), and extract each fault's tree from the in-memory/unpacked `src.tar` (or keep the pristine copy `chmod -R a-w`) so a test cannot silently corrupt subsequent faults. Acknowledge in the spec that same-UID parallel faults in one container are a performance trade-off (or run 1-at-a-time initially; see item 9).

- **F6 — Section 2 & Test 10 (NOT BLOCKING): Fault name validation and stdout line forging.**
  - *Order of events:* A `faults.json` entry has a `"name"` containing `\n` or `\r` (if validated loosely) or ANSI escapes.
  - *What happens:* It cannot forge `K3DM-REMOTE-TEST` on M2 (because `serve.py` routes container stdout+stderr to `serve.py` stdout, while protocol lines are on `serve.py` stderr), nor on M4 (where `run_here` returns a boolean). However, `\n`/`\r` can forge `caught:` / `faults:` summary lines in stdout.
  - *What should happen:* Explicitly restrict `name` to 1–80 ASCII printable characters (`0x20`–`0x7e`, no `\r`, `\n`, or control characters, and non-blank after strip).

- **F7 — Section 2 & Test 5 (NOT BLOCKING): Symlink check must walk every path component after `patch.diff`.**
  - *Order of events:* `patch.diff` creates a symlink `a/b -> /etc` or `a/b -> ../other`, and a fault edit targets `a/b/c`.
  - *What happens:* Checking only `Path.is_symlink()` on the final file misses intermediate directory symlinks.
  - *What should happen:* Specify that edit paths are validated **after** `patch.diff` is applied, checking every path component for symlinks (and `O_NOFOLLOW` on open), rejecting symlinks even when the target is inside the tree, and verifying `realpath` stays inside the fault tree.

---

#### 3 & 4. Version mixes (old image / new client, new image / old client, old M2 clone) and v1 promise for bats

- **F8 — Sections 1, 2, 4 & Test 8 (BLOCKING): Version 1 bats job against an old image gets no old-image hint, and contradicts "byte for byte version 1".**
  - *Order of events:* New client runs a `.bats` file from `bats-remote.list` **without** `--faults` against an old M2 image. Because there are no faults, Section 2 sends `"version": 1`.
  - *What happens:* Old `entry.py:55` rejects the `.bats` filename with `entry: job` (exit 64). `serve.py` emits `status=failed rc=64 reason=entry_rejected`. Because the job is version 1 (not version 2), Section 4's check ("An old image answers a version 2 job with `entry_rejected`") does not trigger. The operator sees only `entry: job` and `status=failed ... reason=entry_rejected` (exit 1, no fallback, no hint to rebuild the M2 image).
  - *What should happen:* Either (a) send bats jobs as `"version": 2` (with `"faults_sha256": null`), scoping the "byte for byte version 1" guarantee to Python jobs without faults, or (b) trigger the old-image message for bats jobs as well as version 2 jobs on `entry_rejected`. Option (a) makes `"version": 1` cleanly mean "v1 contract".

- **F9 — Section 4 & Test 8 (BLOCKING): Any `entry_rejected` on a version 2 job is misdiagnosed as an old image.**
  - *Order of events:* New client sends a version 2 job to a **new** image with a `--patch` that fails `git apply` (`entry: patch`, exit 64) or a bad `faults.json` (`entry: faults`, exit 64).
  - *What happens:* `serve.py` maps all container exit-64 failures to `reason=entry_rejected`. If the client keys the Section 4 message solely on `version == 2 and reason == "entry_rejected"`, it prints `the image on the M2 is older than this client` when the image is actually up to date and the patch simply did not apply.
  - *What should happen:* Distinguish `entry: members` / `entry: job` from `entry: patch` / `entry: faults` (e.g., inspect captured stdout or only emit the old-image hint when the container printed `entry: members` or `entry: job`), and test a bad patch on a version 2 job so it reports a patch failure rather than an old image.

- **F10 — Files table (`host.py`) & `test_remote_test_host.py:881` (BLOCKING): `image_build` copying `faults.py` into `scripts/etc/remote-test/` dirties the clean detached M2 clone.**
  - *Order of events:* On the M2, the operator runs `make remote-test-image` in the dedicated clean detached clone `~/.k3dm/remote-test-src`. Per the Files table, `image_build` puts `faults.py` beside `entry.py` in `scripts/etc/remote-test/`.
  - *What happens:* Copying `faults.py` into `scripts/etc/remote-test/` leaves an untracked file in the git clone (especially if `docker build` fails or is interrupted), which breaks `host.py:28-31` (`key_install` requires `git status --porcelain` to be empty) and pollutes future `git checkout --detach` updates. Conversely, if `image_build` stages into a temporary directory, the existing test `test_remote_test_host.py:881` (`assertEqual(run.call_args.args[0], ["docker", "build", "-q", str(self.home)])`) fails, contradicting the Files table claim that existing tests pass unchanged.
  - *What should happen:* Require `image_build` to stage the build context (`Dockerfile`, `entry.py`, and `faults.py`) in a `tempfile.TemporaryDirectory()` and remove it in `finally`, and explicitly note that `test_remote_test_host.py:881` must be updated to match.

- **F11 — New image + old client (NOT BLOCKING):**
  - Old client only sends version 1 jobs with `test_*.py` files; new `entry.py` accepts them. No breakage expected, though re-running C4's Python suite on the new image (with the 8 added Ubuntu packages + `bats` + `yq`) should be confirmed once before live rollout.

---

#### 5. Fallback on the M4 (`run_here`, cleanup, Ctrl-C)

- **F12 — Section 2 & `client.py:29-56, 224-256` (BLOCKING): Ctrl-C is ignored for up to 300 s during a fault on the M4 and leaks child processes.**
  - *Order of events:* A job with faults falls back to the M4 (`run_here`). While fault 3 is running (up to 300 s), the operator presses Ctrl-C (`SIGINT`).
  - *What happens:* `client.py`'s `Signals` handler only sets `self.stopped = True` (it does not raise `KeyboardInterrupt`). If `faults.py` runs tests with a blocking `subprocess.run(..., timeout=300)`, `SIGINT` is completely ignored until the current fault finishes or hits 300 s. In addition, without `start_new_session=True` + `end_child()` (`os.killpg`), a timed-out or interrupted bats/pytest run leaves child processes running (both on M4 and inside the container, where orphans consume `--pids-limit 512`).
  - *What should happen:* `faults.py` must run each test subprocess in its own process group (`start_new_session=True`), accept an optional stop-check/runner hook from `client.py` (polling `signals.stopped` every ~20 ms), and kill the entire process group on timeout or `Stopped` before cleaning up the temp directory and exiting 130.

- **F13 — Section 1 & `client.py:226` (BLOCKING): `run_here` unconditionally requires `python3` with `pytest` even for `.bats` jobs.**
  - *Order of events:* A `.bats` job runs on the M4 (`LOCAL=1` or fallback) on a machine/environment without `pytest` on `PATH`.
  - *What happens:* `client.py:226` calls `find_python()` before unpacking or checking file type, raising `ValueError("no python3 with pytest found")`.
  - *What should happen:* Only call `find_python()` for Python jobs; for bats jobs, resolve `bats` (`shutil.which("bats")`) and raise a clear error if missing. Also specify whether `tripwire.sh` wraps each individual control/fault test invocation (recommended, so `LaunchAgents` and `blocked.log` are checked per run) and ensure all per-fault temp trees are created inside `run_here`'s `folder` so `finally: shutil.rmtree(folder, ignore_errors=True)` leaves nothing behind.

---

#### 6. `WORKTREE=1` (`--worktree`)

- **F14 — Section 3 & Test 7 (BLOCKING): `GIT_INDEX_FILE` alone still writes loose objects into the user's `.git/objects/` (and fails when `.git` is read-only).**
  - *Order of events:* The user runs `WORKTREE=1` (e.g., inside a repo with untracked files, or in a dispatched worktree where `.git` is read-only). `protocol.build` sets `GIT_INDEX_FILE=<tmp>/index` and runs `git add -A`.
  - *What happens:* `git add -A` hashes every modified and untracked file and writes new loose blob objects into the repo's real `.git/objects/` directory. That mutates `.git/objects/` (leaving untracked/secret blobs in `.git/objects/` until `git gc`) and fails outright when `.git` is read-only.
  - *What should happen:* Set `GIT_OBJECT_DIRECTORY=<tmp>/objects` and `GIT_ALTERNATE_OBJECT_DIRECTORIES=<git-common-dir>/objects` alongside `GIT_INDEX_FILE=<tmp>/index` (all passed only via subprocess `env=`, never mutating `os.environ`), so zero bytes are written to `.git`.

- **F15 — Section 3 & `entry.py:86-90` (BLOCKING): Clean worktree (`b""` diff), binary files, and nested git repos break `git apply`.**
  - *Order of events:*
    1. User runs `WORKTREE=1` on a clean worktree → `git diff --cached HEAD` outputs `b""`. If attached as `patch.diff`, `git apply -` exits 1 (`unrecognized input`) in both `entry.py` and `run_here`.
    2. User has a modified/new binary file → `git diff --cached HEAD` without `--binary` emits `Binary files ... differ`, which `git apply -` cannot apply.
    3. User has an untracked nested git repo / submodule directory → `git add -A` records a `160000` gitlink, which `git apply -` in a non-git `/work/src` rejects.
  - *What should happen:* Specify: (1) empty diff → `patch_bytes = None` (no `patch.diff` member, `patch_sha256: null`), (2) use `git diff --cached --binary HEAD` (or explicitly refuse binary changes), (3) detect/refuse gitlinks (`160000`) or clearly document the behavior.

- **F16 — Section 3 (NOT BLOCKING): Untracked secret-looking or very large files can be sent without guard; `--ref` default trap.**
  - *Order of events:* An untracked non-ignored file (e.g., `.env.local`, `*.pem`, `id_ed25519`, or a 20 MiB log) sits in the worktree when `WORKTREE=1` is run.
  - *What happens:* Section 3 prints the file names to stderr and immediately sends them to the M2, conflicting with the parent spec's "Do not read, copy or forward any credential to the M2." Separately, `client.py:293` currently sets `--ref` default to `"HEAD"`, so a naive `if args.worktree and args.ref:` check will always fail unless `--ref` defaults to `None`.
  - *What should happen:* Document the `--ref` default change to `None` (falling back to `"HEAD"` after mutual-exclusion validation), and consider a `patch.diff` size cap or an explicit allow/deny check (or at minimum refusing obvious key/env patterns like `*.pem`, `*.key`, `.env*`, `id_ed25519*`) on untracked files in `--worktree`.

---

#### 7. Mismatches with the code of today

1. **`FILE_RE` location (Section 1):** Named as "`FILE_RE` (client)", but it lives in `scripts/lib/remote_test/protocol.py:14`, not `client.py`.
2. **`bin/k3dm-remote-test` (Files table):** Listed for changes ("sections 1 to 3"), but it is a 9-line wrapper that only calls `remote_test.client.main()` and needs no edit.
3. **`test_remote_test_protocol.py:32` (Files table — BLOCKING):** Claims "the existing ones pass unchanged", but `test_eligible` explicitly asserts `protocol.eligible(["scripts/tests/a/test_x.bats"])` raises `ValueError`. That existing test must be updated.
4. **`test_remote_test_client.py:114-120` (Files table — BLOCKING):** `World.__init__` only copies `bin/k3dm-remote-test`, `client.py`, `protocol.py`, and `tripwire.sh` into its temp repo — not `faults.py` and not `bats-remote.list`. Importing `faults` from `client.py` will break every existing test in `test_remote_test_client.py` unless `World.__init__` is updated.
5. **`test_remote_test_host.py:881` (Files table — BLOCKING):** `test_invalid_image_id_preserves_settings` asserts `["docker", "build", "-q", str(self.home)]`, which breaks once `image_build` stages a temp build context (see F10).
6. **Python 3.9 requirement (`test_remote_test_host.py:728-733` — NOT BLOCKING):** `test_python_3_9` parses `entry.py` and every `scripts/lib/remote_test/*.py` with `ast.parse(..., feature_version=(3, 9))`. The spec does not mention that `faults.py` must stay Python 3.9 compatible (macOS `/usr/bin/python3`).
7. **`protocol.eligible` signature (`protocol.py:55` — NOT BLOCKING):** Currently takes `local_only_path=None` only; will also need a `bats_remote_path=None` parameter for isolated tests.
8. **`Makefile:9, 2589` (NOT BLOCKING):** Help comments still say "Run Python test files..."; `Makefile:10` needs `[ "$$WORKTREE" = 1 ] || WORKTREE=;` (like `LOCAL`) and `$${FAULTS:+"--faults=$$FAULTS"}`.
9. *(Verified OK)* All 303 paths in `docs/assets/2026-12-27-bats-remote.list` match `^scripts/tests/([a-z0-9_]+/)*[a-z0-9_]+\.bats$`.

---

#### 8. `must_not` requirements without a red test

- **RC-N1** ("A fault that was not applied, ran too long, or met a control that was not green counts as caught"): Test 3 covers the main cases, **missing** red tests for: (a) non-zero exit with zero red test names (crash/collection error/OOM), (b) `edits: []` / `old == new` / `old == ""` / `expect: [""]`, and (c) multi-edit partial failure (edit 1 matches, edit 2 does not → `NOT APPLIED`, tests do not run, edit 1 rolled back).
- **RC-N2** ("The M2 gives a job more rights, more resources or another program than before"): Only mapped to live check `RC-E2`, with **no offline test** on `Dockerfile` (verifying `USER 10001:10001`, `ENTRYPOINT`, SHA-256 verification for `bats`/`yq`, and absence of `kubectl`/`helm`/`docker`/`ssh`/`node`).
- **RC-N3** ("A result of the M2 is accepted by land in place of its own tests"): Covered by existing `test_refused_under_land` for `--` and `--local`, **missing** coverage of `--faults` / `--worktree` / `.bats` under `K3DM_LAND=1`.
- **RC-N4** ("Output of a test or a name of a fault turns a failed job into a passed one"): Test 10 covers `K3DM-REMOTE-TEST status=passed`, **missing** red tests for: (a) a fault name with `\n`/`\r`, and (b) a passing test (`rc=0`) whose stdout prints `not ok 1 - ...` or `FAILED ...` (verifying it is still `NOT CAUGHT`, not `caught`).

---

#### 9. Split and scope

This is **too large and couples three independent features across 13 files** for one clean worker pass. A clean split with **no file overlap** for parallel work (or clean sequential phases):

- **Parallelizable pure module:** `scripts/lib/remote_test/faults.py` + `scripts/tests/bin/test_remote_test_faults.py` touches **zero** existing files and can be built and mutant-tested independently.
- **Sequential split for the shared files (`protocol.py`, `client.py`, `entry.py`, `Dockerfile`, `Makefile`, `docs/howto/remote-test.md`, existing tests):**
  1. **Part C1 (Bats + image):** `Dockerfile`, `bats-remote.list`, `entry.py`, `protocol.py`, `client.py`, `Makefile`, docs, and tests. Delivers 303 bats files on M2 immediately.
  2. **Part C2 (Planted faults wiring):** Wire `faults.py` into `entry.py`, `protocol.py`, `client.py`, `host.py` (staged `image_build`), `Makefile`, docs, and tests.
- **What can be left out / deferred:**
  - **`--worktree` (`WORKTREE=1`):** Completely orthogonal to bats and faults; users already have `PATCH=`. Deferring it avoids the `.git/objects/`, binary-diff, submodule, and untracked-secret surface area in this spec.
  - **2-at-a-time parallel faults inside the container:** CC2 shows serial is already 38 s vs. 21 s (and ~7x faster than M4). Starting serial removes parallel `HOME`/`TMPDIR`/UID-10001/`--pids-limit` hazards until needed.
  - **`bin/k3dm-remote-test`:** Remove from the Files table (no change needed).

---

VERDICT: NOT READY

Files changed: none (read-only review).
