# Astra review: t-rex A1b-2b-1 and A1b-2b-2, rev 5

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-12. **Verdict:** NOT READY for both parts. As received. Claude confirmed in the code: the 500 ms writer wait, `bye` after an outstanding claim at expiry, and the reader cut-off; and that the server shuts down whenever its last live pane ends.

# Rev 5 review

| Spec | Verdict |
|---|---|
| A1b-2b-1 — Subscribe, resync and final screen | **NOT READY** |
| A1b-2b-2 — Row updates | **NOT READY** |

I reviewed both specs against t-rex `v0.0.2` at `05324821`. The sequencing and exit-ownership changes address several earlier findings. Shutdown delivery, starvation, and parts of the test contract still need correction.

**Evidence labels:** **Code** means confirmed against the landed source. **Reasoning** means an interleaving or consequence of the proposed implementation. I did not reproduce the deleted scratch build or run the proposed mutants.

## A1b-2b-1

### BLOCKING

**B1. Shutdown can terminate the writer after admitting the final screen and exit.**
*Change §7, Acceptance M2–M3. Code and reasoning.*

`src/server/session.rs:475–481` waits only 500 ms for attachment completion after `admit_bye`. The attachment thread is unscoped (`src/server/listen.rs:195–209`), and `src/server/daemon.rs:131–137` returns after orderly shutdown.

A subscribed last pane exits with a 3 MiB final screen. The updater successfully queues the screen and exit, and shutdown queues `bye`. A client taking one second to consume the screen is still progressing within the socket timeout. The daemon can return after 500 ms, terminating the writer before the exit reaches the client.

This occurs even when `wait_updater` succeeds. It is separate from OQ2.

**Smallest fix:** Explicitly wait for writer completion or eviction after successful admission. Add a deterministic delayed-writer test that exceeds 500 ms and verifies the complete screen, exit and `bye` on the receiving side.

**B2. Shutdown can queue `bye` ahead of an outstanding exit or omit the exit entirely.**
*Inherited contract, Change §7, Acceptance M3. Code.*

`session.rs:398–439` permits admission when `queuing != 0` once the deadline expires. It also attempts `bye` when `all_queued` is false. `orderly_shutdown_with` ignores the return value at lines 472–474.

A producer claims an exit and pauses before sending. The shutdown budget expires. The inline scan skips the claimed pane because `in_flight` is set, then queues `bye`. The writer closes before the producer's exit. The landed `creation_wait_and_bye_admission_share_one_deadline` test already demonstrates the `["bye"]` outcome with a held claim.

**Smallest fix:** Define and enforce an expiry outcome that cannot signal successful completion past an outstanding or unqueued exit. Reconcile the inherited test and the new M3 guarantee. Add a test covering an outstanding claim and a full channel at expiry.

**B3. A direct exit can remain unreported for the lifetime of a subscribed attachment.**
*Change §§2–3, Acceptance M1–M2. Code and reasoning.*

`queue_exit` releases the claim after a full channel and schedules no retry (`session.rs:723–733`). `report_existing` runs once at attachment startup (`session.rs:916`).

With two live panes, fill the reply channel, let one pane exit before `announce_existing` reaches it, and let its direct `try_send` fail. The announcement scan skips it because `status` is already set. The other pane keeps the daemon alive. Draining the channel does not cause another attempt.

**Smallest fix:** Include published, exited, undelivered panes in a retry mechanism at subscription and during subsequent passes. Preserve the distinction between exits owed a final screen and direct exits. Test the full-channel interleaving while another pane remains live.

### SHOULD

**S1. The shutdown wait predicate is missing from the implementation contract.**
*Change §7. Code and reasoning.*

`wait_updater` calls `self.updater_owes()`, which does not exist in the landed engine. The spec defines `PaneState::owed_to_updater` but omits the engine-level implementation and its locking requirements. Checking only `reader_done` panes, for example, would let shutdown bypass an announced pane whose reader is still draining.

**Fix:** Specify the current-attachment lookup and map scan under the stated lock order. Include every owed exit regardless of reader completion.

**S2. The reader's existing 200 ms cutoff can discard final output.**
*Change §§1 and 8, Acceptance M2. Code and reasoning.*

`session.rs:619–625` stops reading 200 ms after reaping, even if the preceding read returned bytes. A reader delayed while cloning a large screen can resume, consume one 16 KiB chunk, then exit with further buffered data. `reader_done` subsequently certifies an incomplete screen.

