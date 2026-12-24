# t-rex v0.0.2, child B2m: the focus follows the mouse

**Status:** SPEC rev 1, 2026-12-23 (Claude); intents approved, blind review by Astra before the dispatch
**Intent approved:** operator, 2026-12-23
**Approval words:** "yes" (to "Do you approve that Luna builds hover focus for t-rex v0.0.2, with these two tests?", HF-E1 and HF-E2)
**Asked by:** operator, 2026-12-23: "so I like to add one more feature like iTerm, move mouse cursor to any pane, focus go with mouse without clicking on it"; again the same day: "can we build this feature?"
**Decided:** on by default, a setting turns it off (operator, 2026-12-23: "yes")
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md). It was planned as part of B2; S1 (`06092aa`) and S2 (`29746bc`) already receive the mouse, so it no longer waits for B2.
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `4a77c22`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (keys can go to a pane that the operator did not mean)

## Goal

In `t-rex attach` with two or more visible panes, the pane under the mouse gets the focus when the mouse moves into it, or when the operator clicks in it.

## Facts (t-rex at `4a77c22`)

- `Session::mouse_capture()` (`src/client/session.rs:1387`) gives `Off`, `Wheel` (modes 1000, 1006) or `Full` (1000, 1002, 1003, 1006). `attach.rs:480-502` writes the codes on a change, and `terminal::restore()` ends all of them.
- `Session::batch_events` (`session.rs:831`) handles `Event::Mouse` from line 923: keys that came earlier in the batch go out first; of moves that follow each other only the last counts; then `end_drag_if_needed`, `check_view`, and the event goes to the focused pane's program or to the wheel counter.
- A focus change by key is `Action::Move` (`session.rs:480`): `layout.set_focus`, `end_drag_if_needed`, `sync_sizes`, `set_layout`, `dirty`. `check_view` closes the view of older lines when the focus leaves its pane.
- `Session::inside(pane)` is the pane's rectangle without its frame; when zoomed, only the focused pane has one.
- `crossterm` gives `Moved` only when no button is down, else `Drag`.
- iTerm2 3.7.10 (m2 and m4, 2026-12-23) sends a move with no button only in mode 1003, one report for each cell: tag `v3.7.10`, `sources/PTYSession/PTYSession.m:15334-15352`, `sources/TerminalView/PTYMouseHandler.m:1234`.
- Settings are read once at the start (`src/settings.rs`, macro `boolean!`).

## Change

1. **`src/settings.rs`:** a new boolean `focus_follows_mouse`, default `true`, read like `wheel_in_shell_panes`.
2. **Hover is on** when `focus_follows_mouse` and `wheel_in_shell_panes` are both true, there are two or more panes, and no pane is zoomed. `wheel_in_shell_panes: false` means that the terminal keeps the mouse, so it also turns hover off.
3. **`mouse_capture()`:** with hover on, the result is `Full` where it is `Wheel` today, also while older lines are shown. `Off` for an open question or an ended session stays first. With hover off, nothing changes.
4. **The pane under the mouse:** `Session` keeps `hover: Option<u32>`, the pane that the mouse was last seen in. A frame, the status row and a place outside all panes do not change it.
   It becomes `None` whenever the set of panes, a pane's rectangle or the zoom changes (split, close, exit, resize, zoom), and when hover is off.
5. **`Moved`, in `batch_events`, after the drag check and before the event goes to a program:** with hover on, find the pane whose `inside` holds the mouse.
   - No pane: nothing.
   - `hover` is `None`: keep the pane as `hover`; the focus stays. (The mouse rests there; the operator did not move it into the pane.)
   - `hover` is this pane: nothing. So a small move does not take the focus back after a key changed it.
   - Another pane: keep it as `hover` and give it the focus, unless the prefix waits for its next key. In that case change neither, so the next move after the key decides.
6. **A click:** `Down` of any button with hover on, in a pane without the focus: this pane gets the focus and becomes `hover`. The click itself goes to no program, and its drag and release go nowhere. The prefix rule of part 5 holds here too.
7. **One function gives the focus** to a pane for `Action::Move`, part 5 and part 6: `set_focus`, `end_drag_if_needed`, `sync_sizes`, `set_layout`, `dirty`. The mouse does not write a key text and does not change `zoomed`.
   After it, call `check_view`, so older lines close as they do for `Ctrl+H/J/K/L`. The `Moved` event then goes on to the new focused program if it asks for moves.
8. **`README.md`:** `focus_follows_mouse` in the settings example and one paragraph: what it does, that a plain drag selects no text while it is on (hold Option in iTerm2), and that `wheel_in_shell_panes: false` turns it off too. One changelog line.

## Tests (each by this name)

