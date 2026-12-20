# adversary-checks v0.2.0, child A: private data lives outside the program

**Status:** PLANNED — 2026-12-20; waits for Neon's blind review, then the operator's word on the intents
**Priority:** security track
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.2.0` (from `main`)
**Parent:** [`adversary-checks-v0.2.0-macs-and-prompt-attacks.md`](adversary-checks-v0.2.0-macs-and-prompt-attacks.md), first section
**Asked by:** operator, 2026-12-20: "are we able to separate data from code? we need this to protect my privacy or any one use this tool. we should build this first before I ask him"
**Settled:** operator, 2026-12-20, "yes": a new private repository for the program, the current one stays as the archive
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Prior art:** `docs/plans/adversary-checks-harness-bootstrap.md` put `targets.toml` beside the program; no document about separating it. List of slugs read; the similarity search had no credential in this session (2026-12-20)

This child makes the program work without private files in its folder. The next child (B) copies the clean result into the new repository without history; child C adds
`make install`, `make run` and `make uninstall`. Nobody outside is invited before B is verified.

## Facts (read on `main`, 2026-12-20)

- `scope.py:88` reads `<checkout>/targets.toml`; `cli.py:173` and `checks/model_files.py:212` read `<checkout>/approved-models.toml`; `cli.py:304` reads `<checkout>/known-agent-files.toml`;
  `cli.py:39` writes `<checkout>/results/`.
- The account name is fixed in `github_read.py:19-22` and `checks/agent_files.py` (lines 406, 567, 578, 604, 628, 645).
- `gitleaks.toml` holds rules, no private data, and stays. `tools/` and the hook stay.
- Account and Mac names are also in `tests/` and in the recorded samples in `tests/captures/`.

## Change

1. **New module `adversary_checks/userdata.py`**, the only place that knows the folders. Home comes from `pwd.getpwuid(os.getuid()).pw_dir`, not from the environment.
   - Data: `~/.config/adversary-checks/` with `targets.toml`, `known-agent-files.toml`, `approved-models.toml`.
   - Results: `~/.local/state/adversary-checks/results/`, made with mode 0700; result files 0600, written as today.
   - A data folder or file must belong to the current user, be no symbolic link, and give group and others no rights. Files are opened with `O_NOFOLLOW` and checked on the open descriptor.
2. **Three states, never mixed up:**
   - The data folder does not exist: *not set up*.
   - The folder exists and the file a check needs is right: as today.
   - Anything else (file missing, unreadable, wrong owner or rights, link, broken content): `error`, exit code 2, with the file's name and the reason, never its content.
3. **Not set up:** `host-posture` runs for the Mac it is started on, with no accepted port and no accepted key, and says so in one line. `secret-exposure`, `model-files` and `agent-files` print
   `<check> not set up`, write no result and end with the new exit code 4. `host-posture` on a Mac that is missing from an existing `targets.toml` is still refused (3).
4. **Data in the program folder is refused:** when one of the three files lies in the checkout, every check ends with code 2 and names the command of point 5.
5. **`bin/adversary-checks import-data <folder>`** reads the three files there, validates each with the loader the checks use, and only then writes all of them to the data folder (0700, files 0600).
   It never overwrites: an existing data folder is an error. It deletes nothing. On any error no data folder is left behind.
6. **The account comes from the data:** `targets.toml` gets one required key `account` (GitHub's rules for a user name, checked). `github_read.get` takes it as an argument; the five fixed reading
   calls stay exactly these five. `import-data` refuses a `targets.toml` without it.
7. **Examples:** `examples/` with the three files and made-up names (`example-owner`, `mac-one`, UUID of zeros and ones), loadable by the loaders.
8. **Tests and samples** use the made-up names. The real three files leave the branch; they stay in the archive's history and in the operator's data folder.
9. **Guard test** `tests/test_no_private_names.py`: takes account, Mac names, hardware ids and repository names from the data folder of the Mac it runs on and searches every tracked file.
   It reports file and number of hits, never the name. Names shorter than 5 characters and the project's own name are left out and counted. Without a data folder it is *skipped*, with the reason.
10. `README.md` and `TOOLS.md`: where the data lies, the four exit codes, how to set up.

## Files

| File | Change |
|---|---|
| `adversary_checks/userdata.py` | new |
| `adversary_checks/scope.py` | reads through `userdata`, key `account` |
| `adversary_checks/cli.py` | folders, not set up, `import-data` |
| `adversary_checks/github_read.py` | account as argument |
| `adversary_checks/checks/agent_files.py` | account as argument |
| `adversary_checks/checks/model_files.py` | no path of its own |
| `examples/targets.toml`, `examples/known-agent-files.toml`, `examples/approved-models.toml` | new |
| `targets.toml`, `known-agent-files.toml`, `approved-models.toml` | removed |
| `.gitignore` | the three names at the top folder |
| `README.md`, `TOOLS.md` | setup |
| `tests/test_userdata.py`, `tests/test_no_private_names.py` | new |
| `tests/test_agent_files.py`, `tests/test_cli.py`, `tests/test_github_read.py`, `tests/test_scope.py`, `tests/test_secret_exposure.py`, `tests/test_model_files.py`, `tests/test_host_posture.py`, `tests/test_entry_point.py` | folders, made-up names |
| `tests/captures/gitleaks-8.30.1.md`, `tests/captures/macos-26.5-host-posture.md`, `tests/captures/macos-27.3-host-posture.md` | made-up names |

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| the three data files | readers as in Facts; writer: a person | `userdata.py`; writer: a person or `import-data` |
| `results/` | writer `cli.py`; reader: a person | new folder; old results stay where they are, untouched |
| exit codes 0 to 3 | a person; no schedule yet | unchanged, 4 is new |
| account name | `github_read.py`, `agent_files.py` | from `targets.toml` |

## Acceptance

```yaml
must:
  - id: PD-M1
    text: With the operator's data moved by import-data, all four checks give the same outcome and the same items as before the change.
  - id: PD-M2
    text: Without a data folder, host-posture checks this Mac with no accepted port or key, and says that it is not set up.
