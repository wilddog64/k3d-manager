# t-rex v0.0.2 child B2b-1: select text in copy mode

**Status:** SPEC rev 2, 2026-12-24 (Claude), after Astra's blind review of rev 1 (one spec then; [`review`](../reviews/2026-12-24-trex-b2b-astra.md), 16 findings, all in); at Luna as `trex-b2b1-luna`
**Intent approved:** operator, 2026-12-24
**Approval words:** "approved" (to "Do you approve these three checks, so that Luna can build select and copy in t-rex?", SE-E1)
**Asked by:** operator, 2026-12-21 ("probably can allow y, and enter to copy text"; "the copy text should hav an option to remove or keep newline") and 2026-12-24 ("sure", the five parts)
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), child B2, part 2 of 5, first half
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `1fe829e`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low (nothing leaves t-rex)

## Facts (t-rex at `1fe829e`)

- Copy mode has a cursor and a queue of moves (`Copying`, `CopyMove`, `run_moves`, `src/client/session.rs`). A move that needs another picture sends `scroll_rows`; the rest of the queue waits. The queue holds 256 moves, more are dropped. The server keeps a frozen copy, so line numbers do not change while the mode is on.
- A cell is `[text, width, attributes]`. A cell that was never written, and an erased one, has the text `""` and width 1; a typed space is `" "`; the second cell of a wide character has width 0.
- `safe_cell` (`src/client/widget.rs:36`) shows a space for a text of more than 16 bytes and for invisible or control characters. `render_pane` adds `REVERSED` for the cursor last.
- `wrapped` is on a row whose line goes on in the next row, also on the last row of a picture (server test at `src/server/session.rs:5738`). `scroll_frame` keeps only `cells`.
- **Limit of `vt100` 0.18.1** (checked on the m4, 2026-12-24): if a wide character does not fit in the last column, the row has no mark. `abc界` in 4 columns looks the same as `abc`, newline, `界`.

## Change

1. New `src/client/select.rs`, without any I/O: the kind (text, block), the two ends as (line, column) counted from the oldest line, `contains(line, column)`, and the text of the selection from rows that are given one after the other.
2. `v` starts a selection of running text at the cursor, `V` one of a block. The same key again removes it, the other key changes its kind and keeps the start. The moves of part 1 and the wheel change its end; it can be larger than the picture.
3. **Text** goes from the earlier end to the later end, both included, with whole rows between. **Block** is the rectangle between both ends, both included. A wide character with one cell in the selection is taken whole, in both kinds.
4. **Drawing:** a selected cell is reversed, one that is reversed already is shown normal. In a selection the cursor cell is shown the other way round than the selection around it, so it stays visible. Only the picture of copy mode changes.
5. **Text of a row.** Each cell gives what `safe_cell` shows, so text that the user cannot see is never taken. Cells of width 0 are skipped; `""` counts as a blank. In running text, a row with `wrapped` loses only the `""` cells at its end and is joined to the next with nothing between. Every other row, and each row of a block, loses its blanks (U+0020 and `""`) at the end. Never guess a wrap from the width of a row.
6. **Two ways to join:** *keep* puts `\n` between lines, none after the last. *One line* removes U+0020 on both sides of each line, leaves out empty lines and joins with one space. The result says how many lines it has. A text with only blanks and newlines counts as empty.
7. `v` and `V` go through the queue of moves, so `g v G` typed at once is the same as typed slowly.
8. **`Esc`** does not wait in the queue. If there is a selection, or a `v` or `V` waits, it empties the queue and removes the selection, and the mode stays. Else it ends the mode as today. `q` always ends it.
9. `scroll_frame` keeps the `wrapped` marks next to the cells.
10. The status row shows `v V select, Esc ends` in place of `hjkl move, Esc ends`, and with a selection `Esc removes the selection`. The shorter texts of today stay for narrow panes, and a notice is shown as today.

Known limits, for the README in B2b-2: the wide character of the Facts section gives a line break; a program that draws each row itself (Claude Code, vim) gives one line for each row.

## Tests

`src/client/select.rs`: 1. `ends_and_kinds`: start above, below, left and right of the end; one cell; wide characters at each edge; a block that touches only the second cell of one. 2. `text_of_rows` with rows from the pinned `vt100`: `""` and `" "` at the end and in the middle, a line of three wrapped rows, a full row with a real newline, an empty line in the middle, a block over wrapped rows, the wide character of the limit, a hidden character and a cell of 17 bytes. 3. `one_line`: indent, empty lines, a wrapped line, only blanks.
`src/client/session.rs`: 4. `selection_follows_the_moves`: each kind over more than one picture, wheel, the same and the other key. 5. `selection_keys_keep_their_order`: `g v G` in one batch, and with an answer that comes late. 6. `escape_removes_the_selection_first`: set, waiting behind a picture, before the first picture, nothing selected; `q`. 7. `wrap_marks_are_kept`, in an answer of several parts too.
`src/client/widget.rs`: 8. `draw_selection`: both kinds, a reversed cell, the cursor on a selected and on a selected reversed cell, a wide character, a selection that starts above the picture; the other pane is unchanged; the status row at each width.

**Red on pre-fix:** all. These change: the three widget tests that expect `hjkl` (`src/client/widget.rs:494`, `:512`, `:547`) and `copy_mode_keeps_all_keys` (`v` and `V` have a meaning now; the proof that the program gets nothing stays, also before the first picture).

## Mutants (Claude)

M1 the end cell left out → 1. M2 ends not ordered → 1. M3 a block treated as text → 1, 8. M4 a wide character cut → 1. M5 a newline inside a wrapped line → 2. M6 a real space at the end of a wrapped row lost → 2. M7 a wrap guessed from a full row → 2. M8 raw cell text taken → 2. M9 indent kept in one line → 3. M10 `v` jumps over waiting moves → 5. M11 `Esc` waits in the queue, or ends the mode at once → 6. M12 a waiting `v` works after `Esc` → 6. M13 marks lost in the second part → 7. M14 the cursor hides the selection, or a reversed cell stays reversed → 8.

## Files

| File | Change |
|---|---|
| `src/client/select.rs` (new), `src/client/mod.rs` | items 1, 3, 5, 6, tests 1 to 3 |
| `src/client/session.rs` | items 2, 7 to 10, tests 4 to 7 |
| `src/client/widget.rs` | item 4, test 8 |

## Contract readers

- `wrapped` in `scroll` frames: writer `send_scroll` (`src/server/session.rs`), unchanged; first reader here.
- `safe_cell`: readers `render_pane` and now `select.rs`; not changed.

## What NOT to do

- No `y`, no `Enter`, no `Y`, no clipboard, no request for other rows: that is B2b-2. No README and no CHANGELOG line here.
- No server change, no new dependency, no `unsafe`, no mouse selection.
- Do not touch the running t-rex server of the operator.

## Acceptance

```yaml
must:
  - id: SE-M1
    text: The user selects running text or a block with the keyboard, also over more than one screen, sees exactly what is selected, and the text taken from it is what the pane shows.
must_not:
  - id: SE-N1
    text: Hidden text is taken, or a key of copy mode reaches the program.
evidence:
  - id: SE-E1
    proves: [SE-M1, SE-N1]
    mode: offline
    intent: Tests select text and blocks with v and V, also over many screens. The marked cells and the text are compared letter by letter. Hidden characters are left out, and the program in the pane gets no key.
interface:
  - "t-rex attach: copy mode keys v and V"
```
