# t-rex v0.0.2 child A2e: prefix `z` zooms a pane, and again zooms out

**Status:** LIVE-VERIFIED — t-rex@e0b319e0 (Luna, 2 rounds; Claude corrected the real-shell test and added checks of the sent sizes). ZM-E1 passed 2026-12-22: all tests, 13 of 15 deliberate faults found, the other two change nothing (each command key already redraws). CI green. ZM-E2 passed on the m4, operator 2026-12-22 16:54: "work as expected". No Neon review (small, client only)
**Operator, 2026-12-22:** "for t-rex can we have ctrl-a z to zoom in a pane; do it one more time to zoom out"; then "yes" to "Do you want zoom (`Ctrl+A`, `z`) earlier, in t-rex v0.0.2?"
**Intent approved:** standing approval, 2026-12-22
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md); wish recorded in [`t-rex-v0.0.3-leave-tmux.md`](t-rex-v0.0.3-leave-tmux.md), "Zoom"
**Depends on:** A2b-3b (LIVE-VERIFIED, t-rex@0ccac40e). Not on A2b-4: that one changes the server, `attach.rs` and `settings.rs`
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** one behaviour
**Risk:** low: only the client; the server and the protocol do not change

## Goal

With two or more panes, prefix `z` lets the focused pane fill the pane area, without a border. Prefix `z` again brings the layout back, with the same
sizes and the same focus. The programs in all panes keep running.

## Facts (t-rex `dbf6142`, read 2026-12-22)

1. `src/client/keys.rs:99-124`: the keys after the prefix; an unknown letter gives `Action::Nothing`. `z` has no meaning today.
2. `src/client/session.rs`: `boxes()` (`:121`) and `inside()` (`:124`) give each pane its rectangle. `sync_sizes()` (`:134`) sends `resize` only when the
   inside size of a pane changed against `sent_sizes`, and leaves out a pane whose `inside()` is `None`, but keeps its entry in `sent_sizes`.
3. `src/client/widget.rs` `draw` paints the panes of `boxes()`, and a border only when there is more than one box.
4. `Layout::neighbour`, `can_split` and `rects` work on the layout tree, not on `boxes()`.
5. A split is not finished at the key: `Step::NewPane` is sent, and `pane_created` changes the layout later (`:436-470`). Keys can come in between.
6. The server gets the layout by `set_layout`. It does not need to know about zoom.

## Change

1. `Keys`: after the prefix, `z` without Ctrl, Alt or Shift gives the new `Action::Zoom`. `Z` stays `Nothing`.
2. `Session` gets `zoomed: bool`, false at the start. The zoomed pane is always the focused pane.
   - `boxes()`: zoomed and more than one pane: only the focused pane, with the full `pane_area()`.
   - `inside()`: zoomed: the full `pane_area()` for the focused pane, `None` for each other pane.
3. `Action::Zoom`: first send the input that waits in the buffer, as `Move` does. With one pane: nothing changes. Else change `zoomed`, call `sync_sizes`, set `dirty`.
   No `set_layout`: the tree and the focus did not change.
4. What ends the zoom. In each case `sync_sizes` runs, so each pane gets its correct size:
   - a move to another pane: zoom ends, the focus goes to the neighbour in the normal layout. No neighbour in that direction: the zoom stays;
   - a split: `can_split` and the size of the new pane come from the normal layout. No room: the notice as today, the zoom stays. Room: the zoom ends at the key;
   - `pane_created`: zoom ends always (the user can press `z` again while a split waits), before the size of the new pane is used;
   - the zoomed pane ends, or only one pane is left.
   A hidden pane that ends does not end the zoom while two or more panes are left. The notice shows as today.
5. A new size of the terminal while zoomed: the zoomed pane gets it at once. The hidden panes get theirs when the zoom ends.
6. The questions of `x` and `X` work as today; `x` means the zoomed pane. The zoom stays while the question is open and after `n`.
7. Status row: `t-rex   3 panes   zoomed` when zoomed, before a notice. The prefix text does not change.
8. Detach and attach again: not zoomed. `README.md`: one row in the key table (`Ctrl+B, then `z``: `Zoom the focused pane, or go back`). `CHANGELOG.md`: one line.

