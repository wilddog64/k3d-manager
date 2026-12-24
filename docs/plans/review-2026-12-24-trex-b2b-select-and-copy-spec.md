# Review brief: t-rex, copy mode part 2 (spec)

**Status:** DONE, review brief for rev 1, 2026-12-24 (rev 1 was one spec, `t-rex-v0.0.2-child-b2b-select-and-copy.md`; now B2b-1 and B2b-2)
**Repo / branch:** `t-rex`, branch `v0.0.2`, read only; base `1fe829e`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a case in which the copied text is not the selected text, in which a stopped copy still reaches the clipboard, or in which a key reaches a program, and for a wrong fact in the plan and a rule that no test covers, before the work starts.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

The spec: `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-b2b-select-and-copy.md`. The code is the checkout that you run in. Change no file. Answer:

1. Is each point of the Facts section true at the base commit? Look at the pinned `vt100` for never written cells, erased cells, a wide character that does not fit, and `row_wrapped` at the last row of the picture. Name each wrong one with file:line.
2. Is there a selection for which the text of Change items 2 and 7 is wrong: page borders, the oldest and the newest line, wide characters, wrapped rows, a program that draws full width lines, an empty scroll back, a full-screen program?
3. Is there an order of keys, wheel, paste, prefix commands, server answers (late, in parts, for an old view), a pane exit, a resize or a zoom in which a stopped copy sends text, the copy hangs, keys are lost, or input reaches the program?
4. Can a program in a pane use this change to put something into the clipboard, or can the copied text do harm in the outer terminal? Can the text land in a log, a notice or a panic message?
5. Can two parts of the Change section not be true together, or can a worker read one of them in two ways?
6. Which existing tests must change? Which rule has no test, and which mutant would no test notice?
7. Is the build too big for one worker run, and where would you cut it? Is there a simpler way with less new state?

Report only findings with file:line. For each say BLOCKING or NOT BLOCKING. End with READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `src/client/session.rs`
- `src/client/attach.rs`
- `src/client/keys.rs`
- `src/client/widget.rs`
- `src/client/screen.rs`
- `src/client/terminal.rs`
- `src/server/session.rs`
- `tests/attach.rs`
