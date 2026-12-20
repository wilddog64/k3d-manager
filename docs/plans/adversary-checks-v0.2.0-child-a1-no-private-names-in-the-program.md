# adversary-checks v0.2.0, child A1: no private name in the program

**Status:** SPLIT — 2026-12-20 (operator: "Discard and split (Recommended)") into [`…-child-a1a-account-from-the-data.md`](adversary-checks-v0.2.0-child-a1a-account-from-the-data.md) and [`…-child-a1b-name-guard-and-examples.md`](adversary-checks-v0.2.0-child-a1b-name-guard-and-examples.md); dispatch `adc-a1-names-luna` abandoned after three runs
**Intent approved:** operator, 2026-12-20
**guard_ignore filled:** operator, 2026-12-20: "Approve both (Recommended)", to two ordinary words that are also private repository names (the words stay in the private data file, not here); written into `known-agent-files.toml` by Claude in the worktree, with that approval.
**Intent approval words:** "approved" (operator, 2026-12-20, to "Do you approve these three test points (PN-E1, PN-E2, PN-E3) for adversary-checks A1, so that Luna can start building?", with the three intents in full)
**Priority:** security track
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.2.0` (from `main`)
**Parent:** [`adversary-checks-v0.2.0-macs-and-prompt-attacks.md`](adversary-checks-v0.2.0-macs-and-prompt-attacks.md), first section
**Asked by:** operator, 2026-12-20: "are we able to separate data from code? we need this to protect my privacy or any one use this tool. we should build this first before I ask him"
**Settled:** operator, 2026-12-20: "yes" to a new private repository for the program, the current one stays as the archive; "sure" to its name `device-check`, then `security-check` (renamed from `device-check`, operator, 2026-12-20: "security-check (Recommended)")
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Prior art:** `docs/plans/adversary-checks-harness-bootstrap.md` put `targets.toml` beside the program; no document about separating it. List of slugs read; the similarity search had no credential in this session (2026-12-20)
**Review:** Neon, 2026-12-20, on the single spec: NOT READY, six blocking findings; all taken over, split in two as it proposed (`docs/reviews/2026-12-20-adversary-checks-private-data-neon.md`)

Three new behaviours: the account comes from the data, made-up names everywhere else, a test that keeps it so. The three data files stay where they are; child A2 moves them.

## Facts (read on `main`, 2026-12-20)

- The account name is fixed in `github_read.py:19-22` and `checks/agent_files.py` (lines 406, 567, 578, 604, 628, 645), and stands in `LICENSE:1`, `TOOLS.md:12` and five test files.
- A Mac's name is in `TOOLS.md:8`, `tests/test_model_files.py` and the three recorded samples in `tests/captures/`. A repository name is in `CHARTER.md:3` and `:23`.
- `targets.toml` has no key for the account. `scope.py:13` accepts owners in small letters only.
- One real repository name is an ordinary word that the program uses in many places, and the program's own name is in the list of known repositories (Neon).
- `tests/test_scope.py` and `tests/test_cli.py` load the real `targets.toml` of the checkout and expect its real names and its count of targets.
- Two-letter nicknames of Macs stand in `tests/captures/macos-26.5-host-posture.md`, `tests/test_host_posture.py` and `tests/test_cli.py`; they are in no data file.

## Change

1. `targets.toml` gets one required top-level key `account`: `^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$`, checked with `fullmatch`. Missing or wrong: the same error as any broken target list. `Scope`
   carries it. Compared without regard to case, as today. Owners of `own` targets are not tied to it.
   For the check of point 6 on the old code, the verifier adds `account` to a scratch copy of `targets.toml`.
2. `github_read.get`, `agent_files.run` and `agent_files.checkout_name` take `account` as a required keyword argument; it is checked again with the same pattern in `github_read` and escaped in the
   path patterns. The five reading calls stay exactly these five. No default value anywhere. A unit test gives the pattern builder an account with `.`, `*`, `/` and `-` at the start or end: all refused.
3. `tests/test_scope.py` and `tests/test_cli.py` load made-up lists (`Scope.from_toml_text` or a fixture file), never the checkout's `targets.toml`.
   Tests, samples, `TOOLS.md` and `CHARTER.md` use made-up names, also in place of the two-letter Mac nicknames: `example-owner`, `mac-one`, `mac-two`, `example-project`. What a sample proves stays word for word. `LICENSE` is not changed: a licence names its owner.
4. `examples/` with `targets.toml`, `known-agent-files.toml`, `approved-models.toml`, made-up content, each loadable by its loader (tested).
5. Guard test `tests/test_no_private_names.py`:
   - It takes from the real data files: account, owners of targets, target and repository names, Mac names, hardware ids, names of accepted ssh keys, and the user name in a home path of a `[[link]]`. It searches
     every tracked text file, without regard to case.
   - Left out: the three data files themselves; line 1 of `LICENSE` for the account only; the program's own name (`adversary-checks`, and later `security-check`); repository names shorter than 5 characters (account and
     Mac names are never left out for length); and the words of an optional list `guard_ignore = [...]` in `known-agent-files.toml`, so that the ordinary words stay in the private data, not in the program.
     How many were left out is printed as a number. Example names of point 3 are never private.
   - On a hit it fails with file, line number and kind ("account", "mac"), never with the name or the line.
   - Data files missing: skipped with the reason. Data files broken: it fails.

## Files

| File | Change |
|---|---|
| `adversary_checks/scope.py` | key `account` |
| `adversary_checks/github_read.py`, `adversary_checks/checks/agent_files.py` | account as argument |
| `adversary_checks/cli.py` | passes it on |
| `targets.toml` | one new line `account` |
| `known-agent-files.toml` | optional `guard_ignore`, filled by the operator, never by the worker |
| `examples/targets.toml`, `examples/known-agent-files.toml`, `examples/approved-models.toml` | new |
| `TOOLS.md`, `CHARTER.md`, `README.md` | made-up names; the new key |
| `tests/test_no_private_names.py`, `tests/test_examples.py` | new |
| `tests/test_agent_files.py`, `tests/test_cli.py`, `tests/test_github_read.py`, `tests/test_scope.py`, `tests/test_secret_exposure.py`, `tests/test_model_files.py`, `tests/test_host_posture.py`, `tests/test_entry_point.py` | made-up names, argument |
| `tests/captures/gitleaks-8.30.1.md`, `tests/captures/macos-26.5-host-posture.md`, `tests/captures/macos-27.3-host-posture.md` | made-up names |

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `targets.toml` | reader `scope.py:88`; writer: a person | one more required key |
| account name | `github_read.py`, `checks/agent_files.py` | from `Scope` |

## Acceptance

```yaml
must:
  - id: PN-M1
    text: All four checks give the same outcome and items on m4 as before the change.
