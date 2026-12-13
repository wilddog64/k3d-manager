# Astra review: t-rex A1b-2b-1a and A1b-2b-1b, rev 7

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-12. **Verdict:** NOT READY for both. Claude's answer is a design change: one reporter thread per attachment owns every exit. As received.

## Verdict

| Spec | Verdict |
|---|---|
| A1b-2b-1a — subscribe and shutdown | **NOT READY** |
| A1b-2b-1b — final screen | **NOT READY** |

Both prototype commits pass their existing library and pane integration tests. Three additional interleavings reproduced failures against the unchanged prototype code.

## BLOCKING

**B1 — An exit can remain unreported indefinitely after subscription.**
**Reproduced.** 1a `src/server/session.rs:841–853,1600–1623`, spec §3 and M2.

1. The lifecycle thread claims an ended pane while the output channel is full.
2. Subscription scans the pane and skips it because `in_flight` is set.
3. The lifecycle thread's `try_send` fails and releases the claim.
4. The channel drains and subscription succeeds. Another live pane keeps the server running.

The updater has no entry for the ended pane. Three subsequent passes produced:

```text
after three passes, reportable=true [String("subscribed")]
```

The spec acknowledges this window, but M2 and N5 prohibit the resulting loss. Rev 5 B3 remains partially open.

**Smallest fix:** Serialize direct claim, nonblocking send and failed-claim release against announcement. Add a deterministic test that pauses the direct path after claiming and forces its send to fail.

**B2 — Shutdown can send goodbye with an unpublished exit outstanding.**
**Reproduced by the existing test.** 1a `src/server/session.rs:546–557,2096–2111`, spec §7, M3 and C4.

A creation remains unpublished beyond `CREATE_WAIT`. Shutdown ignores the failed creation wait. `to_report` excludes the unpublished pane, and the existing test explicitly expects:

```rust
assert_eq!(kinds(&rx), vec!["bye"]);
```

The test subsequently recovers the exit on another attachment. The actual daemon exits after shutdown, so that recovery cannot happen.

The same issue applies if the kill wait expires with a pane still lacking an exit status.

**Smallest fix:** Suppress `bye` when creation remains outstanding or the kill deadline expires with live panes. Strengthen C4 to require connection loss without goodbye and retain its recovery assertion.

**B3 — The expired drain still admits exits and goodbye.**
**Reproduced.** 1a `src/server/session.rs:426–482`, spec §7 and N5.

An updater claim makes `updater_owes()` false. Its send subsequently fails on a full channel and releases the claim. The channel becomes available at the deadline.

`admit_bye` enters its admission branch when `expired` is true, queues the newly reportable exit and then queues goodbye.

```text
announced, reader done, expired admission=true [String("pane_exited"), String("bye")]
```

U32 covers refusal at expiry, but misses available capacity at expiry.

**Smallest fix:** Check the deadline before admitting further frames. Add a zero-duration test with an empty channel and a pending exit, paired with a positive-duration control.

**B4 — Shutdown can bypass the final screen.**
**Reproduced.** 1b `src/server/session.rs:427–489,500–525,1615–1656,1778–1824`, M1.

Shutdown observes no updater debt. Before `admit_bye`, subscription announces an already-ended pane whose reader is done and whose screen fits the budget. `admit_bye` directly claims it without checking its new updater ownership.

```text
late subscription, admission=true [String("subscribed"), String("pane_exited"), String("bye")]
```

The required `screen` is missing.

**Smallest fix:** Make shutdown recheck announcement ownership during admission under the same synchronization used by subscription. If newly owed work exists, return to the updater wait using the original deadline. Never directly claim an updater-owned exit.

## SHOULD

**S1 — Oversized final screens are rebuilt after a refused exit.**
**Reasoning only.** 1b `src/server/session.rs:1807–1819,1844–1853`, spec N1.

A 1000×1000 pane exits with a full channel. `final_screen` returns `Over`. The exit send fails, and the next pass encodes the oversized screen again. This repeats until capacity becomes available, contrary to the no-retry rule.

**Smallest fix:** Remember the oversized decision for that ended pane. Extend U14c with a full-channel pass followed by a successful retry and assert one encoding attempt.

**S2 — The rewritten reader tests still depend on scheduling.**
**Reasoning only.** 1b `src/server/session.rs:3237–3286`, U36 and U37.

