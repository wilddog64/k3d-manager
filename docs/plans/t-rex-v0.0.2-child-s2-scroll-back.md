# t-rex v0.0.2, child S2: scroll back in a shell pane

**Status:** SPEC rev 1, 2026-12-23 (Claude), before review.
**Operator, 2026-12-23:** "I just want to be able to scroll up as right now it is hard to use mouse whell or anything"
**Operator, 2026-12-23:** "I wonder can we do a nature scroll without ctrl+a ]. only keyboard operation has to" (the wheel works directly; only the keyboard way starts with the prefix)
**Parent:** [`t-rex-v0.0.2-child-s-scroll.md`](t-rex-v0.0.2-child-s-scroll.md)
**Fixes:** docs/bugs/2026-12-23-trex-mouse-wheel-walks-the-shell-history.md
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (new protocol message; the client captures the mouse in shell panes)

## Goal

In `t-rex attach`, the wheel over the focused shell pane shows its older lines at once. `prefix` + `PgUp` does the same from the keyboard. The next normal key goes back to the newest line.

## Facts (t-rex at `06092aa`)

- The server keeps 2,000 old lines for each pane (`src/server/pty.rs:79`, `new_parser` in `src/server/session.rs`). No message reads them.
- `capture()` (`src/server/session.rs:2001`) reads `screen.cell(y, x)` under the parser lock. `cell` follows the parser's scroll position, so a position that stays set would change what every reader gets.
- vt100 0.18.1, measured 2026-12-23 on the m4 with a test program (5 rows, capacity 2,000, 100 lines): `set_scrollback(10)` shows `line86` at the top; a too large value stops at the oldest line; the alternate
  screen has no old lines (`scrollback_len` 0, the position stays 0); `set_size` sets the position to 0.
- An unknown message gets `{"t":"error","msg":"unknown message"}` with no `re` (`src/server/session.rs:1827`). A server that runs already stays old until the operator restarts it.
- `modes` is built in `src/server/session.rs:2013-2036` and has no field for the alternate screen. The client ignores fields that it does not know (`src/client/screen.rs`).
- S1: `Session::batch` drops a mouse event when the focused pane's `mouse_mode` is `none`; `Session::wants_mouse()` (`src/client/session.rs:1098`) controls the capture.
- In `less` or `vim` without mouse support, the terminal can turn the wheel into arrow keys today. With the mouse captured, the terminal stops doing that.

## Change

1. **Server, `modes.alternate_screen`** (bool) in `screen` and `rows`. A server that sends it also knows `history`. A client that does not get it treats the server as old.
2. **Server, new request** `{"t":"history","pane":P,"from_bottom":N,"len_seen":L}`. `L` is optional. In one hold of the parser lock: read `len`; if `L` is given and `len > L`, add `len - L` to `N`, so that the same lines stay in
   view while output arrives; `set_scrollback(N)`; copy the cells; `set_scrollback(0)`. The position is 0 again before the lock is released, on every path. The request does not change `generation`, `PaneSent` or `Base`.
   Reply: one or more frames `{"t":"history","pane","part","last","from_bottom","len","rows"}`, split as `screen` frames are; `from_bottom` is the position really used. Errors as for `snapshot`, with `"re":"history"`.
3. **Client state:** for each pane an optional view: wanted position, shown position, `len`, rows, and whether a request is open. At most one request is open for each pane; more wheel turns only change the wanted position, and the next request goes out when the reply is there.
   `screen` and `rows` frames still update the live cells. A reply for a pane with no view is dropped.
4. **Wheel, focused pane, `mouse_mode` `none`, new server:**
   - Not in the alternate screen: one wheel step is 3 lines. Up opens the view or moves it up; down moves it down; position 0 closes the view. Up with `len` 0 does nothing.
   - In the alternate screen: one step sends 3 Up or Down arrow keys, in the pane's cursor key mode. This is what the terminal does today for `less` and `vim`.
   - Clicks, drags and moves are dropped. A program that asks for the mouse gets it as in S1.
