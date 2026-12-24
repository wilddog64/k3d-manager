# t-rex v0.0.2 child B2b: select and copy with the keyboard

**Status:** SPEC rev 1, 2026-12-24 (Claude), for a blind review; then it waits for the operator's intents
**Asked by:** operator, 2026-12-21 ("probably can allow y, and enter to copy text"; "the copy text should hav an option to remove or keep newline") and 2026-12-24 ("sure", the five parts)
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), child B2, part 2 of 5
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `1fe829e`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** medium (it writes to the clipboard of the outer terminal)

## Facts (t-rex at `1fe829e`)

- Copy mode has a cursor and a queue of moves (`Copying`, `CopyMove`, `run_moves`, `src/client/session.rs`). A move that needs another picture sends `scroll_rows` and the rest of the queue waits. The server keeps a frozen copy, so the lines and their numbers do not change while the mode is on.
- Each row of a `scroll` frame has `"wrapped": true` if its line goes on in the next row (B2a-1). `scroll_frame` keeps only `cells` today.
- A cell is `[text, width, attributes]`. A cell that was never written has the text `""` and width 1; a typed space is `" "`; the second cell of a wide character has width 0 (`cell_data`, `blank_cell`, `src/server/session.rs`). If a wide character does not fit in the last column, that column stays `""` and the row is marked as wrapped.
- The kept lines are 2,000 at most, plus the screen.
- `send_steps` (`src/client/attach.rs`) runs in the thread that draws, never during a draw.
- Proof, 2026-12-24: `ESC ] 52 ; c ; base64 BEL` from the m4 over ssh fills the clipboard of the m2 (iTerm2 3.7.10, clipboard access allowed). Short text only; a long one is part of SC-E2.
- No terminal says if it took the text. So t-rex can say "sent", not "copied".
- There is no base64 crate among the dependencies.

## Change

1. **Select.** `v` starts a selection of running text at the cursor, `V` one of a block. The cell of the cursor is always part of it. The same key again removes the selection, the other key changes its kind and keeps the start. All moves of part 1 and the wheel change its end; it can be larger than the picture.
2. **Text** goes from the earlier end to the later end, both included, with the whole rows between them. **Block** is the rectangle between both ends. A wide character with one cell in the selection is taken whole.
3. **Drawing.** Selected cells are shown reversed, also blank ones; a cell that is reversed already is shown normal. Only the picture of copy mode is changed.
4. **Order.** `v`, `V`, `y`, `Enter` and `Y` go through the queue of moves. So `g v G y` typed at once does the same as typed slowly.
5. **`y` or `Enter`** copies with line breaks, **`Y`** as one line. Without a selection: the text `nothing selected, press v first`, and the mode stays.
6. **Rows that are not in the picture** are fetched with `scroll_rows`, one request at a time, from the first line to the last; each has the 2 seconds of today. The picture and the cursor do not change meanwhile. Keys and the wheel do nothing while rows are fetched, but `Esc` and `q` stop the copy and end the mode, and the prefix works as in part 1. If the mode ends in any way before the last row is there, nothing is copied.
7. **Text of a row:** the texts of its cells; a `""` between other cells is one space. In running text, a wrapped row loses only `""` at its end and is joined to the next row with nothing between. Each other row, and each row of a block, loses all blanks at its end. `y` puts `\n` between lines, none after the last. `Y` removes blanks on both sides of each line, leaves out empty lines and joins with one space. Control characters (U+0000 to U+001F, U+007F to U+009F) are left out.
8. **Result.** Empty text: `nothing to copy`. More than 1 MiB: `too much text to copy`. In both cases nothing is sent, and the mode and the selection stay. Else a new `Step::Copy(String)`, the mode ends, and the status row says `sent 1 line to the clipboard` or `sent 12 lines to the clipboard` (lines after joining wrapped rows; for `Y` always 1).
9. `attach` writes `ESC ] 52 ; c ; base64 BEL` in one write to the outer terminal and flushes. The base64 code is a small function of our own in the new `src/client/clipboard.rs`. The text goes nowhere else: no file, no log, no notice.
10. **`Esc`** with a selection removes the selection; the next `Esc` ends the mode. `q` ends it at once.
11. The status row shows `v V select, Esc ends` in place of `hjkl move, Esc ends`, and with a selection `y copy, Y one line, Esc undo`. Each falls back to the shorter texts of today if it does not fit.

A pane still cannot write to the clipboard: OSC 52 from a program stays dropped as today.

## Tests

