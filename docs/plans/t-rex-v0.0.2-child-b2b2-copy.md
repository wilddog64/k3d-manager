# t-rex v0.0.2 child B2b-2: copy the selection to the clipboard

**Status:** VERIFIED, 2026-12-24, t-rex `6aa16ee`: SC-E1 passed offline, SC-E2 passed live (operator). Was SPEC rev 2, 2026-12-24 (Claude), after Astra's blind review of rev 1 (one spec then; [`review`](../reviews/2026-12-24-trex-b2b-astra.md), 16 findings, all in); at Luna as `trex-b2b2-luna`
**Intent approved:** operator, 2026-12-24
**Approval words:** "approved" (to "Do you approve these three checks, so that Luna can build select and copy in t-rex?", SC-E1 and SC-E2)
**Asked by:** operator, 2026-12-21 ("probably can allow y, and enter to copy text"; "the copy text should hav an option to remove or keep newline") and 2026-12-24 ("sure", the five parts)
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), child B2, part 2 of 5, second half
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `87029b3`, which has [B2b-1](t-rex-v0.0.2-child-b2b1-select.md)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** medium (it writes to the clipboard of the outer terminal)

## Facts

- The server answers `scroll_rows` with a full picture and limits `from_bottom` to `len` (`src/server/session.rs:1978-2019`). So two pictures can overlap.
- `scroll_frame` puts the parts of an answer together, replaces the picture after the last one and checks the 2 seconds in copy mode (`too_late`).
- `send_steps` (`src/client/attach.rs`) runs in the thread that draws, never during a draw. `Step` derives `Debug`.
- Proof, 2026-12-24: `ESC ] 52 ; c ; base64 BEL` from the m4 over ssh fills the clipboard of the m2 (iTerm2 3.7.10, access allowed). Short text only; a long one is part of SC-E2.
- No terminal says if it took the text. So t-rex can say "sent", not "copied".
- `base64` is in `Cargo.lock` through `termwiz` only; it is not a direct dependency.

## Change

1. **`y` or `Enter`** copies with line breaks, **`Y`** as one line. They go through the queue of moves. If the queue is full, its last place is kept for them, so a copy key is never lost behind moves. Without a selection: `nothing selected, press v first`, and the mode stays.
2. **Rows outside the picture** are fetched with `scroll_rows`, one request at a time, from the first selected line to the last. Pictures may overlap, but each selected line is used exactly once, and the `wrapped` mark counts across pictures. If the whole selection is in the picture, there is no request.
3. The view knows what the next answer is for: the picture, the copy, or nothing. An answer for the copy never changes the picture or the cursor. Its `from_bottom` must be the one that was asked for, else the copy ends with `copy mode: no answer`.
4. **While rows are fetched** the status row says `copying`. Keys, wheel and pastes do nothing, but: `Esc` stops the copy and removes the selection, the mode stays, and the answer that is still on its way is thrown away; `q` ends the mode; the prefix works as in part 1.
5. If the mode ends in any way, or an answer comes too late (checked before its last part is used), the copy ends and nothing is sent.
6. `Esc` also drops a copy key that still waits in the queue (rule 8 of B2b-1).
7. **Result.** Empty: `nothing to copy`. More than 1 MiB of text: `too much text to copy`, found while the rows come in, not at the end. In both cases nothing is sent, and the mode and the selection stay. Else a `Step::Copy`, and the mode ends.
8. **The rest of the same input message is dropped** after a copy key was carried out, keys and pastes. So `y Enter` in one message never sends `Enter` to the shell, with and without a fetch.
9. New `src/client/clipboard.rs`: base64 by a small function of our own, and one function that writes the whole code `ESC ] 52 ; c ; base64 BEL` with `write_all` and `flush` to a given writer. `attach` calls it with stdout. The notice comes after it: `sent 1 line to the clipboard`, `sent 12 lines to the clipboard`, or `could not write to the terminal`.
10. The text is in a type of its own whose `Debug` shows only its length. It goes to no file, log or notice.
11. The status row with a selection: `y copy, Y one line, Esc undo`, and the shorter texts.
12. README: the keys, the two known limits of B2b-1, and that the outer terminal must allow it (iTerm2: Settings, General, Selection, "Applications in terminal may access clipboard"). CHANGELOG: one line.

A program in a pane still cannot write to the clipboard: its OSC 52 stays dropped as today.

## Tests

