# `precommit_docs_check.bats` fails in CI: the copied hook's `agent_rigor.sh` stub lacks `_agent_lint`

**Status:** VERIFIED — CI run 48622219276 on `2e2c0edf` all 7 checks green, including test (1) with `precommit_docs_check.bats` 2/2 (2026-12-10)
**Fix commit:** 2e2c0edf2dbda0c1e9800355558728751cd6a935
**Priority:** P2 (proposed; Neon classifies) — release-branch CI red, test-only cause, no product impact
**Introduced by:** 031ba4f7 (v1.50.0 docs-drift child A)
**Should have been caught by:** offline test
**Introducing change reviewed:** no
**Prior art:** not run (embeddings credential unavailable this session; exact-slug glob found no match) — `scripts/tests/lib/commit_email_allowlist.bats:14` already stubs both functions, the pattern this test should have copied

## What happened

CI run 48617852364 on `k3d-manager-v1.50.0` at `2f61ec75`: shard `test (1)` failed with
`not ok 2 pre-commit docs-check skips unrelated commits and honours the bypass` (line 55, `[ "$status" -eq 0 ]`).
Every other test in the shard passed, and the new "Check generated doc blocks" step passed.

## Cause

CI sets `K3DM_ENABLE_AI=1`. With it set, `.githooks/pre-commit` also calls `_agent_lint` after `_agent_audit`. The
test copies the hook into a scratch repo with a stub `scripts/lib/agent_rigor.sh` that defines only `_agent_audit`,
so `_agent_lint` is undefined in CI and the hook exits 1 for every commit. Test 1 still passed for the right reason
(it asserts the docs guard's `make docs-regen` message, printed before the AI gate); test 2 expects exit 0 and failed.

Local verification of the landed change ran with `K3DM_ENABLE_AI` unset, so it never reached `_agent_lint`.

## Red / green

- Red: `env -i ... K3DM_ENABLE_AI=1 bats scripts/tests/plugins/precommit_docs_check.bats` → `not ok 2` (m4,
  2026-12-10, before the fix).
- Fix: the stub also defines `_agent_lint() { return 0; }`, as `commit_email_allowlist.bats:14` does.
- Green: 2/2 with `K3DM_ENABLE_AI=1` and `=0`, under bash 5 and `/bin/bash` 3.2; shellcheck clean.

## Lesson

Copied-hook tests must stub every function the hook calls on any path CI takes; verify them with CI's env
(`K3DM_ENABLE_AI=1`) as well as a clean env.
