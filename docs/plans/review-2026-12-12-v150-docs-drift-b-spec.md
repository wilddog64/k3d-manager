# Review brief — docs drift child B (`covers:` lines and Hermes weekly digest), rev 1 spec (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind, read-only; do not read other reviewers' output. Low risk.
**Intent approved:** operator, 2026-12-12
Approval given in session ("so can we get plan 1 going?"; the spec review is part of starting it).
**Spec:** [`v1.50.0-docs-drift-b-covers-and-weekly-digest.md`](v1.50.0-docs-drift-b-covers-and-weekly-digest.md)

**Intent:** An independent reviewer confirms that the spec is implementable by one worker run, that its tests go red
on today's code, and that Hermes stays read-only and posts at most one safe digest a week.

## Task

Review the spec read-only against this repo on `k3d-manager-v1.50.0`. Report BLOCKING / SHOULD / NIT findings, each
with the spec section or file:line and a concrete failing input or scenario, and a verdict: READY TO DISPATCH / READY
WITH FIXES / NOT READY. Focus:

- **Line references:** every file:line in Before You Start and Change matches the current code.
- **Gate behaviour:** the `covers:` checks in `scripts/docs-regen.py` (item 2) and the pre-commit trigger (item 4);
  can a bad glob still pass (pathspec magic, globs that match only untracked files, a covers line in a fenced block)?
- **Weekly gate:** item 5's state transitions — any path that double-posts, loses a week, or runs git when disabled.
- **Slack safety:** the digest's redaction and escaping; any other field (doc path, date) that reaches Slack unescaped.
- **Main-loop tests:** every existing test that runs Hermes's poll and would now run real git or reach Slack without
  the stub (grep `monthly_audit_advisory` and `_poll` in `scripts/tests/`).
- **Tests and mutants:** each of tests 1-19 is implementable offline and red on today's code where Acceptance says so;
  each mutant M-a..M-j is caught by the named test.
- **Scope:** Files complete; fits one run; nothing from children C or D.

## Files

- `docs/plans/v1.50.0-docs-drift-b-covers-and-weekly-digest.md` and its parent `docs/plans/v1.50.0-docs-drift-detection.md`
- `docs/assets/2026-12-12-docs-drift-b-git-pathspec-proof.txt`
- `scripts/docs-regen.py`, `scripts/tests/bin/test_docs_regen.py`
- `.githooks/pre-commit`, `scripts/tests/plugins/precommit_docs_check.bats`
- `bin/k3dm-hermes`, `scripts/lib/hermes/audit.py`, `scripts/lib/hermes/slack.py`, `scripts/lib/hermes/e2e_triage.py`
- `scripts/tests/hermes/test_hermes.py`, `scripts/tests/hermes/test_approvals.py`, `scripts/tests/hermes/conftest.py`

## What NOT to Do

- Read-only: do not edit any file, commit, push, open a PR, or run anything that touches the network or the hub.
- Report findings only; do not rewrite the spec.

## Acceptance

```yaml
must:
  - id: M1
    text: Every BLOCKING or SHOULD finding names a spec section or file:line and a concrete failing input.
must_not:
  - id: N1
    text: The review edits a file or runs a networked command.
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "Claude reads the review, checks each finding against the code, and the worktree shows no changes."
```
