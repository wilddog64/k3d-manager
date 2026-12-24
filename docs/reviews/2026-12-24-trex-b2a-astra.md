# Astra, blind review of the t-rex copy mode spec rev 1 (2026-12-24)

# B2a copy-mode spec review

Base `d0a5457` verified. References to `plan` below mean `t-rex-v0.0.2-child-b2a-copy-mode.md`.

## Blocking findings

1. **BLOCKING — The feature advertisement is outside the permitted file list.** `plan:21,67–80`, `src/wire.rs:167,297–305`. The server handshake advertises exactly `["scroll"]`. Changing `src/server/session.rs` alone cannot advertise `copy`. Add `src/wire.rs` to the implementation scope and update `greeting_names_scroll`, which asserts the exact greeting. Otherwise a correctly gated client will never enter copy mode.

2. **BLOCKING — Copy mode needs to own input before its first picture arrives.** `plan:22–23,34,47–50`, `src/client/session.rs:636–650,884–888,1118–1175,2825–2846`. Existing scroll handling deliberately forwards keys and pastes while `screen` is absent. Prefix `]`, followed immediately by `x` or a paste in the same batch, can therefore reach the program if the worker reuses `view_key`. Establish copy ownership synchronously at entry, including during multipart assembly. Specify whether early movement is queued or ignored. Test both same-batch and separate-batch input before the first complete answer.

3. **BLOCKING — “The prefix works as always” contradicts the input prohibition.** `plan:34,101`, `src/client/keys.rs:184–198,217,232–243`, `src/client/session.rs:649–669,856–865`. Prefix twice and prefix followed by Ctrl+H/J/K/L explicitly produce `Action::Send`. Prefix PgUp invokes ordinary scroll handling. Unprefixed Ctrl+H/J/K/L can move focus. Define an explicit copy-mode command allowlist and consume every remaining action. Include these sequences in test 6.

4. **BLOCKING — The configured prefix can collide with movement.** `plan:31,34`, `src/settings.rs:145–154`, `src/client/keys.rs:225–230`. `ctrl+u` is a valid configured prefix and also the half-page-up command. Giving movement precedence makes prefix commands inaccessible. Specify prefix precedence and test it.

5. **BLOCKING — A pending split can invalidate copy mode asynchronously.** `plan:22,34,37`, `src/client/session.rs:969–976,1440–1477,1506–1521`, `src/layout.rs:364–371`. Request a split, enter copy mode before `pane_created`, then receive the creation answer. Focus changes to the new pane. A separate copy flag could survive removal of its view, leaving input captured without a picture. Define entry during a pending split and ensure every view-removal path also removes copy ownership. Test successful creation, failed creation and last-pane exit while waiting.

6. **BLOCKING — The requested cursor can leave the displayed picture.** `plan:23,36,49`, `src/client/session.rs:984–1015,1047–1051`, `src/client/widget.rs:137–153`. Starting on the top visible row, press `k` repeatedly before the next answer. The desired cursor is above the available picture. Another movement may invalidate the incoming picture before it arrives. Specify separate desired and displayed coordinates, retain the last complete picture and a valid visible cursor, and atomically install completed answers. Test intermediate draws and direction reversal while waiting.

7. **BLOCKING — The program cursor can already be outside the grid.** `plan:21–23,34`, `vt100-0.18.1/src/screen.rs:624–626,943–945`, `vt100-0.18.1/src/grid.rs:414–419,831–833`, `src/client/widget.rs:144–152`. After printing the last column, vt100 can report `column == width` while awaiting an automatic wrap. The widget suppresses that cursor. Clamp the initial column and normalize wide-character continuation cells, including when the application hides its cursor. Test an exactly filled row and a wide character ending at the right edge.

8. **BLOCKING — Cursor movement through unloaded rows lacks a defined result.** `plan:23,29–34,48–49`, `src/server/session.rs:2171–2178`. `$`, then repeated `k`, then `h` before the destination arrives requires the destination's last non-space column. That row may be unavailable. Similarly, moving right onto a wide continuation and always snapping left can trap the cursor. Define deferred movement semantics, direction-aware wide-cell stepping, blank-row behavior and the operations that cancel sticky end-of-row movement.

9. **BLOCKING — Mouse handling can still change focus or forward input.** `plan:35,51,101`, `src/client/session.rs:472–479,504–519,1209–1232,1249–1265,1329–1331`. Hover handling runs before the existing view guard. A motion into another pane can close the view through `give_focus`, then continue into program mouse encoding. Conversely, clicking another pane currently depends on hover being enabled. Handle copy events before ordinary hover and program dispatch. Test with hover both enabled and disabled, a program requesting any-motion, and a pending prefix.

10. **BLOCKING — Ordinary scroll responses must never be mistaken for copy responses.** `plan:22–23,47,49`, `src/client/session.rs:927–967,979–1029`, `src/server/session.rs:1912–1927`. An older wheel request can still be waiting when copy starts. Its late `alternate` response can replay accumulated wheel steps, which the server translates into program arrow keys. Require a fresh view number, discard old accumulated movement and multipart state, and ignore obsolete `scroll`, `scroll_end` and error frames. Test replacement of a waiting view as well as a completed one.

