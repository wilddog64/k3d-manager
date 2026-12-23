# t-rex v0.0.2, child S2a: the server gives older lines from a frozen copy

**Status:** SPEC rev 2, 2026-12-23 (Claude), after Astra's review of rev 1 (NOT READY, 10 findings, all taken in; new design). Before review 2.
**Operator, 2026-12-23:** "I just want to be able to scroll up as right now it is hard to use mouse whell or anything"
**Parent:** [`t-rex-v0.0.2-child-s-scroll.md`](t-rex-v0.0.2-child-s-scroll.md); the client is [S2b](t-rex-v0.0.2-child-s2-scroll-back.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** medium (new protocol messages; the wheel can send arrow keys to a program)

## Goal

A client can open a view of a pane's older lines. The view is a copy, so nothing that happens in the pane changes it, and it changes nothing in the pane.

## Facts (t-rex at `06092aa`)

- The server keeps 2,000 old lines for each pane (`src/server/pty.rs:79`). No message reads them. An unknown message gets an `error` with no `re` (`src/server/session.rs:1827`).
- `vt100::Screen` 0.18.1 is `Clone`. Measured 2026-12-23 on the m4, debug build, 200 columns, 60 rows, 2,000 old lines: a copy takes 6 ms and about 13 MB (32 bytes for each cell). `set_scrollback` on the copy leaves the live screen alone.
  After `CSI 3 J`, a resize and `ESC[?1049h` in the live pane, the copy shows the same lines.
- `set_scrollback` on the live screen is not free of effects: it widens old rows and clears their wrap mark (vt100 `src/grid.rs:263-283`, `src/row.rs:129-140`). So this child never calls it on a live screen.
- In the alternate screen `scrollback_len()` is 0. Greeting: `src/wire.rs:138-190`.

## Change

1. **Greeting:** the server's `ok:true` reply gets `"features":["scroll"]`. The version stays 1. An old client ignores the field.
2. **`{"t":"scroll_open","pane":P,"view":V,"from_bottom":N,"wheel":W}`.** `V` is a number that the client chooses. `wheel` is optional: a number of steps from -20 to 20, not 0; positive is up. With `wheel`, `from_bottom` is not used. In one hold of the parser lock, decide:
   - The program asks for the mouse and `wheel` is given: do nothing. Reply `scroll_end`, `why` `mouse`.
   - Alternate screen: with `wheel`, put 3 arrow keys for each step into the pane's input queue, in its cursor key mode, as one entry and without waiting; if the queue is full, drop them. Reply `scroll_end`, `why` `alternate`. Without `wheel`, send no keys; same reply.
   - `wheel` is negative, or the pane has no old lines: reply `scroll_end`, `why` `empty`.
   - Else copy the screen. The position is 3 lines for each step, or `from_bottom`. Release the lock. Then answer as in 3.
3. **`{"t":"scroll_rows","view":V,"from_bottom":N}`** answers from the copy: frames `{"t":"scroll","pane","view","part","last","from_bottom","len","rows"}`, split as `screen` frames are. `from_bottom` is the position really used (0 to `len`).
4. **`{"t":"scroll_close","view":V}`** drops the copy, no reply. A `scroll_rows` for a view that is not open gets `scroll_end`, `why` `unknown view`.
5. **One copy for each connection.** A new `scroll_open` drops the copy before it, whatever its result. The end of the connection drops it. The end or a resize of the pane does not change it.
6. **Errors:** wrong or missing fields: `error` `malformed message` with `re`; unknown pane, ended pane: `scroll_end` with `why` `unknown pane` or `pane exited`. The connection goes on.
7. The parser lock is not held while cells are encoded or frames are sent. `generation`, `PaneSent` and `Base` are not touched.
8. **Docs:** `docs/ui-protocol.md`, `CHANGELOG.md` one line.

## Tests (each by this name, `src/server/session.rs` unless named)

1. `scroll_open_returns_older_rows`: 100 numbered lines; the exact rows, `from_bottom` and `len`; a too large position gives the oldest lines.
2. `scroll_copy_does_not_change`: open; then output, `CSI 3 J` and 100 new lines, a resize, the alternate screen; each time `scroll_rows` gives the same rows.
3. `scroll_leaves_the_live_pane_alone`: long wrapped lines, a wider pane, then open, rows, close: a clone of the live screen from before is equal in each old and visible row, with its wrap mark, position, cursor and modes. The next pushed `rows` frame has only the changed rows.
4. `scroll_wheel_is_decided_by_the_server`: a table: normal, normal without old lines, alternate in both cursor key modes, mouse asked, up and down. Exact bytes in the input queue: arrows only in the alternate screen, else none.
5. `scroll_wheel_after_the_program_left`: the pane goes to the alternate screen and back, no frame is read by the client, then `wheel` 1: no byte in the input queue.
6. `scroll_one_copy_for_each_connection`: a second open drops the first (`unknown view`); close and disconnect drop it (count of live copies is 0).
7. `scroll_errors_keep_the_connection`: each case of part 6, `wheel` 0, 21 and text, negative `from_bottom`; then a `list` still works.
8. `scroll_does_not_hold_the_parser_lock`: a client that does not read its socket: the pane's parser still takes output.
9. `scroll_many_parts`: 1,000 columns with colours: several parts, `last` once, all rows there.
10. `greeting_names_scroll` (`src/wire.rs`): the field is there; a client from `06092aa` (its check copied in the test) accepts it.

**Red on pre-fix:** all.

## Mutants (Claude, one at a time)

M1 `set_scrollback` on the live screen in place of the copy → 3. M2 the copy made again for each `scroll_rows` → 2. M3 arrows also in the normal screen → 4, 5. M4 the cursor key mode ignored → 4. M5 the mouse check removed → 4. M6 no clamp → 1. M7 the old copy kept → 6. M8 `why` missing → 7. M9 sending under the lock → 8. M10 `last` on each part → 9.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | parts 2 to 7, tests 1 to 9 |
| `src/wire.rs` | part 1, test 10 |
| `docs/ui-protocol.md`, `CHANGELOG.md` | part 8 |

## Contract readers

- Greeting `features`: writer `src/wire.rs:167`; reader S2b. `src/wire.rs:190` checks `proto`, version and `ok` only.
- `scroll_*`: new; reader and writer S2b. Only the attached client can ask, over the same socket with the same user check. The rule that an agent's screen read returns the visible screen only stays: such reads must not use these messages.
- Pane input queue: existing; the arrows use the same path as `input`.

## What NOT to do

- No client change. No change of the 2,000 lines. No version change, no new dependency, no `unsafe`.
- Do not call `set_scrollback` on a pane's live parser, also not for a moment.
- Do not write `claude` or `Command` in a file under `src/`. Do not touch the operator's running server.

## Acceptance

```yaml
must:
  - id: SS-M1
    text: The server returns any part of the 2,000 old lines from a copy that stays the same until it is closed.
must_not:
  - id: SS-N1
    text: Opening, reading or closing a view changes the live pane or what the server pushes.
  - id: SS-N2
    text: A wheel request puts bytes into a pane that is not in the alternate screen at that moment.
evidence:
  - id: SS-E1
    proves: [SS-M1, SS-N1, SS-N2]
    mode: offline
    intent: The computer runs the server with test panes. The tests read older lines while the pane prints, clears its screen and changes its size, and the lines stay the same. The live pane is the same as before. The wheel sends arrow keys only to a full-screen program such as less, and never to a shell.
    command: cargo test --locked
interface:
  - "t-rex-ui protocol, version 1"
```
