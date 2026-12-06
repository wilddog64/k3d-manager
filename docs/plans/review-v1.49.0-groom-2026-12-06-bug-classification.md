# Blind classification brief — 10 untriaged bugs (groom 2026-12-06)

**Status:** REVIEW BRIEF — 2026-12-06 · reviewer: Neon (gemini-4-neon-medium), classification only
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "/release-groom" (Step 0: every untriaged bug is classified by a second agent from the doc alone)
**Role:** review — change no files, make no network request; your last message is the classification.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-05-acg-node-deps-cross-spawn-critical-cve.md` | read only |
| `docs/bugs/2026-12-05-find-similar-docs-unavailable-on-m4-no-hub-context.md` | read only |
| `docs/bugs/2026-12-05-agent-skills-dashboard-half-width-and-raw-label-columns.md` | read only |
| `docs/bugs/2026-12-05-ask-claude-answer-stale-context-wrong-namespace.md` | read only |
| `docs/bugs/2026-12-05-lint-python-skips-untracked-worker-files.md` | read only |
| `docs/bugs/2026-12-05-shopping-cart-frontend-ci-signs-but-never-attests.md` | read only |
| `docs/bugs/2026-12-05-spec-intent-gate-skipped-for-old-filed-date.md` | read only |
| `docs/bugs/2026-12-05-webhook-bats-slack-cap-test-cubic-under-bash32.md` | read only |
| `docs/bugs/2026-12-06-dev-hub-bats-fails-under-bash32.md` | read only |
| `docs/bugs/2026-12-06-webhook-make-job-lock-leaks-when-job-setup-raises.md` | read only |
| `docs/process/rules.md` (section "Bug priority and escape origin") | read only |

## Task

Read each bug doc **alone** (do not read code, other bugs or git history). For each, assign a priority using only the
rules' definitions: P0 outage, data loss or security now; P1 broken without a workaround; P2 degraded with a
workaround; P3 cosmetic, hygiene or test-only. Ignore the doc's own proposed priority when deciding, then compare.

## Output

One table: `| Doc | Your priority | Doc's proposed | Agree? | One-line reason (cite the doc's words) |`. Then list any doc
you think is a duplicate of another in this set. No other text. Do not edit any file.
