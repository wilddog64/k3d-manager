# Neon review brief: t-rex v0.0.2 child A2b-2 spec (rev 1)

**Status:** review brief, 2026-12-21
**Repo / branch:** spec in `k3d-manager` `k3d-manager-v1.52.0`; code in `wilddog64/t-rex` `v0.0.2` (head `e78e1e1`), checkout `/Users/cliang/src/gitrepo/personal/t-rex`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/t-rex-v0.0.2-child-a2b2-split-and-move.md` against the t-rex code (`src/`, `tests/`, `docs/ui-protocol.md`).

Look for: a must_not that would stay green on the named mutant; a fact in the spec that the code contradicts (give file:line); a landed test that the change breaks but the spec does not list; anything a worker cannot do without guessing; scope larger than three new behaviours; a way for input to reach a pane without the focus (paste, batches, a pane that ends, a split that is pending); a race between frames, `pane_created` and `pane_exited`; a test that cannot work in a pty as described or would be flaky; a way for pane output to reach the real terminal.

Answer: a verdict (READY, READY WITH FIXES, NOT READY), then blocking findings, then non-blocking ones, each with file:line and a proposed fix. At most 700 words. Do not change any file.

## Files

- `docs/plans/t-rex-v0.0.2-child-a2b2-split-and-move.md`
- `docs/plans/t-rex-v0.0.2-child-a2b1-layout.md`
