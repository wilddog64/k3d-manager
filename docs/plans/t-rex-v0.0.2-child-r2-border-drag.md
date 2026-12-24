# t-rex v0.0.2 child R2: change the size of a pane with the mouse

**Status:** SPEC rev 2, 2026-12-23 (Claude), after Astra's blind review of the joint rev 1; intents not approved, do not dispatch before R1 has landed
**Asked by:** operator, 2026-12-23 (words in [`t-rex-v0.0.2-child-r-pane-size.md`](t-rex-v0.0.2-child-r-pane-size.md))
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base the landed R1
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (many size changes reach running programs)

## Facts (t-rex at `638d05a`)

- The frame lines of two neighbours stand side by side: the last column or row of part `a` and the first of part `b`.
- With hover on, capture is `Full`. With `focus_follows_mouse: false`, a shell pane has `Wheel` (1000, 1006), which reports no drags.
- `Session::drag` holds the program that owns a pressed button. A drag or a release without an owner goes nowhere.
- `batch_events` drops a `Drag` when the next event of the batch is a `Drag` of the same button.
- The attach loop waits for a message with a fixed limit (`src/client/attach.rs:394-468`), and leaves at once at `Step::Detach` (`attach.rs:127`).

## Change

1. **`src/layout.rs`:**
   - `border_at(area, x, y)`: the path of the split whose border holds this cell, or none. Both frame lines count, over the full length of the border, with its ends. Where borders cross, the deepest split wins. The other cells of the outer frame are no border.
   - `move_border(area, path, to)`: of the allowed percents (R1, part 1) take the one whose border is nearest to `to`; if two are equally near, the one nearest to the present percent. Change nothing if the present percent is as near.
