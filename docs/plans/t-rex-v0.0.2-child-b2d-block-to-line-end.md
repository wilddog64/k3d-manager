# t-rex v0.0.2 child B2d: a block that goes to the end of each line

**Status:** LANDED t-rex `ac29e38`, 2026-12-24; BE-E1 passed offline, BE-E2 passed live 2026-12-24 (operator). The approved text is in the private t-rex repository, `docs/plans/v0.0.2-b2d-block-to-line-end.md`
**Asked by:** operator, 2026-12-24, after the live test of the vim keys: "I suggest $ can extend to all lines"
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md); builds on [B2c](t-rex-v0.0.2-child-b2c-vim-keys.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, after [E1](t-rex-v0.0.2-child-e1-reload-window.md)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low

## Facts

- `$` and End set `at_end` in the copy cursor (`src/client/session.rs:95`, `:179`). While it is set, up and down go to the end of each line. Each move that is not up or down clears it.
- A block goes from the smaller to the larger of its two columns (`columns`, `src/client/select.rs`). So `Ctrl+V`, `G`, `$` ends at the length of the last line and cuts all longer lines.
- vim: `Ctrl+V` and `$` go to the end of each line of the block, whatever its length.

## Change

1. `Selection` gets `to_end: bool`. It is true only for a block while `at_end` is set.
2. With `to_end`, a block goes in each line from the column of its start (where `Ctrl+V` was pressed) to the end of that line. Drawing and copying use the same columns, as today.
3. A move that clears `at_end` (`h`, `l`, `0`, `^`) gives back the normal block. `v` and `V` do not change.
4. README and CHANGELOG, one line each.

## What NOT to Do

- No change in `src/server/` and no new message. No change for a block without `$`.

## Files

| File | Change |
|---|---|
| `src/client/select.rs` | `to_end`, tests |
| `src/client/session.rs` | sets it, tests |
| `tests/attach.rs` | one more step in `copy_in_a_real_terminal` |
| `README.md`, `CHANGELOG.md` | text |

## Tests

1. `a_block_to_the_line_end`: lines of 12, 18 and 20 characters, start column 0 and 5: each line is whole from the start column, also if the last line is the shortest, and if the cursor line ends left of the start column.
2. `other_moves_end_the_wide_block`: `$` then `j` and `k` keep it; `h`, `l`, `0` end it; `$` again brings it back; with `v` and `V` nothing changes.
3. `the_wide_block_is_drawn_as_it_is_copied`: the drawn cells with a character are the copied ones, also with a wide character at the right edge.
4. `copy_in_a_real_terminal`: `Ctrl+V`, up, `$`, `y` gives both lines whole at the outer terminal.

Red on the base: 1, 2, 3 and the new part of 4.

## Acceptance

```yaml
must:
  - id: BE-M1
    text: Ctrl+V and $ copy each line of the block up to its own end.
must_not:
  - id: BE-N1
    text: A block without $ changes its size or its text.
evidence:
  - id: BE-E1
    proves: [BE-M1, BE-N1]
    mode: offline
    intent: Tests select lines of different length with Ctrl+V and $. Each line must come whole. A block without $ must stay as it is today.
    command: cargo test
  - id: BE-E2
    proves: [BE-M1]
    mode: live
    intent: You select your three start lines with Ctrl+V and $, and copy them. The paste on the m2 has "load gh completion" and "source yq completion" whole.
interface:
  - "copy mode: Ctrl+V, then $"
```