**Fix:** Distinguish a quiet post-reap timeout from a reader still draining available data. Test a delayed reader with multiple buffered chunks and a final marker.

**S3. Several must-not protections lack the promised deliberate breakage.**
*Mutants, Acceptance N1–N4. Reasoning.*

- N1 covers double release. M-a–M-e exercise other accounting and batching failures.
- N3 prohibits a second outstanding `resync`. No mutant deliberately repeats it.
- N4 prohibits unsolicited updates to unsubscribed clients. I11 is a positive compatibility control, but no mutant enables those pushes.
- M-ac and M-ah exercise the lock at the hook. Releasing it immediately after the hook and before admission can escape U23.

**Fix:** Add targeted mutants and observe the sequencing lock at admission itself. Keep the existing positive controls.

**S4. `read_any` can lose framing after a partial timeout.**
*Tests, client helpers. Code.*

`src/wire.rs:42–55` uses `read_exact` independently for the header and body. A timeout after consuming the header or a body prefix returns `Timeout` without preserving offsets. Returning `None` and reading another frame interprets the remaining body as a new length.

**Fix:** Use a buffered incremental reader, or limit the short timeout to waiting for the first byte and then finish that frame with an appropriate timeout. Test a split header and split body.

### NIT

- **Coordinator decisions F** still says “One case only, after OQ1.” This contradicts the explicitly unresolved OQ2.
- **Change §9** leaves README unchanged, while the parent Children section requires each child to update README. Record the exception or include the update.
- **Inherited contract** describes `in_flight` as queued. It also covers the interval between claim and admission. That distinction matters for B2.

## A1b-2b-2

### BLOCKING

**B1. A caught-up pane's exit can starve indefinitely despite the new rotation rule.**
*Change §3 steps 1, 3 and 4, Acceptance M3–M4. Reasoning.*

Consider two panes and a channel with one free entry per pass.

1. Low-ID A changes continuously and successfully takes the available entry.
2. High-ID B has exited with a current baseline. Its `pane_exited` admission fails.
3. The inherited exit step releases the claim. No update was `Deferred`, so rotation resets to zero.
4. The writer drains one entry before the next pass.

A wins every pass. B never reports its exit. A remains live, so orderly shutdown never rescues B.

**Smallest fix:** Include failed exit admission in the fairness mechanism, or prioritize previously failed ready exits before ordinary updates. Add a repeated one-slot recovery test with continuous output from A.

**B2. A deferred pane's priority can move to another pane when the map changes.**
*Change §3 steps 1 and 3, U9 and U31. Reasoning.*

For ascending IDs `[1, 2, 3]`, pane 1 is removed during the pass and pane 2 is deferred. Saving its original index `1` makes the next pass start at pane 3 in `[2, 3]`. Pane 3 can consume capacity reserved by the intended priority rule.

U9 uses fixed membership. U31 removes a pane after the deferred pane, so neither exercises this case.

**Smallest fix:** Remember the first deferred pane's ID and locate it in the next pass, with a defined successor if it disappeared. Add a test removing a lower-ID pane during the deferring pass.

**B3. I15 cannot reach its completion marker as written.**
*Integration I15. Code.*

`tests/fixtures/full-screen.pl:7–13` prints `WIDE_READY`, blocks on `<STDIN>`, and only then draws the truecolour repaint and prints `FILL_READY`. I15 never supplies that input.

The landed `tests/pane.rs:505–514` explicitly waits for `WIDE_READY` and sends `refill\r`.

**Smallest fix:** Specify that same trigger in I15, then run its push-tolerant recovery loop. This also corrects the claim that I15 can pass on 2b-1 as written.

**B4. Snapshot hashing has no specified path to the attachment's hash key.**
*Inherited contract, Change §1, Contract readers. Reasoning.*

`SentState` owns a per-attachment `RandomState`. The inherited `snapshot_stream`, `send_snapshot_marked`, and `final_screen` signatures receive no hasher. The new `PaneSent::blank(pane, epoch)` signature receives none either.

If any of these use a fresh `RandomState`, their hashes disagree with subsequent updater hashes. A cursor-only change can consequently resend every row. A new blank pane can also appear entirely changed.

**Smallest fix:** Pass the attachment's hasher through every baseline-producing path, including blank construction and final-screen recording. Name the resulting signature and test-helper changes. Add a snapshot-to-idle-to-cursor-only test using the actual attachment key.

### SHOULD

**S1. The deferred-phase stop rule leaves later resyncs ambiguous.**
*Change §3 step 3, Acceptance M4. Reasoning.*

