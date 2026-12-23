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
  to that pane, with positions counted from the pane's corner, in the encoding that the program asked for. Else `attach` does not capture. Events
  outside the pane are dropped. At the end, on a crash too, the terminal gets its mouse state back. Gives: wheel, click and selection in Claude Code.
  In a shell pane the terminal's own selection still works, and the wheel stays as the terminal is set until S2.
- **S2, scroll back in a shell pane.** The wheel and keys show the 2,000 saved lines. Needs a protocol message for old lines. A key press goes back to the newest line.

## Proven (2026-12-23)

- Claude Code 2.1.357 in fullscreen asks for modes 1000, 1002, 1003 and 1006 (read in a scratch terminal with a scratch profile; nothing sent). In the classic
  renderer it asks for none. The server already reads all four.
- Mode 1007 cannot stop the arrow keys in iTerm2 when its own setting is on; see the bug doc. So S1 does not use it.
- The operator attaches over ssh from the m2 (iTerm2 3.7.10).

## Open before the S1 spec is dispatched

- **Copy over ssh.** Text that Claude Code copies goes to the m4's clipboard, or in an OSC 52 code that t-rex drops on purpose (test in `tests/attach.rs:634`). So a selection in
  Claude Code does not reach the m2. Clipboard over ssh is in v0.0.6 today. Until then: hold Option and drag in iTerm2, then Cmd+C.
