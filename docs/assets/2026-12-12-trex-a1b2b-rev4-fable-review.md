# Fable review: t-rex A1b-2b-1 and A1b-2b-2, rev 4

**Reviewer:** Fable, blind, read-only. **Date:** 2026-12-12. **Verdict:** READY WITH FIXES for both parts. As received.

## Verdicts

- **2b-1 (subscribe/resync): READY WITH FIXES** — 2 blocking, both in the test and mutant text; I found no flaw in the production design.
- **2b-2 (rows): READY WITH FIXES** — 1 blocking (the cut: 2b-1 tests that break are not all listed), plus several tests that are flaky or vacuous as written.

Nothing was run, as instructed. "Confirmed in code" means I read t-rex `v0.0.2` (HEAD `0532482`, 2a landed); "reasoning" means it follows from spec text only.

I found no deadlock, lost exit or duplicate exit in the lock order, the claim, the detach sweep or the teardown order. A stale `announced_to = Some(old id)` left by a subscribe after the writer has already detached is harmless, as the spec says.

---

## 2b-1

### BLOCKING

**B1. M-ad cannot go red on U26.** (Mutant table M-ad; U26; item 6.) Reasoning, with the code confirmed.
- `send_snapshot` repeats the status test under `pane.state` (`session.rs:1089-1092`), and `status` only goes `None` to `Some`.
- In U26 the status is set after the snapshot thread starts, so a re-added early check either sees "alive" and falls through to the inner check, or sees "exited" as the inner check would. The reply is the same in every interleaving.
- The only observable difference is for a pane that is already exited: the error returns without waiting for `sent`. That is U23's last sub-case, so M-ad goes red on U23, not on its named test.
- Smallest fix: add a U26 case where `status` is set first and the test holds `sent`; `process_request` must not return within about 300 ms and must return the error after release. Or rename M-ad's test to U23.

**B2. U16 case 1 is racy or wrong three ways.** (U16; item 5 step 3.) Confirmed in code for the `bye` part.
- "Same set-up with `orderly_shutdown_with_wait(limit, 100 ms, seam)`" plus a hook that runs `admit_bye` means `admit_bye` runs twice. It does not check `closing` (`session.rs:391-446`), and there is no writer in a unit test, so a second `bye` is queued. Expected frames "screen, one `pane_exited`, `bye`" fail.
- If the shutdown thread's 100 ms wait expires before the test's pass starts, step 1 drops the pane. No screen is built and the hook never runs. That is a race the test cannot control.
- "The pane leaves `SentState`" contradicts step 3: after the hook's `admit_bye`, `in_flight == Some(id)`, and step 3 drops only when `in_flight` is not `Some(id)`. The pane leaves on the next pass (step 1).
- Smallest fix: case 1 uses no shutdown thread (`mark_exited`, set `reader_done`, announce); the hook calls `engine.admit_bye(..)` once. Either change step 3 to "claim `None` and `status` set: drop the pane", or have U16 assert removal after a second pass. Case 2 (100 ms expiry, no pass) is fine as written.

### SHOULD

**S1. U17 races the updater thread.** Reasoning. Subscribe step 1 starts the updater, whose first pass turns `NeedResync` into `ResyncSent` at once. U17 asserts `NeedResync` after "subscribing as attachment 2". Fix: name a helper for step 4 (for example `announce_existing(engine, id, &mut SentState)`) and have U17 call it.

**S2. `record_snapshot` is used but never defined.** U27 here and U8 in 2b-2 call it; item 6 and 2b-2's inlined contract do not name it. Fix: define it in item 6 and add it to 2b-2's contract.

**S3. `finish_create_subscribed` lands with no unit test and no mutant.** Its test (U20) moved to 2b-2, yet the findings table here cites U20. Only I13's normal path covers it. Fix: add a 2b-1 unit test covering:
- `pane_created` queued first;
- entry `Synced` at generation 0, announced;
- status already set at creation, so the next pass sends the exit;
- failed send: published, not announced.

Add one mutant (announce in a separate `state` acquisition, or not at all).

