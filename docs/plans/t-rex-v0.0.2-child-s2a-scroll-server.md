# t-rex v0.0.2, child S2a: the server gives older lines from a frozen copy

**Status:** LANDED 2026-12-23, `924a5fc`; offline tested (SS-E1): 429 tests, 25 of 25 breakages caught. Luna wrote the first version and no tests; Claude finished the code and wrote the tests; Astra (blind) checked both, 6 findings, 5 repaired, 1 refused (a reply cut by `bye`: the connection is over).
**Intent approval words:** "yes" (operator, 2026-12-23, to "Do you approve the build of the two scroll parts, with these tests and limits?"; SS-E1)
**Intent approved:** operator, 2026-12-23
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
2. **`{"t":"scroll_open","pane":P,"view":V,"from_bottom":N}`** or the same with `"wheel":W` in place of `from_bottom`. Exactly one of the two. `P` and `V` are 1 to 2^32-1, chosen `V` by the client; `N` is 0 to 2^32-1; `W` is a number of steps from -20 to 20, not 0, positive is up.
   Take the pane state lock, then the parser lock: the order that resize and snapshot use. Under both, decide:
   - The pane has ended: `scroll_end`, `why` `pane exited`.
   - The program asks for the mouse and `wheel` is given: do nothing. `why` `mouse`.
   - Alternate screen: with `wheel`, put 3 arrow keys for each step into the pane's input queue, in its cursor key mode, as one entry, with `try_send`; set `input_stalled` and its one log line as the `input` request does; if the queue is full, drop them. Without `wheel`, no keys. `why` `alternate`.
   - `wheel` is negative, or the pane has no old lines: `why` `empty`.
   - Else copy the screen. The position is 3 lines for each step, or `N`, at most `len`.
   The pane state lock is already held, so do not take it a second time. Release both locks on every path, then answer.
3. **`{"t":"scroll_rows","view":V,"from_bottom":N}`** answers from the copy: frames `{"t":"scroll","pane","view","part","last","from_bottom","len","rows"}`, split as `screen` frames are. `from_bottom` is the position really used.
4. **`{"t":"scroll_close","view":V}`** drops the copy if it is view `V`, else does nothing. No reply.
5. **One copy for each connection.** A well-formed `scroll_open` drops the copy before it, whatever its result. A malformed one leaves it. The end of the connection drops it. The end or a resize of the pane does not change it.
6. **Answers:** each `scroll` and `scroll_end` frame has `view`; `scroll_end` is `{"t":"scroll_end","view":V,"why":…}`. An unknown pane gives `why` `unknown pane`; `scroll_rows` for another view gives `why` `unknown view`. Wrong or missing fields, or both `wheel` and `from_bottom`: `error` `malformed message` with `re` and, if it can be read, `view`. The connection goes on. A JSON key that comes twice counts with its last value, as in every message today.
7. No lock of the pane is held while cells are encoded or frames are sent. The request does not touch `generation`, `PaneSent` or `Base`. Scroll frames share the connection's queue with live updates, so an update can come later or be joined with the next one; the last picture is always right.
8. **Docs:** `docs/ui-protocol.md` with these ranges and reasons, `CHANGELOG.md` one line.

## Tests (each by this name, `src/server/session.rs` unless named)

1. `scroll_open_returns_older_rows`: 100 numbered lines; the exact rows, `from_bottom` and `len`; position 99999 reports `len` as `from_bottom`.
2. `scroll_copy_does_not_change`: open; then output, `CSI 3 J` and 100 new lines, a resize, the alternate screen; each time `scroll_rows` gives the same rows.
3. `scroll_leaves_the_live_pane_alone`: wrapped lines at 20 columns, then 40 columns. Two panes get the same bytes; only one gets open, rows, a failed open and close. Then make both 20 columns wide again and compare `contents_formatted()` and each row's wrap mark at each scroll position,
   and one `snapshot` of each. Do not look at old rows before that: looking changes them.
4. `scroll_wheel_is_decided_by_the_server`: a table: normal, normal without old lines, alternate in both cursor key modes, alternate with mouse, normal with mouse; up and down. Exact bytes in the input queue and the exact `why`.
5. `scroll_wheel_uses_the_state_at_the_request`: the pane goes to the alternate screen and back, the client reads no frame, then `wheel` 1: no byte in the input queue.
6. `scroll_one_copy_for_each_connection`: a second open drops the first; a malformed open and a close with another number keep it; close and disconnect drop it (count of live copies).
7. `scroll_errors_keep_the_connection`: each case of parts 2 and 6 with the exact `why` or `msg`, `re` and `view`: `wheel` 0, 21, -21, text; both fields; none; negative; 2^32. Then a `list` still works.
8. `scroll_holds_no_pane_lock_while_sending`: fill the connection's queue so that the send blocks (check that it does), then take both pane locks from the test within 2 seconds.
9. `scroll_and_resize_do_not_deadlock`: the test holds the parser lock and starts a wheel request in a thread; within 2 seconds the pane state lock is taken (`try_lock` fails), which proves the order. Then it releases the parser lock, and the request and a resize are done within 2 seconds.
10. `scroll_many_parts`: 1,000 columns with colours: several parts, `last` once, all rows there; after it the live picture is right again.
11. `greeting_names_scroll` (`src/wire.rs`): the field is there; a client from `06092aa` (its check copied in the test) accepts it.

**Red on pre-fix:** all.

## Mutants (Claude, one at a time)

M1 `set_scrollback` on the live screen in place of the copy → 3. M2 the copy made again for each `scroll_rows` → 2. M3 arrows also in the normal screen → 4, 5. M4 the cursor key mode ignored → 4. M5 the mouse check removed → 4 (alternate with mouse). M6 the asked position reported in place of the real one → 1.
M7 the old copy kept → 6. M8 one fixed `why` → 7. M9 encoding and sending under the parser lock → 8. M10 `last` on each part → 10. M11 the locks in the other order → 9. M12 close ignores the number → 6. M13 `view` left out of `scroll_end` → 7.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | parts 2 to 7, tests 1 to 10 |
| `src/wire.rs` | part 1, test 11 |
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
    text: Opening, reading or closing a view changes the live pane, or leaves the client with a wrong live picture.
  - id: SS-N2
    text: A wheel request queues keys for a pane whose screen, as the server knows it when it handles the request, is not the alternate screen.
evidence:
  - id: SS-E1
    proves: [SS-M1, SS-N1, SS-N2]
    mode: offline
    intent: The computer runs the server with test panes. The tests read older lines while the pane prints, clears its screen and changes its size, and the lines stay the same. The live pane is the same as before. If a full-screen program such as less is open, the wheel sends it arrow keys. If the server sees a normal shell screen, the wheel sends nothing.
    command: cargo test --locked
interface:
  - "t-rex-ui protocol, version 1"
```

## Known limits (accepted by the operator, 2026-12-23)

- Arrow keys that are queued just before a full-screen program ends can reach the shell. They only show an old command line; nothing runs without Enter. iTerm2 does the same today. A program that ends without leaving the alternate screen has the same effect until the screen is reset.