5. **Keys:** `prefix` + `PgUp` opens the view one page up (inside height minus 1); in the alternate screen it does nothing. While the view is open: `PgUp` and `PgDn` move a page; `Esc` closes the view and is not sent; any other key that goes to the pane, and a paste, closes the view first and is then sent.
   t-rex's own keys keep the view. A pane without focus keeps its view.
6. **The view closes by itself** when the pane's size changes, the pane goes to the alternate screen, its program asks for the mouse, the pane ends, or an error with `re` `history` arrives.
7. **Drawing:** an open view draws its rows and no cursor. The status row shows `scrolled <shown> of <len>` for the focused pane, before the notice.
8. **Capture:** `wants_mouse()` is also true if the server is new and the setting `wheel_in_shell_panes` is `true`. With an old server or the setting `false`, a shell pane behaves as in S1: no capture, the terminal's own selection works. The keyboard way works in both settings, and with an old server it shows the notice `scroll back needs a new t-rex server`.
9. **Setting** `wheel_in_shell_panes`, bool, default `true`, read as `ask_before_close` is.
10. **Docs:** `README.md` (keys, setting, Option or Shift to select text), `docs/ui-protocol.md` (request, reply, new field), `CHANGELOG.md` one line.

## Tests (each by this name)

Server, `src/server/session.rs`:
1. `history_returns_older_rows_and_leaves_the_live_screen`: 100 lines; `from_bottom` 10 gives the exact rows; after it `screen().scrollback()` is 0, and a `snapshot` equals the one before.
2. `history_clamps_and_reports`: a too large position gives the oldest lines, the real position and `len`; the alternate screen gives `len` 0.
3. `history_keeps_the_place_while_output_arrives`: ask, add 3 lines, ask again with `len_seen`: the same top row.
4. `history_errors`: unknown pane, ended pane, missing or negative `from_bottom`; the connection lives on.
5. `history_does_not_disturb_the_push`: a subscriber, a `history` request, then output: the next `rows` frame has only the changed live rows.
6. `modes_carry_alternate_screen`: false, true after `ESC[?1049h`, false after `ESC[?1049l`, and a frame is pushed when only this changes.

Client, `src/client/session.rs`:
7. `wheel_scrolls_a_shell_pane`: up, reply, down to 0; three lines for each step; no `input` is sent.
8. `one_history_request_at_a_time`: 20 steps before the reply send one request; the reply sends one more, with the last wanted position.
9. `output_does_not_move_the_view`: a `rows` frame while the view is open: the view's rows stay, and after closing the live rows are the new ones.
10. `a_key_closes_the_view_and_is_sent`: a letter, a paste, `Esc` (not sent), `PgUp` and `PgDn` (not sent), a t-rex key (view stays).
11. `the_view_closes_by_itself`: a table with each case of part 6; a late reply is dropped.
12. `wheel_in_the_alternate_screen_sends_arrows`: both cursor key modes; no `history` request.
13. `old_server_behaves_as_before`: no `alternate_screen` field: `wants_mouse` false, no `history` request, `prefix` + `PgUp` shows the notice.
14. `wheel_setting_off`: no capture in a shell pane; `prefix` + `PgUp` works; a program that asks still gets the mouse.
15. `clicks_in_a_shell_pane_send_nothing`: press, drag, release, move.

Others: 16. `settings_wheel_in_shell_panes` (`src/settings.rs`): default, `false`, wrong type gives the notice. 17. `draw_scrolled_pane` (`src/client/widget.rs`): the view's rows, no cursor, the status text.

End to end, `tests/attach.rs`: 18. `wheel_shows_older_lines_in_a_shell_pane`: a pane prints 200 numbered lines; wheel events show a line that was gone; a key brings the newest line back and reaches the program.

**Red on pre-fix:** all but 13 and 15, which guard today's behaviour; the breakages below make those red.

## Mutants (Claude, one at a time)

