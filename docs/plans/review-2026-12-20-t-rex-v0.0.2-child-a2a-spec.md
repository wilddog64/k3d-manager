# Neon review brief: t-rex v0.0.2 child A2a spec (rev 1)

**Status:** review brief, 2026-12-20
**Repo / branch:** spec in `k3d-manager` `k3d-manager-v1.52.0`; code in `wilddog64/t-rex` `v0.0.2` (head `6b3a878`), read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/t-rex-v0.0.2-child-a2a-attach-one-pane.md` against the t-rex code at `v0.0.2` (`src/`, `tests/`, `docs/ui-protocol.md`) and its parent `docs/plans/t-rex-v0.0.2-panes.md` (threat model, decisions).

Look for: a must_not that would stay green on the named mutant; a fact in the spec that the code contradicts (give file:line); a landed test that the change breaks but the spec does not list; anything a worker cannot do without guessing; scope larger than three new behaviours; a way for pane output to reach the real terminal, or for the client to start anything but `t-rex serve`.

Answer: a verdict (READY, READY WITH FIXES, NOT READY), then blocking findings, then non-blocking ones, each with file:line and a proposed fix. At most 600 words.

## Files

- `docs/plans/t-rex-v0.0.2-child-a2a-attach-one-pane.md`
- `docs/plans/t-rex-v0.0.2-panes.md`
