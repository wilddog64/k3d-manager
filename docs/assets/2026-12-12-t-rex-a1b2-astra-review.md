# Review verdict — NOT READY

I completed the independent, read-only review against t-rex `v0.0.2` at `96417514`. The opt-in subscription and snapshot-based recovery are sound design choices. The current draft has blocking ordering defects, incompatible test fixtures, and gaps in its acceptance evidence.

## BLOCKING

### B1. A fast exit can precede `pane_created`

**References** — Change §2, §6. `src/server/session.rs:329–335,373–378,482–493,520–552,698–700`.

The following interleaving violates M3.

1. The spawner starts `final.sh` and sends `LifeMessage::Add`.
2. The child exits before the connection thread receives the spawn result.
3. The lifecycle thread reaps it. The pane has not been announced yet, so §6 retains the existing direct `queue_exit` path.
4. The writer receives `pane_exited` before `pane_created`.

Taking `SentState` around the creation reply cannot prevent this because the lifecycle thread never takes that lock.

The spec needs an explicit publication state established before the child becomes visible to the lifecycle thread. Test 13 should exercise an immediately exiting child.

### B2. Orderly shutdown bypasses final-row sequencing

**References** — Change §6–7, M3, N5. `src/server/daemon.rs:119–131`, `src/server/session.rs:226–295`.

When the last subscribed pane exits, `live_count()` becomes zero as soon as the lifecycle thread records its status. The daemon can enter `orderly_shutdown()` before `reader_done` or the updater's next tick.

`orderly_shutdown()` independently queues `pane_exited` and `bye`, without consulting the proposed `exit_pending`, `reader_done`, or sent generation.

Consequently, a pane that prints `FINAL` immediately before exiting can lose its final update even after a successful initial snapshot. The same race applies during SIGTERM.

The shutdown producer needs to participate in subscribed exit sequencing. The draft's list of `OutFrame` producers also omits this producer.

### B3. Subscription membership has no safe synchronization contract

**References** — Change §2–3, §6. `src/server/session.rs:205–225,520–552,654–661`.

`queue_exit` must determine whether a pane is announced, but announcement is represented inside `SentState`, which the lifecycle thread is forbidden to acquire.

A straightforward implementation that acquires it creates a serious failure mode. A subscribed snapshot holds `SentState` while blocked on the full writer channel. The reaper then waits behind that snapshot before processing other children.

A separately maintained membership flag also needs defined atomicity. Otherwise, a pane can be observed alive during subscription, exit through the direct path, and subsequently be added to the updater's announced set.

Specify how attachment identity, membership, publication and pending exits are synchronized, including the existing `output` mutex in the lock order.

### B4. Test 8 cannot pass with the specified fixture

**References** — Tests 8, Files, N1. `tests/fixtures/producer.sh:1–5`, `tests/pane.rs:336–366`.

The existing fixture:

- Writes **2 MiB of NUL bytes**, rather than 16 MiB of changing visible output.
- Prints `PRODUCER_DONE`.
- Sleeps 200 ms and exits.
- Never creates an end-marker file.

NUL output does not produce the sustained visible changes required to fill the update queue. The pane can also exit before the two-second stall finishes.

Changing this fixture would undermine the existing detached-output test, which expects the producer to exit. The Files section needs a separate controlled producer fixture.

### B5. Test 15 cannot reliably create the specified oversized diff

**References** — Tests 15, Files, M-n. `tests/fixtures/fill.sh:1–9`, `tests/fixtures/full-screen.pl`, `tests/pane.rs:496–514`.

`fill.sh` writes colored ASCII `X` characters once, then sleeps indefinitely. It neither draws wide characters nor accepts a repaint command.

If the initial snapshot completes after filling, no subsequent repaint occurs. If it completes during filling, the updater can observe multiple small changes instead of one oversized diff.

`full-screen.pl` provides an input-triggered repaint, but even that repaint can cross multiple updater ticks. A deterministic oversized-diff test needs control over the generation seen by the updater, or a unit-level test of the completed diff.

### B6. The proposed budget does not bound temporary memory

**References** — Change §4 steps 3–8, N1. `src/server/session.rs:841–847,884–918,945–972`.

