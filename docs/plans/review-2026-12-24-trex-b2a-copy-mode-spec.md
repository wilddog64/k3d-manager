# Review brief: t-rex, copy mode part 1 (spec)

**Status:** DONE, review brief for rev 1, 2026-12-24 (rev 1 was one spec; the file has a new name since)
**Repo / branch:** `t-rex`, branch `v0.0.2`, read only; base `d0a5457`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a case in which a key, a paste or a mouse event of copy mode reaches a program, for a cursor or a shown part that is wrong, for a wrong fact in the plan, and for a rule that no test covers, before the work starts.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

The spec: `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-b2a2-copy-mode-client.md`. The code is the checkout that you run in. Change no file. Answer:

1. Is each point of the Facts section true at the base commit? Is `Screen::row_wrapped` of the pinned `vt100` right for rows of the scroll back too? Name each wrong one with file:line.
2. Is there an order of keys, a paste, mouse events, server answers (late, in parts, for an old view), a split that waits, a pane exit, a resize, a zoom, hover, or an older-lines view that is open or waits for its answer, in which input reaches a program, copy mode stays open without a picture, or the cursor is outside the picture?
3. Is a line number counted from the oldest line right for the frozen copy, with an empty scroll back, with 2,000 lines, and in a full-screen program?
4. Can two parts of the Change section not be true together, or can a worker read one of them in two ways?
5. What happens with an old server and a new client, and with a new server and an old client?
6. Which existing tests must change? Which rule has no test, and which mutant would no test notice?
7. Is there a simpler way to do the same with less new state? Is the build too big for one worker run, and where would you cut it?

Report only findings with file:line. For each say BLOCKING or NOT BLOCKING. End with READY, READY WITH FIXES or NOT READY. Write the review as your final message.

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
