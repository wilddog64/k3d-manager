# Review: M2 test runner child C, rev 3, parts C1 and C2 (Neon, 2026-12-27)

**Verdict:** C1 READY, C2 READY WITH FIXES. **Settled:** C2-F1 to C2-F6 are in rev 2 of C2, the notes on C1 in its page.

### Blind Review: M2 test runner child C, rev 3 (parts C1 and C2)

Reviewed `v1.51.0-console-mac-test-runner-child-c-bats-and-faults.md`, `v1.51.0-console-mac-test-runner-child-c1-bats.md`, `v1.51.0-console-mac-test-runner-child-c2-faults.md`, the parent spec, captures `CC1`/`CC2`, `2026-12-27-bats-remote.list`, and the current code/tests (`bin/k3dm-remote-test`, `scripts/lib/remote_test/*`, `scripts/etc/remote-test/*`, `Makefile`, `scripts/tests/bin/test_remote_test_*.py`, `scripts/tests/tripwire.sh`).

---

### Check of rev 2 BLOCKING findings (`docs/reviews/2026-12-27-m2-runner-child-c-rev2-neon.md`)

All rev 2 BLOCKING findings are cured in rev 3:
- **F1** (failure parsing / `rc != 0` with zero red tests): Cured in C2 Change 4 & Test 3 (`caught` requires exit code 1 + ≥1 parsed red test name; everything else is `BROKEN RUN`).
- **F2** (schema guards on `edits`/`expect` and atomic multi-edit): Cured in C2 Changes 1 & 3, Tests 1 & 6.
- **F4, F5** (tree reuse and parallel-fault isolation): Cured in C2 Change 3 & Test 5 (serial execution, fresh unpacked tree + isolated `HOME`/`TMPDIR` per run, permissions restored before delete).
- **F8, F9** (old image vs `entry: patch` / v1 promise for bats): Cured in C1 Changes 2 & 6, C2 Change 6, C1 Test 6, C2 Test 11 (Python stays v1, bats is v2, faults is v3; old-image hint keys on `entry_rejected` + stdout tail `entry: job` / `entry: members`).
- **F10** (`image_build` dirtying M2 clone + `test_remote_test_host.py:881`): Cured in C2 Change 7, Files table, and Test 12 (staged temp build dir, test updated).
- **F12** (Ctrl-C latency and orphan children on M4): Cured in C2 Changes 3 & 5, Tests 7 & 8 (`start_new_session=True`, 0.02 s `check` hook, process-group kill).
- **F13** (`run_here` requiring pytest for bats): Cured in C1 Change 5 & Test 5.
- **F14, F15, F16** (`WORKTREE=1`): Removed from scope in rev 3.
- **Rev 2 §7 code mismatches** (`FILE_RE` in `protocol.py`, removing `bin/k3dm-remote-test`, updating `test_eligible`, `World`, `test_invalid_image_id_preserves_settings`, Python 3.9 note, `bats_remote_path`): All addressed.

---

### New findings (questions 1–9)

#### 1. False `passed` paths (exit code from test → `entry.py` → container → `serve.py` → client)

- **C2-F1 — C2 Change 4 & Test 2 (NOT BLOCKING): `pytest -q -rfE --tb=no` summary lines include the exception message after ` - `, which can satisfy `expect`.**
  - *Order of events:* A fault has `"expect": ["test_target"]`. A different test `test_other` fails with `AssertionError: expected test_target`, so `pytest -q -rfE --tb=no` prints `FAILED scripts/tests/bin/test_x.py::test_other - AssertionError: expected test_target` and exits 1.
  - *What happens:* C2 Change 4 defines red tests for pytest as "the summary lines that start with `FAILED ` or `ERROR ` and hold `::`". If `expect` is matched against the full summary line rather than the nodeid, `"test_target"` matches the assertion message and classifies a `WRONG TEST` as `caught` (and wastes the 120-char display budget on `FAILED ` and the exception text).
  - *What should happen:* Specify that for pytest the red test name is the nodeid between `FAILED `/`ERROR ` and the optional ` - ` separator (`line.split(" ", 1)[1].split(" - ", 1)[0]`).

*(C1 exit-code chain checked and clean: `bats` rc → `entry.py` rc → container rc → `serve.py` `exit_nonzero`/`entry_rejected` → `protocol.decide` → `client.py` exit 1; forged `K3DM-REMOTE-TEST` on stdout cannot reach `serve.py` stderr.)*

---

#### 2. Untrusted code under test (tree, `faults.py`, status line)

