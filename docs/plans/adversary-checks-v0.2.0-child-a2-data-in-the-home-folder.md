# adversary-checks v0.2.0, child A2: each user's data lies in the home folder

**Status:** PLANNED — 2026-12-20; after A1 has landed; rev 2 after Neon's second review (READY WITH FIXES, all taken over); next the operator's word on the intents
**Priority:** security track
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.2.0` (from `main`)
**Parent:** [`adversary-checks-v0.2.0-macs-and-prompt-attacks.md`](adversary-checks-v0.2.0-macs-and-prompt-attacks.md), first section
**Asked by:** operator, 2026-12-20: "are we able to separate data from code? we need this to protect my privacy or any one use this tool. we should build this first before I ask him"
**Settled:** operator, 2026-12-20: "yes" to a new private repository for the program, the current one stays as the archive; "sure" to its name `device-check`, then `security-check` (renamed from `device-check`, operator, 2026-12-20: "security-check (Recommended)")
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Prior art:** `docs/plans/adversary-checks-harness-bootstrap.md` put `targets.toml` beside the program; no document about separating it. List of slugs read; the similarity search had no credential in this session (2026-12-20)
**Review:** Neon, 2026-12-20, on the single spec: NOT READY, six blocking findings; all taken over, split in two as it proposed (`docs/reviews/2026-12-20-adversary-checks-private-data-neon.md`)

Three new behaviours: data and results lie in the home folder, "not set up" is a state of its own, one command moves existing data.

## Facts (read on `main`, 2026-12-20)

- Readers beside the program: `scope.py:88` (`targets.toml`), `cli.py:173` and `checks/model_files.py:212` (`approved-models.toml`), `cli.py:304` (`known-agent-files.toml`). Writer: `cli.py:39` (`results/`).
- `cli.py:265` loads the targets before the options of `model-files` and `agent-files` are checked (266-273).
- `tests/test_entry_point.py` starts the program as a process of its own; a patch in the test does not reach it.
- A broken `approved-models.toml` writes no result today, a broken `known-agent-files.toml` writes one.
- `model-files` and `agent-files` ask whether this Mac is on the list before they read their second file; two tests expect that (`test_model_files.py` test 16, `test_agent_files.py` test 22).
- `scope.py:93` and `model_files.py:45` open without `O_NONBLOCK`: a pipe in place of a file would hang the check.
- `cli.py:39-47` quietly changes an existing `results/` folder from 0755 to 0700; two tests in `test_cli.py` expect that.

## Change

1. **New module `adversary_checks/userdata.py`**, the only place that knows the folders. Home is `pwd.getpwuid(os.getuid()).pw_dir`, in one function `home()`.
   - Data: `~/.config/adversary-checks/`. Results: `~/.local/state/adversary-checks/results/`, 0700, files 0600, written as today.
   - `home()` must be a folder (a link to a folder is followed only here, as macOS does with `/var`), belong to the user and not be writable by group or others.
   - The folder `adversary-checks` and each file belong to the current user, are no links, give group and others no rights, and are of the right type: files `S_ISREG`, folders `S_ISDIR`. The folders above it
     (`.config`, `.local`, `.local/state`) must be real folders of the user that group and others cannot write to (0755 is fine, 0775 and 0777 are errors); their rights are never changed.
   - Files are opened with `O_RDONLY | O_NOFOLLOW | O_NONBLOCK` and checked on the open descriptor.
   - The results folder and `~/.local/state/adversary-checks` are made one step at a time with `mkdir`, never `parents=True`. An existing folder with wrong rights is an error, never quietly changed; the two tests that
     expect the old behaviour change.
2. **Three states**, decided with `lstat` from the home folder downwards, never with `exists()`:
   - *not set up*: `.config` or `.config/adversary-checks` gives exactly `ENOENT`, and everything above it is right;
   - *right*: folder and every file this check needs are right. `host-posture` and `secret-exposure` need `targets.toml`; `model-files` also `approved-models.toml`; `agent-files` also `known-agent-files.toml`;
   - *error*: anything else, also a dangling link, `EACCES`, `ENOTDIR`, an empty folder, a pipe. Exit code 2, file name and reason on stderr, never content, and the usual last line `<check> <host> error` on stdout
     as today. No result is written, for every check alike.
   - **Order:** options (point 4), then the state of the folder and `targets.toml`, then whether this Mac is on the list (refused: 3, the second file is not read), then the second file.
3. **Not set up:** `host-posture` checks the Mac it runs on with no accepted port and no accepted key. It prints "no settings found: strict defaults" on stdout before the last line, writes a result with
   `targets_sha256: null`, and ends as usual (0, 1, 2); an identity that cannot be read stays refused (3). The other three print `<check> not set up`, write no result and end with the new code 4.
   A Mac missing from an existing `targets.toml` is still refused (3).
4. **Options are checked before any data is read.**
5. **Data beside the program is refused:** when one of the three names exists in the top folder of the checkout (`lstat`, so a dangling link counts) in the top folder of the checkout, every check ends with code 2 and names `import-data`. `import-data` itself is allowed.
6. **`bin/adversary-checks import-data <folder>`**:
   - Reads each source file once into memory (`O_NOFOLLOW | O_NONBLOCK`, `S_ISREG`), validates exactly those bytes with the loader the checks use, and later writes exactly those bytes.
   - Checks `~/.config` with `lstat` and makes it only on `ENOENT`, never removes it. Then makes the data folder with one `mkdir` (0700; never a rename). If the folder exists, even empty, it ends with code 2 and touches
     nothing.
   - Writes each file to a hidden temporary name in that folder (`O_CREAT | O_EXCL`, 0600), `fsync`, then `os.replace` to its name, so that a check running at the same time sees a missing file (error) but never an empty
     or half-written one.
   - If anything fails it removes only what this run made. It never deletes the source. Two at once: one wins, the other gets the error and removes nothing. A broken source file is named on stderr, without content.
7. `model_files.run` needs `approved`; without it, it raises. No path of its own.
8. The three real files leave the branch; `.gitignore` names them. The guard test of A1 reads the data folder instead, and its exception for the three files goes.
9. Tests that start a process use a small starter that replaces `userdata.home` and then calls `cli.main`. `test_entry_point_ignores_cwd_and_pythonpath_package` starts the real launcher with a wrong option (code 2),
   which by point 4 reads no data, so it still proves the isolation. The control of PD-N6 runs the whole suite in one process with `userdata.home` replaced, because `pwd` ignores `HOME`.

## Files

| File | Change |
|---|---|
| `adversary_checks/userdata.py` | new |
| `adversary_checks/scope.py`, `adversary_checks/cli.py`, `adversary_checks/checks/model_files.py` | read through it |
| `targets.toml`, `known-agent-files.toml`, `approved-models.toml` | removed |
| `.gitignore`, `README.md`, `TOOLS.md` | names; set-up, states, exit codes |
| `tests/test_userdata.py` | new |
| `tests/test_entry_point.py`, `tests/test_cli.py`, `tests/test_scope.py`, `tests/test_model_files.py`, `tests/test_agent_files.py`, `tests/test_secret_exposure.py`, `tests/test_host_posture.py`, `tests/test_no_private_names.py` | folders |

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| the three data files | as in Facts; writer: a person | `userdata.py`; writer: a person or `import-data` |
| `results/` | writer `cli.py`; reader: a person | new folder; old results stay where they are |
| exit codes 0 to 3 | a person; no schedule yet | unchanged, 4 is new |

## Acceptance

```yaml
must:
  - id: PD-M1
    text: With the operator's data moved by import-data, all four checks give the same outcome and items as before.
  - id: PD-M2
    text: Without a data folder host-posture checks this Mac with no accepted port or key and says so.
