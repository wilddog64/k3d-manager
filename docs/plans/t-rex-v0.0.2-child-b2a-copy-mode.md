# t-rex v0.0.2 child B2a: copy mode, part 1 of 5: start, move, end

**Status:** SPEC rev 1, 2026-12-24 (Claude); not reviewed, not dispatched
**Asked by:** operator, 2026-12-21 and 2026-12-22: "copy & paste functions: ctrl-a + ] to start copy mode"; "the copy mode as ctrl+a ]"; accepted mock-up `docs/assets/2026-12-21-trex-copy-windows-zoom-mockup.html`; five parts (operator, 2026-12-24, "sure")
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), child B2
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `d0a5457`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** medium (no key may reach a program in this mode; one server change)

## Facts (t-rex at `d0a5457`)

- Scroll back works on a frozen copy that the server keeps for each client: `scroll_open` (`wheel` or `from_bottom`), `scroll_rows`, `scroll_close`; the answers are `scroll` frames or `scroll_end` with `why` (`src/server/session.rs`, `scroll_decide`, `send_scroll`).
- `scroll_decide` refuses a full-screen program ("alternate") and a pane without older lines ("empty"). Copy mode must work in both.
- The client closes its view when it comes to the newest line (`Session::scroll`, `target == 0`), and `check_view` closes it when the focus or the size changes. With `focus_follows_mouse` a mouse move into another pane changes the focus.
- `vt100` 0.18.1 has `Screen::row_wrapped`; the server does not send it. Part 2 (copy) needs it. It is sent from this part on, so that the parts 1 to 3 need one new server only.
- The server names what it can do in `features` (`Session::set_features` reads `scroll`).
- A running server keeps the old code until all its panes are closed.

## Change

1. **Server.** `scroll_open` takes `"copy": true` with `from_bottom` (0 is allowed): then a full-screen program and an empty scroll back are not refused; "pane exited" stays. `copy` with `wheel`, or a value that is not a boolean, is malformed. Each row of a `scroll` frame gets `"wrapped": true` if the line goes on in the next row, else no field. The first frame of an answer to `copy` has `cursor` `[row, column]` of the program. New feature word: `copy`.
2. **Start.** Prefix, then `]`: copy mode in the focused pane. The cursor starts at the program's cursor. Older lines that are open are replaced. Without the feature word: notice `copy mode needs a new t-rex server`, and nothing is sent.
3. **Position.** The cursor is a line, counted from the oldest one, and a column. The shown part follows it: it moves only as far as needed to keep the cursor visible. One request at a time, as today; after an answer the wanted part is worked out again from the cursor.
4. **Keys**, without the prefix:

| Keys | Move |
|---|---|
| `h` `j` `k` `l`, arrows | one cell or line |
| `0`, `Home`; `$`, `End` | start of the row; last character that is not a space. After `$`, `j` and `k` stay at the ends until a move to the side |
| `g`; `G` | oldest line; newest line |
| `Ctrl+U`, `Ctrl+D`; `PgUp`, `PgDn` | half a page; a page |
| `Esc`, `q` | end; the pane shows the present again |

   A move stops at the edges. On a wide character the cursor stands on its first cell. Every other key and a paste do nothing and reach no program. The prefix works as always: a move to another pane, a split, zoom, close or size mode ends copy mode first; prefix, `]` in copy mode does nothing.
5. **Mouse.** The wheel moves the cursor 3 lines. Moves of the mouse do not change the focus in copy mode. A click in another pane ends copy mode and gives that pane the focus; other mouse events in the panes go nowhere. A border drag ends copy mode.
6. **Seen.** The frame of the pane is yellow, with ` COPY MODE  line 5 of 60 ` at the top right. Without a frame (one pane, zoom, narrow) the status row shows `copy mode  line 5 of 60`. If the text does not fit, only `COPY MODE`. The terminal cursor stands on the copy cursor. The status row shows `copy: hjkl move, Esc ends`.
7. **Ends by itself:** the pane exits or changes its size, `scroll_end` comes, no answer in 2 seconds (`copy mode: no answer`), the terminal changes its size, detach.
8. README: a paragraph; CHANGELOG: a line.

## Tests

