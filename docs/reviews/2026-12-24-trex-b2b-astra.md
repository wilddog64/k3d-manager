# B2b rev 1 — Blind review

Base `1fe829e` verified. References to `plan` mean `t-rex-v0.0.2-child-b2b-select-and-copy.md`.

## BLOCKING

1. **The wide-character wrapping fact is false.** `plan:14,29,41,87`, `vt100-0.18.1/src/screen.rs:885–916,1083–1085`, `src/server/session.rs:2013–2016`. On a four-column screen, printing `abc界` moves `界` to the next row but leaves the first row unwrapped when its last cell is empty. The proposed algorithm copies `abc\n界`. An existing character in that column can instead survive and cause the wrap flag to be set. The frozen picture cannot reliably distinguish the first case from `abc\r\n界`. SC-M2 needs a narrower promise or additional information from the server.

2. **Escape can leave a cancelled copy queued.** `plan:26–28,32`, `src/client/session.rs:1010–1025,1029–1073`. With a selection active, type `G y Esc` while `G` waits for another picture. Escape currently bypasses the queue. Clearing only the selection leaves pending actions, while queuing Escape behind `y` permits the copy to execute first. Specify cancellation of pending copy actions, including actions queued before the first picture arrives. Test late replies after cancellation.

3. **The input boundary after `y` depends on reply timing.** `plan:26–28,30,92`, `src/client/session.rs:674–675,729–751,1420–1453`. With an immediately available selection, `y Enter` can copy and then send Enter to the shell. With missing rows, Enter is ignored. A paste following `y` has the same timing dependency. Define which remaining events in the current batch belong to copy mode and test both paths. Otherwise a repeated copy key can execute a shell command.

4. **The fetch contract cannot guarantee nonoverlapping server responses.** `plan:28,43,71`, `src/server/session.rs:2007–2019`, `src/client/session.rs:1040–1065`. The server always returns a full picture and clamps its offset. With height five and seven selected rows, two pictures necessarily overlap. Specify that each selected absolute row is *consumed* exactly once, permit overlapping responses, and test partial first and last pages in both directions. Preserve the wrap flag across page boundaries.

5. **The proposed copy can contain text the user cannot see.** `plan:24,29,35,85`, `src/client/widget.rs:36–46,83–85`, `vt100-0.18.1/src/cell.rs:4,56–68`. Rendering replaces invisible characters and cell strings exceeding 16 bytes with a space. Copying raw cell contents while removing only C0 and C1 controls bypasses that protection. A pane can arrange for hidden Unicode text to enter a user-initiated copy. Define a shared display and extraction policy, including invisible characters and long combining sequences. Base64 protects the OSC framing but does not make the decoded text safe to paste.

6. **Multipart fetch completion and cancellation lack a precise contract.** `plan:28,43,55`, `src/client/session.rs:1235–1279,1301–1318`, `src/server/session.rs:2021–2044`. The existing reader replaces the displayed picture on completion and accepts a new part zero for an outstanding view. A separate copying path must retain the displayed picture, validate the expected offset and complete sequence, and reject late completion before emitting `Step::Copy`. Test cancellation between parts, reopening another view, stale replies, and a final part arriving exactly at the deadline. A mutant that processes the final part before checking the timeout can otherwise escape detection.

7. **The real-terminal test does not prove successful copy exits the mode.** `plan:49,55`, `tests/attach.rs:2397–2399`, `src/client/session.rs:2920–2926`. M18 survives if a successful copy clears the selection but leaves copy mode active, because the test then presses Escape. Conversely, a correct implementation may send that Escape to the shell. Assert that copy mode disappears and the next ordinary letter reaches the program **without Escape**. Test Escape cancellation separately.

## NOT BLOCKING

8. **The dependency fact is overstated.** `plan:19,31,76`, `Cargo.lock:57–60,1447–1453`, `Cargo.toml:8–16`. `base64` 0.22.1 is already locked through `termwiz`. It is absent from the direct dependencies. Correct the wording. The prohibition on adding dependencies can remain.

