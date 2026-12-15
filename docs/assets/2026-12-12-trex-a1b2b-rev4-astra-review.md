# Astra (gpt-6.3-astra) review: t-rex A1b-2b-1 and A1b-2b-2, rev 4

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-12. **Verdict:** NOT READY for both parts. As received.

# Blind review — A1b-2b rev 4

| Spec | Verdict | Blocking | Should | Nit |
|---|---|---:|---:|---:|
| A1b-2b-1 — subscribe and resync | **NOT READY** | 5 | 4 | 2 |
| A1b-2b-2 — rows | **NOT READY** | 4 | 5 | 2 |

Reviewed against t-rex `v0.0.2` at `05324821e9c0a22ea1aa954dc92157633b6a6a94`.

**Evidence labels:** **Code** means verified against the landed source. **Design** means a counterexample derived from the proposed implementation. Neither child has been built in this review.

## A1b-2b-1 — subscribe and resync

### BLOCKING

**B1. Shutdown can discard a final screen below 4 MiB.**
§7, lines 359–366, §8, lines 374–379, M2/M3. **Code + Design.**

The six-second safety argument is invalid. `listen.rs:162,217–223` configures a socket write timeout. `wire.rs:57–70` performs separate `write_all` operations. Neither bounds the total duration of a multipart snapshot.

A client can make steady progress, completing each write within five seconds, while a large snapshot holds `sent` for more than six seconds. Another announced pane exits with a small final screen. Shutdown expires its updater wait and `admit_bye` queues that pane's exit without its screen.

U16's second case explicitly expects this loss.

**Smallest fix:** Give shutdown an explicit transition that either completes the owed final update before claiming the exit or terminates the attachment without falsely reporting successful final delivery. Revise U16 accordingly. Any additional permitted final-screen loss needs an operator decision.

**B2. A failed updater exit send can lose the exit to `bye`.**
§5, lines 297–301, §7. **Code + Design.**

The specified order drops the `Claim` before calling `release_exit` on failure.

1. The updater claims an exit. `in_flight` is set.
2. `try_send` fails because the channel is full.
3. The updater drops its claim. `queuing` becomes zero.
4. The writer frees one slot.
5. Shutdown sees no owed exit and `admit_bye` skips the in-flight pane, then queues `bye`.
6. The updater releases the failed exit claim too late.

The landed `queue_exit` at `session.rs:723–734` releases the failed claim while its guard is still alive.

**Smallest fix:** Release `in_flight` before dropping the `Claim`. Add a deterministic shutdown interleaving test at the failed-send boundary.

**B3. Subscription acknowledgement opens an exit-ownership gap.**
§3, lines 220–229, Goal, OQ1. **Code + Design.**

An existing live pane can exit after `subscribed` is queued but before its `announced_to` is set. The lifecycle thread sets `status` and successfully takes a Direct claim. The subscription scan subsequently skips the pane because `status.is_some()`.

The subscriber receives `subscribed`, then `pane_exited`, with no final screen, even for a one-character final output.

**Smallest fix:** Establish the subscription's ownership boundary before acknowledgement can become visible. Use one synchronized announcement operation with Direct claims, then queue the acknowledgement before allowing updater output. Add a barrier test for this interleaving.

**B4. M-ad survives U26.**
§Tests, lines 495–498, §Mutants, line 529. **Code + Design.**

Restoring the early `status` check at `session.rs:1074–1081` leaves the inner check at `1089–1092` intact.

In U26, the early check can observe a live pane, then block on `sent`. After the test sets `status`, the inner check returns the expected error. The mutant passes.

**Smallest fix:** Start with an already exited pane while the test holds `sent`. Prove that the snapshot request cannot complete before the lock is released, using a deterministic entry seam. Retain the existing live-to-exited case separately.

**B5. U16 contradicts the specified removal rule and races its own shutdown.**
§5, lines 299–301, U16, lines 474–479. **Design.**

The hook runs `admit_bye`, setting `in_flight = Some(id)`. The subsequent updater claim fails. The specified removal condition requires `in_flight != Some(id)`, so the pane remains in `SentState` until another pass. U16 requires immediate removal.

Additionally, starting real shutdown with a 100 ms wait while the hook independently calls `admit_bye` creates two shutdown producers. The landed `admit_bye` does not reject an already-closing attachment on entry.

**Smallest fix:** Remove the pane immediately when the competing claim is confirmed. Separate the deterministic hook-driven claim test from the real wait-expiry test, with exactly one `admit_bye` producer per case.

### SHOULD

**S1. `reader_done` does not make generation final.**
§1, §5 step 3, `session.rs:1019–1047`. **Code + Design.**

A resize passes its early status check. The lifecycle thread then sets status, the reader finishes, and the updater reads the supposedly final generation. The resize subsequently acquires `state` and changes the parser.

