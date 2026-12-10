# codex_dispatch_project.bats P2 and P4 fail under /bin/bash 3.2 (pass under bash 5)

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies) — test-only; CI runs bash 5
**Introduced by:** unknown (file last changed by 2245f70f, advisory prior-art lookup)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-07
**Prior art:** not run (Pass 2 identifier grep `codex_dispatch_project` found no doc)

## What happened

While verifying L235 (m4, 2026-12-07, base `af6ee1a4` and the L235 tree alike), `bats --filter 'project P'
scripts/tests/bin/codex_dispatch_project.bats` under the `/bin/bash` 3.2 PATH shim fails 2 of 7:

- `project P2: dirused start is versioned by the project, not k3d-manager` — line 56,
  `[ "$status" -eq 0 ]; [ -f "$K3DM_WORKTREE_ROOT/v0.0.5/p2.run/project" ]` failed.
- `project P4: land, abandon and resume find a dirused task from a k3d-manager release branch`.

Both pass under bash 5. Same result on the pre-L235 base, so L235 did not cause it. Root cause not investigated
(likely a bash-3.2-only construct reached by `start` for a non-k3d-manager project, possibly the prior-art step).
