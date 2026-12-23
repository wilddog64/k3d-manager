# t-rex v0.0.2, child S2b: scroll back in a shell pane

**Status:** SPEC rev 2, 2026-12-23 (Claude), after Astra's review of rev 1 (NOT READY, 10 findings, all taken in; server part split off as S2a). Before review 2.
**Operator, 2026-12-23:** "I just want to be able to scroll up as right now it is hard to use mouse whell or anything"
**Operator, 2026-12-23:** "I wonder can we do a nature scroll without ctrl+a ]. only keyboard operation has to" (the wheel works directly; only the keyboard way starts with the prefix)
**Parent:** [`t-rex-v0.0.2-child-s-scroll.md`](t-rex-v0.0.2-child-s-scroll.md)
**Depends on:** [S2a](t-rex-v0.0.2-child-s2a-scroll-server.md) landed
**Fixes:** docs/bugs/2026-12-23-trex-mouse-wheel-walks-the-shell-history.md
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (the client captures the mouse in shell panes)

## Goal

In `t-rex attach`, the wheel over the focused shell pane shows its older lines at once. `prefix` + `PgUp` does the same from the keyboard. The next normal key goes back to the newest line.

## Facts (t-rex at `06092aa`)

- `Session::batch` drops a mouse event when the focused pane's `mouse_mode` is `none`, before it checks the position (`src/client/session.rs:711-740`). `wants_mouse()` (`:1098`) controls the capture in `attach.rs:463-475`.
- crossterm's `EnableMouseCapture` also turns on 1002 and 1003, so each move is an event. `DisableMouseCapture` turns all of them off.
- crossterm 0.29 gives a lone `ESC` when a read ends with that byte; the rest of a mouse report then arrives as normal characters, for example `[<64;2;2M` (`src/event/source/unix/mio.rs:96-102`, `sys/unix/parse.rs:34-42`). Over ssh a split read is possible.
- `Settings` is written out in full in `src/settings.rs:352-362` and `src/client/session.rs:1577-1594`.

## Change

1. **Old or new server:** the client keeps `features` from the greeting. Without `scroll`, no `scroll_*` message is ever sent.
2. **One view at a time,** with: pane, view number (each open takes a new one), shown position, wanted position, `len`, rows, the parts so far, and the time of the open request. A frame whose `view` is not the current one is dropped.
   One request is open at a time; more steps change the wanted position, and the next request goes out after the reply. `screen` and `rows` frames still update the live cells.
3. **A request without its last part after 2 seconds** closes the view, sends `scroll_close` and shows the notice `scroll back: no answer`. The main loop checks this in each turn, also when nothing arrives.
4. **Order of rules for a wheel event:** (a) question open, session ended, or later events of the batch dropped: drop. (b) Outside the inside rectangle of the focused pane: drop. (c) A view of this pane is open: move the view, 3 lines for each step; at position 0 it closes. (d) The program asks for the mouse: as in S1.
   (e) Else send `scroll_open` with `wheel`; the server decides. Steps that follow each other in one batch are added, at most 20. `scroll_end` drops the view with no notice.
   Other mouse events in a pane whose program does not ask, or that has a view open: dropped.
5. **Keys:** `prefix` + `PgUp` opens the view one page up without `wheel` (page = inside height minus 1, at least 1). On `scroll_end` it shows the notice `no older lines here`; on an old server the notice `scroll back needs a new t-rex server`. While the focused pane has the view:
   `PgUp` and `PgDn` move a page, `prefix` + `PgUp` too; `Esc` closes it and is not sent; any other key for the pane, and a paste, closes it first and is then sent. t-rex's own keys and a question leave it open.
6. **The view closes, with `scroll_close`,** when its pane changes size (also by zoom or a split), its pane ends, or a view opens in another pane. A focus change leaves it open.
7. **Drawing:** the view's rows in place of the live cells, also when the pane has no focus, and no cursor of either kind (terminal cursor, reversed cell). The status row shows `scrolled <shown> of <len>` for the focused pane, before the notice.
8. **Capture has three states:** off; wheel (`ESC[?1000h ESC[?1006h` only, so no move events); full, as in S1. Full if the focused program asks and it has no view. Wheel if the pane has a view, or if the server is new and the setting is on. Else off, also while a question is open. A change goes through off.
9. **Setting** `wheel_in_shell_panes`, bool, default `true`, read as `ask_before_close` is. With `false`, a shell pane has no capture while no view is open, and the keyboard way still works.
10. **Broken mouse reports:** while capture is not off, if a batch is one `ESC` and nothing else, and the next batch comes within 100 ms and is exactly `[<`, three numbers with `;`, and `M` or `m`, that second batch is dropped. The `ESC` keeps its effect. A pasted text and any other key sequence are not touched.
11. **Docs:** `README.md` (keys, setting, Option or Shift to select), `docs/ui-protocol.md` (what the client sends), `CHANGELOG.md` one line.

## Tests (each by this name)