For a 1000×1000 truecolor pane, the draft instructs the updater to clone the screen, encode and retain changed rows, build frames, and then check their total size.

A worst-case repaint can produce approximately 130 MB of encoded data before rejection. The parser grid, cloned cells, allocated cell strings, frame buffers and other panes remain additional memory consumers.

The 4 MiB queue budget cannot establish the stated 200 MB RSS guarantee with this algorithm. Stop accumulating data as soon as the prospective update exceeds the budget. Define whether the RSS limit applies to the particular test workload or every supported pane configuration.

### B7. Several named mutants lack reliable detection

**References** — Tests 4, 8, 10, 11, 14, 15, Acceptance E1.

| Mutant | Failure in the proposed evidence |
|---|---|
| M-b | Test 8's fixture cannot reliably generate queue refusal. Even with a corrected producer, a budget refusal and a channel `try_send` failure are different paths. |
| M-c | `burst.pl` can finish before the initial snapshot. A correct implementation may never push `MARK`, while a no-tick implementation can still coalesce the burst into a single parser read. |
| M-k | Starting an updater on attach does not necessarily produce frames if its announced-pane set remains empty. Test 11 observes frames only. |
| M-l | Racing a 2 ms counter against 100 ms snapshots gives no controlled interval between cloning and enqueueing. The required three failures in five runs are scheduling-dependent. |
| M-n | Test 15 cannot establish that one oversized diff was observed. Its fixture also has no second repaint. |

These are acceptance blockers because the draft explicitly requires each mutant to fail its named test.

## SHOULD

### S1. Define counter ownership and rollback

**References** — Change §4, Test 16. `src/server/session.rs:576–598`.

If the updater increments counters after successful `try_send`, the writer can consume and decrement the frame first. Incrementing before sending requires rollback on both full and disconnected channels.

A writer failure also drops queued frames without passing through the normal successful-write path.

Require reservation before publication, exactly-once release on every drop path, and accounting independent of `SentState`. Otherwise the writer can block behind a snapshot holding that mutex while waiting for queue space.

Test 16 should cover failed enqueue, writer failure and receiver teardown.

### S2. The reply-capacity guarantee is too strong

**References** — Change §4 step 8, N1. `src/server/session.rs:26,619–624,907–912,938–943`.

Eight permitted update frames plus eight queued snapshot parts fill all 16 slots. The next reply can block.

The update limit reserves capacity against updates alone. Existing blocking snapshot sends can consume all remaining capacity. Define the intended reply guarantee and distinguish it from the existing client-paced snapshot behavior.

### S3. Resize can expose mismatched dimensions and generation

**References** — Change §1, §4. `src/server/session.rs:766–781,823–847`.

The existing resize path releases the parser lock after `set_size` and updates `p.size` afterwards. An updater that reads the parser and separately reads `p.size` can observe the new generation with old dimensions.

Require dimensions from the same locked screen instance, or preserve the existing state-lock protection consistently. Also specify whether a resize from 80 to 100 columns and back to 80 between ticks must trigger resync. Comparing only the final size misses that sequence.

### S4. Full-screen hashing needs a CPU and latency bound

**References** — Change §4 steps 3–5, §7.

A continuously changing million-cell pane requests up to 62.5 million cell visits per second. At the draft's worst-case encoding estimate, this approaches 8 GB/s of serialized data before additional encoding and allocation work.

The updater holds the attachment-wide sequencing lock during this work. A one-character change in a large pane can delay another pane's snapshot, new-pane publication and detach.

Require measured worst-case tick duration, bounded temporary allocation, and cancellation checks during expensive processing. The one-second teardown assertion needs to account for an updater already processing a large screen.

### S5. Exit and resync need an explicit terminal-state contract

**References** — Change §6, §8, M3, Test 9. `src/server/session.rs:583–590,801–818`.

A pane awaiting resync is explicitly allowed to exit without its final screen. M3 currently requires final rows without that exception.

Additionally, after the writer removes the pane, a snapshot racing its exit can return `unknown pane` instead of `pane exited`. Test 9 permits only the latter.

A2 needs documented handling for both errors when a resync request crosses an exit. It also needs to know when to discard outstanding snapshot state.

