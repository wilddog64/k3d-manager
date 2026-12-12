# Review brief — docs drift child B, rev 1 spec, reviewer-comparison backfill (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind, read-only. Fable and Astra reviewed the same rev 1 separately; do not read their output.
**Intent approved:** operator, 2026-12-12
Approval given in session ("so then can we have Astra review more so that we have a fair comparsion").
**Spec under review:** rev 1, read it ONLY with `git show 18c969e8:docs/plans/v1.50.0-docs-drift-b-covers-and-weekly-digest.md`.

**Intent:** Neon reviews the same spec text another reviewer already reviewed, so the reviewers can be scored on one
spec (precision and recall).

## Blindness rules

- Do NOT open the working-tree copy of `docs/plans/v1.50.0-docs-drift-b-covers-and-weekly-digest.md`, or any later
  revision of it: it contains another reviewer's findings ("Review history").
- Do NOT read `git log -p`, `git show` or `git diff` of any commit after `18c969e8` that touches that spec, and do NOT
  read `memory-bank/`, other review briefs or outputs, or anything under `docs/assets/` named `*-review.md`.
- Code, tests and the other files below: read them from the working tree (they are unchanged since `18c969e8`).

## Task

Review rev 1 read-only against this repo. Report BLOCKING / SHOULD / NIT findings, each with the spec section or
file:line and a concrete failing input or scenario. Prove claims by reading code or by prototypes in `$TMPDIR` only.
Give a verdict: READY TO DISPATCH / READY WITH FIXES / NOT READY. Focus:

- **Line references:** every file:line in Before You Start and Change matches the current code.
- **Gate behaviour:** the `covers:` checks in `scripts/docs-regen.py` (item 2) and the pre-commit trigger (item 4);
  can a bad glob still pass?
- **Weekly gate:** item 5's state transitions — any path that double-posts, loses a week, or runs git when disabled.
- **Slack safety:** redaction and escaping of everything that reaches Slack.
- **Existing tests:** every test that runs Hermes's poll and would now run real git or reach Slack.
- **Tests and mutants:** each of tests 1-19 implementable offline and red on today's code where Acceptance says so;
  each mutant M-a..M-j caught by its named test.
- **Scope:** Files complete; fits one worker run.

## Files

- the rev 1 spec (above), its parent `docs/plans/v1.50.0-docs-drift-detection.md`,
  `docs/assets/2026-12-12-docs-drift-b-git-pathspec-proof.txt`
- `scripts/docs-regen.py`, `scripts/tests/bin/test_docs_regen.py`, `.githooks/pre-commit`,
  `scripts/tests/plugins/precommit_docs_check.bats`
- `bin/k3dm-hermes`, `scripts/lib/hermes/audit.py`, `scripts/lib/hermes/slack.py`, `scripts/lib/hermes/e2e_triage.py`
- `scripts/tests/hermes/` (all)

## What NOT to Do

- Read-only: do not edit any file, commit, push, open a PR, or run anything networked.
- Report findings only; do not rewrite the spec.

## Acceptance

```yaml
must:
  - id: M1
    text: Every BLOCKING or SHOULD finding names a spec section or file:line and a concrete failing input.
must_not:
  - id: N1
    text: The review edits a file, runs a networked command, or reads the spec revision after 18c969e8.
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "Claude reads the review, checks each finding against the code, and the worktree shows no changes."
```
