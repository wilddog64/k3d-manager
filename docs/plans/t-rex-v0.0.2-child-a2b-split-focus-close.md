# Plan: t-rex v0.0.2 child A2b: split, focus and close panes in `t-rex attach`

**Status:** LANDED — in t-rex v0.0.2. Before: OPEN — 2026-12-21 (Claude): split into four children, because a build has at most 3 behaviours; design approved by the operator, 2026-12-21: "Yes, build it (Recommended)" (mock-up `docs/assets/2026-12-21-trex-split-panes-mockup.html`)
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
2. ANSWERED 2026-12-21, operator: "| and - and the tmux keys (Recommended)". **Which keys?** Recommended, after the prefix: `|` split to the right, `-` split below, arrow keys go to the next
   pane, `x` close. Also accept `%` and `"` of tmux.
   Added 2026-12-21, operator: "can we use ctrl+l,h,j,k to move around split panes". Without the prefix, as the
   operator's tmux plugin `vim-tmux-navigator` does: `Ctrl+H/J/K/L` = left, down, up, right. Prefix then `h/j/k/l` or an
   arrow does the same. Prefix then `Ctrl+L` (or H, J, K) sends that key to the program, because the shell uses these keys
   (Ctrl+L clears). With one pane the keys go to the program. crossterm 0.29.0 `src/event/sys/unix/parse.rs:92-109`:
   Backspace (0x7F) and Enter (`\r`) stay different from Ctrl+H and, in raw mode, from Ctrl+J. Not in this child: when vim
   runs in the pane, vim gets the keys first (the plugin asks which program runs; same work as "folder of the current
   pane"). t-rex inside tmux: tmux with that plugin takes the keys first; the prefix keys still work.
3. ANSWERED 2026-12-21, operator: "it ask me first but provide an option for permnent set". The question gets a third answer that closes and never asks again; it is kept in the settings file and can be turned back. **Must close ask first?** Recommended: yes, `Close this pane? y/n` in the bottom row, because close ends the shell and
   the programs in it.
4. ANSWERED 2026-12-21, operator: "same as a project but should allow configurable like iTerm directory advance settings". Default: the folder where t-rex was started. Setting, as in iTerm2 (Working Directory, Advanced): start folder, folder of the current pane, or a fixed folder. "Folder of the current pane" needs the server to read it from the running program; if that is not ready, it is a later child and the setting refuses it with a clear message. **In which folder does the new shell start?** Recommended: the folder where you ran `t-rex attach`. The folder of
   the pane you split is nicer, but the server must then read it from the running program on macOS and Linux; a
   later child.

## Children (in this order)

- **A2b-1** — [`t-rex-v0.0.2-child-a2b1-layout.md`](t-rex-v0.0.2-child-a2b1-layout.md): layout module; the server keeps the layout.
- **A2b-2** — [`t-rex-v0.0.2-child-a2b2-split-and-move.md`](t-rex-v0.0.2-child-a2b2-split-and-move.md): show, split, move; draw only after a change.
- **A2b-3a** — [`t-rex-v0.0.2-child-a2b3a-close.md`](t-rex-v0.0.2-child-a2b3a-close.md): `x` asks, `y` closes.
- **A2b-3b** — [`t-rex-v0.0.2-child-a2b3b-settings.md`](t-rex-v0.0.2-child-a2b3b-settings.md): `a` = close and never ask again; settings file (ask before close; start folder or a fixed folder).
- **A2b-4** — folder of the current pane; vim in the pane gets Ctrl+H/J/K/L first (both need the program that runs in the pane, macOS and Linux). Spec to write.

## Not here

Other prefix, paste guard (A2c; the settings file itself moves up, because answers 3 and 4 need it: own child before A2b or first part of it); items view and version (A2d); making panes larger or smaller with keys.
