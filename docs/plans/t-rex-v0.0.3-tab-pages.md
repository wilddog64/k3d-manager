# t-rex v0.0.3: tab pages

**Status:** STUB — 2026-12-23 (Claude); no spec yet, do not dispatch
**Asked by:** operator, 2026-12-23: "ctrl+a t to create a tab page. ctrl+a tab to move to next page"; first asked 2026-12-21 (`t-rex-v0.0.3-leave-tmux.md`)
**Placed:** at the front of v0.0.3, before the flow view; was v0.0.5 (operator, 2026-12-23: "yes" to "Should tab pages move from v0.0.5 to the front of v0.0.3?")
**Repo:** `wilddog64/t-rex` (private)

## What it does

| Keys | Action |
|---|---|
| prefix, `t` | a new page with one shell pane |
| prefix, `Tab` | the next page; after the last one comes the first |
| prefix, `Shift+Tab` | the page before |
| prefix, `1` to `9` | that page (from the mock-up of 2026-12-21) |

None of these keys has a use after the prefix today (`src/client/keys.rs`, `Keys::next`, at `4a77c22`).

## To settle in the spec

- The server keeps the pages, so that they are there after a detach. Today it keeps one tree (`set_layout`): the protocol changes, and an old client or server must say so and not break.
- A page that is not shown: its programs run on; which size do they have after a resize?
- The last pane of a page closes the page; the last page ends t-rex as today.
- `X` closes all panes today: of the page, or of all pages? The question must say it.
- Where the pages show (status row), and how a page gets its name.
- The older proposals `n` and `p` (next, before): keep or drop.
- Close, zoom, older lines, hover focus and pane size work on the shown page only.
