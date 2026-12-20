# Neon's check of t-rex A1b-2b-2, rev 7

2026-12-20, dispatch `review-trex-a1b2b2-rev7-neon`, model `gemini-4-neon-medium`, read only. Its three findings are folded into rev 7.1.

**Verdict: READY WITH FIXES**

All ten findings from rev 6 are closed, the landed-tests table is complete, and neither the `rep.cv` pause nor `NeedResync` on an exited pane introduces a fault. One blocking issue remains in Test 19 (`T_REX_SERVE_WRITE_TIMEOUT_MS=30000` is silently rejected by landed `listen.rs`), plus two non-blocking clarifications.

---

### Findings

1. **[Blocking] Test 19 sets `T_REX_SERVE_WRITE_TIMEOUT_MS=30000`, which `listen.rs` silently ignores and clamps back to 5,000 ms** — `t-rex-v0.0.2-child-a1b2b2-rows.md` vs `listen.rs`
   `write_timeout_ms()` enforces `.filter(|n| (100..=5000).contains(n)).unwrap_or(5000)`, and `src/server/listen.rs` is not in the spec's `Files` table. Passing `T_REX_SERVE_WRITE_TIMEOUT_MS=30000` silently falls back to 5 s while Test 19 allows up to 20 s for `done` with an unread socket. Once the Unix socket send buffer fills, `writer_loop` blocks against the 5 s `SO_SNDTIMEO`; if 2 MiB through debug `vt100` exceeds 5 s on a loaded CI runner, the server evicts the client and closes the connection, flaking Test 19.
   **Smallest fix:** Either (a) add `src/server/listen.rs` to the `Files` table to raise the `write_timeout_ms()` upper bound from `5000` to `30_000`, or (b) drop `T_REX_SERVE_WRITE_TIMEOUT_MS=30000` and size Test 19's output so it reliably finishes well under 5 s on debug builds (e.g. 512 KiB of changing lines, still exceeding the socket send buffer, with a 4 s limit for `done`).

2. **[Non-blocking] Test 19's helper program must stay alive after renaming `done`** — `t-rex-v0.0.2-child-a1b2b2-rows.md`
   Test 19 asserts "the last line arrives as `rows`, no `resync`, the connection is open." If the program exits immediately after renaming `done` and is the only pane, the server begins `orderly_shutdown`, sends `pane_exited` and `bye`, and closes the connection.
   **Smallest fix:** State in Test 19 that the program stays open after renaming `done` (e.g. waits on a release file or `cat`) until the client finishes reading and checks that the connection is open.

3. **[Non-blocking] Early exit from `pause(work)` should skip the unbounded idle wait, and drop `Engine` before it** — `t-rex-v0.0.2-child-a1b2b2-rows.md` vs `session.rs`
   In `reporter_loop`, `e: Arc<Engine>` is dropped at `session.rs:1081` before entering the unbounded `while !*dirty` wait. During the bounded `pause(work)` wait, holding `e` to check `e.shutting` and `e.expired` is fine, and all production callers pair those flags with `wake_reporter` (so `*dirty` becomes `true`). Still, if the pause ends early on `rep.stop || e.shutting || e.expired`, jumping directly to `continue` avoids depending on a paired wake, and dropping `e` before the idle wait preserves the landed lifetime behavior.
   **Smallest fix:** Add one clause to Change 6: if the pause ends early for `stop`, `shutting`, or `expired`, continue to the next loop iteration without entering the idle wait; drop the `Engine` handle before the idle wait as landed.

---

### Answers to the brief's 4 questions

