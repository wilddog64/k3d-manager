# Blind review brief — t-rex waiting page, child B3 (tokens and limits)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intent goes to the operator after this review.
**Reviewer role:** blind, read-only; do not read `memory-bank/`; change no files. Do not open Claude's session files under `~/.claude/projects` or the limits file: the section "Measured" holds what is needed

## What to review

`docs/plans/t-rex-waiting-page-child-b3-usage.md`, against the code it names.

## Questions

1. Do the rules for Codex (cumulative per session) and agy (per round) match what `bin/k3dm-codex-dispatch` writes? Look at every place that writes `codex_usage`, `agent_usage`, `start`, `resume`, `codex_exit` and `agent_exit`, and at their order in the file.
2. Is there any input for which tokens are counted twice, a missing value looks like zero, or a partial number looks complete?
3. Can any text, path, project name or account value from a session file or the limits file reach the output, an error message or the item `source-error/usage`?
4. Does change 5 leave every existing item and field of `bin/k3dm-trex-source` as it is? Which existing tests break, and does the Files table cover them (copied file lists too)?
5. Is each mutant red on the test named for it? Which fault would pass all nine tests?
6. What in the spec can be read in two ways by the worker?

## Files

- `docs/plans/t-rex-waiting-page-child-b3-usage.md` (read only)
- `docs/plans/t-rex-waiting-page.md` (read only)
- `docs/captures/2026-12-18-trex-child-b-sources/README.md` (read only)
- `bin/k3dm-trex-source`, `bin/k3dm-codex-dispatch`, `scripts/lib/trex_projects.py`, `scripts/lib/chat_questions.py` (read only)
- `scripts/tests/bin/test_trex_source.py` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