- **C2-F2 — C2 Change 1 (NOT BLOCKING): `faults.load()` should explicitly reject NUL bytes in `file` and non-string / extra-key fields in `edits` items.**
  - *Order of events:* A `faults.json` edit contains `"file": "a\x00b"` or an extra key or non-string `old`/`new`.
  - *What happens:* If `faults.load()` only checks `not isabs` and `".."` without rejecting `\x00` and non-string / extra keys on edit dicts, `os.lstat` inside `faults.run()` raises `ValueError: embedded null byte` inside the container, exiting 1 (`exit_nonzero`) instead of `entry: faults` (64).
  - *What should happen:* State in Change 1 that each edit dict has exact keys `{"file", "old", "new"}` (all `str`) and `file` contains no `\x00`.

- **C2-F3 — C2 Change 5 & `tripwire.sh` (NOT BLOCKING): Per-fault `HOME` redirects `tripwire.sh`'s `LaunchAgents` watch.**
  - *Order of events:* On the M4 (`run_here`), `faults.run` sets `HOME` to `<folder>/run-<i>/home` before invoking `tripwire.sh`.
  - *What happens:* `tripwire.sh:57` defaults `_tripwire_watch_dir` to `$HOME/Library/LaunchAgents`, so it watches the empty temp `HOME` rather than the operator's real `~/Library/LaunchAgents`. Tests still cannot reach real `$HOME` via `$HOME` or `~`, so this is minor; passing `K3DM_TRIPWIRE_WATCH_DIR=<real HOME>/Library/LaunchAgents` when wrapping on M4 would preserve the real-home watch as well.

---

#### 3 & 4. Version mixes and v1 promise for bats

Checked all combinations:
- **Old image (v1) + C1 client (v2 bats):** v1 `entry.py` rejects `version == 2` with `entry: job` (64) → `entry_rejected` → C1 prints the old-image hint, exits 1, no M4 fallback. Python jobs stay byte-for-byte v1.
- **Old image (v1) or C1 image + C2 client (v3 faults):** Both v1 and C1 `entry.py` reject `faults.json` in `_read_bundle` with `entry: members` (64) → `entry_rejected` → C2 prints the old-image hint, exits 1, no M4 fallback.
- **New image (C1 or C2) + old client (v1):** Old client sends v1 Python jobs only → accepted as before.
- **Old M2 clone (`serve.py`) + new image:** `serve.py` is unchanged in both C1 and C2 → works.

No blocking issues in version negotiation.

---

#### 5. Fallback on the M4 (`run_here`, cleanup, Ctrl-C)

- **C2-F4 — C2 Change 3, What NOT to do, `entry.py`, and `client.py` (BLOCKING): `faults.run()` unpacking `src.tar` and applying `patch.diff` has an unspecified Python 3.9 vs 3.12 incompatibility and undefined v3 error mapping.**
  - *Order of events:*
    1. On the M4, `Makefile:10` invokes `/usr/bin/python3 -I bin/k3dm-remote-test` (macOS system Python 3.9). Inside the container, `entry.py` runs on Ubuntu 24.04 Python 3.12.
    2. `entry.py:76` uses `tarfile.extractall(source_dir, filter="data")` to block path traversal (`../x`) and escaping symlinks (`test_remote_test_entry.py:test_source_that_leaves_its_folder`). On Python 3.9, `extractall(..., filter="data")` raises `TypeError: extractall() got an unexpected keyword argument 'filter'`. Conversely, calling `extractall()` without `filter="data"` in the container reopens the path-traversal/symlink hole.
    3. On the M4, `client.py:237` passes `GIT_CEILING_DIRECTORIES=os.path.realpath(folder)` to `git apply -` so `git` does not walk up into a parent repository when `TMPDIR` is inside a repo/worktree. C2 does not specify this for `faults.run()`.
    4. C2 does not specify what happens on a version 3 job when `src.tar` is invalid or `patch.diff` fails `git apply`: in `entry.py` those must still exit 64 with `entry: source` / `entry: patch` (and on M4 raise `ValueError` → exit 2), not report `control: not green` (exit 1).
  - *What should happen:* Specify in C2 Change 3 that:
    - `faults.run()` either takes an `unpack` callback (`entry._extract_source` with `filter="data"` in the container, `tar -xf -` on the M4, matching `client.py:233`) or uses `filter="data"` on Python ≥3.12 and `tar -xf -` on Python <3.12;
    - `git apply -` always sets `GIT_CEILING_DIRECTORIES` to the run's parent folder;
    - unpack or patch failure during setup raises distinct errors mapped to `entry: source` / `entry: patch` (exit 64) in `entry.py` and `ValueError` (exit 2) in `run_here` (and add a v3 bad-patch / bad-source test in `test_remote_test_entry.py`).

