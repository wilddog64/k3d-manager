# Blind review brief — t-rex waiting page, child B2 (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-18
**Intent approval words:** "sounds good" (operator, 2026-12-18, to the first child spec; spec reviews start without a separate go)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/plans/t-rex-waiting-page-child-b2-eight-steps.md`. Context: `docs/plans/t-rex-waiting-page.md` ("Status bar per repo").
Proof of outside behaviour: `docs/captures/2026-12-18-trex-child-b-sources/README.md`.
Code: `scripts/lib/trex_projects.py`, `bin/k3dm-trex-projects`, `bin/k3dm-trex-source`, `bin/k3dm-codex-dispatch` (who writes which
ledger event), `scripts/lib/spec_intent.py`; tests `scripts/tests/bin/test_trex_projects.py`.

When a task first appears is the operator's decision; do not report it.

## Questions

1. Can any missing, old, damaged or contradictory input give a step `done`, or make a task look like it waits for the operator?
2. Are the eight rules complete and free of contradiction? Look for an event order with an undefined or wrong answer.
3. Choice of the task: any real ledger case where the shown task is clearly the wrong one?
4. Review to plan to build matching: any wrong join, and is path handling safe?
5. Does the change alter any B1 fact, its cache, time limit or number of processes?
6. Is every `must_not` red on pre-fix code or its named mutant? Missing files or contract readers, or a policy choice made without the operator?

## Files

- `docs/plans/t-rex-waiting-page-child-b2-eight-steps.md` (read only)
- all code and tests named above (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
