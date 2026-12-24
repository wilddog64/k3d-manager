# hub-deploy stops with "unbound variable" under bash 3.2 when no agent is pending

**Status:** LIVE-VERIFIED — `c147fc1f` (with `process-size-luna`; 75 tests, 6 of 6 mutants red); HB-E2 passed 2026-12-21
**Fix commit:** `c147fc1f`
**Live evidence:** 2026-12-21 · run hub-promote/20261221T211225Z · env hub · scenario hub-deploy-no-agent-pending · commit 1e968f7b · proves fix
**Live evidence detail:** operator ran `make hub-deploy REF=1e968f7b` on the hub, 2026-12-21 13:12 PST (tag `hub-promote/20261221T211225Z`); no agent pending, the case that failed before, and it ended `hub-deploy: deploy/hub 8e184cf..1e968f7; reapply skipped; appsets-check ok; platform-ops ok; exporter rolled out; launchd skipped 0; agents unchanged` (read by Claude from the operator's tmux pane). Four Keychain items unreadable over ssh: known, `2026-11-29-hub-deploy-reports-ok-when-keychain-locked-skips-secret-sync`.
**Priority:** P3 (proposed; needs bash 3.2, a bash 5 first on PATH avoids it; which bash the hub uses is not checked)
**Introduced by:** unknown (`git log -S` on the loop reaches the squashed v1.45.0 release commit 0c27b830)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve both (Recommended)" (question card with HB-E1 and HB-E2, 2026-12-21)
**Parent:** `docs/plans/process-size-check.md` (its land is refused by this bug)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** docs/bugs/2026-12-01-cleanup-stale-sandbox-empty-array-unbound-under-bash-3-2.md (same class, other script; found by filename search) — new file; `make find-similar-docs` not run (Keychain locked)
**Found by:** Claude, landing `process-size-luna` on m4 (2026-12-21)

## What happened

`bats scripts/tests/bin/hub_deploy.bats` fails in most tests with `/bin/bash` 3.2 and passes with bash 5. The land of
`process-size-luna` ran both shells and was refused. One of the failing tests was run on the branch without that change
and failed the same way, so that failure is older than the change.

Trace of `agents: changed webhook code restarts once and records the promoted sha` (m4, bash 3.2):

```text
+ pending=()
+ write_state
bin/k3dm-hub-deploy: line 54: pending[@]: unbound variable
```

## Cause

`set -u` with bash 3.2 treats `"${array[@]}"` of an empty array as unbound. `write_state` stops before it replaces the
state file. Expansions of the same form, by reading (only `write_state` was seen to fail): lines 59, 81, 87, 229, 301.

## Second defect: a killed run can keep the lock

With only the 11 expansions changed (scratch copy, m4), 70 of 71 tests pass under bash 3.2 and 71 under bash 5. The
last one, `P1 unrelated child does not keep run lock after deploy is killed`, fails 3 of 3 times. `lsof` shows the
started `make` and its child holding `run.lock` as descriptor **10**: for a function call with `9>&-`, bash 3.2 saves
descriptor 9 as 10 and the child gets that copy. Under bash 5 no process holds it. The script has 67 lines with this form.

## Why not start again under a newer bash (rev 1)

Rev 1 did that. Neon (`docs/reviews/2026-12-21-hub-deploy-bash-rev1-neon.md`, NOT READY): the second stage and
`bin/k3dm-hub-promote` (`mapfile`, line 534) are started through `PATH` and fall back to bash 3.2 **after** `deploy/hub`
moved; and a caller-named shell would run before the role check. A clear stop before any step has none of these problems.

## Change (rev 2)

`bin/k3dm-hub-deploy`, directly after the first line and before `set -euo pipefail`: stop when the running bash **or**
the first `bash` on `PATH` (this one runs the second stage and the child scripts) is older than 4. One line on stderr,
exit 2: `[hub-deploy] ERROR: bash 4.0 or newer is required, first on PATH; nothing was changed. Run: eval "$(/opt/homebrew/bin/brew shellenv)", then start again`.
The question to the `bash` on `PATH` reads its **output** (`printf %s "${BASH_VERSINFO[0]}"`, stdin from `/dev/null`,
stderr to `/dev/null`); no number counts as too old. No `K3DM_BASH_BIN`. The array and `9>&-` lines stay as they are.
Same rule as `bin/install-sudoers.sh:13`.

## New tests (`scripts/tests/bin/hub_deploy.bats`)

All use a valid reference (`fixture-base`) inside the fixture. "Old bash" is a stub folder first on `PATH` whose `bash`
is a link to `/bin/bash`; B1 and B2 skip when `/bin/bash` is version 4 or newer (Linux CI).
- **B1** script started by the old bash: exit 2, the message, no `calls` line, no state folder. Red on the old code (exit 1, `unbound variable`, and `calls` is not empty).
- **B2** script started by a new bash, old bash first on `PATH`: the same.
- **B3** (also on Linux) `bash` on `PATH` is a stub that answers the version question with `3`, then with nothing, then with text: exit 2 each, no `calls` line. The script itself runs under the real new bash by its full path.
- **B4** control: new bash both times: exit 0 and the `calls` file has the promote line.
- `setup`: when the first `bash` on `PATH` is older than 4, tests other than B1 to B4 skip with the text `hub-deploy needs bash 4`.

## Files

| File | Change |
|---|---|
| `bin/k3dm-hub-deploy` | the check at the top |
| `scripts/tests/bin/hub_deploy.bats` | B1 to B4, the skip rule |

## What NOT to do

- Do not run the script outside the test fixture; it changes the hub. Do not change the lock or the state format.
- Do not change `bin/k3dm-hub-promote` (its own `mapfile` calls under bash 3.2 are a separate bug).
- Do not touch `memory-bank/`.

## Acceptance

```yaml
must:
  - id: HB-1
    text: With the old bash of macOS, the hub deploy script stops at once with a message that says what to do.
must_not:
  - id: HB-N1
    text: The script changes something, or moves deploy/hub, when it or its second stage would run under the old bash. (B1, B2, B3)
  - id: HB-N2
    text: A normal deploy under the new bash is stopped. (B4, the present tests)
evidence:
  - id: HB-E1
    proves: [HB-1, HB-N1, HB-N2]
    mode: offline
    intent: "Claude shows that the hub deploy script stops under the old bash of macOS before it changes anything. The message says what to do. All present tests pass under the new bash."
  - id: HB-E2
    proves: [HB-N2]
    mode: live
    intent: "Your next normal hub deploy runs as before. No extra run is necessary."
```
