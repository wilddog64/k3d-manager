# t-rex v0.0.2 child B2a-1: copy mode, the server part

**Status:** LANDED, 2026-12-24, t-rex `0529fa3`, offline tested (CS-E1). Was SPEC rev 2, 2026-12-24 (Claude), after Astra's blind review of rev 1 (one spec then; [`review`](../reviews/2026-12-24-trex-b2a-astra.md), 20 findings, all in)
**Intent approved:** operator, 2026-12-24
**Approval words:** "approved" (to "Do you approve these three checks, so that Luna can start to build copy mode part 1 in t-rex?", CS-E1)
**Asked by:** operator, see [`t-rex-v0.0.2-child-b2a2-copy-mode-client.md`](t-rex-v0.0.2-child-b2a2-copy-mode-client.md)
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), child B2, part 1 of 5
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `d0a5457`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low (new fields only; the present scroll back stays as it is)

## Facts (t-rex at `d0a5457`)

- The greeting names what the server can do: exactly `["scroll"]` (`src/wire.rs:167`; asserted by `greeting_names_scroll`).
- `scroll_open` has `wheel` or `from_bottom` (`scroll_start`); `scroll_decide` refuses an exited pane, a full-screen program ("alternate") and a pane without older lines ("empty") (`src/server/session.rs`). A wheel turn in a full-screen program is sent to it as arrow keys.
- `send_scroll` sends the rows of a frozen copy, in several frames if they are large; the rows are in `part` 0 and later, `last` is true on the last one.
- `vt100` 0.18.1: `Screen::row_wrapped` reads the same rows as `cell` after `set_scrollback`. In a pane of one row the mark is never set. After the last column is printed, the cursor column can be equal to the width.

## Change

1. `src/wire.rs`: the greeting names `scroll` and `copy`.
2. `scroll_open` takes `"copy": true` together with `from_bottom` (0 is allowed). Then "alternate" and "empty" are not refused; "pane exited" and "unknown pane" stay. `copy` with `wheel`, and a `copy` that is not a boolean, are malformed. `"copy": false` is the same as no field.
3. The frame with `part` 0 of the answer to a copy open has `"cursor": [row, column]` of the program at that moment, with the column at most width - 1. Answers to `scroll_rows` have none.
4. Each row of a `scroll` frame gets `"wrapped": true` if the line goes on in the next row; else the field is absent.

Copy (part 2 of 5) needs the marks of item 4. They come now, so that parts 1 to 3 need one new server only.

## Tests

1. `greeting_names_scroll_and_copy` (in place of `greeting_names_scroll`).
2. `copy_opens_what_scroll_refuses`: a full-screen program and an empty scroll back answer with rows, `len` 0 and the cursor; without `copy`, and with `false`, both are refused as today; an exited pane is refused with `copy`; each malformed form. A copy open sends nothing to the program.
3. `copy_cursor_is_in_the_picture`: an exactly filled row gives width - 1; an answer in several frames has the cursor in `part` 0 only; the answer to `scroll_rows` has none.
4. `rows_say_if_they_go_on`: a line of three rows in the scroll back and one on the live screen: marked on each row but the last; a full row that ends with a real newline has no field.

**Red on pre-fix:** all four. All other scroll tests stay as they are and stay green.

## Mutants (Claude)

M1 "alternate" refused with `copy` → 2. M2 "empty" refused → 2. M3 `false` counts as true → 2. M4 `copy` with `wheel` accepted → 2. M5 the column not limited → 3. M6 the cursor on each part, on the last part only, and on `scroll_rows` → 3. M7 the mark on the last row too → 4. M8 marks only for live rows → 4. M9 `wrapped: false` is written → 4.

## Files

| File | Change |
|---|---|
| `src/wire.rs` | item 1, test 1 |
| `src/server/session.rs` | items 2 to 4, tests 2 to 4 |

## Contract readers

- `features`: writer `src/wire.rs`; reader `src/client/session.rs`, `set_features`, looks for `scroll` only and ignores other words. No change here.
- `scroll` frames: writer `send_scroll`; reader `src/client/session.rs`, `scroll_frame`, ignores new fields. `scroll_open`: writer `Session::open_view`, not changed here.

## What NOT to do

- No client change, no README line (nothing to see yet), no new dependency, no `unsafe`, no change to the wheel.
- Do not touch the running t-rex server of the operator. Tests use their own socket folder.

## Acceptance

```yaml
must:
  - id: CS-M1
    text: The server gives a frozen picture with the cursor and the line marks for copy mode, in a shell and in a full-screen program.
must_not:
  - id: CS-N1
    text: Normal scroll back changes, or a copy request sends something to the program.
evidence:
  - id: CS-E1
    proves: [CS-M1, CS-N1]
    mode: offline
    intent: Tests ask the server for the picture of a shell and of a full-screen program. The picture, the cursor and the line marks are right, the program gets nothing, and the normal scroll back is as before.
interface:
  - "t-rex wire: feature copy, scroll_open copy, scroll cursor and wrapped"
```
