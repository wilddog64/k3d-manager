# t-rex v0.0.2 child R4: a border under the mouse lights up and shows its direction

**Status:** LANDED, 2026-12-24, t-rex `816f280` and `d0a5457` (bigger arrows), offline tested (BH-E1); BH-E2 open (operator, live). Was SPEC rev 2, no blind spec review. Rev 1 changed the mouse pointer with OSC 22; dropped, see Facts
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (to "Do you approve that Luna builds this yellow border with arrows for t-rex v0.0.2, with these two checks?", BH-E1, BH-E2)
**Asked by:** operator, 2026-12-24: "mouse drag also work. but can we change cursor shape to the direction it goes to?"
**Parent:** [`t-rex-v0.0.2-child-r-pane-size.md`](t-rex-v0.0.2-child-r-pane-size.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `0d6b846`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low (only what the client draws)

## Facts

- **Why not the mouse pointer:** iTerm2 documents `OSC 22 ; sb_h_double_arrow ST`, and the source at `v3.7.10` handles it (`PTYSession.m`, `screenSetPointerShape:`), also with mouse reporting on (`PTYTextView+ARC.m`, `updateCursor:action:`). The operator tried it live on the m2 (iTerm2 3.7.10, 2026-12-24): inside tmux, then twice in a plain tab, with ST and with BEL: "nothing". The cause is not known. tmux 3.8a has no case for 22 (`input.c`, `input_exit_osc`).
- `Layout::border_at` and `split_at` (`src/layout.rs`) give the border under a cell and its direction. `Session::borders_on` says if borders can move.
- `widget::draw` draws each pane as a `Block`: green frame for the focus, gray for the others (`src/client/widget.rs:127`). Two neighbours have two frame lines side by side.
- Capture is `Full` with `focus_follows_mouse: true` (default), so the client hears each move. With `false` it is `Drags`: only a pressed button is heard.

## Change

1. `src/client/session.rs`: `border_hint()` gives the path of a border and the last mouse position, or nothing. In a border drag: that border. Without a pressed button: the border under the last mouse position, if a press there would start a drag now (`borders_on`, no prefix, no waiting split, no question, not ended). Else nothing, also while a program owns a button. The last position is forgotten when the terminal changes its size. A change of the hint marks the screen dirty; a move that changes nothing does not.
2. `src/client/widget.rs`: with a hint, both frame lines of that border are yellow over the length of the split. At the mouse row, the left line shows `←` and the right line `→`; for an upper and a lower pane, at the mouse column, `↑` in the upper line and `↓` in the lower one. In a drag the arrows stay on the border, at the mouse row or column, kept inside the split. A pane without a frame gets no arrow and no colour.
3. One sentence in the README and one line in the CHANGELOG.

## Tests

1. `the_hint_names_the_border`: a move on each frame line gives the border; in a pane nothing; at a crossing the deepest border; dirty once for a change and not for a move inside a pane.
2. `the_hint_stays_in_a_drag`: the mouse leaves the border because the border is at its limit: the hint stays; after the release it follows the position.
3. `no_hint_when_no_drag_can_start`: prefix, waiting split, question, zoom, one pane, `wheel_in_shell_panes: false`, a button owned by a program, a terminal resize.
4. `draw_border_hint`: for both directions the exact cells that are yellow and the two arrows; all other cells are the same as without a hint; no hint draws as today.

**Red on pre-fix:** 1, 2, 4. Test 3 guards; a mutant makes it red.

## Mutants (Claude)

M1 the directions swapped → 4. M2 the outer border at a crossing → 1. M3 the hint follows the position in a drag → 2. M4 one of the conditions of test 3 missing, each → 3. M5 dirty on each move → 1. M6 only one frame line → 4. M7 yellow over the whole screen height → 4.

## Files

| File | Change |
|---|---|
| `src/client/session.rs` | part 1, tests 1 to 3 |
| `src/client/widget.rs` | part 2, test 4 |
| `README.md`, `CHANGELOG.md` | part 3 |

## What NOT to do

- No OSC 22, no new setting, no protocol change, no new dependency, no change to the capture modes or to the drag itself.
- Do not touch the running t-rex server of the operator.

## Known limits

- With `focus_follows_mouse: false` the hint shows only during a drag.

## Acceptance

```yaml
must:
  - id: BH-M1
    text: A border that can move is yellow while the mouse is on it and during its drag, with arrows that show the direction.
must_not:
  - id: BH-N1
    text: The yellow border or an arrow stays after the mouse went into a pane, or covers a cell of a program.
evidence:
  - id: BH-E1
    proves: [BH-M1, BH-N1]
    mode: offline
    intent: Tests move the mouse over borders and panes and compare the drawn screen cell by cell, with and without the yellow border.
  - id: BH-E2
    proves: [BH-M1]
    mode: live
    intent: You move the mouse over a border on the m2. The border becomes yellow with two arrows, and it is normal again inside a pane.
interface:
  - none
```

## Result (2026-12-24)

- Landed `816f280`: 334 unit tests, the attach suite with a real t-rex, clippy and fmt pass. 18 breakages, all caught. Evidence: `keep/2026-12-24/bh-e1.txt` on the m4.
- Claude changed Luna's version: one rule (`free_border`) decides both the hint and the start of a drag, so size mode shows the hint too; cells without a frame stay as they are; most tests are new.

## Bigger arrows (operator, 2026-12-24)

- "I saw it [...]. just too small", then "yes, bigger like that" to a mock-up in colour. One cell for each arrow was hard to see, and the mouse pointer covers it.
- Now: a block of black arrows on yellow around the mouse. Left and right panes: 3 rows of `◄►`. Upper and lower panes: 5 `▲` over 5 `▼`. Shorter at the end of a border. This replaces the arrows of Change part 2; the rest stays.
- `◀▶` are not used: they have an emoji form.