must_not:
  - id: PD-N1
    text: A missing, foreign, linked, group-readable or broken file or folder counts as empty, as a pass, or as not set up. (Mutant - each test of owner, rights, link and errno removed in turn; exists() instead of lstat.)
  - id: PD-N2
    text: secret-exposure, model-files or agent-files end with another code than 4, or write a result, when nothing is set up. (Red on the old code.)
  - id: PD-N3
    text: import-data changes an existing folder, even an empty one, or removes something it did not make. (Mutant - rename over the folder; clean-up of the whole folder by the loser of two runs.)
  - id: PD-N4
    text: import-data leaves a folder behind after an error, writes before all three files are valid, or lets a reader see an empty or half-written file. (Mutant - order changed; written in place without temporary name.)
  - id: PD-N5
    text: An error text of a check or of import-data holds content of a data file. (Mutant - exception text printed.)
  - id: PD-N7
    text: A check hangs on a pipe, quietly changes the rights of an existing folder, or reads the second file on a Mac that is not on the list. (Red on the old code for the pipe and the rights; mutant - order changed.)
  - id: PD-N6
    text: A test touches the real data or results folder, except the guard test, which only reads. (Control - a run of the whole suite with a fake home that holds a trap, and no new file in the real one.)
evidence:
  - id: PD-E1
    proves: [PD-N1, PD-N2, PD-N5, PD-N6, PD-N7, PD-M2]
    mode: offline
    intent: We damage or remove your data files in a test folder. The program must report every damage as an error and must never say "all good" when nothing is set up.
  - id: PD-E2
    proves: [PD-N3, PD-N4]
    mode: offline
    intent: We break off the move in the middle and start it twice at once. Nothing that was there before may be changed, and nothing half-finished may be left.
  - id: PD-E3
    proves: [PD-M1]
    mode: live
    intent: On m4 all four checks run before and after the move. The results must be the same. Your old files stay until you have seen this.
interface:
  - "bin/adversary-checks import-data <folder>"
  - "exit code 4: not set up"
```

## What NOT to do

- No second way to choose the data folder (no environment variable, no option): a wrong folder must not be possible by accident.
- No new dependency, no schedule, no Makefile (child C), no new repository (child B). Do not delete old results or old data.
- No real private name in a test, a message or the report. Do not skip hooks, do not open a pull request, do not touch `memory-bank/`.
