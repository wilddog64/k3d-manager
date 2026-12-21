# t-rex v0.0.3: the layout comes back after a quit or a restart (stub)

**Status:** OPEN — stub, 2026-12-21 (Claude): wish and one answer of the operator recorded; no design, not reviewed, no Acceptance, not to be dispatched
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

## Open, for the operator (before the spec)

1. Does the layout come back by itself at the next start, or only with a key or a command? Also after "close all"?
2. One saved layout, or several with names?

## Open, technical (Claude)

- **How t-rex learns the command.** A program that still runs can be read from the process table (the foreground process group of the pane). A command that has ended, like `kubectl get pods`, is not there: it needs a small hook in zsh and bash that
  reports each command line (for example OSC 133 and a private sequence). To prove on m4 first. Without the hook: only running programs come back, and the operator must be told this.
- **Showing it without a start.** The text goes to the shell only when its prompt is ready, as a paste, with every control character removed. A saved text with a line break is not shown as is: it must never start by itself, also in a shell without bracketed paste.
- **Secrets.** File mode 0600 with the checks of `src/settings.rs`. Proposed: do not save a command that starts with a space, or that has a word such as password, token or secret; the pane then gets an empty prompt.
- When it is saved (after each change of the layout, not only at the end, because a restart gives no time), a folder that is gone, a damaged file (start with one pane, keep the file), a terminal of another size.
- The text on the screen is not saved.