`src/client/session.rs`:
1. `wheel_scrolls_a_shell_pane`: open, reply, up, down to 0, closed; no `input` message at any time.
2. `wheel_rules_in_order`: a table for part 4: question, on the frame, other pane, status row, view open, program with mouse (also with a view open), shell.
3. `one_scroll_request_at_a_time`: 20 steps before the reply; one request, then one with the last wanted position.
4. `an_old_reply_never_enters_a_new_view`: open, `Esc`, open again, then the first reply in two parts and its `scroll_end`: nothing changes; the right reply works.
5. `no_answer_closes_the_view`: no reply, and a first part only: after 2 seconds closed, notice, `scroll_close`; the next wheel works. The clock is passed in, no sleep.
6. `output_does_not_move_the_view`.
7. `a_key_closes_the_view_and_is_sent`: a letter, a paste, `Esc`, `PgUp`, `PgDn`, a t-rex key, a question and its answer, and prefix, wheel, command in one batch.
8. `the_view_closes_with_its_pane_and_size`: zoom, split, terminal resize, pane exit, a view in another pane; a focus change keeps it; a pane with one row pages by 1.
9. `old_server_gets_no_scroll_message`: also before the first `screen` frame and right after a new pane; the notice for `prefix` + `PgUp`; capture state off.
10. `wheel_setting_off`: capture off in a shell pane; keyboard way works; a program that asks gets full.
11. `broken_mouse_reports_are_dropped`: the split `ESC` and rest; not dropped: after 100 ms, a different text, a paste, capture off.

12. `settings_wheel_in_shell_panes` (`src/settings.rs`). 13. `draw_scrolled_pane` (`src/client/widget.rs`): focused and not: rows, status text, no terminal cursor, no reversed cell.

`tests/attach.rs` (real program in a PTY; the capture codes that reach the outer terminal are asserted, not only the state):
14. `wheel_shows_older_lines_in_a_shell_pane`: 200 numbered lines; the wheel shows a line that was gone; the next key shows the newest line and reaches the program; only 1000 and 1006 were turned on.
15. `no_capture_with_an_old_server_or_setting_off`: a stub server without `features`, and the setting `false`: no capture code until a program asks.
16. `split_mouse_report_does_not_type`: `ESC`, a flush, then `[<64;2;2M`: the shell gets no `[<`.
17. `less_still_scrolls`: a small test program in the alternate screen gets arrow keys; after it ends the wheel sends nothing to the shell.

**Red on pre-fix:** all; in 9, 10 and 15 the parts about no capture guard today's behaviour, and M7 and M8 make them red.

## Mutants (Claude, one at a time)

M1 a request for each step → 3. M2 the view number not checked → 4. M3 no time limit → 5. M4 `rows` frames replace the view → 6. M5 `Esc` is sent → 7. M6 a key does not close the view → 7, 14. M7 `features` not checked → 9, 15. M8 the setting ignored → 10, 15. M9 position check after the mouse check → 2. M10 the wheel sent as `input` arrows by the client → 1, 17.
M11 each cursor kind drawn → 13. M12 full capture in a shell pane → 14. M13 no filter for broken reports → 11, 16. M14 the filter without its time limit → 11. M15 each case of part 6 removed → 8.

## Files

| File | Change |
|---|---|
| `src/client/session.rs`, `src/client/keys.rs`, `src/client/screen.rs` | parts 1 to 6, 8, 10; tests 1 to 11 |
| `src/client/attach.rs`, `src/client/terminal.rs` | parts 1, 3, 8, 10 |
| `src/client/widget.rs` | part 7; test 13 |
| `src/settings.rs` | part 9; test 12; the full `Settings` value in `bad_values_keep_the_others` |
| `src/wire.rs` | the client keeps `features` |
| `tests/attach.rs` | tests 14 to 17; the two tests named below |
| `README.md`, `docs/ui-protocol.md`, `CHANGELOG.md` | part 11 |

Landed tests that change, because a shell pane now captures the wheel: `mouse_reaches_a_program_that_asks` and `terminal_gets_its_mouse_back` (their helper `enable_capture` waits for the first capture). Set the start state with `wheel_in_shell_panes` `false` there and keep every assertion.
Name any other changed test in the report; do not weaken it.

## Contract readers

- `scroll_*` and `features`: writer S2a; first reader is this child.
- `wheel_in_shell_panes`: writer the operator's settings file; reader `src/settings.rs`.
- The outer terminal's mouse modes: writers `attach.rs` and `terminal::restore()`, which already turns all of them off.

## What NOT to do

- No copy mode, no search, no clipboard, no focus by mouse, no server change, no new dependency, no `unsafe`.
- The client never makes arrow keys from the wheel; only the server knows the pane's state at that moment.
- Do not write `claude` or `Command` in a file under `src/`. Do not touch the operator's running server. Tests use their own socket folder.

## Acceptance

```yaml
must:
  - id: SB-M1
    text: The wheel over the focused shell pane, and prefix + PgUp, show the pane's older lines, up to the 2,000 that the server keeps.
  - id: SB-M2
    text: The next key for the pane goes back to the newest line and reaches the program.
must_not:
  - id: SB-N1
    text: A whole mouse report, or one that is split after its first byte, types text into a shell.
  - id: SB-N2
    text: With an old server, or with the setting off and no view open, t-rex captures the mouse in a shell pane.
evidence:
  - id: SB-E1
    proves: [SB-M1, SB-M2, SB-N1, SB-N2]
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

## Known limits

- The view is a copy from the moment it opened. New output shows after the view closes.
- A plain drag no longer selects text in a shell pane; Option (iTerm2) or Shift (most others) does, until copy mode (B2).
- Only one pane shows older lines at a time. Old lines keep the line breaks of the width that they were printed with.
- A mouse report that is split at a later byte is put together by crossterm. If the `ESC` and the rest are more than 100 ms apart, the rest reaches the pane as text. S1 has this limit today for programs that ask for the mouse.
