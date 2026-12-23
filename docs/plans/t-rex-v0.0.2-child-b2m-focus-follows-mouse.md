# t-rex v0.0.2 child B2m: the focus follows the mouse

**Status:** STUB — 2026-12-23; no spec yet, do not dispatch
**Asked by:** operator, 2026-12-23: "so I like to add one more feature like iTerm, move mouse cursor to any pane, focus go with mouse without clicking on it"
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), part of B2 (copy mode and mouse)
**Depends on:** the mouse capture of B2. The client turns on no mouse mode today (A2a and A2b-2 forbid it), so this is not possible before B2.
**Order:** A2c (done) → A2d → scroll back → B2 with this child → v0.0.2 release
**Decided:** on by default, with a setting that turns it off (operator, 2026-12-23: "yes")

## What it does

Move the mouse from one pane into another: that pane gets the focus and the keys go to it. No click.

## Proposed rules (to settle in the spec)

- Only a move **into another pane** changes the focus. A mouse that rests does not take the focus back after `prefix` + arrow, a split or a close.
- No change of focus while a mouse button is down (a selection stays in its pane), after the prefix key, while a question is open, in copy mode, or when a pane is zoomed.
- On a border or the status row, the focus stays.
- A click selects a pane too (asked 2026-12-21, `t-rex-v0.0.3-leave-tmux.md`).

## Drag stays in one pane

Operator, 2026-12-23: "can we lime mouse drag only happen in pane boundary instead going out of scope? iTerm has this feature I think". The parent's B2 row has it already ("confined to one pane"). Proposed rules for the B2 spec:

- The pane where the button goes down owns the drag until the button is up. The selection never takes text or border characters of another pane.
- When the mouse leaves the pane, the selection stops at the nearest edge of that pane.
- Above the top edge or below the bottom edge, the pane scrolls and the selection grows. This needs scroll back.
- When the button is up, the text is copied, also when the mouse is over another pane. The focus stays in the pane of the drag until the mouse moves into another pane again.
- With Option held, iTerm2 does its own selection and does not know the panes of t-rex, so it can cross them.

## Facts to prove first

- The outer terminal must report every move (`any-event` mouse mode, 1003), not only clicks and drags. Prove in iTerm2, direct and over ssh, with host, date and version.
- With mouse capture on, iTerm2's own selection needs the Option key. B2 accepts this already.
- The number of events over ssh: a move inside the same pane must cause no drawing and no message to the server.
- crossterm's `EnableMouseCapture` and what it turns on; the crash cleanup in the parent's table must turn it off.
- A program with its own mouse mode (vim, htop) must still get its events; settle whether a move into its pane gives the focus first.