must_not:
  - id: PN-N1
    text: A private name is in a tracked file outside the three data files and the licence line. (Red on the old code.)
  - id: PN-N2
    text: The guard prints a name or a line it found. (Mutant - name added to the message.)
  - id: PN-N3
    text: The guard passes when it read no data or broken data. (Mutant - broken data gives an empty list; missing data passes without being skipped.)
  - id: PN-N4
    text: A GitHub call outside the five fixed ones, for another account, or without an account is made. (Mutant - account check in github_read removed, so `.*` or `a/b` is taken; default value added.)
  - id: PN-N5
    text: A target list without account, or with a wrong one, is accepted. (Red on the old code.)
evidence:
  - id: PN-E1
    proves: [PN-N1, PN-N2, PN-N3]
    mode: offline
    intent: We search the whole program for your account, your Macs and your repository names. It must find them in today's version and none in the new one, and it must never print a name it finds.
  - id: PN-E2
    proves: [PN-N4, PN-N5]
    mode: offline
    intent: We try to make the program ask GitHub about someone else's account. It must refuse before any call goes out.
  - id: PN-E3
    proves: [PN-M1]
    mode: live
    intent: On m4 all four checks run before and after the change. The results must be the same. The checks only read.
interface:
  - "targets.toml: account = \"<GitHub name>\""
```

## What NOT to do

- No real private name in a test, a message or the report. Do not print the content of the data files.
- Do not move the data files (A2), no change to what a check looks for, no new dependency.
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`.
