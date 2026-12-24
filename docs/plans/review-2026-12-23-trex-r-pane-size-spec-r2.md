# Review brief: t-rex, pane size by key and by mouse (specs, second review)

**Status:** review brief, 2026-12-23
**Repo / branch:** `t-rex`, branch `v0.0.2`, read only; base `638d05a`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a case in which a key or a mouse event of a size change reaches a program, for a pane that gets too small, for a wrong fact in the plan, and for a rule that no test covers, before the work starts.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

There are two specs, R1 first, then R2 on top of it: `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-r1-size-keys.md` and `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-r2-border-drag.md`. The code is the checkout that you run in. Change no file. Answer:

1. Is each point of the Facts section true at the base commit? Name each wrong one with file:line.
2. Is there an order of mouse events, keys, a paste, a split that waits for its answer, a pane exit, a resize, a zoom, hover or an open view of older lines in which a key or a mouse byte reaches a program, a border drag or the size mode stays open, the focus changes, or a program keeps an old size?
   Is the arithmetic of `step_border` and `move_border` with whole percents and rounding down right for nested splits and for terminals from 24 to 250 columns?
3. Can two parts of the Change section not be true together, or can a worker read one of them in two ways?
4. Which existing tests must change, and does the spec allow exactly that?
5. Which rule has no test, and which mutant would no test notice?
6. Is there a simpler way to do the same with less new state?

Report only findings with file:line. For each say BLOCKING or NOT BLOCKING. End with READY, READY WITH FIXES or NOT READY for each spec. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `src/client/session.rs`
- `src/client/attach.rs`
- `src/client/keys.rs`
- `src/client/mouse.rs`
- `src/layout.rs`
- `src/client/widget.rs`
- `src/server/session.rs`
- `src/settings.rs`
- `tests/attach.rs`