`src/client/session.rs`:
1. `select_text_and_block`: both kinds, start above and below the end, one cell only; the same key again, the other key; wide characters at each edge.
2. `copy_text_of_rows`: `""` and `" "` at the end and in the middle; a line of three wrapped rows; a wide character that did not fit; an empty line in the middle; a block over wrapped rows; control characters.
3. `copy_as_one_line`: indented lines, empty lines, a wrapped line.
4. `copy_fetches_missing_rows`: a selection of 5 pictures: the exact requests in order, no gap and no row twice, at the oldest and the newest end; the picture stays; `Esc`, `q`, the time limit, a new size, an exited pane and a lost view in the middle: no `Step::Copy`. A selection inside the picture sends no request.
5. `copy_keys_keep_their_order`: `g v G y` in one batch gives the same text as key by key.
6. `copy_says_what_happened`: no selection, empty text, 1 MiB and one byte more, one line, 12 lines, `Y`.
7. `escape_removes_the_selection_first`; `q` ends at once.
`src/client/widget.rs`: 8. `draw_selection`: both kinds, a reversed cell, a wide character, a selection that starts above the picture; the other pane is unchanged; the status row at each width.
`src/client/clipboard.rs`: 9. `base64_of_known_text`: the RFC 4648 values (`""`, `f`, `fo`, `foo`, `foob`, `fooba`, `foobar`), and Chinese text.
`tests/attach.rs`: 10. `copy_in_a_real_terminal`: a shell prints 100 lines, one of them longer than the pane; `prefix ] g v G y`: the output has exactly one OSC 52 code, and its decoded text has the lines with the long one whole; after `Esc` a letter reaches the shell. Control: the existing test that OSC 52 of a program does not reach the terminal stays green.

**Red on pre-fix:** 1 to 10. All tests of part 1 stay; `copy_mode_keeps_all_keys` changes only where a key has a meaning now (`v`, `V`, `y`, `Y`, `Enter`), and it still proves that the program gets nothing.

## Mutants (Claude)

M1 the end cell left out → 1. M2 ends not ordered → 1. M3 block drawn or copied as text → 1, 8. M4 wide character cut → 1. M5 a newline inside a wrapped line → 2, 10. M6 a real space at the end of a wrapped row lost → 2. M7 blanks kept at the end of other rows → 2. M8 control characters kept → 2. M9 `Y` keeps the indent → 3. M10 first or last page left out, a page twice → 4. M11 the picture changes during the copy → 4. M12 a stopped copy still sends → 4. M13 `y` jumps over the moves that wait → 5. M14 no limit → 6. M15 `Esc` ends at once → 7. M16 a reversed cell stays reversed → 8. M17 wrong base64 padding → 9. M18 the mode stays on after `y` → 10.

## Files

| File | Change |
|---|---|
| `src/client/session.rs` | items 1, 2, 4 to 8, 10, 11, tests 1 to 7 |
| `src/client/widget.rs` | item 3, test 8 |
| `src/client/clipboard.rs` (new), `src/client/mod.rs` | item 9, test 9 |
| `src/client/attach.rs` | item 9: `Step::Copy` |
| `tests/attach.rs` | test 10 |
| `README.md`, `CHANGELOG.md` | the copy mode paragraph with the new keys; that the outer terminal must allow OSC 52 (iTerm2: Settings, General, Selection, "Applications in terminal may access clipboard"); one line |

## Contract readers

- `scroll` frames: writer `send_scroll` (`src/server/session.rs`), unchanged; `wrapped` gets its first reader, `scroll_frame`.
- `scroll_rows`: writers `scroll` and `run_moves`, and now the copy; reader `scroll_rows` in the server, unchanged. It answers from the frozen copy and limits `from_bottom` to `len`.
- `Step`: writer `Session`; reader `send_steps` only (tests aside).

## What NOT to do

- No server change, no new dependency, no `unsafe`, no other program (`pbcopy`, `clip-copy`), no reading of the clipboard.
- No mouse selection (part 3), no word moves, no search (parts 4 and 5).
- Do not touch the running t-rex server of the operator. Tests use their own socket folder and never the real clipboard.

## Acceptance

```yaml
must:
  - id: SC-M1
    text: In copy mode the user selects running text or a block with the keyboard, also over more than one screen, and the outer terminal gets exactly that text, with line breaks or as one line.
  - id: SC-M2
    text: A line that is wrapped in the pane is copied as one line.
must_not:
  - id: SC-N1
    text: A copy that was stopped, that is empty or that is too large sends something to the clipboard.
  - id: SC-N2
    text: A key of copy mode reaches the program, or a program in a pane writes to the clipboard.
evidence:
  - id: SC-E1
    proves: [SC-M1, SC-M2, SC-N1, SC-N2]
    mode: offline
    intent: Tests select text and blocks over many screens and compare the copied text letter by letter. Long lines stay whole, a stopped copy sends nothing, and the program in the pane gets no key.
  - id: SC-E2
    proves: [SC-M1, SC-M2]
    mode: live
    intent: You select a few lines in t-rex over ssh, press y, and paste them into another app on the m2. Then you copy all kept lines of a shell pane the same way.
interface:
  - "t-rex attach: copy mode keys v, V, y, Enter, Y"
```
