# Blind review brief — t-rex waiting page, child A

**Status:** review brief, 2026-12-18
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-18
**Intent approval words:** "sounds good" (operator, 2026-12-18, to writing the first child spec; spec reviews start without a separate go)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/plans/t-rex-waiting-page-child-a-questions-and-ids.md`. Context: `docs/plans/t-rex-waiting-page.md`.
Code: `bin/k3dm-trex-source`, `bin/k3dm-waiting`, `scripts/lib/waiting_queue.py`, `scripts/lib/webhook/redact.py`,
`scripts/lib/hermes/pr_checks.py`, `scripts/lib/papercut_display.py`; tests `scripts/tests/bin/test_trex_source.py`,
`scripts/tests/bin/test_waiting_queue.py`.

## Questions

1. Is the item table complete and unambiguous for every row `waiting_queue.collect()` can return? Can any input still give
   a duplicate id, an id over 200 characters, or lose an item that waits on the operator?
2. Joining a dispatches row to an open row by version and slug: `waiting_queue.clean()` escapes and cuts both values. When
   does the join fail, and is the result then still correct?
3. Text filter, locking, damaged-store rule and file modes: any gap, race or leak?
4. Which existing tests would break that the spec does not list? Would any test read the operator's real files?
5. Is every `must_not` red on pre-fix code or on its named mutant? Are the mutants fair, with positive controls?
6. Missing contract readers, missing files, or a policy choice made without the operator?

## Files

- `docs/plans/t-rex-waiting-page-child-a-questions-and-ids.md` (read only)
- all code and tests named above (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
