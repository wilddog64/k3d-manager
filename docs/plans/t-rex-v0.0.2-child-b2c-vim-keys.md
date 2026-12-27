# t-rex v0.0.2 child B2c: copy mode keys as in vim, and Ctrl+C ends each mode

**Status:** LANDED, 2026-12-24, t-rex `a8ef07c`; VK-E1 passed offline (538 tests, 9 of 9 breakages caught); VK-E2 (live, operator): passed 2026-12-24 (`v`, `V`, Ctrl+V, copy, Ctrl+C in both modes). Code by Luna, new tests by Claude
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (to "Do you approve these four checks, so that Luna can build the new keys and the window reload in t-rex?", VK-E1, VK-E2, RL-E1, RL-E2)
**Asked by:** operator, 2026-12-24, during the live check of copy: "can we use ctrl+c to cancel any pending mode (borrow from (n)vim)"; "v V has same behavior"; "type v and enter does not cancel the copy mode". "yes" to the four repairs for v0.0.2.
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), child B2, after part 2. The fourth repair (line ends) has its own spec: [bug](../bugs/2026-12-24-trex-narrower-pane-loses-line-ends.md).
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `6aa16ee`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low (client only; no change of the protocol, the server or the clipboard code)

## Facts (read in `6aa16ee`)

- `V` starts a block (`src/client/session.rs:154`). In vim and tmux `V` takes whole lines and `Ctrl+V` a block.
- `CopyMove::of` knows only `u` and `d` with Ctrl (`:127`). `Ctrl+C` does nothing in copy mode and in size mode, and the program does not see it.
- `finish_copy` says "nothing to copy" and stays in the mode if the text has only blanks (`:1223`). Without a selection it says "nothing selected, press v first" and stays (`:1139`).
- After the prefix, `Ctrl+C` already does nothing and ends the wait (`src/client/keys.rs:198`). A question already takes each key but `y` and `a` as no (`session.rs:676`). Both only need a test.
- The server is not part of this change: detach and attach is enough to get it.

## Change

1. `select.rs`: a third kind `Line`: each row from the first to the last line with all its columns, from both directions. The text is made as for `Text`, so wrapped rows are joined.
2. `v` = `Text`, `V` = `Line`, `Ctrl+V` = `Block`. As today, the same key again removes the selection, and another one changes the kind and keeps the start. The drawing of a line selection covers the full width of the pane.
3. `y`, `Enter` and `Y` end copy mode also with only blanks selected or without a selection. The notice "nothing to copy" (with blanks) or "nothing selected" (without a selection) shows after the end, and nothing goes to the clipboard. "too much text to copy" stays in the mode as today, so that the selection can be made smaller.
4. `Ctrl+C` in copy mode ends it at once: with a selection, with moves that wait, before the first picture, and while a copy still collects lines. Nothing goes to the clipboard, and no late answer opens the mode again or copies.
5. `Ctrl+C` in size mode ends it. The sizes stay as they are, as with `Esc`.
6. The bottom line: without a selection `v text, V lines, ^V block, ^C ends`; with one `y copy, Y one line, Esc undo, ^C ends`. If the width does not fit, the texts of today without `^C ends` or the shorter forms are used.
7. README: the copy mode and size mode paragraphs. CHANGELOG: one line for the keys, one for `Ctrl+C`.

## What NOT to Do

- `Ctrl+C` in a pane without a mode, and with older lines shown by the wheel or `PgUp`, goes to the program as today.
- `Esc` and `q` keep their meaning. No other key changes.
- No change in `src/server/`, `src/protocol.rs`, `src/client/clipboard.rs`, `Cargo.toml`, `Cargo.lock`.

## Files

| File | Change |
|---|---|
| `src/client/select.rs` | kind `Line`, tests |
| `src/client/session.rs` | keys, end of the mode, bottom line, tests |
| `src/client/widget.rs` | drawing if needed, tests of the bottom line |
| `src/client/keys.rs` | tests only |
| `tests/attach.rs` | one end to end test |
| `README.md`, `CHANGELOG.md` | text |

## Tests (each new one red on `6aa16ee`, except those marked "stays")

1. `line_selection_takes_whole_rows`: down, up, one row, a wrapped line, wide characters at the edge, an empty row.
2. `selection_keys_as_in_vim`: `v`, `V`, `Ctrl+V`, each change between them, the same key twice; `g V G y` typed at once gives all lines.
3. `copy_keys_always_end_the_mode`: `y`, `Enter`, `Y`, each with blanks only and without a selection: mode over, notice there, no clipboard step. Control: with text, one clipboard step. Too much text: the mode stays.
4. `ctrl_c_ends_copy_mode`: no selection, each kind, waiting moves, before the first picture, during a copy (then the late answer comes): mode over, no clipboard step, no byte to the program. The next `Ctrl+C` reaches the program (control).
5. `ctrl_c_ends_size_mode`: mode over, sizes unchanged, no byte to the program; the next one reaches it.
6. `ctrl_c_cancels_prefix_and_question` (stays): nothing closes, no byte to the program.
7. `ctrl_c_goes_to_the_program_without_a_mode` (stays): plain pane, and a view opened with the wheel.
8. Bottom line: both new texts, and the shorter ones on narrow windows.
9. `tests/attach.rs`: a real shell; copy mode, `Ctrl+C`, then a typed command runs, which proves that the shell got no `Ctrl+C` and all later keys.

The tests at `src/client/session.rs:3498`, `:3508` and `:3515` expect that the mode stays; they change to its end and the new notices. Existing tests that use `V` for a block change to `Ctrl+V`: `selection_follows_the_moves` and each one found by `grep -n "Char('V')" src/client/session.rs`.

## Acceptance

```yaml
must:
  - id: VK-M1
    text: V selects whole lines and Ctrl+V a block. y, Enter and Y always end copy mode unless the text is too long.
  - id: VK-M2
    text: Ctrl+C ends copy mode and size mode at once.
must_not:
  - id: VK-N1
    text: The program in the pane gets the Ctrl+C that ended a mode, or a Ctrl+C without a mode no longer reaches it.
  - id: VK-N2
    text: Something reaches the clipboard after Ctrl+C.
evidence:
  - id: VK-E1
    proves: [VK-M1, VK-M2, VK-N1, VK-N2]
    mode: offline
    intent: Tests press the new keys in every mode of t-rex. They check that Ctrl+C leaves the mode, copies nothing and does not reach your program, and that it still stops a program when no mode is on.
    command: cargo test
  - id: VK-E2
    proves: [VK-M1, VK-M2]
    mode: live
    intent: You copy everything with g, V, G, y and a block with Ctrl+V. Then you leave copy mode and resize mode with Ctrl+C, and your shell stays as it was.
interface:
  - "t-rex attach: copy mode keys v, V, Ctrl+V, Ctrl+C; size mode key Ctrl+C"
```