`src/client/session.rs`: 1. `copy_uses_each_line_once`: height 5, selections of 7 and 23 lines, at the oldest line, in the middle and at the newest, both directions, a wrapped line across two pictures; the exact requests; the picture stays; a selection in the picture sends none; an empty scroll back and a full-screen program. 2. `stopped_copy_sends_nothing`: `Esc`, `q`, zoom, another focus, a new size, an exited pane, a new view, between two parts and between two requests; a late answer after each; the last part exactly at the limit; an answer for other lines. After `Esc` the next move works. 3. `copy_keys_wait_for_the_moves`: `G y Esc`, also before the first picture: nothing is sent; `g v G y`, and `Enter` and `Y`; 256 moves and `y`. 4. `rest_of_the_message_is_dropped`: `y Enter` and `y` with a paste in one message, with and without a fetch: the program gets nothing; the next message goes to it. 5. `nothing_works_during_a_copy`: keys, wheel, a paste, prefix and a paste; a terminal resize that leaves the pane as it is does not stop it. 6. `copy_says_what_happened`: no selection, only blanks, exactly 1 MiB, one byte more, 1 line, 12 lines, `Y`.
`src/client/clipboard.rs`: 7. `base64_of_known_text`: the values of RFC 4648 and Chinese text. 8. `writes_the_whole_code`: a writer that takes 3 bytes at a time, a writer that fails; `Debug` of the step does not show the text.
`tests/attach.rs`: 9. `copy_in_a_real_terminal`: a shell prints 100 lines, one longer than the pane; `prefix ] g v G y`: exactly one OSC 52 code, the decoded text has the long line whole, `COPY MODE` goes away without `Esc`, and the next letter reaches the shell. The test that OSC 52 of a program does not reach the terminal stays green.

**Red on pre-fix:** 1 to 9. `copy_mode_keeps_all_keys` changes for `y`, `Y` and `Enter` only; the program still gets nothing.

## Mutants (Claude)

M1 a line used twice or left out at a page border → 1. M2 the picture changes during the copy → 1. M3 the mark is lost between pictures → 1. M4 a stopped copy still sends → 2. M5 the last part is used before the time check → 2. M6 a late answer replaces the picture after `Esc` → 2. M7 the wrong lines are accepted → 2. M8 `y` jumps over moves, or `Esc` leaves it waiting → 3. M9 a full queue loses `y` → 3. M10 `Enter` after `y` reaches the shell → 4. M11 the wheel moves the cursor during a copy → 5. M12 no limit, or a limit that is off by one → 6. M13 wrong padding → 7. M14 `write` in place of `write_all`, or `sent` after an error → 8. M15 the text in `Debug` → 8. M16 the mode stays on → 9.

## Files

| File | Change |
|---|---|
| `src/client/session.rs` | items 1 to 8, 10, 11, tests 1 to 6 |
| `src/client/clipboard.rs` (new), `src/client/mod.rs` | items 9, 10, tests 7, 8 |
| `src/client/attach.rs` | item 9: `Step::Copy` |
| `src/client/widget.rs` | status row texts in the existing tests |
| `tests/attach.rs` | test 9 |
| `README.md`, `CHANGELOG.md` | item 12 |

## Contract readers

- `scroll_rows`: writers `scroll`, `run_moves` and now the copy; the reader in the server is unchanged.
- `Step`: writer `Session`; reader `send_steps` only (tests aside).

## What NOT to do

- No server change, no new dependency, no `unsafe`, no other program (`pbcopy`, `clip-copy`), no reading of the clipboard.
- No mouse selection (part 3), no word moves, no search (parts 4 and 5).
- Do not touch the running t-rex server of the operator. Tests never use the real clipboard.

## Acceptance

```yaml
must:
  - id: SC-M1
    text: The outer terminal gets exactly the selected text, with line breaks or as one line, also for a selection over many screens.
  - id: SC-M2
    text: A line that the terminal wrapped is copied as one line, except at a wide character that did not fit (known limit).
must_not:
  - id: SC-N1
    text: A copy that was stopped, that is empty or that is too large sends something to the clipboard.
  - id: SC-N2
    text: A key of copy mode, or the rest of its input message, reaches the program; or a program in a pane writes to the clipboard.
evidence:
  - id: SC-E1
    proves: [SC-M1, SC-M2, SC-N1, SC-N2]
    mode: offline
    intent: Tests copy selections over many screens and compare the sent text letter by letter. Long lines stay whole, a stopped copy sends nothing, and an Enter right after y does not reach the shell.
  - id: SC-E2
    proves: [SC-M1, SC-M2]
    mode: live
    intent: You select a few lines in t-rex over ssh, press y, and paste them into another app on the m2. Then you copy all kept lines of a shell pane the same way.
interface:
  - "t-rex attach: copy mode keys y, Enter and Y"
```