**Fix:** Recheck status inside the existing resize state guard immediately before performing the resize. Test the interleaving explicitly.

**S2. U23 expects a frame that `process_request` does not queue.**
U23, lines 489–491, `session.rs:930–934,1067–1083`. **Code.**

Calling `process_request` directly on an exited pane returns `Err(Value)`. `handle` queues that error. The specified test's channel will contain no snapshot error unless the test reproduces that outer handling.

**Fix:** Exercise the production request-and-error-queue path or assert the returned error separately.

**S3. Several must-not clauses lack a corresponding breakage.**
N1–N5, lines 605–615, mutant table. **Design.**

Examples include sending unsolicited pushes without subscription, sending repeated resyncs while outstanding, double-releasing a permit, and leaking a permit on writer failure. M-v changes snapshot recording, which does not exercise repeated `ResyncSent` pushes. U3 exercises successful writing only.

**Fix:** Add distinct mutants and tests for these paths, including a failing multipart writer with a held permit and a positive subscribed control for I11.

**S4. The protocol promises atomic delivery beyond what the transport supplies.**
M4, line 604, §5, `wire.rs:57–70`. **Code + Design.**

The writer can successfully write part zero and fail on part one. One channel entry guarantees atomic admission and contiguous writing. The client can still receive a prefix.

**Fix:** State the guarantee in terms of admission, ordering and client-side completion. Require clients to discard incomplete sets on disconnect and test a failure after the first complete frame.

### NIT

- **N1 — Inlined contract, lines 101, 162–166.** **Code.** `Claim` also contains `pane_id` at `session.rs:147–152`. `test_attachment` independently constructs `OutputAttachment` at `1704–1719`. Correct both descriptions.
- **N2 — Test inventory, lines 503, 637.** **Code.** The landed `tests/pane.rs` contains 34 `#[test]` declarations, not 33. Update the count.

## A1b-2b-2 — rows

### BLOCKING

**B1. The cut leaves an inherited test that must fail.**
§3, lines 157–162, §Tests, lines 294–297, 2b-1 U14, lines 460–465. **Design.**

U14's third case creates a `Synced` pane with an older generation and `FINAL` output. It requires a complete `screen` followed by `pane_exited`.

The rows child must instead send `rows` followed by `pane_exited`. Editing only I1a and U27 cannot satisfy the inherited suite.

**Smallest fix:** Explicitly migrate U14's third case to U12's rows behavior. Preserve U14's `NeedResync`, `ResyncSent`, unchanged baseline and over-budget cases. Update Files, Acceptance and Definition of Done.

**B2. The prohibition on pushed screens contradicts OQ1.**
§3 step 3, lines 159–162, §4, lines 176–180, What NOT to do, line 352. **Design.**

A pane exits in `ResyncSent` with a 24×80 final screen. The required exit step pushes a complete screen. The prohibition expressly forbids that operation.

**Smallest fix:** Restrict the prohibition to ordinary updates and recovery while the pane is alive. Explicitly retain the final-screen exception.

**B3. Rotation does not guarantee progress under byte pressure.**
§3, lines 141–155, N3, U9. **Design.**

Suppose a pane needs a 3.9 MiB update and another pane continuously emits smaller updates. At each tick, 256 KiB of earlier updates remain reserved. The large pane is visited first and deferred, after which the smaller pane acquires newly available capacity. This can repeat indefinitely.

If the large pane exits while another pane remains live, its final rows and exit may remain outstanding indefinitely. U9 drains the channel completely between passes and cannot expose this.

**Smallest fix:** Once a previously deferred, admissible update is first in rotation and still lacks byte capacity, prevent later updates from continually consuming its required capacity. Add a deterministic partial-drain test including an exiting pane.

**B4. The 200 MB requirement is incompatible with allowed pane sizes and counts.**
M4, line 386, §3, lines 148–152. **Code + Design.**

The landed server permits 64 panes at up to 1000×1000 cells (`session.rs:24,504,960–961`). Even four bytes per visible cell across those panes would exceed 200 MB before scrollback, clones, serialization or queues. The actual cell representation requires more.

I8 measures one particular pane workload at one instant. It cannot demonstrate the universal requirement.

**Smallest fix:** Scope the RSS threshold to an explicitly defined workload and measure the incremental memory attributable to slow-subscriber updates. If 200 MB is intended as a global server limit, that requires a separate resource-admission policy.

### SHOULD

**S1. U12 does not exercise reservation refusal as claimed.**
§3 step 2a, line 145, U12, lines 278–281, mutant explanation, lines 317–319. **Design.**

Holding all eight entry permits causes the pre-check to skip `look`. No reservation occurs. M-u may still fail if the exit step runs, but the claimed reservation-path evidence is absent.

