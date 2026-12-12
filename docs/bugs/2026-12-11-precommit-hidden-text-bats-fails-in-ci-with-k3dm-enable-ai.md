# `precommit_hidden_text.bats` fails in CI: its hook fixture lacks `_agent_lint`, which CI's `K3DM_ENABLE_AI=1` calls

**Status:** LIVE-VERIFIED 2026-12-12 — fix `b55e916c`; CI shard 4 green with K3DM_ENABLE_AI=1
**Priority:** P2 (proposed) — release-branch CI red (BATS shard 4); test-only, the scanner itself works (E2 passed)
**Introduced by:** `e1a3b30b` (hidden-instruction scanner land)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Neon, spec only)
**Fix commit:** `b55e916c`
**Live evidence:** 2026-12-12 · run 48969084547 · env github-actions-ubuntu · scenario ci-shard4-enable-ai · commit 6770b003 · proves E2
**Evidence file:** [`docs/assets/2026-12-12-precommit-hidden-text-ci-shard4.txt`](../assets/2026-12-12-precommit-hidden-text-ci-shard4.txt)
**Fix spec:** [`docs/plans/v1.50.0-bugfix-precommit-hidden-text-bats-agent-lint-stub.md`](../plans/v1.50.0-bugfix-precommit-hidden-text-bats-agent-lint-stub.md) (dispatched to Luna, slug `bugfix-precommit-hidden-agent-lint-stub`)
**Prior art:** none (exact slug; grep `precommit_hidden_text` in docs/bugs, docs/issues: no hit)

## What happened

CI run 48927696135 (push, `k3d-manager-v1.50.0` at `01b57a84`) and PR #172 run 48927022181: `test (4)` fails
`not ok 1 14a`, `2 14b`, `3 14c` in `scripts/tests/plugins/precommit_hidden_text.bats`, all at `setup` line 21
(`[ "$status" -eq 0 ]` after the seed commit). Every earlier push-CI on the branch was cancelled by the next push, so
this was the first CI run of the file.

## Root cause (reproduced on m4, 2026-12-11)

The CI step "Run BATS shard" sets `K3DM_ENABLE_AI: "1"` (`.github/workflows/ci.yml:205`). With it, `.githooks/pre-commit`
calls `_agent_lint`, which the fixture's stub `scripts/lib/agent_rigor.sh` does not define (setup writes only
`_agent_audit`), so the seed commit fails. Local: `K3DM_ENABLE_AI=0` → 3/3 ok; `K3DM_ENABLE_AI=1` → 3/3 not ok.
The sibling `precommit_docs_check.bats:11` stubs both functions.

## Fix (one line, test-only)

In `precommit_hidden_text.bats` setup, stub `_agent_lint() { return 0; }` next to `_agent_audit`. Prove: 3/3 ok under
`K3DM_ENABLE_AI=1` and `=0`, bash 5 and 3.2; pre-fix 3/3 not ok under `=1`.
