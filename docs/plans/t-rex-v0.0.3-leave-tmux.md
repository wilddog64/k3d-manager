# t-rex v0.0.3 stub: what t-rex needs before the operator stops using tmux

**Status:** STUB — 2026-12-21 (Claude): release proposed (v0.0.3), scope waits for the operator's choice
**Operator, 2026-12-21:** "I am not going to use tmux once this complete"
**Repo:** `wilddog64/t-rex` (private)

## What the operator uses in tmux (m4, read-only, 2026-12-21: key and plugin lines of `~/.tmux.conf`, `tmux list-sessions`, `tmux list-panes -a`)

Three sessions of three windows each; in each: two windows with `ssh` (the first with two panes) and one with `zsh`.

| Function in tmux | Setting today | In t-rex |
|---|---|---|
| prefix Ctrl+A, twice sends it | `prefix C-a`, `send-prefix` | A2b-3b, as a setting |
| split, move with Ctrl+H/J/K/L | `tmux-pain-control`, `vim-tmux-navigator` | works (A2b-2); vim gets the keys first in A2b-4 |
| detach | prefix `d`, also Ctrl+Q without prefix | prefix `d` works; Ctrl+Q not planned |
| close a pane | plugin | A2b-3a |
| scroll back 50000 lines, vi keys, `v` and `y`, mouse | `mode-keys vi`, `mouse on`, `clip-copy` | B2 (copy mode, mouse); the number of lines to check against the cap |
| paste guard, vim cursor keys | tmux itself | A2c |
| **windows**: several full screens, next, previous, last | Ctrl+[, Ctrl+], Tab | **not planned** |
| **zoom**: one pane fills the screen and goes back | prefix Up and Down | **not planned** |
| **come back after a restart of the Mac**: panes, folders and text | `tmux-resurrect`, `tmux-continuum`, saves every 15 minutes | **not planned**; today the shells end with the server |
| **several sessions** | three today | **not planned**; `T_REX_RUNTIME_DIR` gives a separate one by hand |
| make a pane larger or smaller | `tmux-pain-control` | **not planned** (keys) |
| clear the history of a pane | Ctrl+K without prefix | not planned; Ctrl+K moves up now |
| open a link, search a session | `tmux-urlview`, `tmux-fzf`, `tmux-menus` | not planned |

`docs/plans/t-rex-waiting-page.md`, "Sessions", says that t-rex does not provide a multiplexer and uses dtach or tmux (operator, 2026-12-18). The line above changes this for
the operator's own terminal; for the input box of that page the choice dtach or tmux is still open.

## Open question to the operator

Which of the functions that are not planned must work before you stop using tmux?
