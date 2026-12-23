# t-rex v0.0.2, child S: scrolling (stub)

**Status:** STUB — 2026-12-23 (Claude): facts and slices; no Acceptance yet, not reviewed, not to be dispatched
**Operator, 2026-12-23:** "I just want to be able to scroll up as right now it is hard to use mouse whell or anything"
**Order:** first t-rex work now, before A2d
**Fixes:** docs/bugs/2026-12-23-trex-mouse-wheel-walks-the-shell-history.md
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`

## Facts (t-rex at `bf7fcb7`, read 2026-12-23)

- The operator's Claude Code runs with `tui: fullscreen`. It draws on the alternate screen, keeps its own history, and wants the mouse for scrolling and
  for selecting text. The pane's saved lines are empty for such a program, so scroll back in t-rex alone does not help there.
- PgUp and PgDn already reach the pane (`src/client/keys.rs:63-64`, test `:666-667`).
- The server already sends each pane's `mouse_mode` and encoding (`src/server/session.rs:2013-2035`). The client does not read them, and `attach` never turns
  on the mouse. So the outer terminal turns the wheel into arrow keys.
- The server keeps 2,000 lines for each pane. No protocol message asks for them. `vt100` 0.18.1 can show them (`set_scrollback`).

## Slices

- **S1, the mouse goes to the program that asks for it (client only, no protocol change).** While the focused pane's program asks for the mouse, `attach` captures it and sends the events
  to that pane, with positions counted from the pane's corner, in the encoding that the program asked for. Else `attach` does not capture, and turns
  alternate scroll off (mode 1007), so the wheel sends no arrow keys to a shell. Events outside the pane are dropped. At the end, on a crash too, the terminal gets its mouse state back.
  Gives: wheel, click and select-to-copy in Claude Code. In a shell pane the terminal's own selection still works.
- **S2, scroll back in a shell pane.** The wheel and keys show the 2,000 saved lines. Needs a protocol message for old lines. A key press goes back to the newest line.

## To prove before the S1 spec is dispatched

- Which mouse modes Claude Code asks for (read-only capture in a scratch pane), and that crossterm 0.29 gives the events.
- That the operator's terminal obeys mode 1007. If it does not, S1 needs another way for shell panes.
- How the operator's terminal selects text while the mouse is captured (iTerm2: hold Option).
