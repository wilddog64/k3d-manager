# Blind review brief — t-rex waiting page, child B1 (rev 3)

**Status:** review brief, 2026-12-18
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-18
**Intent approval words:** "sounds good" (operator, 2026-12-18, to the first child spec; spec reviews start without a separate go)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/plans/t-rex-waiting-page-child-b1-repo-facts.md`. Context: `docs/plans/t-rex-waiting-page.md`.
Proof of outside behaviour: `docs/captures/2026-12-18-trex-child-b-sources/README.md`.
Code: `bin/k3dm-trex-source`, `scripts/lib/waiting_queue.py`, `scripts/lib/chat_questions.py`,
`scripts/lib/hermes/pr_checks.py`, `bin/k3dm-codex-dispatch` (`open --json`), `scripts/etc/projects.list`;
tests `scripts/tests/bin/test_trex_source.py`.

This is rev 3, changed after an earlier review. The rule for running builds is waiting for the operator; do not report it.

## Questions

1. Can any missing, old or damaged input still give promote state `ready` or `nothing`?
2. Version, head and CI rules: any repo state (no branch, no tag, branch deleted, force-pushed) with a wrong or undefined answer?
3. Bug ownership by file name: which real files in `docs/bugs` would go to the wrong repo, and is the error on the safe side?
4. Cache, time limits and parallel reads: any race, stale value shown as current, or load on GitHub or the kgi-vm beyond the stated rate?
5. Do the fetch rules really leave a clone unchanged, also with an ssh remote and a worktree?
6. Is every `must_not` red on pre-fix code or its named mutant? Missing files, contract readers, or a policy choice made without the operator?

## Files

- `docs/plans/t-rex-waiting-page-child-b1-repo-facts.md` (read only)
- all code and tests named above (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
