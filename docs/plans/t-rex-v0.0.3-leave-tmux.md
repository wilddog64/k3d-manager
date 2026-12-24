# t-rex v0.0.3 stub: what t-rex needs before the operator stops using tmux

**PARKED — 2026-12-21, not v0.0.3.** **Partly back (operator, 2026-12-22, "yes"):** windows, scroll back and zoom go to v0.0.5 as part of `t-rex attach`; copy mode (B2 in `t-rex-v0.0.2-panes.md`) joins them in v0.0.5 (operator, 2026-12-22: "mouse will work: [...] but I like copy mode complete before we turn those services off"). **Changed 2026-12-23:** scroll back and copy mode go to v0.0.2, after A2c and A2d (operator, 2026-12-23, "that's what I want", to the question whether scroll back and copy mode go ahead of the flow view); windows, now called tab pages, go to the front of v0.0.3 (operator, 2026-12-23: [`t-rex-v0.0.3-tab-pages.md`](t-rex-v0.0.3-tab-pages.md)). The mock-up may show Ctrl+B ("this is fine for mock up"); the real key is the prefix from the settings, then `]`. Several sessions and return after a restart stay parked. **Re-scope (operator, 2026-12-21):** "we should come back to focus ai command center idea but allow some light way tmux function, those basic keyboard movement. the main idea should focus on how t-rex can present the command flow between agents and I. we need some terminal function but should not be too complicate as you can execute most of the commands except some sudo commands. what do you think?" — then "yes" to Claude's proposal: trim A2b-4 to the current folder only; vim navigation, `t-rex move`, copy mode, windows, zoom and layout templates parked; v0.0.3 = read-only flow view (needs-you list, running agents and their last messages, events line); v0.0.4 = answer approvals in t-rex and the one-time window for sudo and passwords (child C). This plan keeps the operator's answers for a later release; it is not scheduled.

**Status:** STUB — 2026-12-21 (Claude): release proposed (v0.0.3), scope answered by the operator, 2026-12-21; mock-up made, waits for the operator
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
| **zoom**: one pane fills the screen and goes back | prefix Up and Down | prefix `z`, see Zoom below |
| **come back after a restart of the Mac**: panes, folders and text | `tmux-resurrect`, `tmux-continuum`, saves every 15 minutes | **not planned**; today the shells end with the server |
| **several sessions** | three today | **not planned**; `T_REX_RUNTIME_DIR` gives a separate one by hand |
| make a pane larger or smaller | `tmux-pain-control` | **not planned** (keys) |
| clear the history of a pane | Ctrl+K without prefix | not planned; Ctrl+K moves up now |
| open a link, search a session | `tmux-urlview`, `tmux-fzf`, `tmux-menus` | not planned |

`docs/plans/t-rex-waiting-page.md`, "Sessions", says that t-rex does not provide a multiplexer and uses dtach or tmux (operator, 2026-12-18). The line above changes this for
the operator's own terminal; for the input box of that page the choice dtach or tmux is still open.

## Operator's answer (2026-12-21, question card)

"Windows (Recommended), Zoom (Recommended), "copy & paste functions: ctrl-a + ] to start copy mode. v -> line wise copy, V -> block copy, and y to yank. mouse
copy: normal copy line, blockwise: opt+cmd and mose; select to copy. mouse click to select pane. these should be on by default. I don't need every tmux
fuunctions mainly is navigation, copy & paste""

So: windows and zoom must work. Copy and paste must work, and they are on without a setting. Not needed: back after a restart, pane size keys, the rest of the table.

| Wish | Plan |
|---|---|
| prefix `]` starts copy mode | B2. In tmux `]` pastes and `[` starts copy mode; the operator's words count. `[` can do the same, if nothing else needs it |
| `v` selects lines of text, `V` selects a block, `y` copies | B2; with `Shift+Y` (joins the lines, answer of the same day). In vim `V` selects whole lines and Ctrl+V a block: show the operator the picture first |
| mouse: drag selects and copies at once | B2, only inside one pane |
| mouse: Option+Command and drag selects a block | iTerm2 does this itself and does not tell the program about the Command key. To prove in iTerm2: what arrives in t-rex with Option, and with Option+Command |
| a click selects a pane | small; can come before B2, it needs mouse capture |
| on by default | mouse capture on; then the terminal's own selection needs its extra key (Option in iTerm2) |

Windows as tab pages (operator, 2026-12-23): prefix `t` makes a new page; prefix `Tab` goes to the next page, and from the last page to the first; prefix `Shift+Tab` goes to the page before (the end of the message was typed one key to the right and is read this way). `t` replaces the proposed `c`. Plan: `t-rex-v0.0.3-tab-pages.md`.

