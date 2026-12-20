# `promote_authority.bats` fails 1 to 9 of 16 tests under macOS bash 3.2 (test stub `args[@]: unbound variable`); CI (bash 5) does not see it

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies) — test-only, bash 3.2 only; the script runs under `env bash` (bash 5 on the hub) and CI runs bash 5
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Test-only bash 3.2 stub failure; passes cleanly under bash 5 in CI and on the hub."
**Introduced by:** unknown (the stub is in `scripts/tests/bin/promote_authority.bats` since v1.45.0, `0c27b830`)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-15
**Prior art:** `docs/bugs/2026-12-03-hub-promote-bats-fails-27-under-macos-bash-3-2.md` (0.754) — read, same family (bats under bash 3.2), different file and cause; `docs/bugs/2026-11-05-install-sudoers-crashes-under-macos-bash-3-2.md` (identifier grep) — different variable (`probe_args`, in the real lib), closed

## What happened

2026-12-15, m4, while verifying promote 3a child a (`ff06f1ff`, which does not touch this file or any shell file):

```
env -i HOME="$HOME" PATH="<shim with /bin/bash 3.2.57 first>:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
  bash --norc --noprofile -c 'bats scripts/tests/bin/promote_authority.bats </dev/null'
```

- The set of failing tests changes from run to run: in the child a worktree one run failed only test 16; on the branch
  (`4d0a9f7f`, and again at `658f88a6`) runs failed 3, 6, 7, 8, 10, 12, 14, 15 and 16 (sometimes fewer).
- Six of the failures print `…/test/<n>/repo/scripts/lib/system.sh: line 37: args[@]: unbound variable`. That file is the
  stub `_run_command` the test writes at `scripts/tests/bin/promote_authority.bats:34`; its line 37 is
  `set -- "${args[@]}"` (`promote_authority.bats:71`), reached with an empty `args` array under `set -u`, which bash 3.2
  treats as unbound (bash 4.0+ does not).
- Tests 3, 6 and 15 fail without that message; their cause is not yet known (possibly order- or timing-dependent, given the
  varying set).
- Under bash 5.3.20 the same file passes 16/16, and the land gate and CI (bash 5) are green.

## Fix options (for triage)

- A. In the stub, `set -- ${args[@]+"${args[@]}"}` (and the same for `sources[@]` in the `cat-file` branch), then rerun under
  the bash 3.2 shim several times to find the cause of the remaining varying failures.
- B. Batch with `2026-12-03-hub-promote-bats-fails-27-under-macos-bash-3-2.md` as one "bats suites are bash-3.2 safe or
  declare bash 4" decision (the repo's stated floor is bash 4).
