# t-rex v0.0.2 child A2b-2: show, split and move between panes in `t-rex attach` (rev 2)

**Status:** LANDED — t-rex@a2bd049e, offline_tested 2026-12-21 (SP-E1, SP-E2, SP-E3; 307 tests, 14 of 14 deliberate errors found); SP-E4 passed on m4, operator 2026-12-21: "multiple panes, detach and attach back" (screenshot)
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve all four (Recommended)" (question card that listed SP-E1 to SP-E4 in full, 2026-12-21)
**Parent:** [`t-rex-v0.0.2-child-a2b-split-focus-close.md`](t-rex-v0.0.2-child-a2b-split-focus-close.md); the approved
mock-up is `docs/assets/2026-12-21-trex-split-panes-mockup.html` (operator, 2026-12-21: "Yes, build it (Recommended)")
**Depends on:** A2b-1 landed ([`t-rex-v0.0.2-child-a2b1-layout.md`](t-rex-v0.0.2-child-a2b1-layout.md))
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** three behaviours (show, split, move). Drawing only after a change comes with the input thread that `alone` needs.
**Risk:** medium: keys that went to the shell now move the focus; input must never reach the wrong pane

## Goal

`t-rex attach` shows every living pane at its place. Ctrl+B then `|` or `%` makes a pane on the right, Ctrl+B then `-` or
`"` one below. Ctrl+H, J, K, L go left, down, up, right. After detach and attach the picture is the same.

Not here: `x` close and its question, the settings file, a fixed folder (A2b-3); folder of the current pane, vim gets the
keys first (A2b-4); other sizes than half; other prefix, bracketed paste, application cursor mode (A2c). Until A2b-3 a pane closes with
`exit` or Ctrl+D.

## Facts (t-rex `e78e1e1`, read 2026-12-21)

- `src/client/attach.rs:255-352`: one loop; it draws, then waits up to 100 ms in `event::poll`; frames from the server
  wait in a channel in that time, so new output can show up to 100 ms late, and an idle client draws 10 times a second
  (1.2 s of processor time in 30 s, debug build, m4, 2026-12-20).
- `src/client/attach.rs:324-349` handles the prefix itself; `src/client/keys.rs:27` `PrefixState` does the same and is
  used only by its own test.
- `src/client/widget.rs:47` `PaneWidget` clips to its area and draws the cursor of its pane in reverse.
- A new pane starts as synced: the server pushes `rows` for it (`src/server/session.rs:1441-1473`). `resync` comes on
  `subscribe` for living panes and after `resize` (`:914-916`); the client answers with `snapshot`. `pane_exited` of a pane comes after its `pane_created`. Errors of `new_pane` carry
  `"re":"new_pane"`.
- crossterm 0.29.0 `src/event/sys/unix/parse.rs:92-109`: `0x7f` is Backspace, `0x08` is Ctrl+H, `\r` is Enter, and `\n`
  in raw mode is Ctrl+J. So a pasted line feed looks like the key Ctrl+J.
- `src/server/session.rs:27`, `:1746`: a client may ask `snapshot` for many panes; the server's queue holds 16 frames, so the
  client must read while it asks.

- `src/client/attach.rs:301-308` sets, shows or hides the cursor outside `terminal.draw`, so bytes go out on every turn.
- `event::read()` gives an error when the terminal is closed (`tests/attach.rs:486` expects exit 128 from the watcher).

## Change

1. **Keys** (`src/client/keys.rs`). `PrefixState` becomes `Keys` with `prefix(&self) -> bool`
   (the prefix was pressed; for the status row) and `next(&mut self, k: KeyEvent, panes: usize, alone: bool) -> Action`; `attach.rs` uses it and has no prefix logic.
   `Action` is `Send(Vec<u8>)`, `Split(dir)`, `Move(way)`, `Detach` or `Nothing`.
   After the prefix (Ctrl+B): `|` or `%` → `Split(Right)`; `-` or `"` → `Split(Below)`; arrow, or `h j k l` without Ctrl →
   `Move`; Ctrl+H, J, K, L → `Send` of that byte (`0x08`, `0x0a`, `0x0b`, `0x0c`); Ctrl+B → `Send([2])`; `d` → `Detach`;
   another key → `Nothing`. For `|`, `%`, `"` and `-` a Shift modifier is ignored; with Ctrl or Alt they are "another key".
   Without the prefix: Ctrl+H, J, K, L → `Move` only when `panes > 1` **and** `alone`; else `Send` of the byte. All other
   keys as today.
2. **Input thread.** One thread calls `event::read()`, then takes every event that is ready (`event::poll(ZERO)`), and
   sends them as one batch to the same channel the server frames use. The main loop waits on that channel for at most
   100 ms (the stop flags are checked at least that often). `alone` is true when the batch has exactly one key event **and** the
   batch before it ended at least 20 ms earlier or was itself a single move key (a held key repeats faster). So a paste
   does not move the focus: its keys arrive together. On an error from `read` or `poll` the thread ends and sends
   nothing; the watcher ends the client with 128 as today. The watcher thread of A2a stays.
