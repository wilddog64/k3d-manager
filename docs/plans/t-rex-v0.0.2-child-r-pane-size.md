# t-rex v0.0.2 child R: change the size of a pane, by key and by mouse

**Status:** STUB, 2026-12-23 (Claude); no spec yet, do not dispatch
**Asked by:** operator, 2026-12-23: "for t-rex can we add a key to adjust the pane size: [Image #4]. ctrl+a d to size down, u to size up, l, r for left and right. also also can support mose dragging. add a feature to allow auto save if user opt-in"
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Order:** R1 and R2 after B2m (the focus follows the mouse), then R3; same file, so not at the same time (operator, 2026-12-23: "sounds good")
**Decided:** `prefix` + `r` starts size mode; `u`, `d`, `l`, `r` or the arrows move the border one step for each press; `Esc` or `Enter` ends it (operator, 2026-12-23: "sounds good")

## Facts (t-rex at `bf7fcb7`)

- `prefix` + `d` is Detach and `prefix` + `l` moves the focus right (`src/client/keys.rs:212-213`). `u` and `r` are free.
- Each split already has a `percent` from 10 to 90 (`src/layout.rs:22`, `parse`), and `set_layout` already sends it to the server. So a new size needs no protocol change.
- S1 and S2 capture the mouse; B2m captures every move while two or more panes are visible, so R2 needs no new capture.

## Slices

- **R1, keys.** `prefix` + `r` starts size mode. Then `u`, `d`, `l`, `r` or the arrows move the border one step for each press. `Esc` or `Enter` ends it. The status row shows the mode. `prefix` + `d` stays Detach.
- **R2, mouse.** Drag the border between two panes. It needs capture while a border can be dragged, so also in shell panes: settle it together with S2 and B2m.
- **R3, auto save (opt-in, off by default).** t-rex saves the layout after a change, and loads it at the next start. It reuses the format and the safety rules of [`t-rex-v0.0.3-saved-layout.md`](t-rex-v0.0.3-saved-layout.md), which is
  parked and says "t-rex does not save on every change" (operator, 2026-12-21). The request of 2026-12-23 adds the opt-in to that answer.

## Open, for the operator

- What auto save keeps: the panes, their sizes and folders (assumed), or also the last command as text, as answered on 2026-12-21.

## Rules for the spec

- No pane gets smaller than a split allows today (`Layout::can_split`). A step that is not possible does nothing and says so.
- Resizing while zoomed does nothing. Keys typed in size mode never reach a program.