Server (`src/server/session.rs`):
1. `copy_opens_what_scroll_refuses`: a full-screen program and an empty scroll back answer with rows, `len` and `cursor`; without `copy` both are refused as today; an exited pane is refused with `copy` too; the malformed forms.
2. `rows_say_if_they_go_on`: a line longer than the pane has `wrapped` on each of its rows but the last; a full row that ends with a real newline has none.

Client (`src/client/session.rs`):
3. `copy_mode_starts_at_the_cursor`: the exact message; the cursor is the program's; older lines that are open are closed first.
4. `copy_moves`: each key of the table from the middle, and at each edge; exact cursor and exact requests; wide characters; `$` over lines of different length.
5. `the_shown_part_follows`: many `k` in one batch give one request, and after its answer one more to the last place; an old answer changes nothing; a move inside the shown part sends nothing.
6. `copy_mode_keeps_all_keys`: each letter, `Ctrl+C`, `Enter`, `Tab`, function keys and a paste send no `input`; after `Esc` the next key does.
7. `the_mouse_in_copy_mode`: wheel, move into another pane, click there, click in the pane, border drag.
8. `copy_mode_ends_by_itself`: each case of part 7, and each prefix command of part 4.
9. `copy_needs_the_feature`: notice, nothing sent.

Drawing (`src/client/widget.rs`):
10. `draw_copy_mode`: frame, text and terminal cursor with two panes, one pane, zoom and a narrow pane; all other cells as in the frozen picture.

Real t-rex (`tests/attach.rs`):
11. `copy_mode_in_a_full_screen_program`: a program in the alternate screen draws and counts the bytes it gets; prefix `]`, `k`, `g`, `x`; the frame says `COPY MODE`; the program got nothing; after `Esc` it gets a key. Then a shell with 100 lines: `g` shows the first line.

**Red on pre-fix:** 1 to 5, 7, 9 to 11. Tests 6 and 8 have a control: the same keys without copy mode reach the program.

## Mutants (Claude)

M1 "alternate" still refused with `copy` → 1, 11. M2 "empty" still refused → 1. M3 `wrapped` on the last row too → 2. M4 `wrapped` missing → 2. M5 start at column 0 → 3. M6 each edge check missing → 4. M7 `$` forgets the end after `j` → 4. M8 a request for each key → 5. M9 the wanted place is not worked out again after the answer → 5. M10 unknown keys go to the program → 6. M11 a paste goes to the program → 6. M12 hover changes the focus → 7. M13 a click in another pane does nothing → 7. M14 to M18 one end of part 7 missing, each → 8. M19 no feature check → 9. M20 no yellow frame, no text without a frame → 10.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | part 1, tests 1 and 2 |
| `src/client/keys.rs` | prefix `]` |
| `src/client/session.rs` | parts 2 to 5 and 7, tests 3 to 9 |
| `src/client/widget.rs` | part 6, test 10 |
| `tests/attach.rs` | test 11 |
| `README.md`, `CHANGELOG.md` | part 8 |

## Contract readers

- `scroll_open`, `scroll`: writer of the new fields is `src/client/session.rs` (`copy`) and `src/server/session.rs` (`wrapped`, `cursor`, feature word); readers are the same two files. An old client ignores the new fields; a new client asks an old server for nothing.

## What NOT to do

- No selection, no copy, no clipboard code, no search, no word moves: parts 2 to 5.
- No change to the wheel and `PgUp` outside copy mode, no new setting, no new dependency, no `unsafe`.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Known limits

- The operator's server must be started again once for this part: all panes are closed for it.
- The picture is frozen: new output shows after the end of copy mode.

## Acceptance

```yaml
must:
  - id: CM-M1
    text: Prefix, then ] starts copy mode in a shell and in a full-screen program, the keys move a visible cursor through all kept lines, and Esc ends it.
must_not:
  - id: CM-N1
    text: A key or a paste in copy mode reaches a program, or a mouse move alone ends copy mode.
evidence:
  - id: CM-E1
    proves: [CM-M1, CM-N1]
    mode: offline
    intent: Tests start copy mode in a shell and in a full-screen program, press every key and move the mouse. The cursor moves, and the program gets none of it.
  - id: CM-E2
    proves: [CM-M1]
    mode: live
    intent: You press Ctrl+A, then ] in a Claude Code pane and in a shell pane. The frame becomes yellow and says COPY MODE, h j k l move the cursor, and Esc brings the normal screen back.
interface:
  - "t-rex server and client: scroll_open with copy, scroll rows with wrapped"
```
