# Neon review: private data outside the program (single spec, before the split)

**Date:** 2026-12-20
**Reviewer:** Neon (`gemini-4-neon-medium`), blind; run `review-adc-private-data-neon`
**Result:** NOT READY; every finding taken over in child A1 and child A2

**Verdict: NOT READY**

## Blocking findings

1. **Subprocess test contradiction between `pwd.getpwuid` isolation and PD-N7 (`tests/test_entry_point.py:30-68`; spec Change 1, PD-N7, What NOT to do)**
   - `tests/test_entry_point.py:30-41` (`test_entry_point_runs_isolated`) and `43-68` (`test_entry_point_ignores_cwd_and_pythonpath_package`) spawn `python3 -I bin/adversary-checks run secret-exposure --target torvalds/linux` in a real subprocess and assert exit code `3` plus a written result JSON.
   - Change 1 requires the data/results home to come from `pwd.getpwuid(os.getuid()).pw_dir` (never the environment), and "What NOT to do" forbids any env var or CLI option to choose the data folder.
   - **Failing case:** `unittest.mock.patch` cannot cross `subprocess.run`. Running `tests/test_entry_point.py` will always read the real `~/.config/adversary-checks/targets.toml` and write a real result JSON into `~/.local/state/adversary-checks/results/` (violating PD-N7), or exit `4` with no result on a machine without a data folder (breaking `test_entry_point_runs_isolated`).

