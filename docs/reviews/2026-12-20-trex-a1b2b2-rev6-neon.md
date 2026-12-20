# Neon's blind review of t-rex A1b-2b-2, rev 6

2026-12-20, dispatch `review-trex-a1b2b2-rev6-neon`, model `gemini-4-neon-medium`, read only. All ten findings are folded into rev 7.

**Verdict: NOT READY**

5 blocking findings (one unlisted landed test that turns red, 13 unlisted landed tests that fail to compile under the stated signature/struct changes, and three test/mutant gaps where the paired mutant stays green) plus 5 non-blocking findings.

---

### Blocking findings

1. **Missing landed test that turns red under Change 6** — `~/src/gitrepo/personal/t-rex/src/server/session.rs:2312-2327` (`docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:83-96`)
   `a_current_picture_still_waits_for_the_reader_before_the_exit` calls `synced(&rep, &pane)`, feeds `b"new output"`, sets `reader_done = true`, runs `report_pass`, and asserts `assert_eq!(kind(screen.clone()), "screen")` at `session.rs:2324`. Under Change 6, an exited `Synced` pane with new output sends `rows`, not `screen`, so this test turns red. Because the spec forbids editing any landed test not in the table, the worker will hit a stop gate.
   **Smallest fix:** Add `a_current_picture_still_waits_for_the_reader_before_the_exit` (`screen` → `rows` at `session.rs:2324`) to the "Landed tests that change" table.

2. **Signature and struct changes break compilation of 13 unlisted landed tests** — `~/src/gitrepo/personal/t-rex/src/server/session.rs:107, 871, 1477, 1825, 2386, 2505, 2512, 2532, 2556, 2648, 2670, 3302, 3332, 3485, 3672, 3685, 3926, 3941, 3964` (`docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:45, 59, 73, 83-96`)
   - Changing `OutFrame` to add `permit` breaks struct literals in `a_multi_frame_entry_is_written_whole_and_in_order` (`session.rs:2532, 2556`) and helper `exit_frame` (`session.rs:1825`).
   - Changing `snapshot_stream` to take `hasher` and return `(Mark, Base)` breaks `a_final_screen_over_the_budget_is_skipped_once_and_never_rebuilt` (`session.rs:2386`) and `the_screen_stream_stops_at_the_first_refusal` (`session.rs:2505, 2512`).
   - Changing `report_pass` to also return whether it built an update breaks 10 landed tests matching `PassEnd::Continue` / `PassEnd::Closed` (`session.rs:2648, 2670, 3302, 3332, 3485, 3672, 3685, 3926, 3941, 3964`).
   **Smallest fix:** Keep `report_pass` returning `PassEnd` (wrapping an internal `report_pass_work` called by `reporter_loop`), keep `snapshot_stream` with its 3-argument signature (wrapping an internal `snapshot_stream_with_hasher` called by `send_snapshot_marked`), and list `a_multi_frame_entry_is_written_whole_and_in_order` (plus helper `exit_frame`) in the table for the `permit: None` field.