*(Cleanup and Ctrl-C otherwise look solid: per-fault folders live under `run_here`'s temp folder, permissions are restored before deletion, and `faults.run` polls `signals.check` every 0.02 s and kills the process group before cleanup.)*

---

#### 6. Independence of C1 and C1-image + C2-client mix

- **C1 can be built, landed, and used alone** before C2 exists: it has no reference to `faults.py`, `FAULTS=`, or v3 (other than rejecting v3 as `entry: job`).
- **C1 image + C2 client:** Python (v1) and bats (v2) jobs work; fault jobs (v3) fail cleanly with `entry: members` → `entry_rejected` → old-image hint, exit 1, no fallback.
- *(Note, NOT BLOCKING)* C1 Test 3 asserts `version: 3` is rejected as `entry: job`; when C2 lands, C2 will update that case in `test_remote_test_entry.py` (which is already in C2's Files table) to test `version: 4` as `entry: job` and `version: 3` without `faults.json` as `entry: faults`.

---

#### 7. Mismatches with the code of today

- **C2-F5 — C2 Change 7, `test_remote_test_entry.py`, and `test_remote_test_protocol.py` (BLOCKING): `entry.py` adding only its own folder to `sys.path` breaks repo-based tests.**
  - *Order of events:* C2 Change 7 says: "The Dockerfile copies `faults.py` beside `entry.py`; `entry.py` runs with `-I`, so it adds its own folder to the search path itself." Both `test_remote_test_entry.py:16-23` and `test_remote_test_protocol.py:91-94` load `scripts/etc/remote-test/entry.py` directly from the repo via `importlib.util.spec_from_file_location`.
  - *What happens:* In the repo, `entry.py` is in `scripts/etc/remote-test/` while `faults.py` is in `scripts/lib/remote_test/`. Adding only `Path(__file__).resolve().parent` to `sys.path` works inside the Docker image (`/opt/remote-test/`) but fails with `ModuleNotFoundError: No module named 'faults'` in `test_remote_test_entry.py` and `test_remote_test_protocol.py`.
  - *What should happen:* Specify in C2 Change 7 that `entry.py` checks its own folder first (container `/opt/remote-test/faults.py`), and falls back to `Path(__file__).resolve().parents[2] / "lib/remote_test"` (repo checkout) when importing `faults`.

- **C2-F6 — C2 Change 4 vs `entry.py` / `client.py` (NOT BLOCKING):** Existing pytest invocations pass `-p no:cacheprovider`; C2 Change 4 says `(run with -q -rfE --tb=no)`. Worth keeping `-p no:cacheprovider` explicitly for consistency.

---

#### 8. `must_not` requirements without a red test

- **C1:** Every `must_not` (`C1-N1`, `C1-N2`, `C1-N3`) has a red test (Tests 1, 3, 4, 6, 7, 8, 9).
  - *(NOT BLOCKING)* `C1-N2` says "or another program than before", whereas C1 intentionally adds 10 approved programs; tightening the wording to "an unapproved program" matches Test 8.
  - *(NOT BLOCKING)* In C1 Test 4, also testing a pair `(listed.bats, unlisted.bats)` ensures a mixed list sends the whole job to M4 (`reason=local_only`).
- **C2:** Every `must_not` (`C2-N1`, `C2-N2`, `C2-N3`) has a red test (Tests 1–7, 10). Adding a test for C2-F1 (failing pytest whose assertion message contains the `expect` text → still `WRONG TEST`) and C2-F4 (v3 bad patch → `entry: patch` / exit 64, not `control: not green`) closes the remaining gaps.

---

#### 9. Scope and worker readiness

- **Part C1:** Well-scoped, self-contained, and unambiguous for one worker pass. Nothing needs to be left out.
- **Part C2:** Well-scoped once built on C1, and the right size for one worker pass after dropping `WORKTREE=1` and parallel faults. Fixing the two BLOCKING items (`C2-F4`, `C2-F5`) removes the only spots where the worker would otherwise hit Python 3.9 / import failures or have to guess.

---

### Verdicts

- **Part C1 (`v1.51.0-console-mac-test-runner-child-c1-bats.md`):** READY
- **Part C2 (`v1.51.0-console-mac-test-runner-child-c2-faults.md`):** READY WITH FIXES (2 BLOCKING: `C2-F4`, `C2-F5`)

VERDICT: READY WITH FIXES

Files changed: none (read-only review).