must_not:
  - id: PD-N1
    text: A missing, foreign, linked, group-readable or broken data file counts as an empty list or as a pass. (Mutant - each test of owner, rights and link removed in turn; a missing file read as empty.)
  - id: PD-N2
    text: secret-exposure, model-files or agent-files end with code 0 when nothing is set up. (Red on the old code - there is no such state.)
  - id: PD-N3
    text: import-data overwrites a file, or leaves a half-filled data folder after an error. (Mutant - overwrite allowed; folder written before the last file is validated.)
  - id: PD-N4
    text: A private name is in a tracked file. (Red on the old code.)
  - id: PD-N5
    text: The guard, an error text or a result prints a private name it found. (Mutant - name added to the message.)
  - id: PD-N6
    text: A GitHub call outside the five fixed ones, or for another account, is made. (Mutant - account pattern widened.)
  - id: PD-N7
    text: A test reads or writes the real data folder, except the guard test, which only reads. (Positive control - a fake home with a trap file.)
evidence:
  - id: PD-E1
    proves: [PD-N1, PD-N2, PD-N3, PD-N5, PD-N6, PD-N7, PD-M2]
    mode: offline
    intent: We break the new version on purpose. It must notice every damaged or missing data file and must never say "all good" when nothing is set up.
  - id: PD-E2
    proves: [PD-N4]
    mode: offline
    intent: We search the whole program for your account, your Macs and your repository names. It must find them in today's version and none in the new one.
  - id: PD-E3
    proves: [PD-M1]
    mode: live
    intent: On m4 all four checks run once before and once after the move. Both results must be the same. The checks only read; your old files stay until you have seen this.
interface:
  - "bin/adversary-checks import-data <folder>"
  - "exit code 4: not set up"
```

## What NOT to do

- No real private name, hardware id or result in a test, an error text, this repository or the report.
- No second way to choose the data folder (no environment variable, no option): a wrong folder must not be possible by accident.
- No new dependency, no change to what the checks look for, no schedule, no Makefile (child C).
- Do not delete old results or old data. Do not create or push the new repository (child B).
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`.
