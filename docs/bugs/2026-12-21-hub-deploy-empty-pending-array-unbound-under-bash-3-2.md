# hub-deploy stops with "unbound variable" under bash 3.2 when no agent is pending

**Status:** OPEN
**Priority:** P3 (proposed; needs bash 3.2, a bash 5 first on PATH avoids it; which bash the hub uses is not checked)
**Introduced by:** unknown (`git log -S` on the loop reaches the squashed v1.45.0 release commit 0c27b830)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-21 (intents HB-E1, HB-E2)
**Parent:** `docs/plans/process-size-check.md` (its land is refused by this bug)
**Branch:** `k3d-manager-v1.52.0`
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

## Change

`bin/k3dm-hub-deploy`, directly after the first line and before `set -euo pipefail`: when `BASH_VERSINFO[0]` is below 4,
start again under the first usable one of `$K3DM_BASH_BIN`, `/opt/homebrew/bin/bash`, `/usr/local/bin/bash`, with
`exec "$candidate" "$0" "$@"`. Usable: executable, and `"$candidate" -c '((BASH_VERSINFO[0] >= 4))'` succeeds (so an old
bash in `K3DM_BASH_BIN` cannot make a loop). None: one line on stderr,
`[hub-deploy] ERROR: bash 4.0 or newer is required; run ./install.sh or set K3DM_BASH_BIN`, exit 2, before any other
step. Same pattern as `scripts/k3d-manager:16`. The 11 expansions and the 67 `9>&-` lines stay as they are.

## New tests (`scripts/tests/bin/hub_deploy.bats`)

- **B1** started with `/bin/bash` (skip when it is version 4 or newer), `K3DM_BASH_BIN` set to a stub that writes a
  marker and its arguments for a script call, and answers the version question with the real bash: the marker is there,
  the arguments are the script and the same reference, also one with a space.
- **B2** the same with `K3DM_BASH_BIN` that says it is old: not used for the script; no loop (ends within 10 s).
- **B3** copy of the script with the two fixed paths replaced by missing ones, `K3DM_BASH_BIN` unset: exit 2, the
  message, no `calls` line, no state folder.
- **B4** started with a new bash: no new start (the stub's marker is absent).

## Files

| File | Change |
|---|---|
| `bin/k3dm-hub-deploy` | the check at the top |
| `scripts/tests/bin/hub_deploy.bats` | B1 to B4 |

## What NOT to do

- Do not run the script outside the test fixture; it changes the hub. Do not change the lock or the state format.
- Do not touch `memory-bank/`.

## Acceptance

```yaml
must:
  - id: HB-1
    text: The hub deploy script always works under bash 4 or newer, also when the old bash of macOS starts it.
must_not:
  - id: HB-N1
    text: The script changes something before it knows that the bash is new enough. (B3)
  - id: HB-N2
    text: The script starts itself again without end. (B2)
  - id: HB-N3
    text: A killed run keeps the deploy lock when the old bash started it. (the present test "unrelated child", bash 3.2)
evidence:
  - id: HB-E1
    proves: [HB-1, HB-N1, HB-N2, HB-N3]
    mode: offline
    intent: "Claude shows that all tests of the hub deploy script pass, also when the old bash of macOS starts it, and that the script stops with a clear message when no newer bash is there."
  - id: HB-E2
    proves: [HB-1]
    mode: live
    intent: "Your next normal hub deploy runs as before. No extra run is necessary."
```
