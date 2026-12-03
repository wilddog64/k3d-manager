# Commit-email guard's pre-commit test fails in CI because the fixture lacks an `_agent_lint` stub

**Status:** LANDED — test-only fix in `scripts/tests/lib/commit_email_allowlist.bats`, same commit as this doc
**Priority:** P1 (release-branch CI red)
**Introduced by:** 07b68a34 (v148-commit-email-guard)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (both)
**Prior art:** exact-slug scan: none

## What happened

CI on `6dc76852` (job `test (2)`, 2026-12-03): "pre-commit refuses disallowed author forms and accepts an allowed
identity" failed at the allowed commit (`commit_email_allowlist.bats:102`). CI's BATS step sets `K3DM_ENABLE_AI=1`
(`.github/workflows/ci.yml`, "Run BATS shard"), so the end of `.githooks/pre-commit` calls `_agent_lint`; the fixture's
stub `agent_rigor.sh` defined only `_agent_audit`, so the hook exited 1. Only the allowed commit reaches that block.
Claude's verification ran under `env -i`, which drops the variable; a stock Ubuntu 24.04 container also passed.

## Fix

The fixture stub also defines `_agent_lint() { return 0; }`. Claude, m4: red with `K3DM_ENABLE_AI=1` before the fix;
15/15 with `K3DM_ENABLE_AI` 0 and 1 under bash 5.3 and 3.2 after.

## Lesson

Clean-env verification must also run with CI's own step environment (`K3DM_ENABLE_AI=1` for BATS) when a test runs a hook.
