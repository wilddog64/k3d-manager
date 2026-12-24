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



## Second round (children A1 and A2, run `review-adc-private-data-r2-neon`)

**Result:** A1 READY WITH FIXES, A2 READY WITH FIXES; every finding taken over in rev 2 of both.

  /Users/cliang/.pyenv/versions/3.13.6/lib/python3.13/site-packages/_pytest/pathlib.py:95: PytestWarning: (rm_rf) error removing /private/tmp/pytest-of-cliang/garbage-518bc3ab-e6e6-446c-9353-6ef68ac482af
  <class 'OSError'>: [Errno 66] Directory not empty: '/private/tmp/pytest-of-cliang/garbage-518bc3ab-e6e6-446c-9353-6ef68ac482af'
    warnings.warn(

-- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html
1 passed, 12 warnings in 0.24s
   99d41749..4ee71e8f  HEAD -> k3d-manager-v1.52.0
run: /Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-adc-private-data-r2-neon.run
status: bin/k3dm-codex-dispatch status review-adc-private-data-r2-neon
exit 0
### Child A1 (`docs/plans/adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md`): **READY WITH FIXES**

#### Blocking findings

1. **Guard test fails on clean files because the program's own repository/CLI name is listed in `known-agent-files.toml`, and two hit files are missing from `## Files` (Q1, Q2).**
   - **Location:** `known-agent-files.toml:9`; hits at `bin/<launcher>:2`, `gitleaks.toml:1`, `README.md:1,4,5,13,25`, `CHARTER.md:4`, `tests/test_entry_point.py:31,73`.
   - **Failing case:** `known-agent-files.toml` contains a `[[repository]]` entry equal to the program's own 16-character hyphenated repository/CLI name. Because it is at least 5 characters long and contains a hyphen (not letters-only), A1's guard test treats it as a private name and fails on all five files above. `bin/<launcher>` and `gitleaks.toml` are not in A1's `## Files`, and `tests/test_entry_point.py:73` explicitly asserts that `README.md` documents the launcher command.
   - **Fix:** Exempt the program's own repository/command name in `tests/test_no_private_names.py` (then neither `bin/<launcher>` nor `gitleaks.toml` needs to be edited in A1).

2. **`PN-N4` mutant "account not escaped" is an equivalent mutant and cannot be caught by tests (Q6).**
   - **Location:** A1 Change 1–2, `PN-N4`; `adversary_checks/github_read.py:18-23`.
   - **Failing case:** `account` is validated against `^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$` before building the five path patterns. Outside a regex character class `[...]`, none of `A-Za-z0-9-` is a regex metacharacter, so removing `re.escape(account)` produces an identical matcher for every valid `account`. No test of `github_read.get` can turn red on that mutant alone.
   - **Fix:** Replace that mutant with a catchable one (for example, removing or weakening the `account` pattern check in `github_read.py` so `.*` or `a/b` is accepted), or specify a direct unit test on the pattern builder with a metacharacter input.

#### Should-fix findings

3. **Guard exceptions are wider than intended and miss distinctive private names (Q1).**
   - **Location:** A1 Change 5; `known-agent-files.toml` (135 `[[repository]]` entries).
   - **Concrete counts:** 9 repository names are skipped for length `< 5` (lengths 2–4); 21 are skipped for being `>= 5` characters and letters-only. Only 2 of those 21 actually match any tracked file; the other 19 include distinctive single-word/compound project names (lengths 6–13) that are silently ignored.
   - In addition, "names shorter than 5 characters" is not scoped to repository names, so a 3–4 character `account` or Mac name would also be skipped.
   - Also not extracted by the guard: `[[target]]` `owner` (if different from `account`), `[[link]]` target paths in `known-agent-files.toml` (which contain an OS username in a home path — 0 hits outside data files today), and `local:...` checkout paths.
   - **Fix:** Scope the `< 5` exception to repository names (never `account` or Mac names), extract `target.owner`, and decide whether skipping all 21 letters-only repository names (rather than a small explicit allowlist of common words) is acceptable.

4. **Testing A1 while real data files remain in the checkout requires decoupling `test_scope.py` and `test_cli.py` from the live `targets.toml` (Q2).**
   - **Location:** `tests/test_scope.py:16,32,47,63-77`; `tests/test_cli.py:25,78,126,136,150`.
   - **Failing case:** Both files currently load the checkout's real `targets.toml` via `load_default_scope()` / `load_default_scope_and_digest()` and assert real slugs (`test_cli.py:126` also hardcodes 11 `own` targets). Replacing those slugs with `example-owner/example-project` while the real `targets.toml` still lies in the checkout causes `ScopeRefused` (exit 3).
   - **Fix:** Note explicitly in A1 that `test_scope.py` and `test_cli.py` must use fixture `targets.toml` / `Scope.from_toml_text` with made-up names instead of the checkout's `targets.toml` (both files are already in `## Files`).

5. **`PN-N1` pre-fix red check on `main` fails on missing `account` before scanning tracked files (Q6).**
   - **Location:** A1 `PN-N1`, `PN-N3`; `targets.toml` on `main`.
   - **Failing case:** On pre-fix `main`, `targets.toml` has no top-level `account` key. If `test_no_private_names.py` treats missing `account` as broken data (required by `PN-N3`), running it unmodified on `main` fails on data validation rather than reporting private-name hits.
   - **Fix:** Clarify that pre-fix verification of `PN-N1` adds `account` to a scratch copy of `targets.toml` (or that the guard also reads `target.owner` when verifying pre-fix).

6. **Minor (Q1/Q2):** Short 2-character Mac nicknames appear in `tests/captures/macos-26.5-host-posture.md:586-609`, `tests/test_host_posture.py:108`, and `tests/test_cli.py:93,100,111,118`. They are not in `targets.toml` (so the guard will not catch them); scrub them during A1's edits to those files. All existing tests that need signature updates (`Scope.from_toml_text` in `test_scope.py`, `test_cli.py`, `test_host_posture.py`; `Scope(...)` in `test_model_files.py:84,590,660`; `scope = object()` and `checkout_name(...)` in `test_agent_files.py:736,747,767,854,1029,1052,1084,1110,1170,1277`) are already listed in A1's `## Files`.

---

### Child A2 (`docs/plans/adversary-checks-v0.2.0-child-a2-data-in-the-home-folder.md`): **READY WITH FIXES**

#### Blocking findings

1. **A concurrent reader during `import-data` is not safe: it can read a 0-byte or truncated file and report false findings or false refusals (Q4).**
   - **Location:** A2 Change 6; `adversary_checks/checks/model_files.py:59-61`; `adversary_checks/checks/agent_files.py:113-118`.
   - **Failing case:** Change 6 creates the live data directory with `mkdir` first, then opens each target file directly at its final path with `O_EXCL` and writes it. Between `os.open(..., O_CREAT | O_EXCL)` (0 bytes on disk) and completion of `write()`, a concurrent check sees a valid 0600 regular file owned by the user:
     - For `approved-models.toml` and `known-agent-files.toml`, an empty file is **valid TOML** (`load_approved` returns `{}`; `load_known` returns empty sets), causing `model-files` or `agent-files` to report false findings (exit 1, and for `agent-files` the worm-infection warning).
     - For `targets.toml`, a partial write at a table boundary can parse as valid TOML missing later `[[target]]` or `[[host]]` rows, causing false refusals (exit 3).
   - **Fix:** Inside the freshly `mkdir`'d data folder, write each file to a hidden temporary file (`O_CREAT | O_EXCL`, 0600), `fsync`, and `os.replace` into its final name (readers then never see a 0-byte or truncated file; at worst they see a missing file = *error*, exit 2). Also specify:
     - Read each source file once into memory (`O_NOFOLLOW | O_NONBLOCK`, `S_ISREG`), validate those exact bytes, and write those exact bytes (eliminating source TOCTOU).
     - Handle missing `~/.config` explicitly: `lstat`-validate `~/.config` (refusing symlinks/foreign ownership before `mkdir`) and create `~/.config` only if `ENOENT`, without removing `~/.config` if a racing `import-data` wins the `mkdir` of the data folder.

2. **Several owner/rights/link/type/errno cases are unspecified or contradict existing behavior (Q3).**
   - **Location:** A2 Change 1–2, `PD-N1`; `adversary_checks/scope.py:93`, `adversary_checks/checks/model_files.py:45`, `adversary_checks/cli.py:39-47`, `tests/test_cli.py:98-102,116-120`.
   - **Failing cases:**
     - **`home()` itself:** Change 2 says "decided with `lstat` from the home folder downwards" and "everything above it is right", but Change 1 never defines what makes `home()` itself right (e.g., symlinked home as in `tests/test_agent_files.py:424`, `/var` -> `/private/var` in temp dirs, foreign-owned home, or `ENOENT`/`EACCES` on `home()`).
     - **Non-regular files (FIFO hang):** A user-owned `0600` FIFO at `targets.toml` or `approved-models.toml` is not a link, belongs to the current user, and gives group/others no rights. Neither `scope.py:93` nor `model_files.py:45` passes `O_NONBLOCK`, so `os.open(..., O_RDONLY | O_NOFOLLOW)` hangs indefinitely. Change 1 must require `S_ISREG` for files, `S_ISDIR` for the data/results folders, and `O_NONBLOCK` on open.
     - **Results folder mode contradiction & intermediate directory:** Change 1 says results are "0700, files 0600, written as today", where `cli.py:39-47` (`_results_dir`) and `tests/test_cli.py:98-102,116-120` silently `fchmod` an existing `0755` `results/` to `0700` and succeed — which contradicts `PD-N1` ("A ... group-readable ... folder counts as ... a pass"). Also, Change 1 does not specify the required mode or creation/validation rules for the intermediate `~/.local/state/<app>/` directory or missing `~/.local` / `~/.local/state` (must be created step-by-step without following symlinks, not `mkdir(parents=True)`).

3. **Order between host-gate refusal (exit 3) and reading `approved-models.toml` / `known-agent-files.toml` (exit 2) is unspecified and breaks existing tests (Q6).**
   - **Location:** A2 Change 2; `adversary_checks/cli.py:165-176,290-310`; `tests/test_model_files.py:570-597` (`test_15_approved_list`, `test_16_mac_not_on_the_list`); `tests/test_agent_files.py:1076-1096` (`test_22_other_mac`).
   - **Failing case:** Today, `model-files` and `agent-files` run `_allowed_host(scope)` *before* calling `load_approved` / `load_known`, and `test_16_mac_not_on_the_list` and `test_22_other_mac` assert that `load_approved` / `load_known` is **not** called on a refused Mac. Under A2 Change 2, if `userdata.py` validates/loads all files needed by the check up front, those two tests fail. In addition, `test_15_approved_list` (`test_model_files.py:578`) asserts stdout `"model-files <host> error"` on a broken `approved-models.toml`, whereas Change 2 specifies stderr (`file name and reason on stderr`).
   - **Fix:** State the exact order (state/metadata check vs host gate vs TOML load) and whether stdout still prints `<check> <host> error` alongside stderr on broken data files.

#### Should-fix findings

4. **Checkout-data refusal (Change 5) should specify `lstat`/`lexists` and "no result written" (Q3).**
   - **Location:** A2 Change 5.
   - **Failing case:** If implemented with `exists()`, a dangling symlink at `targets.toml` in the checkout would be silently ignored instead of refused. Clarify `lexists`/`lstat` and that no result file is written when refused.

5. **Parent directories `.config`, `.local`, `.local/state` allow group/world-writable modes (Q3).**
   - **Location:** A2 Change 1.
   - **Failing case:** Checking only "real folders of the user" without rejecting `st_mode & 0o022 != 0` allows a `0777`/`0775` `.config` where another local user could rename/remove the data folder and downgrade `host-posture` to *not set up*. Reject group/world-writable parent directories (while still permitting `0755`).

6. **Clarify `PD-N6` control and `test_entry_point.py` isolation (Q5, Q6).**
   - **Location:** A2 Change 9, `PD-N6`; `tests/test_entry_point.py:21-69`.
   - Every test except `test_no_private_names.py` can run without touching the real home folder, provided:
     - `test_entry_point_ignores_cwd_and_pythonpath_package` (`tests/test_entry_point.py:42-69`) invokes the real `bin/<launcher>` with a wrong option (exit 2, reading no data) so it still tests `python3 -I` isolation on the real launcher, while `test_entry_point_runs_isolated` uses the starter from Change 9.
     - `PD-N6`'s whole-suite control is documented as an in-process run with `userdata.home` patched (since `pwd.getpwuid` ignores `HOME` and A2 forbids any env-var override).
   - All existing test files that need updates for A2 (`test_entry_point.py`, `test_cli.py`, `test_scope.py`, `test_model_files.py`, `test_agent_files.py`, `test_host_posture.py`, `test_no_private_names.py`) are listed in A2's `## Files`. `PD-N1`–`PD-N6` are otherwise genuinely red on pre-fix code or their named mutants (noting `PD-N5` must also cover `import-data` stderr when a source file has invalid TOML).

---

**Files changed:** none (read-only review; working tree clean).


