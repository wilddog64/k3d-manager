# t-rex v0.0.2 child R: change the size of a pane, by key and by mouse

**Status:** STUB for R3; R1 and R2 have their own specs since 2026-12-23: [`R1, keys`](t-rex-v0.0.2-child-r1-size-keys.md), then [`R2, mouse`](t-rex-v0.0.2-child-r2-border-drag.md)
**Asked by:** operator, 2026-12-23: "for t-rex can we add a key to adjust the pane size: [Image #4]. ctrl+a d to size down, u to size up, l, r for left and right. also also can support mose dragging. add a feature to allow auto save if user opt-in"; again the same day: "what about mose drag to resize pane?"
**Decided:** `prefix` + `r` starts size mode; `u`, `d`, `l`, `r` or the arrows move the border one step for each press; `Esc` or `Enter` ends it (operator, 2026-12-23: "sounds good")
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Order:** B2m (landed `638d05a`), R1, R2, R3: the same file, so not at the same time (operator, 2026-12-23: "sounds good")

## R3, auto save

Opt-in, off by default. t-rex saves the layout after a change and loads it at the next start. It reuses the format and the safety rules of [`t-rex-v0.0.3-saved-layout.md`](t-rex-v0.0.3-saved-layout.md), which is parked and says "t-rex does not save on every change" (operator, 2026-12-21).
The request of 2026-12-23 adds the opt-in to that answer.
**What it keeps:** "auto save keep probably whole t-rex envirnment including tab page" (operator, 2026-12-24).
- So: each tab page with its name and order, the panes, their sizes and folders, the focus, and which pane is zoomed.
- Programs end with the server, so they cannot be kept. The last command of each pane comes back as text that is typed but not started: answered on 2026-12-21, with the password risk told, and part of "whole". The secret rules of the saved-layout plan apply.
- **Order (operator, 2026-12-24, "sounds good"):** in v0.0.3, after the tab pages and before the flow view, together with the templates of the saved-layout plan. So R3 is not part of v0.0.2.
- Told to the operator as a proposal for the spec: with auto save on, the auto-saved layout wins over the `default` template at the start.