After a large update is deferred, the text prohibits later step 2 work and final screens. `NeedResync` belongs to the inherited phase step outside step 2. A later small `resync` can therefore consume capacity while the large update waits.

**Fix:** Explicitly suppress every later permit-consuming admission, including `resync`, while retaining drop-first and ready exit processing. Extend U31 with a later `NeedResync` pane.

**S2. The list of required 2b-1 edits is incomplete.**
*Change §1, Changes to 2b-1's tests, Contract readers. Reasoning.*

Extending `Mark` changes any construction of the old two-field mark, including U27 if it constructs the mark directly. Passing the attachment key also affects inherited snapshot helpers and callers. The proposed `Baseline` argument of `offer_update` does not correspond to a field in the displayed flat `PaneSent` structure.

**Fix:** Specify the baseline representation, constructors, and updated function signatures. Enumerate affected helpers and mark constructions alongside the existing U14, U24, U27 and I1a edits.

**S3. Several mutants do not establish their advertised protections.**
*Mutants, Acceptance N1–N4. Reasoning.*

| Mutant | Problem | Smallest fix |
|---|---|---|
| M-h | Replacing one production `row_hash` call can leave U5's direct keyed calls unchanged. | Exercise the actual production hashing path or mutate a shared implementation. |
| M-k | Offering exactly the first 4 MiB does not necessarily exceed a 4 MiB reservation. | Specify an exact over-limit prefix or an admitted partial prefix and assert the corresponding failure. |
| M-ar | A pending list requires storage and replay. No single replacement site is specified. U21 cannot observe a retained copy that is subsequently discarded. | Give a compiling mutation and observable retention or replay assertion. |
| N4 frame limit | M-i, M-j and M-k do not deliberately produce an oversized wire frame. | Add a frame-splitting mutant and a multi-frame update below the aggregate budget. |

**S4. I8 can pass without demonstrating backpressure.**
*Integration I8, Acceptance M4. Reasoning.*

If the fixture reaches `DONE` before the first sample and its changes coalesce into a small number of updates that fit in the socket buffers, both progress assertions and RSS checks pass without a blocked writer or a refused update.

**Fix:** Add deterministic evidence that capacity was exhausted during the measured interval, or narrow the evidence claim to continued PTY progress during a read pause. Keep the independent marker and pushed-completion checks.

**S5. `resync` recovery conflicts with the last-screen fallback.**
*2b-1 Change §9, 2b-2 Change §5, decision F. Reasoning.*

The inherited protocol instructs the client to discard its screen on `resync`. If an oversized final screen then prevents recovery, decision F tells the client to keep its last screen. A literal implementation has already discarded it.

**Fix:** Invalidate the incremental baseline while retaining the last displayed screen until a complete replacement arrives.

### NIT

- I9's `ENDING_READY` and `LASTWORDS` share characters. Their full strings are distinct, which is sufficient for the intended assertion.
- The opening integration-test rule requires a READY snapshot for every test, while I9 explicitly exercises a newly created pane without a snapshot. State the exception.
- The intent promises each screen change as it happens, although coalescing can suppress intermediate changes. Describe the latest visible state at each update instead.

## Rev 4 closure and the cut

The proposed changes close the earlier claim-release ordering, announcement-before-acknowledgement, resize recheck, returned-error assertions, and U16 competing-claim issues. The original `claim_exit_with` wrapper and test seam can be preserved. The landed A1b-2a types, helpers, creation barrier, and ordinary lock order substantially match the inlined contract.

The remaining exceptions are the shutdown guarantees, testing coverage, rotation under changing membership, incomplete hashing interface, and I15 trigger identified above.

I found no mandatory dependency on row hashing or `rows` frames in the proposed 2b-1 production path. Its stated scratch results remain historical evidence. I did not independently verify compilation or the 26 mutant results.

## Gate output

The dispatched review brief is explicitly read-only and has no `## Rules` section. Its acceptance evidence requires both repositories to remain unchanged. The child implementation gates and repository mutation-capable test gates were not run.

Actual verification output:

```text
$ git status --short
$ git diff --stat
```

Both commands produced no output in the review worktree.

```text
$ git status --short
$ git diff --stat
$ git branch --show-current
v0.0.2
$ git rev-parse HEAD
05324821e9c0a22ea1aa954dc92157633b6a6a94
$ grep -c '^#\[test\]' tests/pane.rs
34
```

Both Git cleanliness checks also produced no output in t-rex. No networked commands were run.

**Changed files:** None in either repository.