2. **One owner of the mouse:** `drag` becomes an enum: a program (today's fields) or a border (path, and the distance from the mouse to the border at the press). There is never more than one.
3. **Border drag:**
   - A left `Down` on a border cell starts it, if there is no owner, `wheel_in_shell_panes` is true, there are two or more panes, none is zoomed, and neither the prefix nor `pending` waits. This check comes before hover and before the program's mouse. It also works in size mode.
   - `Drag` of the left button: `move_border` to the mouse position, corrected by the distance at the press, so that nothing jumps. A change sets `hover` to `None`, calls `check_view` and draws the boxes at once.
   - `Up` of the left button ends it. A `Moved` ends it too: the release was lost. Other buttons and the wheel do nothing until then.
   - No event from the press to the release reaches a program or changes the focus. If a program owns a button, a press on a border does nothing new: all is as today.
4. **The end of a border drag** is one function: send the sizes that differ from `sent_sizes`, then one `set_layout` if the percent is not the one at the press. It runs at the release, and **before** each of these: a key or a paste is handled, a pane exits or is created, a terminal resize, a detach, an end. The border stays where it is. A later drag or release does nothing.
   It also runs when the rest of a batch is dropped with the release in it (B2m, part 8).
5. **How often programs hear it:** during a border drag, `resize` messages go out only if 100 ms have passed since the last ones; the first go out at once. If sizes wait, the attach loop's limit is at most the rest of the 100 ms, and then they go out. Compare with `sent_sizes`; keep no second list.
6. **`mouse_capture()`**, in this order: question or end `Off`; hover on `Full`; no older lines and the focused program asks `Full`; two or more panes, not zoomed and `wheel_in_shell_panes` the new value `Drags` (1000, 1002, 1006); then as today. A server without `scroll` also gets `Drags`.
7. **`README.md`:** one paragraph. One changelog line.

## Tests (each by this name)

`src/layout.rs`
1. `border_at_finds_the_split`: `[1 | [2 / 3]]`: each cell of the area against a table made from the rectangles.
2. `move_border_is_nearest`: widths 24 to 250, each wanted column, both directions, a split that does not start at 0: no allowed percent is nearer; ties as written; no change gives the same percent.

`src/client/session.rs`
3. `a_border_drag_moves_the_border`: a press on each of the two frame lines, two drags, the release: the border moves as far as the mouse, the focus stays, one `set_layout`, no `input`, with programs that ask for any motion in both panes.
4. `a_press_on_a_border_moves_nothing`: press and release: no message.
5. `two_border_drags_in_one_batch`: both count, two `set_layout`.
6. `a_border_drag_limits_the_messages`: with the session's clock: ten drags in 100 ms give one `resize` for each pane; `next_wait` gives the rest of the time; then the waiting sizes go out with no new event; the release always sends the last sizes.
7. `a_key_ends_a_border_drag_first`: a drag with a waiting size, then `a`, or `Ctrl+L`, or a paste, or prefix and `d`: the sizes and `set_layout` come before the bytes, the focus change or the detach.
8. `a_border_drag_ends_by_itself`: pane exit, new pane, terminal resize, end, a move with no button, a dropped batch: a later drag and release do nothing.
9. `one_owner_of_the_mouse`: a program holds the right button, then a left press on a border: no border drag, the program gets its release. A border drag, then a right press, a wheel turn and a right release: nothing is sent, the border drag goes on.
10. `no_border_drag_when_it_must_wait`: after the prefix, during a split, one pane, zoomed, the right button, `wheel_in_shell_panes: false` with a program that asks.
11. `hover_after_a_border_drag`: the first move after it only looks.
12. `older_lines_close_in_a_border_drag`: `scroll_close` before the `resize`, also when the `resize` waits.
13. `capture_table_with_borders`: each row of part 6.

`tests/attach.rs`
14. `the_mouse_moves_a_border`: hover off: the outer side gets `ESC[?1002h` and not `ESC[?1003h`. Press, drag, release by mouse reports, then `stty size`: the columns of the new box. After closing one pane, `ESC[?1002l`.

**Red on pre-fix:** 1 to 3, 5 to 8, 11 to 14. Tests 4, 9 and 10 guard what holds today; mutants make them red.
**Existing tests that change:** `capture_table_with_hover` expects `Drags` with `focus_follows_mouse: false`, and each other test that expects `Wheel` where part 6 says `Drags`; `frame_and_status_row_change_nothing` sends a release after each press. Name each one in the report; weaken no other assertion.

## Mutants (Claude, one at a time)

M1 one frame line only → 1, 3. M2 the outermost split at a crossing → 1. M3 ties the other way → 2. M4 no distance at the press → 3, 4. M5 the press also changes the focus → 3. M6 the press goes to the program → 3. M7 `set_layout` for each drag → 3. M8 only the last drag of a batch → 5. M9 no 100 ms limit → 6. M10 the waiting size is not sent → 6. M11 no size at the release → 6.
M12 keys before the end of the drag → 7. M13 the path stays after an exit → 8. M14 `Moved` does not end it → 8. M15 a border press takes over a program's button → 9. M16 any button → 9, 10. M17 no prefix rule, no `pending` rule → 10. M18 the setting is not asked → 10. M19 `hover` stays → 11. M20 no `check_view` → 12. M21 `Drags` with one pane → 13. M22 1002 not written → 14.

## Files

| File | Change |
|---|---|
| `src/layout.rs` | part 1, tests 1 and 2 |
| `src/client/session.rs` | parts 2 to 6, tests 3 to 13 |
| `src/client/attach.rs` | the limit of the wait; the codes of `Drags` |
| `tests/attach.rs` | test 14 |
| `README.md`, `CHANGELOG.md` | part 7 |

## Contract readers

- `set_layout`, `resize`: existing messages. Writer: `src/client/session.rs`; reader: `src/server/session.rs`, no change.
- `MouseCapture`: read by `src/client/attach.rs` only; one more arm. `terminal::restore()` already ends 1000, 1002, 1003 and 1006.

## What NOT to do

- No auto save, no swap of panes, no equal sizes, no new setting, no protocol change, no new dependency, no `unsafe`.
- Do not write `claude` or `Command` in a file under `src/`, also not in a comment.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Acceptance

```yaml
must:
  - id: PM-M1
    text: Dragging the border between two panes with the left button moves it with the mouse, and the programs have the final size after the release.
must_not:
  - id: PM-N1
    text: The press, drag or release of a border drag reaches a program or changes the focus, or a drag inside a pane changes a size.
  - id: PM-N2
    text: During a drag, a program gets a new size more often than once in 100 ms, or a pane gets smaller than 12 columns or 5 rows.
evidence:
  - id: PM-E1
    proves: [PM-M1, PM-N1, PM-N2]
    mode: offline
    intent: The computer drags the border between panes with the mouse. The border follows the mouse, and the programs get the final size. No mouse event of this reaches a program, the focus stays, and no pane gets too small.
    command: cargo test --locked
  - id: PM-E2
    proves: [PM-M1]
    mode: live
    intent: You drag the border between Claude Code and a shell with the mouse, from the m2 over ssh. The border follows the mouse, and Claude Code draws itself correctly in the new size.
interface:
  - "outer terminal over ssh (iTerm2 3.7.10 on the m2)"
```

## Known limits

- In a terminal wider than 100 columns, the border can be one or two columns beside the mouse (whole percent).
- With `wheel_in_shell_panes: false` the terminal keeps the mouse: only the keys change a size.
