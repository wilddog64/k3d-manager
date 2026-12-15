# Dispatch prune keeps every task after post-merge deletes the release branches

**Status:** OPEN — captured 2026-12-14, not triaged
**Priority:** P3 (hygiene; worked around by hand the same night)
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-14
**Prior art:** `docs/bugs/2026-10-22-codex-dispatch-has-no-prune-for-stale-task-worktrees.md` (by name) — read, different root cause (that one added `prune`; this is its order against post-merge Step 8)

## Symptom

v1.50.0 post-merge, 2026-12-14: Step 8 (every fifth release) archived and deleted the remote release branches
`k3d-manager-v1.45.0` to `v1.50.0`. `bin/k3dm-codex-dispatch prune` then kept all 147 task worktrees with
`no release branch`, because it compares each task with `origin/k3d-manager-<version>`.

## Workaround used

The same checks as prune (no unapplied commits by `git cherry`, no uncommitted changes, no running worker), run
against `archive/k3d-manager-<version>`, which Step 8 pushes at the deleted branch's exact tip: 130 worktrees and
branches removed, 1 kept (an open dispatch row), git refused none.

## Fix options (for triage)

- `prune` falls back to `archive/k3d-manager-<version>` when the remote release branch is gone.
- `/post-merge` runs `prune --yes` before Step 8 deletes release branches.
