# t-rex v0.0.2 child B2a-2: copy mode, start, move, end

**Status:** LANDED, 2026-12-24, t-rex `1fe829e`, offline tested (CM-E1); CM-E2 open (operator, live, after a restart of the t-rex server). Was SPEC rev 2, 2026-12-24 (Claude), after Astra's blind review of rev 1 ([`review`](../reviews/2026-12-24-trex-b2a-astra.md): NOT READY, 12 blocking and 8 other findings, all in)
**Intent approved:** operator, 2026-12-24
**Approval words:** "approved" (to "Do you approve these three checks, so that Luna can start to build copy mode part 1 in t-rex?", CM-E1 and CM-E2)
**Asked by:** operator, 2026-12-21 and 2026-12-22: "copy & paste functions: ctrl-a + ] to start copy mode"; "the copy mode as ctrl+a ]"; accepted mock-up `docs/assets/2026-12-21-trex-copy-windows-zoom-mockup.html`; five parts (operator, 2026-12-24, "sure")
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), child B2, part 1 of 5
**Depends on:** [`t-rex-v0.0.2-child-b2a1-copy-mode-server.md`](t-rex-v0.0.2-child-b2a1-copy-mode-server.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `0529fa3` (B2a-1 landed)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** medium (no key may reach a program in this mode)

## Facts (t-rex at `d0a5457`)

- `Session::view` (`struct View`) holds the older lines of one pane: number, size, frozen picture, parts of an answer, time of the request. `check_view` closes it when the focus or the size of its pane changes; `scroll` closes it at the newest line.
- While the first picture is awaited, keys and pastes go to the program (`view_key`).
- Prefix twice and prefix with `Ctrl+H/J/K/L` send bytes to the program (`src/client/keys.rs`, `Keys::next`). The prefix can be `ctrl+u` (`src/settings.rs`).
- Hover runs before the view is looked at, and may give the focus to another pane (`Session::batch`, `give_focus`).
- `check_scroll_wait` runs after the queued answers, so an answer that is late can still be taken.
- The program's cursor can stand on the second cell of a wide character.

## Change

1. **One view, two kinds.** `View` gets a kind: the present scroll back, or copy with its own data. Copy mode is on exactly while a view of the kind copy exists: no second flag. Number, picture, parts, request time and `close_view` are shared.
2. **Start:** prefix, then `]`. It ends a button that a program holds, closes a view that is open or waits, with its steps, and opens a new view with a new number: `{"t":"scroll_open","pane":P,"view":N,"copy":true,"from_bottom":0}`. An answer or an error for an old number changes nothing. Notices instead of a start, with nothing sent and an open view left alone: `copy mode needs a new t-rex server` without the feature word `copy`; `wait for the new pane` while a split waits.
3. **All input belongs to copy mode from this key on**, also before the first picture and in the same batch.
4. **The cursor is always inside the picture that is shown.** The answer brings the picture and the cursor together when its last part is there; `cursor` of part 0 counts once, for the first picture. A move to a line outside the picture asks for the least shift that shows it; until the answer is there, the old picture and the old cursor stay. Keys that come meanwhile wait in a queue (at most 256; more are dropped). After an answer the queue goes on: all moves by lines up to the first move to the side are added up and need one request at most.
5. **Lines:** with `L` = `len`, `B` = `from_bottom` and picture row `r` from 0, the line is `L - B + r + 1` of `L + H`, `H` rows in the picture. `B` = 0 does not end copy mode.
6. **Keys:**

| Keys | Move |
|---|---|
| `h` `l`, left, right | one character; not past the first and last cell of the row |
| `j` `k`, down, up | one line |
| `0`, `Home`; `$`, `End` | first cell; last character that is not a space, in an empty row the first cell |
| `g`; `G` | oldest line; newest line |
| `Ctrl+U`, `Ctrl+D`; `PgUp`, `PgDn` | half a page (`H / 2`, at least 1); a page (`H - 1`, at least 1) |
| `Esc`, `q` | end, at once, also with a queue |

   A move by lines keeps the wanted column; after `$` it goes to the end of each new line, until a move to the side. On a wide character the cursor stands on its first cell, and `l` goes to the character after it. Each other key, also `Ctrl+H/J/K/L`, and a paste do nothing.
7. **The prefix comes before all moves**, also if it is `ctrl+u`. After it: split, move to a pane, zoom, close, close all, size mode and detach end copy mode and then do their work. Everything else after it (the prefix again, `Ctrl+H/J/K/L`, `]`, `PgUp`, a key without a command) does nothing, and copy mode stays.
8. **Mouse:** looked at before hover and before programs. The wheel is 3 moves by lines for each step. A left press in another pane ends copy mode and gives that pane the focus, with `focus_follows_mouse` on or off; that press reaches no program. A left press on a border starts a border drag, and the first new size ends copy mode. All other mouse events do nothing.
9. **Seen:** in a pane with a frame, the frame is yellow and has ` COPY MODE  line 5 of 60 ` at its top right; if that is too long ` COPY MODE `, else no text. The status row has `copy: line 5 of 60  hjkl move, Esc ends`, then the same without the help, then `copy`, whichever fits first; a notice goes before the help. The terminal cursor is visible on the copy cursor, also if the program hides its own. Before the first picture the live lines stay, with the yellow frame and no line numbers.
10. **Ends by itself:** the pane exits or gets another size, the focus moves, `scroll_end` or an error for this view comes, or an answer is not complete 2 seconds after its request: also a last part that is taken later than that ends it, with the notice `copy mode: no answer`. A terminal resize that leaves the pane its size does not end it.
11. README: a paragraph; CHANGELOG: a line.

## Tests

`src/client/session.rs`:
1. `copy_mode_starts_at_the_cursor`: the exact message; an answer in three parts; the cursor of part 0 is used, also on the second cell of a wide character; nothing is shown before the last part; a second answer does not set it again.
2. `copy_mode_replaces_older_lines`: an open view and a waiting wheel view with steps: closed first; late `scroll`, `scroll_end` with `alternate` and error frames of the old number send nothing and change nothing.
3. `copy_mode_does_not_start`: no feature word, a waiting split; an open view stays.
4. `copy_moves`: each key of the table from the middle and at each edge, with older lines, without, and in a full-screen program; empty rows, wide characters, rows of different length after `$`; line numbers with 0 and 2,000 older lines.
5. `moves_wait_for_the_picture`: 30 `k` in one batch: one request, the old cursor stays, after the answer one request for the rest; `$`, `k` out of the picture, `h`: the right cell after the answer; a turn back while waiting; the 257th key is dropped; `Esc` while waiting; `B` = 0 again keeps the mode.
6. `copy_mode_keeps_all_keys`: before the first picture in the same batch and in the next, and after it: letters, `Enter`, `Tab`, `Ctrl+C`, `Ctrl+H/J/K/L`, function keys, a paste, prefix twice, prefix with `Ctrl+J`, prefix with `PgUp`: no `input`, no change of the focus. Control: the same without copy mode sends them. After `Esc` a key is sent.
7. `prefix_in_copy_mode`: each command of item 7 closes the view first, then does its work; prefix `ctrl+u`.
8. `the_mouse_in_copy_mode`: wheel; a move into another pane; a press there with hover on and off, in a program that asks for the mouse: focus, no `input`; a press and a drag inside; right button; border drag; a button that a program held before the start gets its release.
9. `copy_mode_ends_by_itself`: each case of item 10, with one last part at 1.9 s and one at 2.1 s; the resize that changes nothing for the pane.

`src/client/widget.rs`:
10. `draw_copy_mode`: two panes, one pane, zoom, narrow, one row high: frame, texts, terminal cursor with a program that hides its own; before the first picture; while an answer is awaited.

`tests/attach.rs`:
11. `copy_mode_in_a_real_terminal`: two panes; a program in the alternate screen counts its bytes; prefix `]`, `k`, `x`, a paste: `COPY MODE` in the frame, 0 bytes; after `Esc` one key is 1 byte. Then a shell with 100 lines: `g` shows the first one.

**Red on pre-fix:** 1, 3 to 5, 7 to 11. Tests 2 and 6 have their controls. All tests of the present scroll back stay as they are.

## Mutants (Claude)

M1 the cursor of part 0 is lost; is set by each answer → 1. M2 keys before the first picture go to the program → 6. M3 a waiting paste goes → 6. M4 old wheel steps are sent again → 2. M5 an old error ends the new view → 2. M6 start without the feature word, or with a waiting split → 3. M7 each edge check missing → 4. M8 `$` is forgotten after `j` → 4. M9 `l` stops at a wide character → 4. M10 the line number off by one → 4. M11 the cursor moves before the picture is there → 5, 10. M12 one request for each key → 5. M13 the queue is lost after an answer; has no limit → 5. M14 `B` = 0 ends the mode → 5. M15 a move wins over the prefix → 7. M16 prefix twice sends → 6. M17 hover changes the focus → 8. M18 the press reaches the program; needs hover → 8. M19 a held button is not released → 8. M20 each end of item 10 missing, and the late last part accepted → 9. M21 ends at each terminal resize → 9. M22 the cursor hidden with the program's → 10. M23 no yellow; no status text → 10.

## Files

| File | Change |
|---|---|
| `src/client/keys.rs` | prefix `]` |
| `src/client/session.rs` | items 1 to 8 and 10, status text, tests 1 to 9 |
| `src/client/widget.rs` | item 9, test 10 |
| `tests/attach.rs` | test 11 |
| `README.md`, `CHANGELOG.md` | item 11 |

## Contract readers

- `scroll_open` with `copy`: writer `src/client/session.rs`, here; reader `src/server/session.rs`, from B2a-1. `cursor`: reader here. `wrapped`: no reader before part 2 of 5.
- `features`: reader `set_features`, looks for `copy` too.

## What NOT to do

- No selection, no copy, no clipboard code, no search, no word moves: parts 2 to 5.
- No server change, no change to the wheel and `PgUp` outside copy mode, no new setting, no new dependency, no `unsafe`.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Known limits

- The operator's t-rex server must be started again once: all panes are closed for that.
- The picture is frozen: new output shows after the end of copy mode.

## Acceptance

```yaml
must:
  - id: CM-M1
    text: Prefix, then ] starts copy mode in a shell and in a full-screen program, the keys move a visible cursor through all kept lines, and Esc ends it.
must_not:
  - id: CM-N1
    text: A key, a paste or a mouse event in copy mode reaches a program, or a mouse move alone ends copy mode.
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
  - "t-rex server: scroll_open with copy (B2a-1)"
```