U36 backdates reaping by 100 ms, then sleeps before writing the first marker. A delayed writer can allow a quiet poll after the 200 ms threshold before the reader enters `feed`. The parser lock cannot prevent that poll.

U37 can pass without exercising the cap if the reader observes a quiet poll before the writer runs.

**Smallest fix:** Synchronize on the reader having consumed available data before establishing the simulated reap time. Test the cutoff predicate independently with explicit elapsed durations and readiness.

**S3 — The framing test races its writer's startup.**
**Reasoning only.** `tests/pane.rs:173–188`, 1a I15.

If the newly spawned writer takes more than 50 ms to run, the first-byte read returns `None` and the test unwraps it.

**Smallest fix:** Write the first byte synchronously before starting the delayed remainder. The helper's framing fix itself is sound.

**S4 — The slow-shutdown test can pass without proving the intended shutdown path.**
**Reasoning only.** `tests/pane.rs:1327–1395`, 1a I16.

The test accepts any positive byte count, treats any non-timeout read error as closure and never establishes that a snapshot frame began before triggering the exit. A short error response followed by closure can satisfy its frame assertions.

**Smallest fix:** Establish snapshot progress before creating `GO_FILE`, validate the received frame type, and distinguish EOF or connection reset from unexpected read errors.

## NIT

- **Reproduced by inspection.** 1a spec lines 852–911 repeat I11, I13, I14 and I15 descriptions. Keep one description each.
- **Reproduced by inspection.** 1b spec §3 says unsubscribed snapshots retain their early status check. The prototype at `src/server/session.rs:1218–1235` removes it from both paths. The guarded check remains in `snapshot_stream`.
- **Reproduced by inspection.** 1b §5 describes a screen arriving after `pane_exited` despite having been queued before it. The single FIFO writer preserves order. State simply that clients ignore subsequent screens for an exited pane.

## Rev 5 closure and size

| Earlier finding | Assessment |
|---|---|
| B1 — 500 ms writer cutoff | Closed |
| B2 — premature goodbye | Partially closed, see B2–B3 |
| B3 — stranded ended pane | Partially closed, see B1 |
| S1 — updater debt and resize | Implemented, with the shutdown ownership race in B4 |
| S2 — reader cutoff | Production change implemented, test weakness remains |
| S3 — missing mutants | Added in the supplied prototype |
| S4 — framing | Helper fixed, test startup race remains |
| README exception | Confirmed in parent lines 151–153 |

I found no permit leak or double release in the reviewed paths. The 1a implementation makes no final-screen promise.

For size, centralize the repeated ordinary `OutFrame` constructors, consolidate the duplicated exit-frame construction, and remove redundant claim wrappers where existing test coverage can be preserved. The independent shutdown split proposed in §Size is reasonable. Moving subscribed creation into the rows child would remove a guarantee required by 1a.

**Earlier hang:** I did not reproduce it or establish its cause. The unbounded joins and waits deserve diagnostic timeouts in the test harness, but I found insufficient evidence to attribute the earlier hang to a particular one.

## Verification and gate output

The review brief is read-only and contains no `## Rules` section. I followed its offline review instructions. Repository-writing gates, including the project Make targets and audit, were not run. The child implementation gates belong to the subsequent implementation dispatch.

Verified t-rex branch `v0.0.2`, head `05324821`, and the two prototype commits. All 16 complete Rust function blocks in the specs matched their corresponding commits after whitespace and trailing-comma normalization.

Run sequentially in temporary copies:

```text
nice -n 15 cargo test --offline -j 2 --lib --test pane
```

Initial sandboxed runs encountered local socket binding failures:

```text
1a
test result: ok. 70 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 1.68s
test result: FAILED. 3 passed; 38 failed; 0 ignored; 0 measured; 0 filtered out; finished in 12.05s

1b
test result: ok. 76 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 2.28s
test result: FAILED. 3 passed; 38 failed; 0 ignored; 0 measured; 0 filtered out; finished in 12.03s

server did not bind: t-rex serve: listener setup failed
```

Offline reruns outside the sandbox:

```text
1a — a4c66b1
test result: ok. 70 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 1.69s
test result: ok. 41 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 22.46s
exit 0

1b — ed973b3
test result: ok. 76 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 2.11s
test result: ok. 41 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 22.88s
exit 0
```

Both repository status checks returned empty output. No networked commands, staging, commits or pushes were performed.

**Files changed in either repository or the kept clone: none.** The disposable copies, probe and test logs were created only under the supplied `TMPDIR`.