3. **Test 2 does not catch the `cursor_visible` mutant** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:104, 134` (`~/src/gitrepo/personal/t-rex/src/server/session.rs:185-191`)
   Test 2 specifies "two cases" (a cursor move and a mode change), while its paired mutant checks "cursor, visibility or modes left out of the comparison". `cursor_visible` is a separate field on `Base` (not part of `Modes`), so dropping `cursor_visible` from the comparison leaves Test 2 green.
   **Smallest fix:** Change Test 2 to three cases: cursor position, `cursor_visible` (e.g., `\x1b[?25l`), and a `Modes` field.

4. **Test 12 cannot catch its paired mutant ("permit dropped after the wake")** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:114, 143` (`~/src/gitrepo/personal/t-rex/src/server/session.rs:1130-1153`)
   In `writer_loop`, the gap between `engine.wake(Wake::WriterPop)` and dropping `frame.permit` at the end of the loop body is <1 µs. Meanwhile, after Pass 1 builds a 2.5 MiB update, `reporter_loop` sleeps `pause(work)` (16–250 ms), and `rows_step` takes milliseconds to capture and encode 2.5 MiB before checking `held`. On the mutant, `permit` is already dropped long before Pass 2 checks `held`, so the second update still arrives well within 2 s and the mutant passes.
   **Smallest fix:** Add a `#[cfg(test)]` seam/hook at `Wake::WriterPop` (or a test barrier in `writer_loop` between `wake` and `drop(permit)`) so Test 12 asserts `held == 0` when `Wake::WriterPop` fires (or holds `permit` past Pass 2 on the mutant).

5. **Test 19's refusal proof is hollow, and 16 MiB in debug `vt100` risks tripping the 5 s write timeout** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:126`
   - Asserting "fewer frames than changes" does not prove a refusal: `pause(work)` (16–250 ms) and 16 KiB PTY read batching already coalesce thousands of changes into tens of frames even with an infinitely fast client and zero refusals.
   - Pushing 16 MiB through an unoptimized debug `vt100::Parser` while the client is not reading can exceed `T_REX_SERVE_WRITE_TIMEOUT_MS=5000` on a slower CI runner and trigger eviction.
   **Smallest fix:** Size the output so the pane finishes well within the 2 s unread window on debug builds (with a wider write timeout, e.g., `15000`), prove non-blocking by asserting the atomic progress file reaches completion *before* the client reads anything, and either prove refusal via a direct signal (e.g. a server/socket backpressure condition or unit tests 10/11/13) rather than "fewer frames than changes".

---

### Non-blocking findings

6. **Tests 13 and 15 can miss their refusal mutants if built with queue capacity 1** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:115, 117, 144, 146`
   With queue capacity 1 and 1 slot used, every subsequent `offer` in the pass also returns `Offer::Full`. A mutant that continues past a refusal (without overwriting `next`) in Test 13, or offers `pane_exited` after a refused `rows` in Test 15, will still fail to queue anything and stay green.
   **Smallest fix:** Specify a byte-limit refusal (queue capacity > 1, `held` ≈ 2.5 MiB, next `rows` ≈ 2.5 MiB) for the "pass goes on after a refusal" check in Test 13 and the "exit not waiting for its refused rows" check in Test 15, so a small `pane_exited` (0 bytes of `held`) sneaks through on the mutant.

7. **Test 5's `width` mutant is not caught via `Pane::feed` alone** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:107, 136`
   Feeding a wide character changes both `text` and `width`, so omitting `width` from `row_hash` still produces a different hash via `text`.
   **Smallest fix:** Note in Test 5 that `width` is tested by calling `row_hash` directly on a trailing wide-continuation cell (`contents() == ""`, `width == 0`, default attrs) vs `None`/`blank_cell()` (`contents() == ""`, `width == 1`, default attrs).

8. **Uninterruptible `pause(work)` sleep can delay detach/expiry and break short `T_REX_SERVE_DRAIN_MS` shutdowns** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:73-75` (`~/src/gitrepo/personal/t-rex/src/server/session.rs:341-347, 584-592, 1070-1099`)
   A plain `thread::sleep(pause(work))` of up to 250 ms does not break on `rep.stop`, `engine.shutting`, or `engine.expired`. While safe against the 30 s default drain, it can stall detach (`handle` joins `reporter_thread`) and expire a short `T_REX_SERVE_DRAIN_MS` (allowed down to 100 ms) before `bye` is sent.
   **Smallest fix:** Skip the pause when `engine.shutting.load(Acquire)` is true, and wait on `rep.cv.wait_timeout` (exiting early on `rep.stop || engine.shutting || engine.expired`, not on `dirty`) instead of `thread::sleep`.

9. **Exited `Synced` pane that gets `Step::Resync` re-runs `rows_step` on retry** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:69-72` (`~/src/gitrepo/personal/t-rex/src/server/session.rs:956-995`)
   If an exited `Synced` pane returns `Step::Resync` (e.g., > 4 MiB diff) and `final_screen` or `pane_exited` hits `Offer::Full`, leaving `st.panes[id]` as `Synced` causes the next pass to re-capture and re-encode 4 MiB in `rows_step` before reaching `st.pending`/`st.over`/`st.screened`.
   **Smallest fix:** Transition `st.panes[id]` to `Phase::NeedResync` (`base: None`) when `rows_step` returns `Step::Resync` on an exited pane (or check `st.pending`/`st.screened`/`st.over` before `rows_step`).

10. **Minor fact and doc nits** — `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md:33, 76-81` (`~/src/gitrepo/personal/t-rex/src/server/session.rs:1101-1129`, `~/src/gitrepo/personal/t-rex/docs/ui-protocol.md:54-55`)
    - Facts bullet 7 cites `:1101` (`#[cfg(test)] fn finish_create`) instead of `:1116` (`finish_create_with`).
    - Change 7 should also update `docs/ui-protocol.md:54-55` ("queues `pane_created` before any `resync` or exit … and `subscribed` before any `resync`") to include `rows`.

---

### Summary against the brief's 6 questions

1. **Facts & readers/writers:** Mostly accurate, except `:1101` → `:1116` and the unlisted test callers of `snapshot_stream`, `report_pass`, and `OutFrame` (Findings 2, 10).
2. **Refusal / lost wake:** With `permit` dropped before `Wake::WriterPop` and "one alone always fits", no wake or update is lost for good; `Step::Resync` on an exited `Synced` pane has a minor retry redundancy (Finding 9).
3. **Client picture consistency:** Sound — `capture` reads mark, `screen.size()`, cells, cursor, and modes under one `pane.parser` lock; `size_epoch` catches resize-and-back and mid-pass resizes; split frames are queued/written atomically in one `OutFrame`; refused updates never advance the baseline.
4. **Landed tests table:** Incomplete — `a_current_picture_still_waits_for_the_reader_before_the_exit` turns red (Finding 1), plus 13 compilation breaks if signatures/structs change directly (Finding 2).
5. **New tests & mutants:** Test 11 is buildable and strong; Tests 2, 5, 12, 13, 15, and 19 have mutant/buildability gaps detailed in Findings 3–7.
6. **Pause vs exit / `bye` / 30 s limit:** Does not hurt the 30 s default limit, but an uninterruptible `thread::sleep` can delay detach or expire short `T_REX_SERVE_DRAIN_MS` drains (Finding 8).

---

**Files changed:** none (blind, read-only review).
