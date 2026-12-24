# Neon review brief: t-rex v0.0.2 child A2b-1 spec (rev 1)

**Status:** review brief, 2026-12-21
**Repo / branch:** spec in `k3d-manager` `k3d-manager-v1.52.0`; code in `wilddog64/t-rex` `v0.0.2` (head `e78e1e1`), checkout `/Users/cliang/src/gitrepo/personal/t-rex`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/t-rex-v0.0.2-child-a2b1-layout.md` against the t-rex code (`src/`, `tests/`, `docs/ui-protocol.md`).

Look for: a must_not that would stay green on the named mutant; a fact in the spec that the code contradicts (give file:line); a landed test that the change breaks but the spec does not list; anything a worker cannot do without guessing; scope larger than three new behaviours; a deadlock or lock order the new engine lock can cause; a rule of `rects`, `remove`, `neighbour` or `reconcile` that is ambiguous or contradicts another; an input that can stop the server.

Answer: a verdict (READY, READY WITH FIXES, NOT READY), then blocking findings, then non-blocking ones, each with file:line and a proposed fix. At most 700 words. Do not change any file.

## Files

- `docs/plans/t-rex-v0.0.2-child-a2b1-layout.md`
- `docs/plans/t-rex-v0.0.2-child-a2b-split-focus-close.md`
