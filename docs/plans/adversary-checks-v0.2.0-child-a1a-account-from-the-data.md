# adversary-checks v0.2.0, child A1a: the account comes from the data

**Status:** LANDED — adversary-checks@b794134d (auto: land 2026-12-22; verify pending); 2026-12-20 (Claude)
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "Confirm, start A1a (Recommended)" (operator, 2026-12-20, to "A1 is now two specs. The test points are the same words you approved today. A1a (account from the data) carries PN-E2 and PN-E3. A1b (name guard and examples) carries PN-E1. … Do you confirm the intents for A1a and A1b, so Luna starts A1a now?")
**Priority:** security track
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.2.0` (data lines already there: commit `3340163`, `account` in `targets.toml` and `guard_ignore` in `known-agent-files.toml`)
**Parent:** [`adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md`](adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md) rev 2 (split; its Facts, review and decisions stand)
**Split:** operator, 2026-12-20: "Discard and split (Recommended)", after three Luna runs did not finish A1 (the third replaced an ordinary word across code and tests: 116 of 182 tests red)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

Three behaviours: `Scope` requires `account`; the account is a required, checked argument of every GitHub read; the scope and CLI tests load made-up lists.

## Change

1. `Scope.from_toml_text` requires the top-level key `account`: `^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$`, checked with `fullmatch`. Missing or wrong: the same `ValueError` as any broken target list. `Scope.account` returns it. Compared without regard to case. Owners of `own` targets are not tied to it.
2. `github_read.get`, `agent_files.run` and `agent_files.checkout_name` take `account` as a required keyword argument, with no default. `github_read` checks it again with the same pattern and escapes it in the path patterns. The five reading calls stay exactly these five. `cli.py` passes `scope.account`.
3. `tests/test_scope.py` and `tests/test_cli.py` load made-up lists (`Scope.from_toml_text` or a fixture file under `tests/fixtures/`), never the checkout's `targets.toml`. Made-up names only: `example-owner`, `mac-one`, `mac-two`, `example-project`.
4. New unit test: the pattern builder refuses an account with `.`, `*`, `/`, or `-` at the start or the end, before any call.

## Files

| File | Change |
|---|---|
| `adversary_checks/scope.py` | key `account` |
| `adversary_checks/github_read.py`, `adversary_checks/checks/agent_files.py` | account as argument |
| `adversary_checks/cli.py` | passes it on |
| `tests/test_scope.py`, `tests/test_cli.py`, `tests/test_github_read.py`, `tests/test_agent_files.py` | made-up lists; the argument; the new refusal test |
| `tests/fixtures/targets-example.toml` | new, made-up content |
| `tests/test_host_posture.py` | `account` added to its inline made-up lists only (spec omission found at verification, Claude, 2026-12-20: `Scope` now requires the key) |

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `targets.toml` | reader `scope.py:88`; writer: a person (line already added, `3340163`) | one more required key |
| account name | fixed in `github_read.py:19-22`, `checks/agent_files.py` (406, 567, 578, 604, 628, 645) | from `Scope` |

## Acceptance

```yaml
must:
  - id: PN-M1
    text: All four checks give the same outcome and items on m4 as before the change.
must_not:
  - id: PN-N4
    text: A GitHub call outside the five fixed ones, for another account, or without an account is made. (Mutant - account check in github_read removed, so `.*` or `a/b` is taken; default value added.)
  - id: PN-N5
    text: A target list without account, or with a wrong one, is accepted. (Red on the old code.)
evidence:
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

## Rules

- `python -m unittest discover -s tests -t .` green, under the m4 python 3.13.
- Report each Acceptance item with its command and output.

## What NOT to do

- **Never run a search-and-replace across files.** Change only the lines this spec names. Identifiers, rule ids and test names that contain an ordinary word (for example `github-read`, `github-token`) stay exactly as they are.
- Do not edit `targets.toml`, `known-agent-files.toml` or `approved-models.toml`. They are the operator's data.
- No examples folder, no guard test, no change to `TOOLS.md`, `CHARTER.md`, `README.md` or `tests/captures/`: that is A1b.
- No real private name in a test, a message or the report. Do not print the content of the data files.
- No new dependency. Do not skip hooks, do not open a pull request, do not touch `memory-bank/`.
- If a step cannot be done as written, stop and report which step and why.