**Fix:** Hold fewer than eight permits while exhausting the byte budget. Keep the channel free. Assert that the frames seam ran and the reservation was refused. Retain entry saturation as a separate case.

**S2. I8 can consume its own completion evidence.**
I8, lines 238–245. **Design.**

The client receives the pushed `DONE` while draining, just before the fixture renames its marker file to `DONE`. The first loop consumes that frame. The second waits for another `DONE`, but the pane is now idle.

The marker may also be absent at the first sample if the fixture has yet to write its initial 256 KiB.

**Fix:** Track marker completion and pushed completion independently throughout both loops. Initialize the marker to zero before triggering the fixture.

**S3. I15 can fail during a correct incremental repaint.**
I15, lines 249–252, `tests/fixtures/full-screen.pl`. **Code + Design.**

The updater can issue `resync` halfway through the repaint. An immediate snapshot can correctly contain neither the final rows nor `FILL_READY`. The fixture continues producing output afterward.

**Fix:** Continue processing snapshots, resyncs and rows until the marker is observed or the deadline expires. Enforce the frame limit throughout.

**S4. Several mutant claims do not establish their stated protections.**
N1–N4, lines 387–395, mutant table. **Design.**

- M-x sends extra rows. It cannot prove that a missing changed row is detected.
- M-z covers mode-only updates through I5. A cursor-only omission can survive.
- No named mutant stores a deferred update for later.
- No named mutant sends unchanged idle updates.
- M-k must contend with the independent 4 MiB permit cap. Merely bypassing the encoding rejection can produce `Deferred` instead of transmitted rows.

**Fix:** Add individual breakages for omitted changed rows, cursor-only updates, idle updates and retained deferred data. Describe M-k's actual mechanism and expected failing assertion precisely.

**S5. The pre-fix evidence contradicts both I6 and I15.**
E1, line 402, pre-fix paragraph, lines 414–416. **Design.**

I6's positive control requires `rows` after the recovery snapshot, so 2b-1 cannot pass it. I15 permits a `resync` followed by a qualifying snapshot, so 2b-1 can pass it. E1 currently claims every integration test fails.

**Fix:** Classify I6 as behaviorally red and I15 as a compatibility control. Make E1 and the pre-fix paragraph agree.

### NIT

- **N1 — §5, line 187.** **Design.** A scroll through identical blank rows produces unchanged hashes. “Scrolls resend every row” exceeds the diff algorithm's behavior. Describe changed visible rows instead.
- **N2 — Definition of Done, line 422.** **Code.** Ordinary `git diff --stat` omits the five new untracked fixtures in an uncommitted working tree. Include an untracked-file inventory in verification.

## Cross-spec assessment

The proposed `SentState` sequencing lock, single-entry update admission, permit ownership through `Drop`, attachment-specific announcements and generation-under-parser-lock pattern are sound foundations.

The landed A1b-2a wrappers are broadly compatible with the proposed cut. The significant remaining issues concern shutdown ownership, the acknowledgement boundary, inherited behavioral tests and claims exceeding what the queue and transport guarantee.

The operator-facing intents should be revised after those issues are resolved. In particular, neither child currently establishes that the only possible last-screen loss is an update exceeding 4 MiB.

## Gate output

The dispatched **review brief** contains no `## Rules` section and specifies read-only, offline review. Its acceptance requires findings and unchanged repositories.

Actual verification output:

```text
$ git --no-optional-locks status --short --branch
## task/v1.50.0/review-trex-a1b2b-r4-astra

$ git -C /Users/cliang/src/gitrepo/personal/t-rex --no-optional-locks status --short --branch
## v0.0.2...origin/v0.0.2

$ git -C /Users/cliang/src/gitrepo/personal/t-rex rev-parse HEAD
05324821e9c0a22ea1aa954dc92157633b6a6a94

$ _agent_audit
_agent_audit exit=0

$ grep -c '^| M-' <2b-1 spec>
21
$ grep -c '^| M-' <2b-2 spec>
13
$ grep -c 'OutFrame {' src/server/session.rs
15
$ rg -c '^#\[test\]' tests/pane.rs
34
```

Final cleanliness checks:

```text
review status exit=0
t-rex status exit=0
```

Both short-status commands produced empty output.

| Gate | Result |
|---|---|
| `_agent_audit` | PASS, exit 0 |
| `make test` | SKIPPED — includes network listeners and Git-writing fixture commands prohibited by this dispatch |
| `make test-pytest` | SKIPPED — includes network listeners prohibited by this dispatch |
| ShellCheck | N/A — no shell files changed |
| Cargo gates and mutants | NOT RUN — implementation gates of the two unbuilt child specs |
| Review M1 | PASS — findings include locations, counterexamples and proposed fixes |
| Review N1 | PASS — no repository edits or networked commands |

No other review output, `docs/assets/` content or `memory-bank/` content was accessed.

**Changed files: None.**