### S6. Detach and reattach need attachment-specific exit ownership

**References** — Change §6–7. `src/server/session.rs:205–225,520–552,583–598,654–658`.

The existing lifecycle path clones `OutputAttachment`, releases the output mutex, then updates the pane's in-flight flag. Detach can clear that flag between those operations.

A stale producer can subsequently mark the pane in flight for the old attachment while the new attachment scans finished panes. The new attachment can skip the exit, and the old producer's failed send can clear the flag after that scan.

Bind pending and in-flight ownership to an attachment identity, or specify an equivalent synchronization mechanism. Test 14 currently exercises only live panes.

### S7. Several integration tests need synchronization barriers

**References** — Tests 3–5, 7, 9–10, 12–14.

| Test | Concrete failure scenario |
|---|---|
| 3, 5 | A loaded CI runner takes over 300 ms to obtain the baseline snapshot. The intended change is already present. |
| 4 | `MARK` is captured in the initial snapshot before any pushed update. |
| 7 | `cat.sh` prints `READY` after the initial snapshot, producing a legitimate update during the idle window. |
| 9 | `final.sh` exits before the baseline snapshot on every run, leaving the final-row assertion unexercised. |
| 10 | Reading a partially rewritten variable-width integer can give an apparent regression unrelated to frame ordering. |
| 12 | A previously queued initial resync is mistaken for a duplicate subscription effect. |
| 13 | A helper that skips pushes can conceal a push arriving before `pane_created`. |
| 14 | Detach removes the connection-handler and writer threads as well as the updater. The attached pre-subscribe thread count is therefore the wrong detached baseline. |

Input-triggered fixtures, explicit readiness markers and raw frame-order assertions would make these tests substantially more reliable.

### S8. Clarify the pre-fix and mutant evidence

**References** — Acceptance E1, pre-fix note.

The blanket requirement that tests 1–18 are red contradicts the explicit statement that test 11 passes on the baseline. Tests 16–18 depend on types absent from the baseline, so their compilation failures cannot establish behavioral regression coverage.

The mutant range also contains no M-g or M-m. Record the exact mutant inventory and separate baseline behavioral failures, compile failures, and the already-green invariant.

## NIT

- **Change §1, §3** — `gen` is reserved in Rust edition 2024 (`Cargo.toml:4`). Use `generation` or `r#gen`.
- **Two deliberate changes §1** — `tests/pane.rs` currently contains 31 `#[test]` declarations. Clarify which 29 tests the draft counts.
- **Contract readers** — Include `Engine::orderly_shutdown` among the `OutFrame` producers.

## Remaining assessment

The sequencing lock correctly prevents an older updater clone from following a newer snapshot **provided** both paths retain the lock through enqueueing and the writer never needs it.

The opt-in protocol preserves the existing request/reply helpers. The `resync` design is appropriate for large panes, and the existing `MAX_FRAME` splitting strategy is suitable for individual rows.

Tests 1, 2, 6, 11, 16, 17 and 18 are feasible with the synchronization qualifications above. M-a, M-d, M-e, M-f, M-h and M-i have suitable intended assertions. M-j needs a corrected teardown baseline.

I would resolve the blocking findings before assigning a single implementation run.

## Gate output

The dispatched review brief has no `## Rules` section. Its acceptance gate is E1, an offline review with both repositories unchanged.

Actual verification output:

```text
_agent_audit exit 0
## task/v1.50.0/review-trex-a1b2-astra
## v0.0.2...origin/v0.0.2
96417514f6758f92b8e17c6e12757243625dceec
Both diff checks passed
```

| Gate | Result |
|---|---|
| `_agent_audit` | PASS, exit 0 |
| `git diff --check`, both repositories | PASS |
| Working-tree cleanliness | PASS, both clean |
| ShellCheck | Not applicable, no shell files changed |
| `make test`, `make test-pytest` | Not run under the read-only review brief |
| Cargo formatting, Clippy, tests, deny | Not run. These belong to the reviewed implementation draft |
| Mutant executions | Not run. The implementation does not yet exist |

No networked commands were run. No other reviewer reports were consulted.

**Changed files — none.** Both repositories and `memory-bank/` remain untouched.