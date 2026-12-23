# Review brief: t-rex child A2c, whole keys, safe paste, command text (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `t-rex` `v0.0.2`, read only; the spec is in `k3d-manager` `k3d-manager-v1.51.1`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a key that arrives wrong, a paste that can act as a command, or a test that would pass without the change, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-a2c-keys-paste-command-text.md` against the t-rex code at the head of `v0.0.2`. The t-rex
checkout is `/Users/cliang/src/gitrepo/personal/t-rex` (branch `v0.0.2`, `8e2b92a`). The pinned
sources of crossterm 0.29.0 and vt100 0.18.1 are in `~/.cargo/registry/src/`. Judge it as it stands. Every probe you start must end by itself. Change no file in either repository. Answer:

1. Are the facts true (file:line)? Is fact 5 (the keypad cannot be seen) right?
2. Is each row of the key table what xterm sends? Which key that crossterm delivers is still lost or wrong? Does Alt break the prefix, the questions, or Ctrl+H/J/K/L?
3. Can a paste still act as a command, answer a question, end its own marks, or reach the wrong pane? Check batches with a paste, keys and a resize, and a paste while a split waits.
4. Does the paste limit hold against the queue of the server? Is a paste with an end mark in a separate input a problem?
5. Can the command text show a secret that a person types? Does its timer draw when it must not, or hide a notice or a question?
6. Which must_not has no test that fails on the current code? Which landed test breaks and is not named?
7. Can the worker build this in one round, or must it be split?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `src/client/keys.rs`
- `src/client/session.rs`
- `src/client/attach.rs`
- `src/client/screen.rs`
- `src/client/terminal.rs`
- `src/client/widget.rs`
- `src/server/session.rs`
- `tests/attach.rs`
