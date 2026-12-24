# t-rex v0.0.2 child R1: change the size of a pane with keys

**Status:** LANDED, 2026-12-23, t-rex `279658c`, LIVE: PK-E1, PK-E2 (operator, 2026-12-24: "work as expected"). Was SPEC rev 3, after two blind reviews by Astra (the joint rev 1: 12 findings; rev 2: 7 findings for R1; all in)
**Intent approved:** operator, 2026-12-23
**Approval words:** "yes" (to "Do you approve that Luna builds the pane size keys and the mouse drag for t-rex v0.0.2, with these four tests?", PK-E1, PK-E2, PM-E1, PM-E2)
**Asked by:** operator, 2026-12-23 (words in [`t-rex-v0.0.2-child-r-pane-size.md`](t-rex-v0.0.2-child-r-pane-size.md))
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `638d05a`
**Decided:** `prefix` + `r` starts size mode; `u`, `d`, `l`, `r` or the arrows move the border one step for each press; `Esc` or `Enter` ends it (operator, 2026-12-23: "sounds good")
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (keys must not reach a program in this mode)

## Facts (t-rex at `638d05a`)

- `prefix` + `d` is Detach, `prefix` + `l` moves the focus right, `prefix` + `r` has no use (`src/client/keys.rs`, `Keys::next`).
- Each split has a `percent` from 10 to 90 (`src/layout.rs`, `Node::parse`). `split_size` rounds down, then keeps 1 to `size - 1` when the size is 2 or more. `set_layout` sends the tree, and the server checks and keeps it (`src/server/session.rs:1663`).
- `can_split` needs 24 columns and 5 rows, or 10 rows and 12 columns. So a split makes no pane under 12 columns by 5 rows, frame included. A terminal resize, also one while a split waits for its answer, or `reconcile` can make smaller ones. That is so today and stays so; this spec limits only what a size key does.
- `sync_sizes` sends `resize` for each usable pane whose size changed. `check_view` closes the older lines when the size of their pane changed.
- A split that was asked has no answer yet while `pending` is set. The answer does not check the room again.

## Change

1. **`src/layout.rs`:**
   - `border_of(pane, dir)`: the path from the root (`Vec<bool>`, true is part `b`) to the nearest split above this pane with this `dir`, or none.
   - `step_border(area, path, forward, least)`: changes the percent of that split. The border position is the size of part `a` in the split's own rectangle. Look at the percents in this direction, from the present one to 10 or 90. Take the first one that is allowed and moves the border by `least` cells or more.
     If there is none, take the allowed one that moves the border most, if it moves it at all. Else change nothing, also not the percent, and return false.
   - **Allowed:** for each pane in both parts, however deep: its new rectangle is at least 12 wide and 5 high, or in a direction where it is under this limit, it is not smaller than now.
2. **`src/client/keys.rs`:** `prefix` + `r` without Ctrl, Alt or Shift gives `Action::Resize`.
3. **Size mode, `Session`:** one new `bool`.
   - `prefix` + `r` starts it. It does not start with one pane (`only one pane`), when zoomed (`zoomed`) or while `pending` is set (`split still open`). When it starts: typed keys that wait in the batch go out first, then `end_drag_if_needed_force(out, true)`, so that no program keeps a pressed button, then the older lines close. The wheel does nothing in this mode, so no older lines can open.
   - While it is on, each key goes to size mode before `Keys::next`. First the prefix: it ends the mode and is a prefix as usual. Then, without a modifier: `l`/Left and `r`/Right move `border_of(focus, Right)` with `least` 2; `u`/Up and `d`/Down move `border_of(focus, Below)` with `least` 1.
     `Esc` or `Enter` ends the mode. Every other key does nothing, also an arrow with Shift.
   - A step that moved: `hover` becomes `None`, then `check_view`, `sync_sizes`, `set_layout`, `dirty`, once each.
   - No split on this axis: `no border there`. No change possible: `no more room`.
   - A paste is dropped with `size mode: paste dropped`, after the keys that came before it in the batch are handled.
   - The mode also ends when a pane exits or is created, at a question, an end and a detach.
   - While it is on, the mouse changes no focus, and no mouse event reaches a program.
   - A character typed before the prefix in the same batch goes out before the first `resize`.
4. **`src/client/widget.rs`:** while the mode is on, the status row starts with `size: u d l r or arrows, Esc ends`, or with `size: udlr, Esc` if the row is too narrow. A notice follows if it fits. The last key text is not shown.
5. **`README.md`:** the key table and one paragraph. One changelog line.

## Tests (each by this name)

`src/layout.rs`
1. `border_of_is_the_nearest`: `[[1 | 2] | 3]`, `[1 | [2 / 3]]`, one pane: each pane, both directions.
2. `step_border_moves_or_says_no`: widths and heights 24 to 250, both directions, a split inside another one so that its rectangle does not start at 0: the border moves in the asked direction by at least `least`, or by the most that is allowed, or nothing changes. At width 150 from 50 percent: `least` 2 gives column 78. The percent stays in 10 to 90.
3. `no_pane_gets_too_small`: a pane deep in the part that shrinks sets the limit; a pane that is already too small can grow and cannot shrink.

`src/client/keys.rs`
4. `prefix_r_is_resize`: with `r`; not with Ctrl, Alt or Shift; `prefix` + `d` is still Detach.