**S4. Fate of `claim_exit_with` is unspecified.** Confirmed in code: 2a's test `claim_check_and_claim_are_one_step` calls it (`session.rs:1624`), and `claim_exit` wraps it (`:356`). If `claim_exit_by` is a copy of the body, `claim_exit_with` becomes test-only (dead code under `-D warnings`) and ignores `announced_to`. Fix: one inner function taking `(by, between)`; both names wrap it.

**S5. Pin the test set-ups so 2b-2 does not break them.** Reasoning.
- U15, U16 and U23 say only "no baseline". If the worker builds that as `Synced` with an old generation, 2b-2 turns the expected `screen` into `rows`. Say `NeedResync`.
- Require tests to build `PaneSent` through one constructor or the `synced` helper, never a literal, because 2b-2 adds seven fields.

**S6. U23 and U26 describe the error answer as being "in the channel".** Confirmed in code: `process_request` returns `Err(value)` and `handle` queues it afterwards, outside `sent` (`session.rs:930-935`). A unit test sees a return value, not a frame, and in production the error frame is not ordered by `sent`. That is harmless (the doc says ignore it), but reword both tests to "returns `Err(pane exited)` after the pass has queued screen and `pane_exited`".

**S7. Acceptance and intent claim more than 2b-1 tests.** Reasoning.
- M4, N3 and the E1 intent say the updater uses at most a quarter of a core, never runs more often than every 16 ms, and that a slow client never slows a pane.
- The only evidence is U18 on the pure `next_sleep`. A loop that ignores `next_sleep` survives every mutant; no slow-client test exists here (I8 and I4 are in 2b-2).
- Fix: trim those clauses to what U1, U2 and U18 show, or add a loop-level mutant and test.

### NIT

- `tests/pane.rs` has 34 `#[test]`, not 33 (confirmed). Say "every existing test" in Tests and Definition of Done.
- The "every text" paragraph cites M3, N6, U12, U13 and U22, none of which are in this spec; the last-screen items here are M2 and N5.
- The inlined `Claim` omits `pane_id` (`session.rs:150`).
- `Subscription.permits` is never read after construction, so `dead_code` fails clippy; the worker will drop it, and 2b-2's inlined struct then differs.
- M-ac and M-ah ("drop the guard before the hook") may not compile as single-site changes if the per-pane borrow is live across the hook. Say "drop and re-lock after the hook".
- U14's "instrumented encoded byte count" has no named seam; say how (for example the builder returns the bytes encoded).
- Item 7's "6 s is above the 5 s write timeout" holds only for a stalled client. The timeout is per write call (`listen.rs:164`), so a trickle reader is never evicted. The bounded wait still makes it safe; soften the sentence.
- `Subscription` has no `Drop`. If `handle` unwinds, the updater is never stopped and its `tx` clone keeps the old writer alive. Implementing `Drop` (stop and join) costs a few lines.
- The `OutFrame {` grep count of 15 is right (confirmed), but 13 are literals; the other two are the struct definition and `exit_frame`'s signature.

---

## 2b-2

### BLOCKING

**B1. The list of 2b-1 tests that change is incomplete, so "edits exactly those two assertions" cannot be met.** Reasoning from both specs.
- **U14 case 3** (`Synced` with an older generation) expects final `screen` then `pane_exited`. Item 3 here changes exactly that case to `rows` then `pane_exited`. The spec's own contract note says so, but the Tests section does not list it. A worker told to keep 2b-1's tests unchanged may bend production code to keep U14 green.
- **Every `PaneSent` literal and the `synced` helper** stop compiling when the fields are added. That edit is not permitted by "only the two named assertions".
- **U15, U16 and U23** break the same way if 2b-1 built "no baseline" as a stale `Synced` (see 2b-1 S5).
- **U27**: "last two steps" is ambiguous. Only "feed gives `NeedResync`" changes; "`resize_pane` gives `NeedResync`" stays true.
- Smallest fix: list U14 case 3 (now `rows` containing `FINAL`, then `pane_exited`), the `synced` helper and any `PaneSent` construction, and name the single U27 step. Update E1 and Definition of Done from "two assertions" to that list.

### SHOULD

**S1. "Do not push full screens" contradicts item 3 step 3**, which keeps 2b-1's final screen push at exit. 2b-1's U14 would catch a removal, but the instruction is still wrong. Fix: "…except 2b-1's final screen at exit".