Mock-up (2026-12-21): `docs/assets/2026-12-21-trex-copy-windows-zoom-mockup.html`, also at https://claude.ai/artifact/4UkyaY2n12MFJ28ZQ9Y2hC (private). Edit the file first, then the page. The operator tries it
(2026-12-21): "mouse copy works" (also a block); "linewise, and blockwise all work", so `v` = running text and `V` = block stay as in the mock-up; "can we add ctrl-a+tab to navigate tabs?": prefix `Tab` = next window, `Shift+Tab` = the one before; "can we have ctrl-a n, p to go to next windows, and previous windows?": prefix `n` and `p`, as in the mock-up (in tmux today `Tab` = last window). Copy mode must be easy to see: the operator
did not notice that it was on. So the pane gets a yellow border and `COPY MODE  line 5 of 6` in it. Choices in it that the operator did not make: prefix `1`-`9`, `n`, `p`, `c` for windows; prefix `z` for zoom; `v` selects running text, not whole lines.

## Zoom (operator, 2026-12-22, while using t-rex on the m2)

"for t-rex can we have ctrl-a z to zoom in a pane; do it one more time to zoom out". So prefix `z` is the operator's choice now, not only Claude's in the mock-up.

- Prefix `z`: the focused pane fills the screen. Prefix `z` again: the old layout comes back, with the same sizes and the same focus.
- The programs in the other panes keep running. The zoomed pane and, after it, the restored panes get their correct size.
- The status line shows that a pane is zoomed, so that hidden panes are not forgotten.
- For the spec (Claude proposes, as in tmux): a move to another pane, a split or a close ends the zoom first. With one pane only, `z` does nothing.
- Release: **v0.0.2** (operator, 2026-12-22, "yes"): [`t-rex-v0.0.2-child-a2e-zoom.md`](t-rex-v0.0.2-child-a2e-zoom.md). Windows stay in v0.0.5; scroll back and copy mode moved to v0.0.2 on 2026-12-23.

## Keys in copy mode (operator, 2026-12-21, while trying the mock-up)

"now ctrl-a + ] works for copy. probably can allow y, and enter to copy text. also can add vi linewise motions like f,F for searching, w,W,b,B move word wise back and forth"; then "and / for regex search". In the mock-up now:

| Keys | What they do |
|---|---|
| `y` or `Enter` | copy the selection, keep line breaks; `Y`: one line |
| `w` `W` `b` `B` (and `e` `E`) | by words; capital letters: only spaces end a word |
| `f` `F` and a letter; `;` and `,` | to that letter on the line, forward or back; again, or the other way |
| `/` and `?`, then `Enter` | search with a regular expression, down or up; all matches are marked; goes round at the end |
| `n` `N` | next match, or the other way |
| `h` `j` `k` `l`, arrows, `0` `$`, `g` `G`, `Ctrl+U` `Ctrl+D` | move |

Operator, 2026-12-21, after trying the search ("others all working"): "a. can we do type as search b. once highlight show, y or enter to copy by default instead of force v,V then y, enter to copy". In the mock-up now:

- The search runs with each letter, from the place where `/` was pressed. The present match is yellow, the others blue, and the last row says `match 1 of 2`. A pattern that is not complete yet gives only a short text, no error. `Esc` goes back to the first place; `Enter` ends the typing.
- After that `y` or `Enter` copies the yellow match, `Y` as one line. `n` goes on. A move away from the match, or `v`, ends this: then the selection counts, as before.

Operator, 2026-12-21, with a picture of twelve blue "split" and one yellow "split right": "when hit v for line can we extend all highlighted one?" In the mock-up now:

- After a search, `v` selects ALL matches (also those outside the visible part; the last row shows the number). Each move on the line (`h` `l` `w` `W` `b` `B` `e` `E` `f` `F` `;` `,` `0` `$`) extends each selection on its own line. `y` or `Enter` copies all, one per line; `Y` with spaces between them.
- `v` again: only the yellow one. `V`: a block from the yellow one. `n`, `N`, `/`: back to one match. `j`, `k` and other moves between lines do nothing here and show a short text. Selections that overlap become one.
- Without `v`, `y` copies only the yellow match.

**Accepted in the mock-up:** operator, 2026-12-21, "that works" (search as you type, copy the match, `v` for all matches); word moves, `f`, `n`: "others all working". The specs follow this mock-up; still to prove in iTerm2: the mouse and Option+Command.

To decide in the spec, not by the operator: small letters in a pattern find capital letters too; a long line that fills more rows is searched as one line; the search runs over the whole scrollback, so the
pattern engine must have linear time (the `regex` crate is a new dependency: check with `cargo deny`), and the pattern has a length limit.

## Saved layout (operator, 2026-12-21)

Panes and windows come back after a quit or a restart of the Mac, each with its old command ready but not started: [`t-rex-v0.0.3-saved-layout.md`](t-rex-v0.0.3-saved-layout.md) (stub).
