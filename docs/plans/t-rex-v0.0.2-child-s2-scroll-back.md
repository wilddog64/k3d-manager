# t-rex v0.0.2, child S2b: scroll back in a shell pane

**Status:** LANDED 2026-12-23, `29746bc`; SB-E1 offline tested, all breakages caught. Luna wrote batch 1, Claude the rest; Astra (blind) had 7 findings, 5 repaired, 2 refused (a reply just after 2 seconds is still shown; a close question uses the whole status row).
**SB-E2, live:** the operator restarted the server at 15:42 and said "scroll works" (2026-12-23). Still open: a key goes back to the newest line, and Option with a drag selects text.
**Intent approval words:** "yes" (operator, 2026-12-23, to "Do you approve the build of the two scroll parts, with these tests and limits?"; SB-E1, SB-E2; the operator chooses the time of the server restart for SB-E2)
**Intent approved:** operator, 2026-12-23
**Operator, 2026-12-23:** "I just want to be able to scroll up as right now it is hard to use mouse whell or anything"
**Operator, 2026-12-23:** "I wonder can we do a nature scroll without ctrl+a ]. only keyboard operation has to" (the wheel works directly; only the keyboard way starts with the prefix)
**Parent:** [`t-rex-v0.0.2-child-s-scroll.md`](t-rex-v0.0.2-child-s-scroll.md)
**Depends on:** [S2a](t-rex-v0.0.2-child-s2a-scroll-server.md) landed (`924a5fc`; read `docs/ui-protocol.md`, section "Older lines")
**Fixes:** docs/bugs/2026-12-23-trex-mouse-wheel-walks-the-shell-history.md
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (the client captures the mouse in shell panes)

## Goal

In `t-rex attach`, the wheel over the focused shell pane shows its older lines at once. `prefix` + `PgUp` does the same from the keyboard. The next normal key goes back to the newest line.

## Facts (t-rex at `06092aa`)

- `Session::batch` drops a mouse event when the focused pane's `mouse_mode` is `none`, before it checks the position (`src/client/session.rs:711-740`). `wants_mouse()` (`:1098`) controls the capture in `attach.rs:463-475`.
- crossterm's `EnableMouseCapture` also turns on 1002 and 1003, so each move is an event. `DisableMouseCapture` turns all of them off.
- `Settings` is written out in full in `src/settings.rs:352-362` and `src/client/session.rs:1577-1594`.

## Change

1. **Old or new server:** the client keeps `features` from the greeting. Without `scroll`, no `scroll_*` message is ever sent.
2. **One view at a time,** with: pane, view number (each open takes a new one), shown position, wanted position, `len`, rows, the parts so far, and the time of the open request. A frame whose `view` is not the current one is dropped.
   One request is open at a time. `screen` and `rows` frames still update the live cells.
3. **Steps while a request is open** are added to a waiting sum, from -20 to 20. After the last part of a `scroll` reply: move by the sum, if it is not 0. After `scroll_end` with `why` `alternate`: send a new `scroll_open` with the sum, if it is not 0. After any other `scroll_end`: drop the sum. The view is dropped with no notice.
   **A request without its last part 2 seconds after it was sent** (each request has its own time) closes the view, sends `scroll_close` and shows the notice `scroll back: no answer`. The main loop checks this in each turn, also when nothing arrives. A server that does not read its socket blocks the client as today; this child does not change that.
4. **Order of rules for a wheel event:** (a) question open, session ended, or later events of the batch dropped: drop. (b) Outside the inside rectangle of the focused pane: drop. (c) A view is open: move it, 3 lines for each step; at position 0 it closes. (d) The program asks for the mouse, as the client knows it: as in S1.
   (e) Else send `scroll_open` with `wheel`; the server decides. Steps that follow each other in one batch are added, and the sum is cut to -20 to 20; a sum of 0 sends nothing.
   Other mouse events in a pane whose program does not ask, or while a view is open: dropped. When a view opens, a drag that is still going ends as in S1, with its release.
   With `ask_before_close` or `ask_before_close_all` `false`, a close key still counts only if it is the last key of the whole batch, not of the keys before a mouse event (`src/client/session.rs:411` looks at one group today).
5. **Keys:** `prefix` + `PgUp` opens the view one page up without `wheel` (page = inside height minus 1, at least 1). On `scroll_end` it shows the notice `no older lines here`; on an old server the notice `scroll back needs a new t-rex server`. The view exists for keys only after its first complete `scroll` reply. Before that, each key and paste for the pane, also `Esc`, `PgUp` and `PgDn`, gives the request up (`scroll_close`, waiting steps dropped) and is sent to the program. While the focused pane has the view:
   `PgUp` and `PgDn` move a page, `prefix` + `PgUp` too; `Esc` closes it and is not sent; any other key for the pane, and a paste, closes it first and is then sent. A question leaves it open.
