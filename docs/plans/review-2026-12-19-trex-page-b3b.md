# Blind review brief — t-rex waiting page, child B3b (short exchange)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intent goes to the operator after this review.
**Reviewer role:** blind, read-only; do not read `memory-bank/`; change no files. Do not open run folders under `~/.local/share/k3d-manager/worktrees`: the section "Measured" holds what is needed

## What to review

`docs/plans/t-rex-waiting-page-child-b3b-exchange.md`, against the code it names.

## Questions

1. Do the files named for Codex and agy match what `bin/k3dm-codex-dispatch` writes for `start`, `resume`, a review, and a run that fails at once? Can a file be there from an earlier run of the same slug?
2. Is there a text for which a secret, or a part of one, gets through the order a to e of change 2? Think of cuts, colour codes, links, fences and hidden characters.
3. Can text from outside the run folder or the two spec folders reach the output? Look at links, path parts, and a file that is exchanged between check and read.
4. Can a missing, empty or refused answer look like an answer, or a finished dispatch look as if it still works?
5. Does change 4 leave every existing item and field of `bin/k3dm-trex-source` as it is? Which existing tests break, and does the Files table cover them (copied file lists too)?
6. Is each mutant red on the test named for it? Which fault would pass all seven tests?
7. What in the spec can be read in two ways by the worker?

## Files

- `docs/plans/t-rex-waiting-page-child-b3b-exchange.md` (read only)
- `docs/plans/t-rex-waiting-page.md` (read only)
- `bin/k3dm-trex-source`, `bin/k3dm-codex-dispatch`, `scripts/lib/trex_error_lines.py`, `scripts/lib/chat_questions.py`, `scripts/lib/webhook/redact.py` (read only)
- `scripts/tests/bin/test_trex_source.py` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
