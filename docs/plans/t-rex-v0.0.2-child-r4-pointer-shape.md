# t-rex v0.0.2 child R4: the mouse pointer shows that a border can move

**Status:** SPEC rev 1, 2026-12-24 (Claude); not reviewed, not dispatched
**Asked by:** operator, 2026-12-24: "mouse drag also work. but can we change cursor shape to the direction it goes to?"
**Parent:** [`t-rex-v0.0.2-child-r-pane-size.md`](t-rex-v0.0.2-child-r-pane-size.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `0d6b846`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low (only what the client draws)

## Facts

- iTerm2 sets the pointer with `OSC 22 ; name ST`: `sb_h_double_arrow` is "resize left and right", `sb_v_double_arrow` is "resize up and down"; an empty or unknown name gives the default back (iterm2.com/documentation-escape-codes.html, read 2026-12-24). The m2 has iTerm2 3.7.10, and that program contains `XTERMCC_SET_POINTER_SHAPE` (`strings`, read-only, 2026-12-24). Not yet seen on the screen.
- `Layout::border_at` and `split_at` give the border under a cell and its direction. `Session::borders_on` says if borders can move.
- Capture is `Full` with `focus_follows_mouse: true` (default), so the client hears each move. With `false` it is `Drags`: only a pressed button is heard, so the pointer changes only during a drag.
- `attach.rs` writes the capture codes when `mouse_capture()` changes; `terminal::restore()` runs at each end of the client.

## Change

1. `src/client/session.rs`: `pub fn pointer(&self) -> Pointer` with `Default`, `LeftRight`, `UpDown`. During a border drag it is the direction of that border. Without a pressed button it is the direction of the border under the last mouse position, if a press there would start a drag now (`borders_on`, no prefix, no waiting split, no question, not ended). Else `Default`, also while a program owns a button.
2. The last mouse position is forgotten when the terminal changes its size.
3. `src/client/attach.rs`: when `pointer()` changes, write one of `ESC ] 22 ; sb_h_double_arrow ESC \`, `ESC ] 22 ; sb_v_double_arrow ESC \` or `ESC ] 22 ; ESC \`. Nothing is written before the first change.
4. `src/client/terminal.rs`: `restore()` writes the empty name, so that the pointer is right after a detach, a quit and an error.
5. One sentence in the README and one line in the CHANGELOG.

## Tests

1. `the_pointer_shows_the_border`: a move on each of both frame lines gives `LeftRight` or `UpDown`; in a pane `Default`; at a crossing the deepest border decides.
2. `the_pointer_stays_in_a_drag`: the mouse leaves the border because the border is at its limit: the shape stays; after the release it follows the position.
3. `no_pointer_when_no_drag_can_start`: prefix, waiting split, question, zoom, one pane, `wheel_in_shell_panes: false`, a button owned by a program, a terminal resize.
4. `tests/attach.rs`, `the_mouse_moves_a_border` gets: the shape once at the drag, the empty name after the release, and the empty name at the detach.

**Red on pre-fix:** 1, 2, 4. Test 3 guards; a mutant makes it red.

## Mutants (Claude)

M1 the two shapes swapped → 1. M2 the outer border at a crossing → 1. M3 the shape follows the position in a drag → 2. M4 one of the conditions of test 3 missing, each → 3. M5 written on each pass → 4. M6 no reset in `restore()` → 4.

## Files

| File | Change |
|---|---|
| `src/client/session.rs` | parts 1 and 2, tests 1 to 3 |
| `src/client/attach.rs`, `src/client/terminal.rs` | parts 3 and 4 |
| `tests/attach.rs` | test 4 |
| `README.md`, `CHANGELOG.md` | part 5 |

## What NOT to do

- No new setting, no protocol change, no new dependency, no change to the capture modes.
- OSC 22 from a program in a pane still goes nowhere.
- Do not touch the running t-rex server of the operator.

## Known limits

- With `focus_follows_mouse: false` the shape shows only during a drag.
- A terminal that does not know OSC 22 shows its normal pointer.

## Acceptance

```yaml
must:
  - id: PT-M1
    text: Over a border that can move, and during its drag, the pointer shows the direction in which the border moves; after that it is normal again.
must_not:
  - id: PT-N1
    text: The special pointer stays after the mouse left the border, after a detach or after an error.
evidence:
  - id: PT-E1
    proves: [PT-M1, PT-N1]
    mode: offline
    intent: Tests move the mouse over borders and panes and check that the right shape is sent once, and that the normal pointer comes back, also after a detach.
  - id: PT-E2
    proves: [PT-M1]
    mode: live
    intent: You move the mouse over a border in iTerm2 on the m2. The pointer becomes a left-right or an up-down arrow, and it is normal again inside a pane.
interface:
  - "outer terminal: OSC 22 (iTerm2 3.7.10 on the m2)"
```
