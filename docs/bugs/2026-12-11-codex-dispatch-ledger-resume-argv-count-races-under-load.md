# codex_dispatch_ledger.bats "S1 open advisory gates do not block resume, land, or a new task" fails under load

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed; Neon classifies at triage) — test-only flake
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Test-only race condition under load; stub output is checked without waiting for background write."
**Introduced by:** unknown
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.1 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.50.1
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** `docs/issues/2026-11-07-copilot-pr156-review-findings.md:48` (grep) — read, different failure (commit at line 384 then)

## What happened

m4, 2026-12-11 ~03:30Z, `bin/k3dm-codex-dispatch land --slug security-hidden-text-scanner` (bash 5, land test
set) failed one of 234 bats tests: `not ok 101 … open advisory gates do not block resume, land, or a new task`,
`scripts/tests/bin/codex_dispatch_ledger.bats:248`,
`[ "$(grep -c 'exec resume' "$BATS_TEST_TMPDIR/resume-clear.argv")" -eq 1 ]` failed. A t-rex `cargo` land ran on the
same machine at the time. Rerun alone: 3/3 ok on the scanner worktree, 2/2 ok on the branch without the scanner.

Likely cause (not proven): `dispatch resume` starts the stubbed worker in the background and the test counts lines in
the stub's argv file without waiting for it, so under load the count runs before the stub writes. Fix direction for
triage: wait for the argv file (bounded) before counting, as other resume tests do.
