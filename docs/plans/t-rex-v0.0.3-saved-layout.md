# t-rex v0.0.3: the layout comes back after a quit or a restart (stub)

**PARKED — 2026-12-21, not v0.0.3.** **Re-scope (operator, 2026-12-21):** "we should come back to focus ai command center idea but allow some light way tmux function, those basic keyboard movement. the main idea should focus on how t-rex can present the command flow between agents and I. we need some terminal function but should not be too complicate as you can execute most of the commands except some sudo commands. what do you think?" — then "yes" to Claude's proposal: trim A2b-4 to the current folder only; vim navigation, `t-rex move`, copy mode, windows, zoom and layout templates parked; v0.0.3 = read-only flow view (needs-you list, running agents and their last messages, events line); v0.0.4 = answer approvals in t-rex and the one-time window for sudo and passwords (child C). This plan keeps the operator's answers for a later release; it is not scheduled.

**Placed again:** v0.0.3, after the tab pages and before the flow view, templates and auto save together (operator, 2026-12-24, "sounds good").

**Status:** LANDED — in t-rex v0.0.4, with its own plan there. Before: OPEN — stub, 2026-12-21 (Claude): wish and one answer of the operator recorded; no design, not reviewed, no Acceptance, not to be dispatched
**Parent:** [`t-rex-v0.0.3-leave-tmux.md`](t-rex-v0.0.3-leave-tmux.md)
**Depends on:** windows and zoom (v0.0.3), the folder of the current pane (A2b-4)
**Repo:** `wilddog64/t-rex` (private)

## Wish

Operator, 2026-12-21, with a picture of the mock-up (three panes, three windows): "can we save the layout so that if we quit and load the layout it well be the same".

Detach (`d`) already keeps panes and programs while the server runs. This plan is for the end of the server: all panes closed, or the Mac restarts.

## Answered

- **What a pane shows (question card, 2026-12-21): "The old command, not started (Recommended)".** The pane shows the old command ready to run. The user presses Enter, or deletes it. Nothing runs by itself. The operator was told that
  the file then has the command text, that only the owner can read the file, and that a password typed in a command would be in it too.
- Windows, pane places, sizes and folders come back.

- **When it comes back (operator, 2026-12-21): "layout should be saved as a template one time. after reboot check if template exist and load it".** The user saves the layout once, as a template, with a command or key; t-rex does not save on every change. At the next start, if a template exists, t-rex loads it.
- **How many (operator, 2026-12-21): "we can have one call default but allow to create multiple".** One template named `default`, loaded at start; the user can save more under other names and load them by name.

- **Not a goal (operator, 2026-12-21): "tmux-resurrent and tmux-conntinum can restore vi/vim but I guess we don't need to be that compleicated".** No vim session restore (open buffers, cursor, `Session.vim`) and no automatic restart of programs; a pane gets its saved command line, not started, and Enter runs it.

- **Auto save (operator, 2026-12-23): "add a feature to allow auto save if user opt-in".** Off by default. See [`t-rex-v0.0.2-child-r-pane-size.md`](t-rex-v0.0.2-child-r-pane-size.md), slice R3.

## Open, for the operator (before the spec)

- None now. To confirm in the spec: `close all` and a later `t-rex attach` also load `default` (same rule as a restart).

## Open, technical (Claude)

- **How t-rex learns the command.** A program that still runs can be read from the process table (the foreground process group of the pane). A command that has ended, like `kubectl get pods`, is not there: it needs a small hook in zsh and bash that
  reports each command line (for example OSC 133 and a private sequence). To prove on m4 first. Without the hook: only running programs come back, and the operator must be told this.
- **Showing it without a start.** The text goes to the shell only when its prompt is ready, as a paste, with every control character removed. A saved text with a line break is not shown as is: it must never start by itself, also in a shell without bracketed paste.
- **Secrets.** File mode 0600 with the checks of `src/settings.rs`. Proposed: do not save a command that starts with a space, or that has a word such as password, token or secret; the pane then gets an empty prompt.
- Saved only when the user saves the template (operator answer above); a folder that is gone, a damaged file (start with one pane, keep the file), a terminal of another size.
- The text on the screen is not saved.
