# t-rex v0.0.2, child S1: the mouse goes to the program that asks for it

**Status:** SPEC rev 1, 2026-12-23 (Claude). Neon review next, then the operator's intents.
**Intent approved:** pending
**Operator, 2026-12-23:** "I just want to be able to scroll up as right now it is hard to use mouse whell or anything"
**Parent:** [`t-rex-v0.0.2-child-s-scroll.md`](t-rex-v0.0.2-child-s-scroll.md) (facts and proofs)
**Fixes:** docs/bugs/2026-12-23-trex-mouse-wheel-walks-the-shell-history.md
**Fixes note:** for programs that ask for the mouse. Shell panes follow in S2, so the bug stays open.
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (a wrong end state leaves the operator's terminal with a captured mouse)

## Goal

In `t-rex attach`, the wheel, clicks and drags work in a program that asks for the mouse, such as Claude Code in fullscreen. All other panes behave as today.

## Facts (t-rex at `bf7fcb7`)

- The server sends `modes.mouse_mode` (`none`, `press`, `press_release`, `button_motion`, `any_motion`) and `modes.mouse_encoding` (`default`, `utf8`, `sgr`) in each `screen` and
  `rows` frame (`src/server/session.rs:2013-2035`). The client does not read them (`src/client/screen.rs:34-37`, `:59-62`). **No protocol change.**
- `Session::batch` (`src/client/session.rs:480`) drops mouse events today (`_ => {}`). `Session::inside(pane)` gives the pane's rectangle without its frame, zoomed or not.
- `terminal::restore()` runs at each end: normal, signal, lost terminal, panic (`src/client/terminal.rs`).
- crossterm 0.29 `EnableMouseCapture` turns on modes 1000, 1002, 1003, 1015, 1006; events come as `Event::Mouse` with column and row from 0.
- Claude Code 2.1.357 in fullscreen asks for 1000, 1002, 1003, 1006 (captured 2026-12-23, m4).

## Change

1. **`src/client/screen.rs`:** keep `mouse_mode` and `mouse_encoding` from the same frames as `bracketed_paste`. A missing or unknown value is `none` and `default`.
2. **New `src/client/mouse.rs`, pure functions:** `encode(event, x, y, mode, encoding) -> Option<Vec<u8>>`, with `x`, `y` from 0 inside the pane.
   - Button code: left 0, middle 1, right 2, no button 3; motion adds 32; wheel up 64, down 65, left 66, right 67; Shift adds 4, Alt 8, Ctrl 16.
   - `sgr`: `ESC [ < code ; x+1 ; y+1 M`, and `m` for a release, with the released button's code.
   - `default`: `ESC [ M` and three bytes `code+32`, `x+33`, `y+33`; a release has code 3. `None` if `x` or `y` is over 222. `utf8`: the same with each number as a UTF-8 character; `None` over 2014.
   - Mode filter: `press` sends presses of the three buttons only, with no modifiers and no wheel. `press_release` adds releases and the wheel. `button_motion` adds drags. `any_motion` adds moves with no button.
3. **`Session::batch`:** keys that came earlier in the batch go out first, in order, as for `Event::Resize`. Then for a mouse event:
   - Drop it if a question is open, if the session has ended, if later events of the batch are dropped, or if the focused pane's `mouse_mode` is `none`.
   - A press or wheel inside the focused pane's rectangle goes to that pane. Outside it is dropped.
   - After a sent press, that pane owns the drag: drags and the release go to it with the position moved to the nearest cell inside, until the release. After a dropped press, drags and
     the release are dropped too. If the owner is gone or is no longer focused, send it one release at the last position if it lives, and end the drag.
   - Moves with no button go out only inside the rectangle; of moves that follow each other in one batch, only the last.
   - A mouse event does not end a waiting prefix, does not change the focus, does not answer a question, and does not change the key text.
4. **Capture on and off:** `Session::wants_mouse()` is true if the session runs, no question is open and the focused pane's `mouse_mode` is not `none`. The main loop in `attach.rs` compares it with the current state
   before each draw, and writes `EnableMouseCapture` or `DisableMouseCapture` only on a change.
5. **`terminal::restore()`** writes `DisableMouseCapture` before it leaves the alternate screen, always, also if capture was never on.
6. **`README.md`:** two lines: the mouse goes to programs that ask for it; hold Option (iTerm2) or Shift (most others) to select text with the terminal. `docs/ui-protocol.md:60`: the client also reads the two mouse fields.

## Tests (each by this name)

Unit, `src/client/mouse.rs`:
1. `sgr_codes_table`: press, release, drag, move, four wheel directions, each modifier, at 0,0 and at 300,200.
2. `default_and_utf8_codes_and_limits`: exact bytes; 222 passes and 223 gives `None`; 2014 and 2015 for utf8.
3. `mode_filter_table`: each of five modes against each kind of event.

Unit, `src/client/session.rs`:
4. `mouse_goes_to_the_focused_pane_with_its_own_corner`: two panes and zoomed; positions counted from the inside corner; on the frame and in the other pane: nothing sent.
5. `no_mouse_bytes_without_a_request`: `mouse_mode` `none` and a missing field: no `input` at all. Positive control: the same event with `any_motion` sends one.
6. `drag_stays_with_its_pane`: drag out of the pane is clamped, release arrives once; a press outside, then a drag in: nothing.
7. `focus_change_or_exit_ends_a_drag`: the old pane gets exactly one release; a dead pane gets nothing.
8. `mouse_keeps_order_with_keys`: `a`, wheel, `b` in one batch arrive in that order; a waiting prefix still takes the next key.
9. `mouse_never_answers_a_question`: with the close question open, nothing is sent and the question stays.
10. `moves_are_joined`: 50 moves in one batch send one; a press between them keeps its place.

End to end, `tests/attach.rs` (real `t-rex attach` in a PTY):
11. `mouse_reaches_a_program_that_asks`: a pane program turns on 1000 and 1006 and prints what it reads; the outer side gets the capture codes only after that; a wheel event arrives with the pane's own position; when the program turns
    the mode off, the outer side gets the codes that end capture.
12. `terminal_gets_its_mouse_back`: with capture on, for detach, SIGTERM and the last pane's exit: the codes that end capture come before `ESC[?1049l`.

**Red on pre-fix:** 4, 6 to 8, 10 to 12. 1 to 3 test new functions; 5 and 9 guard today's behaviour. Mutants make those red.

## Mutants (Claude, one at a time)

M1 x and y swapped → 1, 4. M2 no `+1` → 1. M3 screen position in place of pane position → 4, 11. M4 the check for `none` removed → 5. M5 no clamp → 6. M6 no release on focus change → 7. M7 mouse before pending keys → 8.
M8 question check removed → 9. M9 no `DisableMouseCapture` in `restore` → 12. M10 capture always on → 11. M11 wheel allowed in `press` → 3.

## Files

| File | Change |
|---|---|
| `src/client/mouse.rs` | new, with tests 1 to 3 |
| `src/client/mod.rs` | the new module |
| `src/client/screen.rs`, `src/client/session.rs` | parts 1, 3, 4; tests 4 to 10 |
| `src/client/attach.rs`, `src/client/terminal.rs` | parts 4, 5 |
| `tests/attach.rs` | tests 11, 12 |
| `README.md`, `docs/ui-protocol.md`, `CHANGELOG.md` | part 6, one changelog line |

## Contract readers

`modes.mouse_mode` and `modes.mouse_encoding`: writer `src/server/session.rs:2013-2035`; first reader is this child. Pane input: the existing `input` message, writer `Session::input_steps`; the server passes the bytes to the program unchanged.

## What NOT to do

- No scroll back, no copy mode, no focus by mouse, no clipboard code (OSC 52 stays dropped). No protocol change, no new dependency, no `unsafe`.
- Do not use mode 1007: iTerm2's own setting wins over it (bug doc).
- Do not capture the mouse while the focused pane does not ask for it: the terminal's own selection must work there.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Acceptance

```yaml
must:
  - id: MS-M1
    text: The wheel, clicks and drags reach the focused pane's program if it asks for the mouse, with positions counted in that pane.
  - id: MS-M2
    text: At each end of attach the terminal gets its normal mouse back.
must_not:
  - id: MS-N1
    text: A pane whose program did not ask for the mouse gets bytes from a mouse event that t-rex received.
  - id: MS-N2
    text: A mouse event changes the focus, answers a question or ends a waiting prefix.
evidence:
  - id: MS-E1
    proves: [MS-M1, MS-M2, MS-N1, MS-N2]
    mode: offline
    intent: The computer runs t-rex with a test program that asks for the mouse. The tests show that the wheel, clicks and drags reach that program at the correct position. A shell that does not ask gets nothing. When t-rex stops, also after a stop signal, the terminal gets its normal mouse back.
    command: cargo test --locked
  - id: MS-E2
    proves: [MS-M1, MS-M2]
    mode: live
    intent: You start t-rex from the m2 with the new build and open Claude Code in a pane. You turn the wheel and the conversation scrolls. You go to a shell pane and select text with the mouse as today. You detach, and the mouse works as before in the terminal.
interface:
  - "outer terminal over ssh (iTerm2 on the m2)"
  - "programs in a pane that ask for the mouse (Claude Code fullscreen)"
```

`MS-N1` and `MS-N2` hold on pre-fix, because it drops all mouse events. They are invariants; M4, M7, M8 and M10 prove their tests.

## Known limits

- In a shell pane the wheel does what the terminal is set to do until S2.
- Text that Claude Code copies over ssh does not reach the m2. To select with the terminal while the mouse is captured, hold Option in iTerm2.
- The wheel works only over the focused pane.
