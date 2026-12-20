# adversary-checks v0.2.0, child A2: each user's data lies in the home folder

**Status:** PLANNED — 2026-12-20; after A1 has landed; second review, then the operator's word on the intents
**Priority:** security track
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.2.0` (from `main`)
**Parent:** [`adversary-checks-v0.2.0-macs-and-prompt-attacks.md`](adversary-checks-v0.2.0-macs-and-prompt-attacks.md), first section
**Asked by:** operator, 2026-12-20: "are we able to separate data from code? we need this to protect my privacy or any one use this tool. we should build this first before I ask him"
**Settled:** operator, 2026-12-20: "yes" to a new private repository for the program, the current one stays as the archive; "sure" to its name `device-check`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Prior art:** `docs/plans/adversary-checks-harness-bootstrap.md` put `targets.toml` beside the program; no document about separating it. List of slugs read; the similarity search had no credential in this session (2026-12-20)
**Review:** Neon, 2026-12-20, on the single spec: NOT READY, six blocking findings; all taken over, split in two as it proposed (`docs/reviews/2026-12-20-adversary-checks-private-data-neon.md`)

Three new behaviours: data and results lie in the home folder, "not set up" is a state of its own, one command moves existing data.

## Facts (read on `main`, 2026-12-20)

- Readers beside the program: `scope.py:88` (`targets.toml`), `cli.py:173` and `checks/model_files.py:212` (`approved-models.toml`), `cli.py:304` (`known-agent-files.toml`). Writer: `cli.py:39` (`results/`).
- `cli.py:265` loads the targets before the options of `model-files` and `agent-files` are checked (266-273).
- `tests/test_entry_point.py` starts the program as a process of its own; a patch in the test does not reach it.
- A broken `approved-models.toml` writes no result today, a broken `known-agent-files.toml` writes one.

## Change

1. **New module `adversary_checks/userdata.py`**, the only place that knows the folders. Home is `pwd.getpwuid(os.getuid()).pw_dir`, in one function `home()`.
   - Data: `~/.config/adversary-checks/`. Results: `~/.local/state/adversary-checks/results/`, 0700, files 0600, written as today.
   - The folder `adversary-checks` and each file belong to the current user, are no links and give group and others no rights. The folders above it (`.config`, `.local`, `.local/state`) must be real folders of the
     user; their rights are not changed (0755 is normal). Files are opened with `O_NOFOLLOW` and checked on the open descriptor.
2. **Three states**, decided with `lstat` from the home folder downwards, never with `exists()`:
   - *not set up*: `.config` or `.config/adversary-checks` gives exactly `ENOENT`, and everything above it is right;
   - *right*: folder and every file this check needs are right. `host-posture` and `secret-exposure` need `targets.toml`; `model-files` also `approved-models.toml`; `agent-files` also `known-agent-files.toml`;
   - *error*: anything else, also a dangling link, `EACCES`, `ENOTDIR`, an empty folder. Exit code 2, file name and reason on stderr, never content. No result is written, for every check alike.
3. **Not set up:** `host-posture` checks the Mac it runs on with no accepted port and no accepted key. It prints "no settings found: strict defaults" on stdout before the last line, writes a result with
   `targets_sha256: null`, and ends as usual (0, 1, 2); an identity that cannot be read stays refused (3). The other three print `<check> not set up`, write no result and end with the new code 4.
   A Mac missing from an existing `targets.toml` is still refused (3).
4. **Options are checked before any data is read.**
5. **Data beside the program is refused:** when one of the three files lies in the top folder of the checkout, every check ends with code 2 and names `import-data`. `import-data` itself is allowed.
6. **`bin/adversary-checks import-data <folder>`**: reads the three files, validates each with the loader the checks use, then makes the data folder with one `mkdir` (0700; never a rename) and writes the files with
   `O_EXCL`, 0600. If the folder exists, even empty, it ends with code 2 and touches nothing. If writing fails it removes only what this run made. It never deletes the source.
   Two at once: one wins, the other gets the error and removes nothing.
7. `model_files.run` needs `approved`; without it, it raises. No path of its own.
8. The three real files leave the branch; `.gitignore` names them. The guard test of A1 reads the data folder instead, and its exception for the three files goes.
9. Tests that start a process use a small starter that replaces `userdata.home` and then calls `cli.main`; one test of the real entry point uses only a wrong option (code 2), which by point 4 reads no data.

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
    text: import-data leaves a folder behind after an error, or writes before all three files are valid. (Mutant - order changed.)
  - id: PD-N5
    text: An error text holds content of a data file. (Mutant - exception text printed.)
  - id: PD-N6
    text: A test touches the real data or results folder, except the guard test, which only reads. (Control - a run of the whole suite with a fake home that holds a trap, and no new file in the real one.)
evidence:
  - id: PD-E1
    proves: [PD-N1, PD-N2, PD-N5, PD-N6, PD-M2]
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