3. **Start.** After `list`: `Layout::reconcile(saved, living)`. Nobody lives: `new_pane` as today but with the size of the pane area, then a layout with that
   pane. The thread that reads the server starts **before** the client asks for pictures. Then `subscribe`, one
   `snapshot` for each pane, `resize` for each pane whose size differs, and `set_layout`.
   A saved layout that does not parse counts as none.
4. **Drawing.** The bottom row is the status row; the rest is the pane area (a terminal with 1 row has no status row).
   One pane: no border, it fills the pane area. More: each pane has a one-cell box, green for the pane with the focus,
   grey for the others; the pane's size is the inside of its box. The cursor is set with `Frame::set_cursor_position` inside `terminal.draw`; no
   cursor call stays outside it. A box smaller than 3x3 shows nothing and no cursor, and its pane gets
   no `resize`. Only the pane with the focus shows a cursor (the real cursor at its place, and the reverse cell); so
   `PaneWidget` gets a second field that says if the cursor is drawn.
   Status row: `t-rex   N panes` (`1 pane`); after the prefix `Ctrl+B: press the next key`; a notice in red for 3 s. The prefix text comes before a notice.
   Cell text goes through `safe_cell` as today; no text from a pane is in the status row.
5. **Draw only after a change:** a last `screen` part or `rows` for a shown pane, a pane that came or ended, the prefix, a batch of input that changed something on the screen, a new
   terminal size, a notice that starts or ends. Otherwise no `terminal.draw`.
6. **Split.** `can_split` false: notice `no room to split`. Else `new_pane` with the inside size of the new box,
   the same `env` pairs, and `cwd` the folder where `t-rex attach` was started. One split at a time: until the answer,
   further `Split` keys do nothing. Keys typed before the answer go to the pane that has the focus now. On
   `pane_created`: `split` in the layout with the pane that had the focus **when the key was pressed** (if it is gone: `reconcile`), focus to
   the new pane, `snapshot` for the new pane, `resize` for each pane whose size changed, `set_layout`. On an error with
   `"re":"new_pane"`: the notice, and split keys work again; nothing else changes. A `resync` for any pane in the layout
   is answered with `snapshot` for that pane.
7. **Move.** `neighbour`; `None`: nothing. Else the focus changes and `set_layout` is sent.
8. **A pane ends.** More than one pane: `remove` it, `resize` the others, `set_layout`, notice `pane exited (code N)` or
   `(signal N)`. The last one: as today (restore, message, exit 0). A `pane_exited` for a pane that is not in the layout
   is ignored.
9. **Terminal size.** New rectangles; `resize` for each pane whose size changed.
10. **Docs.** `README.md`: the keys in a table, and one line: inside tmux with `vim-tmux-navigator`, tmux takes Ctrl+H/J/K/L
    first, so use Ctrl+B and then `h j k l`. `CHANGELOG.md`: one line.

## Landed tests that change (only these)

- `src/client/keys.rs` `prefix_behavior`: rewritten for `Keys::next` (the same four cases, with `Action`).
- `src/client/widget.rs` test helper `draw`: the second field of `PaneWidget`.

## New tests

`src/client/keys.rs`: 1. `prefix_table` — every key of point 1 after the prefix, with and without Shift; Ctrl+`|` is
nothing. 2. `move_keys_need_two_panes_and_a_single_key` — Ctrl+H, J, K, L with (1 pane, alone), (2, alone), (2, not
alone). 3. `backspace_and_enter_never_move`.

`src/client/widget.rs`: 4. `cursor_only_with_focus`.

`tests/attach.rs` (real server and pty; the test reads the output through `vt100::Parser` to get the real picture, and
writes keys that must be single with a pause of 50 ms or more between them):
5. `split_right_and_below_show_all_panes` — `|`, then `-`: three boxes; `%` and `"` the same in a second session.
6. `keys_reach_only_the_focused_pane` — two panes; `echo left-$((1+1))` in the left one, move, `echo right-$((2+2))` in
   the right one; each text is only inside its own box; and a second connection after detach reads the two panes.
7. `ctrl_l_moves_with_two_panes_and_reaches_the_shell_with_one` — with one pane, `cat -v` started in it prints `^L`;
   with two panes the focus moves and `^L` is not printed; prefix then Ctrl+L prints `^L`.
8. `pasted_line_feeds_stay_in_the_pane` — three panes (`|`, Ctrl+H, prefix `-`, Ctrl+K), focus top left, so
   a neighbour below **and** one at the right exist; one write of
   `cat -v` input `a\nb\x0cc\n`: all of it is in the top left pane, the focus did not move.
9. `positions_survive_detach` — three panes made with `|` and `-`, focus on the second; detach; attach again: the same boxes, the same green
   box, the same text.
10. `pane_exit_gives_its_place_away` — `exit 3` in one of two: the other fills the area, notice `code 3`; `exit` in the
    last one: `t-rex: pane exited (code 0)`, exit 0, terminal restored.