Unit, `src/client/session.rs`:
1. `a_move_into_another_pane_gives_the_focus`: two panes; move in pane 1, then into pane 2: one `set_layout` with focus 2, and the next key goes to pane 2. Back again: focus 1. Two moves inside the same pane send nothing and do not ask for a draw.
2. `a_resting_mouse_does_not_take_the_focus_back`: mouse in pane 1, `Ctrl+L` to pane 2, then moves inside pane 1: the focus stays on 2. Positive control: over the frame into pane 2 and back into pane 1 gives focus 1.
3. `the_first_move_only_looks`: a table with start, split, close of a pane, resize, zoom on and off: the first move after it changes nothing; the move into another pane after that does.
4. `frame_and_status_row_change_nothing`: moves over each border cell and the status row send nothing, and `hover` stays.
5. `hover_waits_for_the_key_after_the_prefix`: prefix, then a move into pane 2, then `z`: pane 1 is zoomed. Prefix, a move into pane 2, a key that is no command, then a move in pane 2: focus 2.
6. `hover_never_acts_with_a_question_or_an_end`: with the close question open, and after the end: nothing sent, the question stays about the same pane.
7. `a_button_held_keeps_the_focus`: a press in pane 1, drags into pane 2: focus 1, for a program that asks for the mouse and for a shell pane. After the release, the next move in pane 2 gives focus 2.
8. `a_click_gives_the_focus_and_nothing_else`: after `Ctrl+L`, a click in pane 1: focus 1, no `input` for the click, its drag and its release. The next click goes to the program that asks.
9. `older_lines_close_when_the_mouse_leaves`: a view in pane 1, a move into pane 2: one `scroll_close`, focus 2.
10. `hover_order_with_keys`: `a`, a move into pane 2, `b` in one batch: `a` to pane 1, `set_layout`, `b` to pane 2.
11. `capture_table_with_hover`: each of one pane, two panes, zoomed, question, view open, `focus_follows_mouse: false`, `wheel_in_shell_panes: false`, no `scroll` feature: the expected capture.
12. `hover_off_is_as_before`: with `focus_follows_mouse: false`, moves and clicks in another pane change nothing. Keep here what `mouse_goes_to_the_focused_pane_with_its_own_corner` checks today for the other pane, and change that test only for this.

Unit, `src/settings.rs`:
13. `focus_follows_mouse_setting`: missing is `true`, `false` is read, a wrong type gives the notice and `true`.

End to end, `tests/attach.rs`:
14. `the_mouse_chooses_the_pane`: a split; the outer side gets `ESC[?1003h` only after the split; move reports (`ESC[<35;x;yM`) into the left pane make its frame green; typed text appears in the left pane; into the right pane, the same. After closing one pane, the codes for `Wheel` come.

**Red on pre-fix:** 1 to 3, 5 (second part), 7 (last step), 8 to 11, 13, 14. Tests 4, 6 and 12 guard what holds today; mutants make them red.
Existing tests that move or click over another pane keep their meaning: give them `focus_follows_mouse: false` and say so in the report. Do not weaken an assertion.

## Mutants (Claude, one at a time)

M1 each move sets the focus, without `hover` → 2. M2 `hover` kept after a layout change → 3. M3 `boxes()` in place of `inside()` → 4. M4 no prefix rule → 5. M5 `Drag` counts as a move → 7. M6 the click also goes to the program → 8.
M7 no `check_view` → 9. M8 the mouse before the pending keys → 10. M9 hover also with one pane, or zoomed → 11. M10 the setting is not read → 12, 13. M11 a frame clears `hover` → 4. M12 `Off` no longer first → 6, 11. M13 `set_layout` for each move → 1.

## Files

| File | Change |
|---|---|
| `src/settings.rs` | part 1, test 13 |
| `src/client/session.rs` | parts 2 to 7, tests 1 to 12 |
| `tests/attach.rs` | test 14 |
| `README.md`, `CHANGELOG.md` | part 8 |

## Contract readers

- `settings.json`: read by `src/settings.rs` only; a file without the new key works as before.
- `set_layout`: the existing message, one more reason to send it. The server sees no difference. `MouseCapture`: read by `src/client/attach.rs:480` only, no change there.

## What NOT to do

- No text selection, no copy mode, no resize by drag, no new key, no protocol change, no new dependency, no `unsafe`.
- Do not write `claude` or `Command` in a file under `src/`, also not in a comment.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.
- Do not add a delay before the focus changes.

## Acceptance

```yaml
must:
  - id: HF-M1
    text: Moving the mouse into another visible pane, or clicking in it, gives this pane the focus, and typed keys go to it.
  - id: HF-M2
    text: focus_follows_mouse false gives today's behaviour, and the terminal gets its normal mouse back at each end.
must_not:
  - id: HF-N1
    text: The focus changes while a mouse button is held, while a question is open, after the prefix, when a pane is zoomed, or when the mouse did not enter another pane.
  - id: HF-N2
    text: A mouse move or the click that chooses a pane reaches a program that did not have the focus or did not ask for it.
evidence:
  - id: HF-E1
    proves: [HF-M1, HF-M2, HF-N1, HF-N2]
    mode: offline
    intent: The computer runs t-rex with two panes and sends mouse moves. The pane under the mouse gets the focus and the typed text. The focus stays when a button is held, when a question is open, after the prefix key and when a pane is zoomed. After you change the pane with a key, a mouse that stays in its pane does not change the focus back. With the setting off, all is as today.
    command: cargo test --locked
  - id: HF-E2
    proves: [HF-M1, HF-N1]
    mode: live
    intent: You start t-rex with the new build from the m2 over ssh, with Claude Code in one pane and a shell in another. You move the mouse from pane to pane and type. The text goes to the pane under the mouse. You go to another window and back with HoverFocus on, and the pane under the mouse gets the focus.
interface:
  - "outer terminal over ssh (iTerm2 3.7.10 on the m2)"
  - "~/.config/t-rex/settings.json (new key focus_follows_mouse)"
```

## Known limits

- When you come back to the terminal window and the mouse is in the same pane as before, the focus does not change.
- In shell panes, hold Option in iTerm2 to select text. This is already so for the wheel in shell panes.
- Each cell that the mouse crosses is one short message over ssh. t-rex draws nothing and sends nothing to its server for a move inside a pane.

## Later: a drag stays in one pane

Operator, 2026-12-23: "can we lime mouse drag only happen in pane boundary instead going out of scope? iTerm has this feature I think". This is for the B2 spec (selection): the pane where the button goes down owns the drag; the selection stops at its edges;
above the top or below the bottom edge the pane scrolls; the text is copied when the button is up, and the focus stays until the mouse moves into another pane. With Option held, iTerm2 makes its own selection and can cross panes.
