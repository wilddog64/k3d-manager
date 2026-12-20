# Blind review brief — t-rex page child B5, urgent bugs (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intent goes to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## Questions

1. Can the output ever show "no urgent bugs" when one is open or could not be read? Can it disagree with `scripts/lib/urgent_bugs.py`?
2. Does the ledger hold what change 2 and `resolved` need (`land` with `ts`, spec pointer, `resume`)? Check the real `bin/k3dm-codex-dispatch` writers. Is the `close` event handled?
3. Is `fix_states` a safe refactor for the session-start hook and the Slack reminder?
4. Is each test red on its mutant? Which existing test changes behaviour?
5. Missing files, readers, or limits (run time with about 600 bug files)?

## Files

- `docs/plans/t-rex-waiting-page-child-b5-urgent-bugs.md` (read only)
- `scripts/lib/trex_projects.py` (read only)
- `scripts/lib/urgent_bugs.py` (read only)
- `scripts/lib/dispatch_overlap.py` (read only)
- `bin/k3dm-codex-dispatch` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
