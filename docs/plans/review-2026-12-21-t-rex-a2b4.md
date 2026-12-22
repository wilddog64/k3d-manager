# Neon review brief: t-rex v0.0.2 child A2b-4 (spec)

**Status:** review brief, 2026-12-21
**Repo / branch:** spec in `k3d-manager` `k3d-manager-v1.52.0`; code in `wilddog64/t-rex` `v0.0.2` at `dbf6142` (read only)
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a way the new folder rule, the vim-first keys or the new move command could send a key to the wrong place, open a pane in a wrong folder, or let another program move the focus, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/t-rex-v0.0.2-child-a2b4-current-folder-and-vim.md` against the t-rex code at `dbf6142`. Answer:

1. Are the facts true (file:line)? Is the macOS and Linux way to read the program in front and its folder correct for
   a PTY master (`tcgetpgrp` on the master, `proc_pidinfo`, `/proc/<pgrp>/cwd`), also when the program in front is
   owned by root (`sudo`) or has exited?
2. Can the vim-first rule lose a key, send it twice, or race with a paste (the `Alone` rule)? Is 50 ms right?
3. Can `t-rex move` be used by a program in a pane to do more than move the focus, or move the focus of a client that
   is not looking at that pane? Is `T_REX_PANE` enough to identify the pane?
4. Does the vim snippet work in vim and nvim (`winnr()`, `system()`), and does test 13 prove it?
5. Which must_not has no test that fails on the current code? Is a reader or writer missing under "Contract readers"?
6. Are three behaviours too many for one build (the plan's limit is three)?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/t-rex-v0.0.2-child-a2b4-current-folder-and-vim.md`