2. **Guard test permanently false-positives on clean tracked files (`tests/test_no_private_names.py`; spec Change 9, PD-N4)**
   - At least one real 6-character repository name in `known-agent-files.toml` (`>= 5` characters, not the project's own name) is an ordinary word used in the codebase. Even with **case-sensitive whole-word matching**, it matches 8 tracked files (`adversary_checks/gguf.py`, `adversary_checks/cli.py`, `adversary_checks/checks/agent_files.py`, `adversary_checks/checks/secret_exposure.py`, `tests/test_agent_files.py`, `tests/test_model_files.py`, etc.), and with case-insensitive substring matching it matches 17 tracked files.
   - **Failing case:** On the operator's Mac after migrating data, `tests/test_no_private_names.py` fails on `adversary_checks/gguf.py` and 7+ other clean files because the spec only excludes names shorter than 5 characters and the project's own name.

3. **Private names in `LICENSE` and `CHARTER.md` are missing from `## Facts` and `## Files` (`LICENSE:1`, `CHARTER.md:3, 23`)**
   - `LICENSE:1` contains the account name. `CHARTER.md:3` and `CHARTER.md:23` contain a repository name listed in both `targets.toml` and `known-agent-files.toml`. Neither file is in `## Files` (`TOOLS.md:8` also holds a Mac name and `TOOLS.md:12` holds the account name; `TOOLS.md` is in `## Files` but omitted from `## Facts`).
   - **Failing case:** A worker staying within `## Files` leaves `LICENSE` and `CHARTER.md` unchanged, and `tests/test_no_private_names.py` (PD-N4) fails on both tracked files.

4. **CLI loads `targets.toml` before validating `model-files` and `agent-files` flags (`adversary_checks/cli.py:265-273`; `tests/test_model_files.py:593-606`, `tests/test_agent_files.py:1149-1160`)**
   - `cli.main` calls `load_default_scope_and_digest()` at `cli.py:265` before validating `--file`, `--show-template`, `--local-only`, `--target`, and `--all` for `model-files` and `agent-files` at `cli.py:266-273`.
   - **Failing case:** `test_17_argument_errors` (`test_model_files.py:593`) and `test_23_options` (`test_agent_files.py:1149`) call `cli.main` without mocking `userdata`. After removing `targets.toml` from the checkout, those tests either read the real `~/.config/adversary-checks/targets.toml` (violating PD-N7) or return exit `4` ("not set up") instead of `SystemExit(2)` from `parser.error`. Move all argument validation before `userdata` access.

5. **"Not set up" vs broken setup is ambiguous for `host-posture`, and its result/output contract is unspecified (`adversary_checks/cli.py:76-152`; spec Changes 1-3)**
   - **Symlink/errno trap:** A dangling symlink at `~/.config/adversary-checks` makes `Path.exists()` return `False`, and a dangling symlink at `~/.config` makes `os.lstat(~/.config/adversary-checks)` raise `ENOENT`. Unless `userdata` explicitly `lstat`s `~/.config` and `~/.config/adversary-checks` (treating only `ENOENT` on an otherwise valid parent as *not set up*, and `S_ISLNK` / `EACCES` / `ENOTDIR` as `error` exit 2), a broken setup can masquerade as *not set up* and run `host-posture`.
   - **Parent directory mode:** macOS `~/.config` is normally `0755`. Change 1's "give group and others no rights" must explicitly apply to `~/.config/adversary-checks/` and its files (and `~/.local/state/adversary-checks/results/`), not `~/.config`.
   - **Missing `host-posture` "not set up" contract:** The spec does not say whether `host-posture` writes a result JSON when not set up, what `targets_sha256` (`cli.py:84`) is when no `targets.toml` exists (`null` vs `""`), what exit code applies if `scutil`/`ioreg` fails in that state (`cli.py:105-124`), or whether the one-line notice goes to stdout or stderr.

6. **`import-data` overwrite and concurrency hazards (spec Change 5, PD-N3)**
   - **Existing empty directory overwrite:** On POSIX/macOS, `os.rename(staging_dir, target_dir)` silently replaces an existing **empty** `target_dir`.
   - **Concurrent `import-data` race:** If two processes run at once, both pass a pre-check; if the loser's `except` block deletes `target_dir` instead of only its own staging dir, it destroys the winner's imported data. An atomic `os.mkdir(target_dir, 0o700)` (or lock + atomic create, never `os.rename` over `target_dir`, and only cleaning up what the process itself created) is needed; the spec should also state the exact behavior on `EEXIST` and mid-write failure.
   - **Migration conflict with Change 4:** Change 4 refuses every check when one of the three files lies in the checkout; the spec should explicitly exempt `import-data` so the operator can run `import-data <checkout>` during migration.

## Should-fix findings

1. **`account` format and fail-closed wiring (`adversary_checks/scope.py:13`, `github_read.py:19-22`, `checks/agent_files.py:406, 567, 578, 604, 628, 645`)**
   - `TARGET_RE` (`scope.py:13`) allows only lowercase `[a-z0-9]`, while GitHub username rules allow uppercase and disallow consecutive hyphens (`--`). Specify the exact regex, whether `own` targets must match `account`, and that `github_read.get`, `agent_files.run`, and `agent_files.checkout_name` require `account` and fail closed if omitted.
   - For `PD-E3`: the current `targets.toml` on `main` lacks `account`, so `import-data` will refuse it until the operator adds `account` to a copy before importing.

2. **Inconsistent error handling and result writing across checks (`adversary_checks/cli.py:173-176, 304-309`)**
   - Today, `model-files` writes no result file when `approved-models.toml` fails (`test_model_files.py:579`), whereas `agent-files` writes an `error` result file when `known-agent-files.toml` fails (`cli.py:306`). Change 2 should specify stdout vs stderr and whether a result file is written on data-file errors, and clarify "the files a check needs" (`host-posture` and `secret-exposure` need only `targets.toml`, preserving `test_model_files.py:608-619`; `model-files` needs `targets.toml` + `approved-models.toml`; `agent-files` needs `targets.toml` + `known-agent-files.toml`).

3. **Unspecified `model_files.run` fallback and PD-N2 test strength (`adversary_checks/checks/model_files.py:211-213`; spec PD-N2)**
   - Clarify whether `model_files.run(..., approved=None)` raises an error or loads via `userdata` once line 212's repo-relative path is removed.
   - For PD-N2, require the test to assert exit code `4` and no result written (not merely `!= 0`, which could pass accidentally on old code when `targets.toml` is missing from a scratch checkout).

4. **Guard test details (`tests/test_no_private_names.py`; spec Change 9)**
   - Specify case-insensitive matching (for mixed-case account/host/UUID), whether `ssh_keys_unattended` names and `[[link]]` target paths / `local:` names are checked, that a broken/unreadable data folder **fails** rather than skips, and how the omitted-name count is surfaced in `unittest`.

## Answers to brief questions

1. **Facts completeness:** Incomplete. Data readers (`scope.py:88`, `cli.py:173,304`, `checks/model_files.py:212`) and result writer (`cli.py:39`) are complete, but private names also exist in `LICENSE:1` (account), `CHARTER.md:3,23` (repository name), and `TOOLS.md:8,12` (Mac name and account).
2. **Three states:** Unambiguous for a missing secondary file only if "the file a check needs" is stated per check (`host-posture`/`secret-exposure` need `targets.toml`; `model-files` and `agent-files` need two files). Ambiguous for dangling symlinks on `~/.config` or `~/.config/adversary-checks`, `EACCES`/`ENOTDIR`, and `host-posture` result-file fields when not set up.
3. **`import-data` cleanup and concurrency:** Not safe with naive staging + `os.rename` (overwrites an existing empty directory; concurrent loser must never delete `target_dir`). Needs atomic `os.mkdir` or exclusive-create semantics and cleanup strictly scoped to the process's own path.
4. **Is "not set up" for `host-posture` safe?** Fail-safe in strictness (empty port/key allowlists cannot hide findings), **only if** broken setups (dangling symlinks, unreadable parent, wrong perms/owner) are strictly classified as `error` (exit 2) and never fall through to *not set up*.
5. **Guard test & skip visibility:** Misses `LICENSE`/`CHARTER.md` in `## Files`, and **false-positives** on a 6-character ordinary-word repo name in `known-agent-files.toml` across 8+ clean files. In `unittest`, `self.skipTest(reason)` is visible in the summary (`OK (skipped=1)`) and reason is shown under `-v`, but the omitted-name count reporting is unspecified.
6. **`must_not` red-ness & unnamed test changes:** PD-N1, PD-N3, PD-N5, PD-N6 are solid; PD-N2 needs an explicit `== 4` assertion; PD-N4 is blocked by findings #2 and #3; PD-N7 conflicts with `tests/test_entry_point.py` (finding #1). All 8 affected test files are listed in `## Files` (`test_install_gitleaks.py` and `test_precommit_hook.py` need no change), but the spec omits concrete breakages in `test_cli.py:25,45,124` (hardcoded target count `11`), `test_model_files.py:593`, `test_agent_files.py:1149`, and `test_entry_point.py:35`.
7. **Too much for one build? Best cut:** Yes — 21+ files across 4 concerns and >4,000 lines of tests is too much for one Luna dispatch. Best cut into two children:
   - **Child A1 (parameterize & scrub):** Add `account` to `targets.toml`/`scope.py`/`github_read.py`/`agent_files.py`; scrub all private names from the 8 test files, 3 captures, `TOOLS.md`, `CHARTER.md`, `LICENSE`; add `examples/` and `tests/test_no_private_names.py` (excluding the 3 root TOMLs until A2).
   - **Child A2 (external storage boundary):** Add `userdata.py`, the three states, checkout-data refusal, `import-data`, `test_userdata.py`, remove the 3 root TOMLs, update `cli.py`/`model_files.py`/`README.md`/`TOOLS.md`, and remove the A1 guard exclusion.

Files changed: none (read-only blind review).


