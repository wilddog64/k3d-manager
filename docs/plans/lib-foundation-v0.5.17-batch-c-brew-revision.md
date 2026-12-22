# lib-foundation v0.5.17 batch C: the Homebrew revision counts as part of the version

**Status:** SPEC — 2026-12-22 (Claude); a defect of batch B, found by Neon in the review of a consumer's spec before any release
**Parent:** lib-foundation `docs/plans/v0.5.17-pinned-tool-install-and-upgrade.md` rev 2; batches A and B landed as `f8f07db` and `7e52c5b`
**Repo / branch:** `lib-foundation`, `release/v0.5.17`
**Intent approved:** operator, 2026-12-22
**Intent approval words:** "yes to all" (PT-E1 with the line about an interrupted install; PT-E2 "approve both")
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

## Problem

`_pinned_tool_verify` compares with `brew list --versions`, which prints the Homebrew revision: `aws-c-cal 1.0.0_1`. `_pinned_tools_outdated` reads only `versions.stable` from `brew info --json=v2` (`1.0.0`) and ignores
`revision` (1). For a pin `1.0.0_1` it reports `newer` with the older-looking `1.0.0`; for a pin `1.0.0` it reports `current` although install and verify give exit 2. Shown on the m4, 2026-12-22, with `aws-c-cal`.

## Change

In `outdated`, kind `brew`: the newest version is `versions.stable`, and `_<revision>` behind it when `revision` is an integer above 0. A `revision` that is missing counts as 0; a boolean, a text or a negative number is
`unknown`, "bad value". The result must pass the `version` rule.

## Tests

- Test 16, new cases with the `brew` stub: stable `1.0.0`, revision 1: pin `1.0.0_1` is `current`; pin `1.0.0` is `newer` with `1.0.0_1`; revision 0 and no `revision`: pin `1.0.0` is `current`.
- Test 17, new case: `revision` is `"1"`, `true`, `-1`: `unknown`, "bad value"; another tool is still listed.
- Red first: run the new cases on the code of today and paste the failures.
- Run and paste: `env -i HOME="$HOME" PATH="$PATH" bats scripts/tests/lib/pinned_tools.bats`; the same with `/bin` first on `PATH`.

## Files

| File | Change |
|---|---|
| `scripts/lib/pinned_tools.py` | the `brew` part of `outdated` |
| `scripts/tests/lib/pinned_tools.bats` | new cases in tests 16 and 17 |
| `docs/api/functions.md` | one half sentence |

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