6. **The view closes, with `scroll_close` and its number,** when the focus leaves its pane, its pane changes size or has no inside rectangle any more (zoom, split, terminal), or its pane ends. So there is never a view in a pane without focus.
7. **Drawing:** the view's rows in place of the live cells, and no cursor of either kind (terminal cursor, reversed cell). The status row shows `scrolled <shown> of <len>` before the notice.
8. **Capture has three states:** off; wheel (`ESC[?1000h ESC[?1006h` only, so no move events); full, as in S1. Full if the focused program asks and it has no view. Wheel if the pane has a view, or if the server is new and the setting is on. Else off, also while a question is open. A change goes through off.
9. **Setting** `wheel_in_shell_panes`, bool, default `true`, read as `ask_before_close` is. With `false`, a shell pane has no capture while no view is open, and the keyboard way still works.
10. **Docs:** `README.md` (keys, setting, Option or Shift to select), `docs/ui-protocol.md` (what the client sends), `CHANGELOG.md` one line.

## Batches: this run does batch 1 only

One run does one batch. The first run does batch 1 and stops. The next batches come as a new prompt in the same worktree. A batch is done when each of its tests passes alone, by name, and `cargo fmt --check` and `cargo clippy --all-targets --locked -- -D warnings` pass.
Write one part, then its test, run it, and go on. Do not report "not finished": a batch with no change is not a result.

1. **Batch 1:** parts 1, 8 and 9: the client keeps `features`; the setting; the three capture states. Tests 9 (without the notice), 10 (without the keyboard way), 12, and test 15 in `tests/attach.rs`; the two landed tests named under Files.
2. **Batch 2:** parts 2, 3 and 4: the view and the wheel. Tests 1, 2, 3, 4, 5, 6.
3. **Batch 3:** parts 5 and 6: the keys and how a view closes. Tests 7, 8, 10a, 11, and the rest of 9 and 10.
4. **Batch 4:** parts 7 and 10: drawing and docs. Tests 13, 14, 16.

## Tests (each by this name)

`src/client/session.rs`:
1. `wheel_scrolls_a_shell_pane`: open, reply, up, down to 0, closed; no `input` message at any time.
2. `wheel_rules_in_order`: a table for part 4, with pairs: question with a view open; outside the pane while the program asks for the mouse; other pane; status row; view open in a program with mouse; shell.
3. `steps_while_a_request_is_open`: 20 steps before the reply: one request, then one with the sum; a sum of 0 sends nothing; after `alternate` the waiting steps go out, after `empty` and `mouse` they do not; a down and an up step in one batch send nothing; 21 steps in one batch, up and down, send 20.
4. `an_old_reply_never_enters_a_new_view`: open, `Esc`, open again, then the first reply in two parts, its `scroll_end` and its `error`: nothing changes; the right reply works.
5. `no_answer_closes_the_view`: no reply, a first part only, and the second request of a view: 2 seconds after that request closed, notice, `scroll_close`; the next wheel works. The clock is passed in, no sleep.
6. `output_does_not_move_the_view`.
7. `a_key_closes_the_view_and_is_sent`: a letter, a paste, `Esc`, `PgUp`, `PgDn`, a question and its answer, and prefix, wheel, command in one batch. The same keys before the first reply: each is sent to the program, and a late `alternate`, `empty` or `scroll` reply changes nothing.
8. `the_view_closes_by_itself`: focus change, zoom, focus change out of zoom, split, terminal resize, a pane that gets too small, pane exit, exit of the last pane: each sends one `scroll_close` with the right number. A pane with one row pages by 1.
9. `old_server_gets_no_scroll_message`: also before the first `screen` frame and right after a new pane; the notice for `prefix` + `PgUp`; capture state off.
10. `wheel_setting_off`: capture off in a shell pane; keyboard way works; a program that asks gets full.
10a. `a_wheel_does_not_split_the_close_check`: `ask_before_close` `false`; prefix, `x`, wheel, `z` in one batch closes nothing; prefix, `x`, wheel closes.
11. `opening_a_view_ends_a_drag`: one release with the pressed button before the `scroll_open`; a late release is dropped.

12. `settings_wheel_in_shell_panes` (`src/settings.rs`). 13. `draw_scrolled_pane` (`src/client/widget.rs`): rows, status text, no terminal cursor, no reversed cell.

