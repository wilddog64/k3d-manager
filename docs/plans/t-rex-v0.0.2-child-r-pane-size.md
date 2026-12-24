# t-rex v0.0.2 child R: change the size of a pane, by key and by mouse

**Status:** SPEC rev 1 for R1 and R2, 2026-12-23 (Claude); not reviewed, intents not approved, do not dispatch. R3 is a stub (last section)
**Asked by:** operator, 2026-12-23: "for t-rex can we add a key to adjust the pane size: [Image #4]. ctrl+a d to size down, u to size up, l, r for left and right. also also can support mose dragging. add a feature to allow auto save if user opt-in"; again the same day: "what about mose drag to resize pane?"
**Decided:** `prefix` + `r` starts size mode; `u`, `d`, `l`, `r` or the arrows move the border one step for each press; `Esc` or `Enter` ends it (operator, 2026-12-23: "sounds good")
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base: the landed B2m (`638d05a`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (many size changes reach running programs)

## Goal

In `t-rex attach` with two or more visible panes, the operator moves the border between two panes, with keys or by dragging it with the mouse.

## Facts (t-rex at `638d05a`)

- `prefix` + `d` is Detach and `prefix` + `l` moves the focus right (`src/client/keys.rs`, `Keys::next`). `prefix` + `r` has no use.
- Each split has a `percent` from 10 to 90 (`src/layout.rs`, `Node::parse`); `split_size` rounds down. `set_layout` already sends it, and the server checks and keeps it (`src/server/session.rs:1663`). No protocol change.
- The first part's border cells are its last column or row, the second part's its first: two frame lines side by side. Both belong to the border of that split.
- `can_split` needs 24 columns or 10 rows, so the smallest pane that a split makes is 12 columns by 5 rows, frame included.
- `Session::sync_sizes` sends `resize` for each pane whose size changed; the program then gets `SIGWINCH`.
- With hover on, capture is `Full`, so t-rex already gets each drag. With `focus_follows_mouse: false`, a shell pane has `Wheel` (1000, 1006): presses and releases, no drags.
- B2m: with a button down, the focus does not change; a frame does not change `hover`; a changed rectangle sets `hover` to `None`.
- `check_view` closes the older lines when the size of their pane changes.
- `check_scroll_wait` runs from the attach loop with `Session::now`: the pattern for a time limit.

## Change

1. **`src/layout.rs`, two functions without a screen:**
   - `border_at(area, x, y)`: the split whose border holds this cell, as a path from the root (`Vec<bool>`, true is `b`), or none. Where borders cross, the deepest split wins.
   - `border_of(pane, axis)`: the nearest split above this pane with this axis (left and right for `Dir::Right`, up and down for `Dir::Below`).
   - `move_border(area, path, to)`: `to` is a wanted column or row for the first cell of part `b`. Choose the percent from 10 to 90 whose border is nearest to it. Refuse a percent if a pane gets narrower than 12 or lower than 5 **and** smaller than it is now; then take the nearest percent that is allowed. It says whether something moved.
2. **R1, `src/client/keys.rs`:** `prefix` + `r` (no Shift, Ctrl or Alt) gives `Action::Resize`. `prefix` + `d` stays Detach.
3. **R1, size mode in `Session`:** one new `bool`. With one pane, `prefix` + `r` says `only one pane`; zoomed, it says `zoomed`; the mode does not start.
   - `l` or Left, `r` or Right: the border of `border_of(focus, Right)` moves 2 columns to the left or right. `u` or Up, `d` or Down: the border of `border_of(focus, Below)` moves 1 row up or down. If the percent cannot make this step, the border moves the smallest possible step in that direction.
   - No such border: the status row says `no border there`. No room: `no more room`.
   - `Esc` or `Enter` ends the mode. The prefix ends it too and starts a normal command. Each other key does nothing. **No key typed in size mode reaches a program**, and a paste in size mode is dropped with the notice `size mode: paste dropped`.
   - The mode also ends when the set of panes changes, at a zoom, a question, an end or a detach.
   - The status row shows for as long as the mode is on: `size: u d l r or arrows, Esc ends`.
   - While the mode is on, the mouse does not change the focus. A border can be dragged.
4. **R2, drag in `Session`:** a `Down` of the left button on a border cell starts a border drag: keep the path of its split. This check comes before hover and before the program's mouse.
   - Each `Drag` moves the border so that it is under the mouse. In one batch only the last `Drag` counts.
   - The release ends it. The focus stays where it was, during the drag and at its end. No byte of this press, its drags or its release reaches a program.
   - It also ends, and keeps the size it has, when the set of panes changes, at a terminal resize, a zoom, a question, an end or a detach. A later `Drag` or `Up` then does nothing.
   - It does not start while the prefix or a split waits, with one pane, or when zoomed.
5. **How often programs hear it.** The boxes are drawn at once. `resize` messages go out at most once each 100 ms during a border drag, and always at its end. `set_layout` goes out once, at the end of a drag; in size mode, at each step.
   The attach loop sends a waiting size when its 100 ms are over, also when the mouse rests.
6. **Capture:** with two or more panes, not zoomed, `focus_follows_mouse: false` and `wheel_in_shell_panes: true`, use a new value `MouseCapture::Drags` (1000, 1002, 1006) where it is `Wheel` today. `wheel_in_shell_panes: false` keeps today's table: the terminal keeps the mouse, and only the keys change a size.
7. **`README.md`:** the key table, one paragraph on size mode and the drag. One changelog line.

## Tests (each by this name)

`src/layout.rs`:
1. `border_at_finds_the_split`: `[1 | [2 / 3]]`: each cell of the area against a table made from the rectangles: both frame lines of each border give its path, inner cells and outer frames give none, the crossing gives the deepest split.
2. `move_border_is_nearest_and_bounded`: widths 24 to 250: the border is at the wanted column or at the nearest one that a percent can give; never outside 10 to 90; no pane under 12 by 5, also not one deep in the part that shrinks.
3. `a_small_pane_can_grow_again`: a pane that is already under the limit after a terminal resize can grow, and cannot shrink.

`src/client/keys.rs`:
4. `prefix_r_is_resize`: with `r`; not with Ctrl, Alt or Shift; without the prefix `r` goes to the program; `prefix` + `d` is still Detach.

`src/client/session.rs`:
5. `size_mode_moves_the_border`: a table with each of the eight keys: the new `percent`, one `set_layout`, and the `resize` of each changed pane.
6. `size_mode_uses_the_nearest_border`: `[[1 | 2] | 3]` and `[1 | [2 / 3]]`, with the focus on each pane.
7. `size_mode_keeps_all_keys`: letters, control keys, Enter, a paste: no `input` message. After `Esc`, the next letter goes to the program. The same in one batch: `prefix`, `r`, `r`, `Esc`, `a`: one step, and only `a` is typed.
8. `size_mode_ends_by_itself`: a table with a pane that exits, a new pane, zoom, prefix with `x`, detach.
9. `size_mode_says_why_not`: one pane, zoomed, no border on this axis, no more room: the text, and nothing sent.
10. `a_border_drag_moves_the_border`: down on each of the two frame lines, two drags, release: the border is under the mouse, the focus is as before, one `set_layout`, and no `input`, with programs that ask for any motion in both panes.
11. `a_border_drag_limits_the_messages`: with the clock of the session: ten drags within 100 ms give one `resize` for each pane; the waiting size goes out after 100 ms without a new event; the release always sends the last size.
12. `a_border_drag_ends_by_itself`: a table with a pane that exits, a new pane, terminal resize, question, end, detach: a later drag and release do nothing.
13. `a_press_inside_a_pane_is_no_border_drag`: a press in a pane and a drag over a border: the size stays; a program that asks gets its drag as before.
14. `no_border_drag_when_it_must_wait`: after the prefix, during a split, with one pane, zoomed, with the right button.
15. `capture_table_with_borders`: each row of part 6; hover on stays `Full`; one pane stays `Wheel`.
16. `older_lines_close_when_their_pane_changes`: a view is open in a pane, a step changes the size: `scroll_close` comes before the `resize`.

`src/client/widget.rs`:
17. `status_row_shows_size_mode`: the text is there while the mode is on, also after 3 seconds, and gone after `Esc`.

`tests/attach.rs`:
18. `a_new_size_reaches_the_program`: a split; `prefix`, `r`, Left; `stty size` in the pane gives the new columns; then a drag of the border by mouse reports, and `stty size` gives the columns of the new box. Detach, attach again: the boxes are the same.

**Red on pre-fix:** 1 to 12, 15 to 18. Tests 13 and 14 guard what holds today; mutants make them red.
**Existing tests:** none has to change, except one that expects `Wheel` where part 6 says `Drags`. Name it in the report.

## Mutants (Claude, one at a time)

M1 only one frame line is the border → 1, 10. M2 the outermost split wins at a crossing → 1. M3 no lower limit for deep panes → 2. M4 the limit also stops growing → 3. M5 the farthest split in place of the nearest → 6. M6 an unknown key goes to the program → 7. M7 a paste goes through → 7. M8 the mode stays after an exit → 8.
M9 the mode starts when zoomed → 9. M10 the press on a border also changes the focus or goes to the program → 10. M11 no 100 ms limit → 11. M12 the waiting size is never sent → 11. M13 no size at the release → 11. M14 `set_layout` for each drag → 10. M15 the path is kept after an exit → 12.
M16 a drag that began in a pane moves the border → 13. M17 the prefix rule is missing → 14. M18 any button → 14. M19 `Drags` also with one pane → 15. M20 no `check_view` before the size → 16. M21 the text ends after 3 seconds → 17.

## Files

| File | Change |
|---|---|
| `src/layout.rs` | part 1, tests 1 to 3 |
| `src/client/keys.rs` | part 2, test 4 |
| `src/client/session.rs` | parts 3 to 6, tests 5 to 16 |
| `src/client/attach.rs` | the waiting size; the codes of `Drags` |
| `src/client/widget.rs` | the status text, test 17 |
| `tests/attach.rs` | test 18 |
| `README.md`, `CHANGELOG.md` | part 7 |

## Contract readers

- `set_layout`, `resize`: existing messages, no new field. Writer: `src/client/session.rs`. Reader: `src/server/session.rs`; no change there.
- `MouseCapture`: read by `src/client/attach.rs` only; it gets one more arm. `terminal::restore()` already ends 1000, 1002, 1003 and 1006.
- `settings.json`: no change.

## What NOT to do

- No auto save (R3), no swap of panes, no equal sizes, no new setting, no protocol change, no new dependency, no `unsafe`.
- Do not write `claude` or `Command` in a file under `src/`, also not in a comment.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Acceptance

```yaml
must:
  - id: PS-M1
    text: In size mode, u, d, l, r and the arrows move the nearest border of the focused pane, and the programs get the new size.
  - id: PS-M2
    text: Dragging the border between two panes with the left button moves it with the mouse, and the programs have the final size after the release.
  - id: PS-M3
    text: The sizes are still there after a detach and a new attach.
must_not:
  - id: PS-N1
    text: A key or a paste in size mode, or the press, drag or release of a border drag, reaches a program.
  - id: PS-N2
    text: A pane gets smaller than 12 columns or 5 rows by a key or a drag.
  - id: PS-N3
    text: A border drag changes the focus, or sends a size to a program more often than once in 100 ms before its end.
evidence:
  - id: PS-E1
    proves: [PS-M1, PS-M2, PS-M3, PS-N1, PS-N2, PS-N3]
    mode: offline
    intent: The computer runs t-rex with two and three panes. It changes the sizes with the keys and by dragging a border. The programs get the new sizes. No key and no mouse event of this reaches a program, no pane gets too small, and the sizes are still there after you leave t-rex and come back.
    command: cargo test --locked
  - id: PS-E2
    proves: [PS-M1, PS-M2]
    mode: live
    intent: You start t-rex with the new build from the m2 over ssh, with Claude Code in one pane and a shell in another. You change the size with Ctrl+A, then r, then the arrows, and Esc. Then you drag the border with the mouse. Claude Code draws itself correctly in the new size.
interface:
  - "outer terminal over ssh (iTerm2 3.7.10 on the m2)"
  - "t-rex server messages set_layout and resize (existing)"
```

## Known limits

- A split keeps its size in whole percent. In a terminal wider than 100 columns the border can be one or two columns beside the mouse.
- An outer border also changes the panes inside its two parts, each by its percent.

## R3, auto save: stub, not in this spec

Opt-in, off by default. t-rex saves the layout after a change and loads it at the next start. It reuses the format and the safety rules of [`t-rex-v0.0.3-saved-layout.md`](t-rex-v0.0.3-saved-layout.md), which is parked and says "t-rex does not save on every change" (operator, 2026-12-21).
The request of 2026-12-23 adds the opt-in to that answer. Open, for the operator: does auto save keep the panes, their sizes and folders (assumed), or also the last command as text, as answered on 2026-12-21?