**S2. I8's last step fails on a correct server.** Reasoning.
- The test drains "until the marker reads `DONE`, then until a pushed `rows` frame contains `DONE`".
- `visible.pl` prints `DONE` and renames the marker microseconds later; the push follows about 16 ms after.
- A `read_any(200 ms)` already in progress consumes the `DONE` frame in the first loop. The pane is then idle, so the second loop times out at 10 s. This is the common case.
- Fix: one loop that records "`DONE` seen in any `rows` frame" and ends when both that and marker `DONE` hold.
- Also say what a missing marker at 0.5 s means (treat as 0), and that "no `resync`" excludes the initial one.

**S3. I15 is single-shot.** Confirmed in code for the fixture and helper.
- `full-screen.pl`'s repaint is about 10 KB of PTY bytes using REP, so it arrives in a few reads.
- A first partial chunk already gives an over-budget diff, hence a `resync`. A snapshot taken then may precede `FILL_READY`; the rest arrives as a second `resync` or as `rows`.
- The A1b-1 `snapshot()` helper asserts every non-exit frame is `screen` (`tests/pane.rs:171-218`), so a `resync` or `rows` push arriving during the reply panics it.
- Fix: loop for up to 60 s, answering every `resync` with a snapshot, until `FILL_READY` is seen in a snapshot or a `rows` push. Specify a push-tolerant snapshot reader for subscribed tests.
- Also state that tests wait for READY before `subscribe` unless they read raw frames.

**S4. I9 can pass vacuously.** Reasoning. `FINAL_READY` contains `FINAL`, so "a push containing `FINAL` before `pane_exited`" is satisfied by the READY push. Fix: rename the marker (for example `LAST_LINE`), or assert a row whose text is exactly `FINAL`, seen after the input.

**S5. Pre-fix statement is wrong for I6 and contradicts E1.** Reasoning. I6's control ("after that snapshot, input gives `rows`") fails on 2b-1's tree, so I6 does not pass there. E1 says every integration test fails; the paragraph below it says I6 and I15 can pass. Make both say that I15 can pass and I6 fails on its control.

**S6. M4 claims more than the tests show.** "Still disconnected by the existing write timeout" and "never blocks the reaper or the writer" have no test here; I8 deliberately avoids eviction. Drop those clauses, or cite the existing A1b-1 tests `stalled_client_evicted_and_new_client_attaches` and `stalled_client_does_not_stall_reaping` as still green with a subscribed client.

### NIT

- U12 says "reservation refused", but with all eight permits held step 2a skips the look, so nothing is built. M-u still goes red on U12 as claimed; fix the wording.
- M-h is not single-site with a field typed `RandomState` (field type, constructor and `row_hash` signature all change). Make `row_hash` generic over `BuildHasher`, or accept a three-site mutant.
- The "every text" paragraph cites items 8 and 9, M3, N6, U14, U22 and U23, which are not in this spec. "Fable NIT 3 (item 4, U5)" should be item 1.
- In vt100 0.18.1, `screen.cell()` is `None` only out of bounds (confirmed: `grid.rs:238`). A blank in-bounds cell is `Some` with empty contents. The "hash `None` as blank" rule is right, and U5's "`None` row equals a fresh blank row" is the case that matters.
- A size clamped at creation is unknown to the client until the first `rows` frame, because `pane_created` carries no size. Worth one doc line.

---

## What I checked and found sound

- 2b-1 stands alone:
  - no existing test calls `process_request` (only `handle`, `session.rs:930`);
  - `daemon.rs` needs no change;
  - `exit-now.sh` prints nothing, so I13's exact order holds;
  - the three `status.is_some()` checks to keep are at `session.rs:977`, `1019` and `1056`.
- 2b-1 mutants that go red on their named test for the stated reason: M-a to M-e, M-o, M-p, M-q (with the B2 fix), M-r, M-s, M-t, M-v, M-w, M-y, M-aa, M-ab, M-ae, M-af. M-t fails I14 boundedly: the leaked `tx` clone keeps the writer in `recv`, so the thread count never returns to base.
- 2b-2 mutants that go red as named: M-f, M-g, M-i to M-n, M-u, M-x, M-z, M-aj.
- Mutant and test counts in both intents match the tables (21 and 13 mutants; 13 and 10 unit tests).
