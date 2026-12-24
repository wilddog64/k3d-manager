# Neon review brief: t-rex v0.0.2 children A2b-3a and A2b-3b specs (rev 3)

**Status:** review brief, 2026-12-21
**Repo / branch:** spec in `k3d-manager` `k3d-manager-v1.52.0`; code in `wilddog64/t-rex` `v0.0.2` (head `a2bd049e`), checkout `/Users/cliang/src/gitrepo/personal/t-rex`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/t-rex-v0.0.2-child-a2b3a-close.md` and `docs/plans/t-rex-v0.0.2-child-a2b3b-settings.md` (built in this order, as two builds) against the t-rex code (`src/`, `tests/`, `docs/ui-protocol.md`).

Both specs had one review (rev 1). Check first that each point of `docs/reviews/2026-12-21-t-rex-a2b3-rev1-neon.md` is really settled. Then look hardest at the new parts that no reviewer saw: close all (A2b-3a, Change 8) and the own switch for it (A2b-3b, Change 4). The build of A2b-3a already runs from its rev 3.

Look for: a must_not that would stay green on the named mutant; a fact in the spec that the code contradicts (give file:line); a landed test that the change breaks but the spec does not list; anything a worker cannot do without guessing; a way to close a pane without a single y or a (paste, batches, a held key, a slow connection, a split that waits, a pane that ends); a way for the answer key to reach a program; a way to lose or damage settings, or to use a file that another user can change; a race at save; a test that cannot work in a pty as described or would be flaky.

Answer: for each spec, a verdict (READY, READY WITH FIXES, NOT READY), then blocking findings, then non-blocking ones, each with file:line and a proposed fix. At most 700 words. Do not change any file.

## Files

- `docs/plans/t-rex-v0.0.2-child-a2b3a-close.md`
- `docs/plans/t-rex-v0.0.2-child-a2b3b-settings.md`
- `docs/plans/t-rex-v0.0.2-child-a2b2-split-and-move.md`
- `docs/reviews/2026-12-21-t-rex-a2b3-rev1-neon.md`