11. **BLOCKING — Multipart cursor initialization is underspecified.** `plan:21,43,47,49`, `src/server/session.rs:1993–2014,6104–6131`, `src/client/session.rs:991–1015`. The cursor arrives in part zero, while the client publishes rows only at `last`. A reader that initializes from the last frame loses the cursor. A reader that reinitializes on every subsequent answer loses user movement. Specify that initial metadata is staged with the picture and applied once. Add a multipart copy-open test with a nonzero cursor, followed by a multipart movement response.

12. **BLOCKING — The stated timeout can be bypassed by a late final frame.** `plan:37,52`, `src/client/attach.rs:414–423,469–470`, `src/client/session.rs:1005–1015,1037–1044`. The event loop processes queued server replies before checking expiration. A final frame processed after two seconds can clear `asked` before the timeout check. Define whether the deadline is strict and test a partial reply followed by a late final part, including the exact copy-specific notice.

## Non-blocking findings

13. **NOT BLOCKING — The Facts section overstates hover behavior and alternate-screen refusal.** `plan:12–17`, `src/client/session.rs:472–473,504–506,1215–1232`, `src/server/session.rs:1912–1938`. Hover also requires enabled borders, a previous tracked pane, no pending split or prefix and no drag. An alternate-screen wheel request may inject arrow keys before returning `alternate`, or return `mouse` first. The frozen-copy mechanism, zero-offset close, feature reader and normal server lifetime otherwise agree with the base. See `src/server/session.rs:487–500,1877–1889,1940` and `src/client/session.rs:918–919,1718–1720`.

14. **NOT BLOCKING — `row_wrapped` does read scrollback, with a one-row limitation.** `plan:15,21,44`, `vt100-0.18.1/src/screen.rs:675–678`, `vt100-0.18.1/src/grid.rs:197–204,217–218,867–873`. It resolves the same visible rows as `cell` after `set_scrollback`. However, vt100 deliberately skips setting wrap state when scrolling a one-row grid. Add a wrapped row that has actually entered history and document the one-row exception. A mutant that supplies wrap flags only for live rows otherwise survives test 2.

15. **NOT BLOCKING — Oldest-first numbering works if `len` means history only.** `plan:21–23,36`, `src/server/session.rs:1882,1980–1989,4324–4326`, `vt100-0.18.1/src/screen.rs:111–114`. For history length `L`, picture height `H`, offset `B` and zero-based picture row `r`, use:

   - Total physical rows = `L + H`
   - Absolute zero-based row = `L - B + r`
   - Displayed line number = `L - B + r + 1`
   - Initial absolute cursor row = `L + program_row`, opening at offset zero

   Empty history and alternate screens both have `L = 0`. At capacity the total is `2000 + H`. Count retained physical rows, including blank rows and wrapped continuations. Test all three cases and the transition back to offset zero without closing copy mode.

16. **NOT BLOCKING — Mixed-version compatibility is sound once the greeting is fixed.** `plan:22,80`, `src/wire.rs:167,204–213`, `src/client/session.rs:1000–1004,1718–1719`, `src/server/session.rs:1856–1864`. An old client ignores the extra feature and row fields. A new client must check specifically for `copy`, since the base server already advertises `scroll` and ignores an unrecognized `copy` field. Test a scroll-only greeting while an older-lines view is open. The unsupported command should leave that view untouched.

17. **NOT BLOCKING — The display requirements conflict at small sizes.** `plan:36,56,59`, `src/client/session.rs:432–451`, `src/client/widget.rs:122–136,183–185,596`. A single pane has no frame, a narrow split may still have a frame, and a one-row terminal has no status row. The fallback line counter and movement hint compete for the same space. Define their priority and truncation. Test 11 must check the status indicator for a single pane or create two panes before expecting a frame.

18. **NOT BLOCKING — Several existing tests should remain ordinary-scroll regression controls.** `src/client/session.rs:2683–2737,2765–2846,2911–2932,5332,5713`, `src/server/session.rs:6104–6131`, `src/wire.rs:297–305`. The exact greeting assertion must change. Preserve ordinary scroll's forwarding, hover, waiting-wheel and zero-offset behavior. Extend the multipart server test to check cursor placement and omitted false wrap fields separately. Its current live-row equality works for the explicit-CRLF fixture at `src/server/session.rs:5997–6010`.

19. **NOT BLOCKING — The mutation list misses important transitions.** `plan:47–65`, `src/client/session.rs:248–289,382–388,955–967,1382–1396`. Add mutants for dropping the first-frame cursor, forwarding a pending paste, replaying old wheel steps, applying stale error frames, closing copy at offset zero, suppressing copy cursor visibility, retaining copy after an unchanged-pane-size terminal resize and failing to release a pre-existing program drag before entry. Test 6's “each letter” also needs to exclude `q` from the invariant that copy remains active.

20. **NOT BLOCKING — Reuse the existing view and split the implementation into two runs.** `plan:67–76`, `src/client/session.rs:934–947,955–1015`, `src/server/session.rs:1882–1889`. Represent ordinary scroll and copy as alternatives within `View`. Reuse its identity, frozen picture, multipart accumulator, request timestamp and cleanup paths. The first run should implement the wire greeting, server contract and server tests. The second should implement client ownership, movement, drawing and integration tests. This keeps the protocol independently verifiable and avoids a parallel copy lifecycle.

## Rules gates and changed files

The supplied review brief contains no Rules gates and explicitly requires a read-only review. No build or test commands were run.

`git rev-parse HEAD` output:
```text
d0a5457e9d7f4bd73a738342a04a397e1745e829
```

`git status --short` and `git diff --stat` both produced no output.

**Files changed:** None.

**NOT READY**