`src/client/session.rs`
5. `size_mode_moves_the_border`: a table with the eight keys: the border, one `set_layout`, one `resize` for each changed pane.
6. `size_mode_keeps_all_keys`: letters, `Ctrl+C`, `Ctrl+L`, Tab, Shift with an arrow, a paste: no `input`, no focus change, and the paste notice. After `Esc`, and after `Enter`, the next letter is typed. In one batch: `b`, `prefix`, `r`, `r`, `Esc`, `a`: `b` is typed, then one step, then `a` is typed. In one batch: `prefix`, `r`, a paste: nothing is typed.
7. `size_mode_starts_clean`: older lines are open, `prefix`, `r`: `scroll_close` goes out at once; `Esc`, then `a`: `a` is typed. A program holds the left button, `prefix`, `r`: it gets one release; the real release, `Esc` and a later drag send nothing.
8. `the_prefix_ends_size_mode`: prefix, then `x` asks its question; with the prefix set to `ctrl+r`, that key is the prefix and no step.
9. `size_mode_ends_by_itself`: pane exit, new pane, question, detach: the next letter is no step.
10. `size_mode_says_why_not`: one pane, zoomed, a waiting split, no border on this axis, no more room: the text; no message.
11. `the_mouse_waits_in_size_mode`: moves, clicks and the wheel in both panes, with programs that ask: nothing is sent, the focus stays. After a step and `Esc`, the first move only looks.

`src/client/widget.rs`
12. `status_row_shows_size_mode`: 80 and 24 columns, with and without a notice, also after 3 seconds; gone after `Esc`.

`tests/attach.rs`
13. `a_new_size_reaches_the_program`: a split, `prefix`, `r`, Left, `Esc`, then `stty size`: the new columns. Detach, attach again: the same boxes.

**Red on pre-fix:** all; 1 to 4 because the functions are new. **Existing tests:** none changes.

## Mutants (Claude, one at a time)

M1 the farthest split → 1. M2 nearest percent in place of the first with `least` → 2. M3 the percent changes on a no → 2. M4 only the direct panes are checked → 3. M5 the limit stops growing → 3. M6 `r` with Ctrl → 4. M7 unknown key to the program → 6. M8 paste goes through → 6. M9 the older lines stay open at the start → 7; the program keeps its button → 7. M10 resize letter before the prefix → 8.
M11 the mode stays after an exit → 9; after a new pane → 9. M12 starts when zoomed → 10; during a split → 10. M13 the mouse changes the focus → 11. M14 `hover` kept after a step → 11. M15 text gone after 3 seconds → 12. M16 no short text → 12. M17 no `set_layout` → 5, 13. M18 Enter does nothing → 6. M19 the paste is looked at before the waiting keys → 6. M20 the typed character after the `resize` → 6.

## Files

| File | Change |
|---|---|
| `src/layout.rs` | part 1, tests 1 to 3 |
| `src/client/keys.rs` | part 2, test 4 |
| `src/client/session.rs` | part 3, tests 5 to 11 |
| `src/client/widget.rs` | part 4, test 12 |
| `tests/attach.rs` | test 13 |
| `README.md`, `CHANGELOG.md` | part 5 |

## Contract readers

- `set_layout`, `resize`, `scroll_close`: existing messages, no new field. Writer: `src/client/session.rs`; reader: `src/server/session.rs`, no change.

## What NOT to do

- No mouse drag of a border: that is R2.
- No auto save, no swap of panes, no equal sizes, no new setting, no protocol change, no new dependency, no `unsafe`.
- Do not write `claude` or `Command` in a file under `src/`, also not in a comment.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Acceptance

```yaml
must:
  - id: PK-M1
    text: In size mode, u, d, l, r and the arrows move the nearest border of the focused pane, the programs get the new size, and the sizes are there after a detach and a new attach.
must_not:
  - id: PK-N1
    text: A key, a paste or a mouse event in size mode reaches a program.
  - id: PK-N2
    text: A size key makes a pane smaller than 12 columns or 5 rows.
evidence:
  - id: PK-E1
    proves: [PK-M1, PK-N1, PK-N2]
    mode: offline
    intent: The computer runs t-rex with two and three panes and changes their sizes with the keys. The programs get the new sizes. No key of this reaches a program, and no pane gets too small. The sizes are still there after you leave t-rex and come back.
    command: cargo test --locked
  - id: PK-E2
    proves: [PK-M1]
    mode: live
    intent: You press Ctrl+A, then r, then the arrows, and Esc, with Claude Code in one pane and a shell in another. The border moves, and Claude Code draws itself correctly in the new size.
interface:
  - "outer terminal over ssh (iTerm2 3.7.10 on the m2)"
```

## Result, 2026-12-23

Luna wrote the code and all 13 tests. Claude found and corrected: capture was `Off` in size mode, so iTerm2 could send wheel turns as arrow keys and change the size (new assertion in test 11, mutant M21);
a notice was cut in a narrow row (test 12, M22); equal fallback steps took the farther percent (M2b). Tests 2, 3 and 5 to 11 now compare exact messages. All 25 mutants are caught. Evidence: `~/.local/share/k3d-manager/keep/2026-12-23/pk-e1.txt` (m4).

## Known limits

- A split keeps its size in whole percent, so a step to the side is 1 to 3 columns in terminals up to 250 columns.
- An outer border also changes the panes inside its two parts.