M1 no reset to 0 → 1, 5. M2 no clamp report → 2. M3 `len_seen` ignored → 3. M4 a request for each step → 8. M5 `rows` frames replace the view → 9. M6 `Esc` is sent → 10. M7 a key does not close the view → 10, 18. M8 each case of part 6 removed → 11.
M9 no arrows in the alternate screen → 12. M10 the old-server check removed → 13. M11 the setting ignored → 14. M12 clicks sent to a shell → 15. M13 the cursor drawn in the view → 17. M14 `alternate_screen` left out of the change check → 6.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | parts 1, 2; tests 1 to 6 |
| `src/client/screen.rs`, `src/client/session.rs`, `src/client/keys.rs` | parts 3 to 6, 8; tests 7 to 15 |
| `src/client/widget.rs` | part 7; test 17 |
| `src/client/attach.rs` | only if the setting must be passed on |
| `src/settings.rs` | part 9; test 16 |
| `tests/attach.rs` | test 18; existing tests that expect no capture in a shell pane |
| `README.md`, `docs/ui-protocol.md`, `CHANGELOG.md` | part 10 |

Landed tests that change, because a shell pane now captures the mouse: `mouse_reaches_a_program_that_asks` (capture before the program asks) and `no_mouse_bytes_without_a_request` (still no `input`). Name any other one in the report; do not weaken it.

## Contract readers

- `modes`: writer `src/server/session.rs:2013-2036`; readers `src/client/screen.rs` and the server's own change check in `rows_step` (`src/server/session.rs`).
- `history`: new; writer and reader are the server and the client of this child. Only the attached client, over the same socket with the same user check, can ask. The rule that agents' screen reads return the visible screen only stays: those reads must not use `history`.
- `wheel_in_shell_panes`: writer the operator's settings file; reader `src/settings.rs`.

## What NOT to do

- No copy mode, no search, no clipboard, no focus by mouse, no change of the 2,000 lines. No protocol version change, no new dependency, no `unsafe`.
- Do not leave the parser's scroll position set after a request.
- Do not write `claude` or `Command` in a file under `src/`, also not in a comment.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Acceptance

```yaml
must:
  - id: SB-M1
    text: The wheel over the focused shell pane, and prefix + PgUp, show the pane's older lines, up to the 2,000 that the server keeps.
  - id: SB-M2
    text: The next key for the pane goes back to the newest line and reaches the program.
must_not:
  - id: SB-N1
    text: Looking at older lines changes the live screen that the server keeps or pushes.
  - id: SB-N2
    text: The wheel sends bytes to a program in a shell pane that is not in the alternate screen.
  - id: SB-N3
    text: With an old server or the setting off, t-rex captures the mouse in a shell pane.
evidence:
  - id: SB-E1
    proves: [SB-M1, SB-M2, SB-N1, SB-N2, SB-N3]
    mode: offline
    intent: The computer runs t-rex with a pane that prints 200 numbered lines. The tests turn the wheel and see lines that were gone. New output does not move the view. The next key shows the newest line again and reaches the program. The wheel never types into the shell. With an old server, or with the setting off, the mouse works in a shell pane as it does today.
    command: cargo test --locked
  - id: SB-E2
    proves: [SB-M1, SB-M2]
    mode: live
    intent: You choose a moment to restart the t-rex server, because this ends all programs in its panes. You start t-rex from the m2 and run a command with a long output in a shell pane. You turn the wheel and see the older lines. You press a key and the newest line is back. You hold Option and drag to select text.
interface:
  - "outer terminal over ssh (iTerm2 on the m2)"
  - "t-rex-ui protocol, version 1, between an old and a new client and server"
```

`SB-N2` and `SB-N3` hold on pre-fix; M10, M11 and M12 prove their tests. `SB-N1` is new behaviour; M1 proves it.

## Known limits

- When a pane already has 2,000 old lines, new output moves the view, because the oldest lines go away.
- A plain drag no longer selects text in a shell pane; Option (iTerm2) or Shift (most others) does, until copy mode (B2).
- Only the focused pane scrolls. Old lines keep the line breaks of the width that they were printed with.
