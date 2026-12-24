# adversary-checks v0.2.0, child A1b: made-up names, examples and the name guard

**Status:** PLANNED — 2026-12-20 (Claude); after A1a lands; intent carried word for word from A1 rev 2
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "Confirm, start A1a (Recommended)" (operator, 2026-12-20, to "A1 is now two specs. The test points are the same words you approved today. A1a (account from the data) carries PN-E2 and PN-E3. A1b (name guard and examples) carries PN-E1. … Do you confirm the intents for A1a and A1b, so Luna starts A1a now?")
**Priority:** security track
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.2.0` (data lines already there: commit `3340163`, `account` in `targets.toml` and `guard_ignore` in `known-agent-files.toml`)
**Parent:** [`adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md`](adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md) rev 2 (split; its Facts, review and decisions stand)
**Split:** operator, 2026-12-20: "Discard and split (Recommended)", after three Luna runs did not finish A1 (the third replaced an ordinary word across code and tests: 116 of 182 tests red)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Depends on:** [`adversary-checks-v0.2.0-child-a1a-account-from-the-data.md`](adversary-checks-v0.2.0-child-a1a-account-from-the-data.md)

Three behaviours: an `examples/` folder; made-up names in documents, samples and the remaining tests; a guard test that keeps private names out.

## Change

1. `examples/` with `targets.toml`, `known-agent-files.toml`, `approved-models.toml`, made-up content, each loadable by its loader (`tests/test_examples.py`).
2. `TOOLS.md`, `CHARTER.md`, `README.md`, `tests/captures/*.md` and the tests not changed by A1a use made-up names, also in place of the two-letter Mac nicknames: `example-owner`, `mac-one`, `mac-two`, `example-project`. What a sample proves stays word for word. `LICENSE` is not changed. `README.md` documents the `account` key.
3. Guard test `tests/test_no_private_names.py`:
   - It takes from the real data files: account, owners of targets, target and repository names, Mac names, hardware ids, names of accepted ssh keys, and the user name in a home path of a `[[link]]`. It searches every tracked text file (`git ls-files`), without regard to case, on word boundaries.
   - Left out: the three data files; line 1 of `LICENSE` for the account only; the program's own names (`adversary-checks`, `security-check`); repository names shorter than 5 characters (account and Mac names are never left out for length); the words in `guard_ignore` of `known-agent-files.toml`. How many were left out is printed as a number. The example names are never private.
   - On a hit it fails with file, line number and kind ("account", "mac", "repository"), never with the name or the line.
   - Data files missing: skipped with the reason. Data files broken: it fails.

## Files

| File | Change |
|---|---|
| `examples/targets.toml`, `examples/known-agent-files.toml`, `examples/approved-models.toml` | new |
| `tests/test_no_private_names.py`, `tests/test_examples.py` | new |
| `TOOLS.md`, `CHARTER.md`, `README.md` | made-up names; the new key |
| `tests/test_secret_exposure.py`, `tests/test_model_files.py`, `tests/test_host_posture.py`, `tests/test_entry_point.py`, `tests/test_agent_files.py`, `tests/test_cli.py` | made-up names only |
| `tests/captures/gitleaks-8.30.1.md`, `tests/captures/macos-26.5-host-posture.md`, `tests/captures/macos-27.3-host-posture.md` | made-up names |

## Acceptance

```yaml
must_not:
  - id: PN-N1
    text: A private name is in a tracked file outside the three data files and the licence line. (Red on the old code.)
  - id: PN-N2
    text: The guard prints a name or a line it found. (Mutant - name added to the message.)
  - id: PN-N3
    text: The guard passes when it read no data or broken data. (Mutant - broken data gives an empty list; missing data passes without being skipped.)
evidence:
  - id: PN-E1
    proves: [PN-N1, PN-N2, PN-N3]
    mode: offline
    intent: We search the whole program for your account, your Macs and your repository names. It must find them in today's version and none in the new one, and it must never print a name it finds.
```

## Rules

- `python -m unittest discover -s tests -t .` green, under the m4 python 3.13.
- Report each Acceptance item with its command and output.

## What NOT to do

- **Never run a search-and-replace across files.** Replace a private name only where it stands as a name, line by line. Identifiers, rule ids and test names that contain a word from `guard_ignore` (for example `github-read`, `github-token`) stay exactly as they are; the guard leaves those words out.
- Do not edit `targets.toml`, `known-agent-files.toml` or `approved-models.toml`. Do not fill `guard_ignore`.
- No change to program code under `adversary_checks/` or `bin/`.
- No real private name in a test, a message or the report. Do not print the content of the data files.
- No new dependency. Do not skip hooks, do not open a pull request, do not touch `memory-bank/`.
- If a step cannot be done as written, stop and report which step and why.