1. **Rev 6 findings 1–10:** **All 10 are closed** (none remain open):
   - Finding 1: `a_current_picture_still_waits_for_the_reader_before_the_exit` added to the landed-tests table (`:94`).
   - Finding 2: `snapshot_stream` and `report_pass` keep their landed signatures (wrapping `snapshot_stream_with` and `report_pass_work`), and `a_multi_frame_entry_is_written_whole_and_in_order` + `exit_frame` are listed for `permit: None` (`:47-48, :73, :95`).
   - Finding 3: Test 2 now has three cases including `\x1b`?25l` (`cursor_visible`) (`:108`).
   - Finding 4: `Seam::Popped` directly before `Wake::WriterPop` + Test 12 asserting `held == 0` at `Seam::Popped` (`:63, :118`).
   - Finding 5: Test 19 dropped the hollow "fewer frames than changes" check and sized down from 16 MiB to 2 MiB (though introducing the `T_REX_SERVE_WRITE_TIMEOUT_MS=30000` clamp issue in Finding 1 above).
   - Finding 6: Tests 13 and 15 now include byte-limit refusal cases with room in the queue (`:119, :121`).
   - Finding 7: Test 5 tests `width` directly via `row_hash` on a trailing wide-continuation cell vs a blank cell (`:111`).
   - Finding 8: `pause(work)` waits on `rep.cv` with early exit on `stop`/`shutting`/`expired` and skips when `shutting` is set (`:75-77`).
   - Finding 9: Exited `Synced` pane transitions to `NeedResync` (`base: None`) at once on `Step::Resync` (`:71-72`).
   - Finding 10: `finish_create_with` line `:1104` matches [session.rs`, and Change 7 updates `docs/ui-protocol.md:54-55` to include `rows` (`:34, :84-85`).

2. **Completeness of the landed-tests table:** **Complete.**
   - Every `OutFrame { ... }` and `PaneSent { ... }` literal in tests (`exit_frame` at `session.rs:1825`, `synced` at `session.rs:1839`, `a_multi_frame_entry_is_written_whole_and_in_order` at `session.rs:2532,2556`) is in the table.
   - All 6 landed callers of `synced(` (`an_unchanged_resize_asks_for_nothing`, `a_real_resize_asks_again`, `an_exit_with_a_current_picture_sends_only_the_exit`, `an_exit_without_a_current_picture_sends_the_final_screen_first`, `a_current_picture_still_waits_for_the_reader_before_the_exit`, `a_real_resize_wakes_the_reporter_without_the_tick`) are either in the table or stay green.
   - All remaining landed tests in `session.rs` and `tests/pane.rs` expecting `resync` or `screen` operate on unsubscribed/unsynced/`ResyncSent` panes (or `subscribed_fast_exit_reports_created_then_exited_then_bye` at `tests/pane.rs:1542`, which ignores any `rows` frame) and stay green.

3. **Did the fixes introduce a new fault?**
   - **Wait on `rep.cv` leaving `dirty` set:** Sound. In `reporter_loop`, `*dirty = false` runs at the end of the loop right before the next pass (`session.rs:1098`). Any wake during `report_pass_work` or during the `pause(work)` wait sets `*dirty = true` and stays set until the pause finishes, so the idle wait (`while !*dirty`) does not block and the next pass runs immediately—no lost wake and no premature break from the pause. (Minor polish in Finding 3 above.)
   - **`NeedResync` on an exited pane:** Sound. An exited pane (`status.is_some()`) can never re-enter the live-pane branch, `snapshot`, or `resize`. Transitioning it to `NeedResync` (`base: None`) on `Step::Resync` ensures that if `final_screen` or `pane_exited` is refused, subsequent passes skip `rows_step` and reuse `st.pending` / `st.screened` / `st.over`, and `st.panes.remove(&pane.id)` cleans it up once `pane_exited` is queued.

4. **Tests 12, 13, 15, and 19 — buildable and red on their mutants?**
   - **Test 12:** Buildable and deterministically red on its mutant ("permit dropped after the wake") because `Seam::Popped` sits directly before `engine.wake(Wake::WriterPop)`, where `held` is `0` on the fix and `> 0` on the mutant.
   - **Test 13:** Buildable and red on both mutants ("the pass goes on after a refusal" caught by the byte-limit refusal with room in the queue; "always begins with the lowest id" caught by the 3-pane cap-1 rotation while pane 1 keeps changing).
   - **Test 15:** Buildable and red on both mutants ("exit not waiting for its refused rows" caught by the byte-limit refusal with room in the queue; "rows after the exit" caught by the order check).
   - **Test 19:** Has the blocking `T_REX_SERVE_WRITE_TIMEOUT_MS=30000` clamp issue (Finding 1) and the minor keep-alive gap (Finding 2). Once fixed, it is buildable and red on pre-fix code (which sends `resync` instead of `rows`).

---

**Files changed:** none (blind, read-only review).