`tests/attach.rs` (real program in a PTY; the capture codes that reach the outer terminal are asserted, not only the state):
14. `wheel_shows_older_lines_in_a_shell_pane`: 200 numbered lines; the wheel shows a line that was gone; the next key shows the newest line and reaches the program; only 1000 and 1006 were turned on.
15. `no_capture_with_an_old_server` (a stub server without `features`, setting on) and `no_capture_with_the_setting_off` (new server): no capture code until a program asks.
16. `less_still_scrolls`: a small test program in the alternate screen gets arrow keys, and the client sent `scroll_open` and no `input`; after it ends the wheel sends nothing to the shell.

**Red on pre-fix:** 1 to 8, 10a, 11 to 14, 16, and the parts of 9 and 10 about the notice and the keyboard way. 15 and the parts about no capture guard today's behaviour; M7 and M8 make them red.

## Mutants (Claude, one at a time)

M1 a request for each step → 3. M2 the view number not checked → 4. M3 no time limit → 5. M4 `rows` frames replace the view → 6. M5 `Esc` is sent → 7. M6 a key does not close the view → 7, 14. M7 `features` not checked → 9, 15 (old server). M8 the setting ignored → 10, 15 (setting off). M9 a mouse report is sent before its position is checked → 2.
M10 the wheel sent as `input` arrows by the client → 1, 16. M11 each cursor kind drawn → 13. M12 full capture in a shell pane → 14. M13 the waiting steps dropped after `alternate` → 3. M14 the time counted from the first request → 5. M15 the check on a focus change, on a size change, on a lost inside rectangle, and on a pane end removed, one at a time → 8 (each has a case where only that check acts: focus change between panes of the same size without zoom, terminal resize, pane too small, pane end). M17 the first sum not cut → 3. M18 a waiting request takes `Esc` → 7. M19 the close check on one group → 10a. M16 no release when a view opens → 11.

## Files

| File | Change |
|---|---|
| `src/client/session.rs`, `src/client/keys.rs`, `src/client/screen.rs` | parts 1 to 6, 8; tests 1 to 11 and 10a; the full `Settings` value in the `configured` helper |
| `src/client/attach.rs`, `src/client/terminal.rs` | parts 1, 3, 8 |
| `src/client/widget.rs` | part 7; test 13 |
| `src/settings.rs` | part 9; test 12; the full `Settings` value in `bad_values_keep_the_others` |
| `src/wire.rs` | the client keeps `features` |
| `tests/attach.rs` | tests 14 to 16; the two tests named below |
| `README.md`, `docs/ui-protocol.md`, `CHANGELOG.md` | part 10 |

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
    text: A wheel turn or click that t-rex reads as a mouse event sends bytes to a pane whose program, as the client knows it, does not ask for the mouse. The arrow keys that the server chooses for a full-screen program are the one exception.
  - id: SB-N2
    text: With an old server, or with the setting off and no view open, t-rex captures the mouse in a shell pane.
evidence:
  - id: SB-E1
    proves: [SB-M1, SB-M2, SB-N1, SB-N2]
    mode: offline
    intent: The computer runs t-rex with a pane that prints 200 numbered lines. The tests turn the wheel and see lines that were gone. New output does not move the view. The next key shows the newest line again and reaches the program. The wheel types nothing into a normal shell pane. With an old server, or with the setting off, the mouse works in a shell pane as it does today.
    command: cargo test --locked
  - id: SB-E2
    proves: [SB-M1, SB-M2]
    mode: live
    intent: You choose a moment to restart the t-rex server, because this ends all programs in its panes. You start t-rex from the m2 and run a command with a long output in a shell pane. You turn the wheel and see the older lines. You press a key and the newest line is back. You hold Option and drag to select text.
interface:
  - "outer terminal over ssh (iTerm2 on the m2)"
  - "t-rex-ui protocol, version 1, between an old and a new client and server"
```

## Known limits (accepted by the operator, 2026-12-23)

- The view is a copy from the moment it opened. New output shows after the view closes.
- A plain drag no longer selects text in a shell pane; Option (iTerm2) or Shift (most others) does, until copy mode (B2).
- Only the focused pane shows older lines. The view closes when you go to another pane.
- Old lines keep the line breaks of the width that they were printed with.
- As in S1 today: right after a program stops asking for the mouse, if the network splits a mouse report, or if `Esc` and a mouse report arrive together, a few characters such as `[<64;2;2M` can appear in the shell. Nothing runs without Enter.
