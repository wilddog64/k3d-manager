# hub-deploy stops with "unbound variable" under bash 3.2 when no agent is pending

**Status:** OPEN
**Priority:** P3 (proposed; needs bash 3.2, a bash 5 first on PATH avoids it)
**Introduced by:** unknown (`git log -S` on the loop reaches the squashed v1.45.0 release commit 0c27b830)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-21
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

## Fix direction

Use `${array[@]+"${array[@]}"}` at each place, then run the whole suite under both shells. The other failing tests were
not traced one by one; the full run after the fix shows whether they share this cause.