## Files

| File | Change |
|---|---|
| `src/client/keys.rs` | `Action::Zoom` |
| `src/client/session.rs` | points 2 to 7 |
| `src/client/widget.rs` | only a test |
| `tests/attach.rs` | test 10 |
| `README.md`, `CHANGELOG.md` | point 8 |

## New tests

Each test that says that something does NOT happen first shows that the zoom is on: `boxes()` has one entry.

`src/client/keys.rs`: 1. `zoom_key` — prefix `z` is `Zoom`, also with the prefix `ctrl+a`; `Z`, Shift `z`, Ctrl+Z and Alt `z` after the prefix are not; `z` without the prefix is sent.

`src/client/session.rs`, three panes of different sizes unless said:
2. `zoom_fills_the_area_and_comes_back` — one `resize` for the focused pane to the full area, no other step; again: one `resize` back to the first size; `boxes()` and the focus as before.
3. `zoom_with_one_pane_does_nothing` — no step, `zoomed` not in the status. The same with a second pane does zoom.
4. `move_ends_zoom` — to a neighbour: all boxes back, the focus moved, `set_layout` sent; without a neighbour: still zoomed, no step. With the prefix and with Ctrl+H alone.
5. `split_ends_zoom` — the `NewPane` size is the same as for a split without zoom; no room: notice, still zoomed; `z` between the key and `pane_created`: after `pane_created` not zoomed and each size right.
6. `exits_and_zoom` — the zoomed pane ends: not zoomed; a hidden one of three ends: still zoomed; then the second hidden one ends: one pane, not zoomed, and a new split later is not zoomed.
7. `terminal_resize_while_zoomed` — only the zoomed pane gets a `resize`; at the end of the zoom each pane gets the size that the normal layout has now.
8. `zoom_keeps_input_order` — `[a, prefix, z, b]` in one batch: `a`, the `resize`, `b`, all for the focused pane. Close question: `x` then `n` stays zoomed; `x` then `y` closes the zoomed pane only.

`src/client/widget.rs`: 9. `draw_zoomed_has_no_border_and_says_so` — text of the zoomed pane from the first column, no border, no text of the others, `zoomed` in the last row, the cursor in the right place.

`tests/attach.rs`: 10. `zoom_changes_the_real_size` — two panes; `stty size` in the focused one before, while zoomed and after: small, full, small; a program in the hidden pane still answers after it.
The worker cannot run this file in its sandbox; Claude runs it.

## Mutants (Claude, one at a time)

1. `inside()` ignores the zoom. 2. The second `z` does nothing. 3. A move keeps the zoom. 4. `pane_created` keeps the zoom. 5. A split takes its size from the full area. 6. No `sync_sizes` at the end of the zoom.
7. A hidden pane that ends also ends the zoom. 8. Hidden panes get a `resize`. 9. `zoomed` stays true with one pane.

## Contract readers

None changes: no new message, no setting, no file. `Action` is read only in `src/client/session.rs`.

## Acceptance

```yaml
must:
  - id: ZM-M1
    text: With two or more panes, prefix z shows only the focused pane in the full area, and prefix z again brings back the same layout, sizes and focus.
  - id: ZM-M2
    text: The status row says zoomed while other panes are hidden.
must_not:
  - id: ZM-N1
    text: Zoom ends, restarts or resizes a program in a hidden pane.   # tests 2, 7, 10
  - id: ZM-N2
    text: After a move, a split, a close or a new terminal size, a pane keeps a wrong size or stays hidden.   # tests 4 to 7
evidence:
  - id: ZM-E1
    proves: [ZM-M1, ZM-M2, ZM-N1, ZM-N2]
    mode: offline
    intent: "Claude shows with tests and a real shell that Ctrl+A z makes one pane full size, that the same keys bring all panes back, and that the other programs keep running."
  - id: ZM-E2
    proves: [ZM-M1, ZM-M2]
    mode: live
    intent: "You press Ctrl+A z in your own t-rex with two panes. The pane fills the screen and the status row says zoomed. You press it again and both panes are back."
interface:
  - "t-rex attach"
```
