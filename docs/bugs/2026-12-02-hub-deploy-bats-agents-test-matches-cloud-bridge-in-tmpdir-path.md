# hub_deploy.bats "agents: changed webhook code restarts once" fails whenever TMPDIR contains "cloud-bridge"

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; blocks the land of any task whose slug contains `cloud-bridge`, e.g. v1.48.0 plan 1; workaround exists)
**Introduced by:** unknown (the `!= *'cloud-bridge'*` assertion at `scripts/tests/bin/hub_deploy.bats:318`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-02
**Prior art:** `docs/bugs/2026-11-21-hub-deploy-bats-catch-up-test-races-git-index-lock.md` — read, different root cause (Claude first attributed plan 1's failures to that race; wrong)

## What happened

`codex-dispatch land` for `v148-cloud-bridge-diagnostics` failed the fast gate in `scripts/tests/bin/hub_deploy.bats`
three times on 2026-12-02. The third run, with the new fast-gate output from `54ffb5c8`, named the test:

```
not ok 1 agents: changed webhook code restarts once and records the promoted sha
# (in test file scripts/tests/bin/hub_deploy.bats, line 318)
#   `[[ "$output" != *'cloud-bridge'* ]]' failed
```

Cause (proved by Claude on m4, 2026-12-02): land runs the gate with `TMPDIR=$run/state/tmp`, and `$run` is
`…/v148-cloud-bridge-diagnostics.run`, so every bats temp path contains `cloud-bridge`. hub-deploy's `agent_changed`
runs `git diff --quiet` through `_run_command --soft`, which prints `git command failed (1): git -C <fixture path> …`
when the diff is non-empty (exit 1 is the normal "changed" answer). The test's substring check then matches the
task's own slug in that path. Same test, plan 1 worktree: `TMPDIR=…/plain-name.run/state/tmp` → ok;
`TMPDIR=…/x-cloud-bridge-x.run/state/tmp` → not ok, every run. Plan 1 touches no hub-deploy file.

## Fix options (for triage)

1. Tighten the assertion to hub-deploy's own cloud-bridge messages: `!= *'and cloud-bridge (pid'*` and
   `!= *'cloud-bridge is '*` (the success and failure lines, `bin/k3dm-hub-deploy:386,392`); add a control that runs
   the test with `cloud-bridge` in `TMPDIR` and still passes.
2. Also consider whether `_run_command --soft` should print a "failed" line for `git diff --quiet` exit 1, which is not
   a failure (hub-deploy production output; separate decision).
