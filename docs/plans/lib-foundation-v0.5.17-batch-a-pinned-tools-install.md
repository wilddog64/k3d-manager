# lib-foundation v0.5.17 batch A: verify and install a pinned tool

**Status:** SPEC — 2026-12-22 (Claude); dispatch brief for batch A; the contract is the parent spec
**Parent:** lib-foundation `docs/plans/v0.5.17-pinned-tool-install-and-upgrade.md` rev 2 (in your worktree)
**Repo / branch:** `lib-foundation`, `release/v0.5.17`
**Intent approved:** operator, 2026-12-22
**Intent approval words:** "yes to all" (PT-E1 with the line about an interrupted install; PT-E2 "approve both")
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

## Before You Start

Read the parent spec in full, then `scripts/tests/lib/system.bats` lines 10-53 for the fixture style.

## Task

1. Build only batch A of the parent: the pins file checks, the exit codes, `_pinned_tool_verify` and `_pinned_tool_install`. Do not write `_pinned_tools_outdated` or
   `_pinned_tool_propose`; batch B adds them to the same two files, so keep the archive checks and the download in functions of their own.
2. Write tests 1-15 of the parent, each with its exact name. Write them in two parts: 1-8, run them, then 9-15.
3. The archive helper `pinned_tools_archives.py` makes every unsafe archive with `tarfile`, never with `tar`.
4. Where the parent leaves a choice open, stop and write it in your last message. Do not guess.

## Rules

- Tests use a scratch root and stub `curl` and `brew`; no test uses the network or the real `~/.local`. Each stub logs its arguments; a test first proves that its stub ran.
- A line that must fail a test is `run` plus a status check, not a bare `! cmd`.
- No fixed sleep as proof; no process stays alive after a test.
- Run and paste: `env -i HOME="$HOME" PATH="$PATH" bats scripts/tests/lib/pinned_tools.bats`; the same with `/bin` first on `PATH`; `shellcheck -S warning scripts/lib/pinned_tools.sh`;
  `/usr/bin/python3 -I -m py_compile scripts/lib/pinned_tools.py` (remove the cache folder after it).

## Files

| File | Change |
|---|---|
| `scripts/lib/pinned_tools.py` | new |
| `scripts/lib/pinned_tools.sh` | new, two functions |
| `scripts/tests/lib/pinned_tools.bats` | new, tests 1-15 |
| `scripts/tests/lib/pinned_tools_archives.py` | new, test helper |
| `docs/api/functions.md` | the two functions |
| `CHANGE.md` | one line under Unreleased |

## Acceptance

```yaml
must:
  - id: PT-M1
    text: A consumer installs, verifies, lists newer versions of and proposes an upgrade for a tool with the same four functions.
must_not:
  - id: PT-N1
    text: A file or archive that differs from its pin is installed or passes verify.
    red_on_current: n/a (new function); mutants of tests 3, 4, 5 and 9 are red.
  - id: PT-N2
    text: An upgrade is installed, or a pins file in use is changed, without a reviewed change.
    red_on_current: n/a (new function); mutants of tests 18 and 20 are red.
  - id: PT-N3
    text: A failed or interrupted install loses the old working version.
    red_on_current: n/a (new function); mutants of tests 13 and 14 are red.
evidence:
  - id: PT-E1
    proves: [PT-M1, PT-N1, PT-N2, PT-N3]
    mode: offline
    intent: The computer uses made-up tools. It installs a tool only when the checksum is correct. If an installed file changes, the check finds it. If an install fails, the old version stays. If the computer stops during an install, the next install repairs the tool. The computer shows newer versions, but it does not install them. An upgrade makes a new list for review. It does not change the list in use.
    command: env -i HOME="$HOME" PATH="$PATH" bats scripts/tests/lib/pinned_tools.bats
  - id: PT-E2
    proves: [PT-M1, PT-N1]
    mode: live
    intent: I run the new functions on the m4 in a temporary folder. I install the real llama-server. I change one file, and the check must find it. Then I ask for newer versions. The list must show promtool 3.1.0 as old. Your installed tools do not change.
interface:
  - "GitHub releases API; Hugging Face tree API; Homebrew"
```
