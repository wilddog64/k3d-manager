# Plan: t-rex v0.0.2 child A2b: split, focus and close panes in `t-rex attach`

**Status:** DRAFT — 2026-12-20 (Claude): facts and open questions; the Change, tests and Acceptance follow after the operator's answers and a clickable mock-up of the screen
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (A2 split: A2b "split, focus, close, resize")
**Depends on:** A2a, landed on `v0.0.2` (head `e78e1e1`); its live check AT-E4 passed in one terminal app, the second is open
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`

## Facts (t-rex `e78e1e1`, read 2026-12-20)

- `src/client/attach.rs` shows one pane: the living pane with the smallest number, or a new one. Other living panes stay
  in the server and cannot be seen.
- The server already has `new_pane`, `close_pane`, `resize` for each pane and `subscribe` for all panes
  (`docs/ui-protocol.md`), and a limit on their number (`too many panes`). Split and close need no new server function.
- The server knows each pane's number, size and state. It does **not** know which pane is beside which. A client that
  detaches forgets the picture.
- The new shell starts in the folder the client sends (`cwd`). The server does not report the folder a shell is in now.
- Prefix keys already decided: `d` detach, twice = send it, `i` items view, `c` clipboard switch of a pane, `v` image
  upload (v0.0.3). So `c` cannot mean "new pane" as in tmux.
- The client draws the screen every 100 ms, also with no change: 1.2 s of processor time in 30 s (about 4% of a core,
  debug build, measured on m4 2026-12-20 with an idle attached client). A2b draws more panes, so it must draw only
  after a change: a frame from the server, a key, a new size, or the end of a notice.

## Open questions to the operator (one at a time)

1. ANSWERED 2026-12-21, operator: "At the old position (Recommended)" (the server keeps the picture). **After detach and attach, must the panes be at the same places?** Recommended: yes, and the server keeps the
   picture (which pane is beside which, and the sizes in per cent). It needs one new protocol message. Other way: the
   client puts all living panes side by side in equal columns; simple, but your arrangement is lost at each detach.
2. **Which keys?** Recommended, after the prefix: `|` split to the right, `-` split below, arrow keys go to the next
   pane, `x` close. Also accept `%` and `"` of tmux.
3. **Must close ask first?** Recommended: yes, `Close this pane? y/n` in the bottom row, because close ends the shell and
   the programs in it.
4. **In which folder does the new shell start?** Recommended: the folder where you ran `t-rex attach`. The folder of
   the pane you split is nicer, but the server must then read it from the running program on macOS and Linux; a
   later child.

## Not here

Settings file and other prefix, paste guard (A2c); items view and version (A2d); making panes larger or smaller with keys.