11. `shell_size_is_the_inside_of_the_box` — `stty size` in each pane equals the inside of its box, after a split, after a
    new terminal size, and after the other pane ended.
12. `no_room_for_a_split` — 20x8 terminal: the notice, one pane.
13. `new_pane_starts_in_the_start_folder` — `cd /` in the first pane, split, `pwd` in the new one is the folder where
    attach was started (its own temporary folder, compared after `canonicalize`: `/tmp` is a link on macOS).
14. `idle_client_does_not_draw` — first with one idle pane, then again after a split: when the prompt shows and 300 ms
    passed without a byte, no byte is written to the pty for 2 s; then `echo hi` shows (control). The first half is red on
    `e78e1e1`.
15. `old_position_with_a_pane_that_ended_while_detached` — detach, end one pane with `close_pane` over a raw socket, attach: the
    others are shown, no empty box.

## Mutants (Claude, one at a time, each must turn a test red)

1. `alone` always true. 2. Move also with one pane. 3. Input goes to the pane with the smallest number. 4. `set_layout`
not sent after a split; and after a move. 5. `resize` with the outside of the box. 6. Draw on every turn of the loop. 7.
`pane_exited` of any pane ends the client. 8. `cwd` not sent. 9. Prefix then Ctrl+L moves. 10. The cursor calls
outside `terminal.draw` stay.

## Files

| File | Change |
|---|---|
| `src/client/attach.rs` | start, loop, split, move, exit, size, drawing |
| `src/client/keys.rs` | `Keys`, `Action` |
| `src/client/widget.rs` | cursor only with focus |
| `tests/attach.rs` | tests 5 to 15 |
| `README.md`, `CHANGELOG.md` | keys; one line |

`attach.rs` has 352 lines: move the terminal setup, watcher and restore to `src/client/terminal.rs` and the session state
to `src/client/session.rs` when that keeps each file below 400 lines; both are then in scope, with `src/client/mod.rs`.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `set_layout`, `layout` in `panes` | server (A2b-1); no client | writer and reader `src/client/` |
| Ctrl+H, J, K, L | the program in the pane | the client first, when there are two or more panes |
| size of a pane | the whole terminal | terminal less the status row, less the box with two or more panes |
| `T_REX_TEST_PANIC_AFTER_DRAW` | `attach.rs`, `tests/attach.rs` | unchanged |

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all) and `cargo deny check` green on m4.
- No new crate, no new feature; `#![forbid(unsafe_code)]` stays; no change under `src/server/` or in `src/layout.rs`. If
  the layout module lacks something, stop and report it.
- Report each test name with its result.

## What NOT to do

- Do not start a program or name a socket type in the new files; do not write the word `Command` in them.
- Do not turn on mouse capture, bracketed paste or any other terminal mode.
- Do not draw text of a pane without `safe_cell`.
- Do not build close, settings, or a resize key.
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`. If a step cannot be done as written, stop
  and report which step and why.

## Acceptance

```yaml
must:
  - id: SP-M1
    text: Ctrl+B then | or % makes a pane on the right, Ctrl+B then - or " one below; every living pane is visible.
  - id: SP-M2
    text: Ctrl+H, J, K, L (or Ctrl+B then h, j, k, l or an arrow) move the focus left, down, up, right.
  - id: SP-M3
    text: After detach and attach, the panes, the focus and the text are at the same place.
must_not:
  - id: SP-N1
    text: Input reaches a pane that does not have the focus, also when a paste contains line feeds or Ctrl+L. (Mutants 1, 3.)
  - id: SP-N2
    text: With one pane, Ctrl+H, J, K or L do not reach the program. (Mutant 2.)
  - id: SP-N3
    text: The end of one pane ends the client or closes another pane. (Mutant 7.)
  - id: SP-N4
    text: The client draws while nothing changes. (Mutant 6; red on e78e1e1.)
evidence:
  - id: SP-E1
    proves: [SP-M1, SP-M2, SP-M3]
    mode: offline
    intent: A test splits the screen into three panes and moves between them. It detaches and attaches again. Each pane, its text and the green box are at the old position.
  - id: SP-E2
    proves: [SP-N1, SP-N2]
    mode: offline
    intent: A test types and pastes text into one of the panes. No other pane gets the text. With one pane, Ctrl+L goes to the program.
  - id: SP-E3
    proves: [SP-N3, SP-N4]
    mode: offline
    intent: A test closes one of two panes with exit. The other pane fills the screen and continues. T-rex writes nothing to the terminal while nothing changes.
  - id: SP-E4
    proves: [SP-M1, SP-M2, SP-M3]
    mode: live
    intent: On m4 you run t-rex attach in a normal terminal window. You make three panes, and you move between them. You detach, and you attach again. All panes are at the old position.
interface:
  - "t-rex attach"
```

## Review history

- rev 1 → rev 2 (Neon, 2026-12-21, READY WITH FIXES, 7 blocking, all taken over):
  `docs/reviews/2026-12-21-t-rex-v0.0.2-a2b2-rev1-neon.md`. Added by Claude: the 20 ms rule for `alone`, because a long
  paste can arrive in several pieces.
