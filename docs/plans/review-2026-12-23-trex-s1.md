# Review brief: t-rex child S1, the mouse goes to the program that asks for it (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `t-rex` `v0.0.2`, read only; the spec is in `k3d-manager` `k3d-manager-v1.51.1`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a mouse event that reaches the wrong pane, a terminal left with a captured mouse, or a test that would pass without the change, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-s1-mouse-to-program.md` against the t-rex code at the head of `v0.0.2`. The t-rex
checkout is `/Users/cliang/src/gitrepo/personal/t-rex` (branch `v0.0.2`, `bf7fcb7`). The pinned sources of crossterm 0.29.0 and vt100 0.18.1 are in
`~/.cargo/registry/src/`. Judge it as it stands. Every probe you start must end by itself. Change no file in either repository. Answer:

1. Are the facts true (file:line)? Does the server send a frame when only the mouse mode changes?
2. Are the button codes, limits and mode filter what xterm sends, for each encoding? Which event that crossterm delivers is lost or wrong?
3. Can an event reach the wrong pane, or a drag stay open? Check focus change, zoom, resize, pane exit and a stale screen.
4. Can the terminal keep a captured mouse at any end of `attach`? Check panic, signal, lost terminal and a question that opens during a drag.
5. Can mouse events change what keys, pastes, questions or a waiting prefix do today, or fill the server's input queue?
6. Which must_not has no test that can fail? Which landed test breaks and is not named?
7. Can the worker build this in one round, or must it be split?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `src/client/attach.rs`
- `src/client/keys.rs`
- `src/client/screen.rs`
- `src/client/session.rs`
- `src/client/terminal.rs`
- `src/server/session.rs`
- `tests/attach.rs`
