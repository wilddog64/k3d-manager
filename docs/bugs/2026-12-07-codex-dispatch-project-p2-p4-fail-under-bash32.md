# codex_dispatch_project.bats P2 and P4 fail under /bin/bash 3.2 (pass under bash 5)

**Status:** CLOSED — 2026-12-27: repaired by other work (`391d518b`, `eb57f51a`, `51fa76a0`; the tests pass under bash 3.2, run by Neon)
**Priority:** P3 (proposed; Neon classifies) — test-only; CI runs bash 5
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Test-only bash 3.2 failures; all tests pass under bash 5 used by CI and dispatcher."
**Introduced by:** unknown (file last changed by 2245f70f, advisory prior-art lookup)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Triage:** close — operator, 2026-12-27 (was: patch → v1.50.1)
**Branch:** k3d-manager-v1.50.1
**Prior art:** not run (Pass 2 identifier grep `codex_dispatch_project` found no doc)

## What happened

While verifying L235 (m4, 2026-12-07, base `af6ee1a4` and the L235 tree alike), `bats --filter 'project P'
scripts/tests/bin/codex_dispatch_project.bats` under the `/bin/bash` 3.2 PATH shim fails 2 of 7:

- `project P2: dirused start is versioned by the project, not k3d-manager` — line 56,
  `[ "$status" -eq 0 ]; [ -f "$K3DM_WORKTREE_ROOT/v0.0.5/p2.run/project" ]` failed.
- `project P4: land, abandon and resume find a dirused task from a k3d-manager release branch`.

Both pass under bash 5. Same result on the pre-L235 base, so L235 did not cause it. Root cause not investigated
(likely a bash-3.2-only construct reached by `start` for a non-k3d-manager project, possibly the prior-art step).

## Recurrence (2026-12-11, m4, wider than P2/P4)

Running the ten `land` suites (`codex_dispatch*.bats`, `codex_land_pending.bats`) under `/bin/bash` 3.2 on
`k3d-manager-v1.50.0` (scratch worktree at the scanner dispatch base) fails 8 of 127, identical with and without the
scanner change:

- `terminal and verified plan statuses stay unchanged; auto LANDED is refreshed`
- `only one same-spec slug lands without explicit superseding`
- `third same-spec landing names every prior round`
- `project P2: dirused start is versioned by the project, not k3d-manager`
- `project P4: land, abandon and resume find a dirused task from a k3d-manager release branch`
- `prune removes landed current and earlier release tasks and branch-only leftovers`
- `prune keeps unsafe tasks and preserves run research data`
- `ordinary scope rules remain unchanged`

All pass under bash 5. Found while verifying `security-hidden-text-scanner`; still test-only (CI and the dispatcher run
bash 5), P3 stands.