9. **Blank cells need a more exact definition.** `plan:14,29`, `vt100-0.18.1/src/cell.rs:35–40,94–108`, `vt100-0.18.1/src/row.rs:102–112`, `src/server/session.rs:2205–2212`. Never-written and erased ordinary cells both yield `""` with width one. A wide continuation can also have empty text but has width zero. Skip continuations before expanding internal blanks. Specify whether trimming removes ASCII spaces alone or Unicode whitespace, and whether multiple empty selected rows producing only newlines count as empty.

10. **The last visible row can carry a valid wrap flag.** `plan:13,29,41`, `vt100-0.18.1/src/screen.rs:675–678`, `vt100-0.18.1/src/grid.rs:197–218`, `src/server/session.rs:5738–5750`. The pinned implementation reads the underlying visible row, including the last row of a scrolled picture. The existing server test confirms this. Add a client test distinguishing a wrap across pictures from a full-width hard newline. Never infer wrapping from row width.

11. **Selection drawing conflicts with cursor drawing.** `plan:25,47`, `src/client/widget.rs:80–93`. The cursor unconditionally adds `REVERSED` after cell styling. A selected, already-reversed cursor cell therefore remains reversed. Test that exact intersection and a block touching only a wide continuation.

12. **Existing widget tests must change.** `plan:33,51`, `src/client/widget.rs:494,512,547,552–558`. Three existing expectations explicitly require the old `hjkl` hint. Update them and retain the narrow-width and notice assertions. `copy_mode_keeps_all_keys` at `src/client/session.rs:2868–2913` should retain its input-isolation assertions for the new commands, including before the first picture.

13. **Queue overflow can silently discard a copy command.** `plan:26,44`, `src/client/session.rs:82,1020–1025,2834–2839`. The queue holds 256 moves. A delayed response followed by 256 moves and `y` can lose `y`. Specify overflow behavior and test it. Also cover `Enter`, `Y`, and selection toggles behind outstanding moves.

14. **Several cancellation and isolation mutants have no required test.** `plan:28,43–46,55`, `src/client/session.rs:741–751,1076–1084,1420–1423,1493–1495,3086–3094`. Missing cases include wheel movement during fetching, prefix zoom or focus change, prefix followed by paste, and a terminal resize that leaves the pane dimensions unchanged. Also exercise successful copying with zero scrollback and an alternate-screen program, both supported by `src/server/session.rs:1949–1964`.

15. **Clipboard output and failure handling need explicit guarantees.** `plan:30–31`, `src/client/attach.rs:97–143,483–501`, `src/client/session.rs:18–25`, `src/client/terminal.rs:76–83`. A single `write` can be short. Use one assembled OSC sequence, `write_all`, and flush. Report success only after successful output. `Step` derives `Debug`, so adding `Copy(String)` makes clipboard contents printable in diagnostics and assertion failures. Redact the payload and test short writes, write failures, and diagnostic formatting.

16. **The work should be split after selection and extraction.** `plan:23–33,61–65`, `src/client/session.rs:85–93,1235–1279`. One run combines selection geometry, rendering, asynchronous pagination, cancellation, encoding, and terminal integration. First implement selection, shared geometry, drawing, and pure extraction with pinned-parser fixtures. Then implement fetching and clipboard delivery. Keep the anchor and optional fetch accumulator inside the existing per-view `Copying` state. Reuse the outstanding-request timer and multipart assembly so closing the view discards all pending copy state.

## Rules gates

The supplied review brief contains no Rules section or executable gates. Its explicit instruction is read-only review.

`git rev-parse HEAD`
```text
1fe829e38f61bc2c9b237b63c97462f242ca36b2
```

`git status --short`
```text
```

`git diff --stat`
```text
```

**Files changed:** None.

**NOT READY**

## Answer (Claude, 2026-12-24)

All 16 taken into rev 2, now two specs ([B2b-1](../plans/t-rex-v0.0.2-child-b2b1-select.md), [B2b-2](../plans/t-rex-v0.0.2-child-b2b2-copy.md)). Finding 1 checked with `vt100` 0.18.1 on the m4: `abc界` in 4 columns gives the same rows and the same mark (none) as `abc`, newline, `界`. So this is a known limit, not something to guess.
