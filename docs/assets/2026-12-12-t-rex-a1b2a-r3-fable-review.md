# Review: t-rex v0.0.2 child A1b-2a exit ownership spec, rev 3 (blind, read-only)

## Verdict

**READY WITH FIXES: do not dispatch rev 3 as committed.** 1 BLOCKING, 2 SHOULD, 8 NIT.

The core design held up. I could not find an interleaving that loses, doubles or reorders an exit, leaks a counter, deadlocks, or leaves the server unable to accept a client. The blocking item is a guarantee the spec states (Goal 1, M1, the E1 intent) that the design does not deliver on the wire.

**How I checked.** I built my own implementation of the spec's contract (items 1-6 plus the `daemon.rs` change) in a scratch copy of t-rex at `96417514`, cargo offline, on this Mac. It is my reading of the spec, not the author's prototype. Each finding says "ran" or "read". The scratch copies are deleted; both repos are unchanged (t-rex clean at `9641751`, k3d-manager clean). I did not read `docs/assets/` or any other review output.

## BLOCKING

### B1. A `panes` reply can list a pane after the same client has received its `pane_exited` (ran)

**Where:** spec Goal 1 ("`list` never shows a pane whose exit is delivered or queued to the asking client"), item 6, M1, and the E1 intent ("never shows up in the pane list after it was delivered"). Code: `src/server/session.rs:671-688`. The spec's `list_items(..)` followed by `queue_json(..)` has the same shape.

**Interleaving:**
1. The connection thread runs `list_items(att)`; pane `b` is still alive or not yet claimed, so it is included.
2. The lifecycle thread reaps `b`, claims it and `try_send`s `pane_exited(b)`.
3. The connection thread queues the `panes` frame it already computed.

On the wire the client sees `pane_exited(b)` and then `panes` with `b` as `alive:true`. The exit is sent at most once, so nothing corrects it later.

**Evidence:** one client creates an `exit3.sh` pane, releases it, and sends `list` in a loop.

| Build | Rounds with the pane listed after its exit |
|---|---|
| Unmodified `96417514` | 31 of 600 |
| Spec as written (my implementation) | 5 of 300 |
| With the fix below | 0 of 1,800 (three runs of 600) |

I also saw it 3 times in about 1,350 rounds of a plain detach/reattach stress, for example `pane_exited` for pane 372 followed by `panes` listing 372 as alive.

**Proposed fix (prototyped):** in the `list` arm, take the `output` lock, compute `list_items`, and `try_send` the `panes` frame while still holding it. On a full channel, release, sleep 5 ms and retry; on `Disconnected`, return the error. This is the `admit_bye` pattern and keeps the lock order `output -> map -> state`.
- A claim made before the lock hides the pane; a claim made after it queues the exit behind the reply.
- A blocking send under the lock is not an option: the writer's `detach_output` needs `output` while the channel is still open, which deadlocks.
- All 31 existing `tests/pane.rs` tests stayed green with it.
- **Test and mutant:** a `between` seam between computing and sending that asserts `engine.output.try_lock().is_err()` (as U15 does); the mutant releases the lock before the send.

**Alternative:** keep the code and reword Goal 1, M1, the E1 intent and the protocol paragraph to say a `panes` reply may list a pane whose `pane_exited` was already received, and clients must ignore it (ids are never reused). That changes approved intent text, so it needs re-approval, and A2 and 2b inherit the rule.

## SHOULD

### S1. Nothing tests that `handle` obeys the refusal; add one unit test before dispatch (ran)

**Where:** item 5, M4, N4, and the author's first named gap.

**Input:** change `if !engine.begin_attachment(..)` in `handle` so the result is ignored. All 31 existing `tests/pane.rs` tests still passed against my implementation, because no integration test can hold a writer for over 1 s after the slot is released; U18 calls `begin_attachment` directly, so it cannot see this either. The result is a connection that holds the slot, answers requests, is never the current attachment, and never receives an exit.

**Smallest deterministic test (prototyped, about 1.0 s, no sockets, static scan still green):**
- Begin an attachment by hand whose completion is never set, then `detach_output` it.
- Create one exited, published pane.
- Call `handle` with `io::empty()` as reader, a shared `Vec<u8>` writer, and closures that record their names.
- Assert:
  - elapsed time is at least `PRIOR_WRITER_WAIT`;
  - the bytes written are exactly one frame, `another client is attached`;
  - the recorded calls are exactly `["release", "closer"]`, so `ready` and the reader wake never ran;
  - `engine.output` is `None`;
  - `prev_writer` is still the unfinished completion;
  - the pane's `in_flight` is `None` and `delivered` is false.

It went red on the mutant above. Add that mutant to N4.

### S2. Mutant M-x is equivalent under U24 in a straightforward implementation (ran)

**Where:** Mutants table M-x, U24, the N3 clause "after a failed exit send", and the Definition of Done line requiring every mutant red.

**Input:** U24 exactly as written (capacity 1, filler, hook drains). With the `bye` block's condition replaced by `if true`, U24 still passes: same two waits, same frames `filler`, `pane_exited`, `bye`. Under the `output` lock with no concurrent receiver, if the exit's `try_send` found the channel full, so does `bye`'s. No hook-driven test can tell the two apart.

The author's table says red, so their mutation site must differ from the one-line description. A worker reading only that line may not be able to meet the Definition of Done.

**Proposed fix:** either state the exact mutation, or redefine M-x as "`admit_bye` does not release the claim after a failed exit send". The next pass then skips the pane and queues `bye` without it. I ran that against U24 and it is red (one wait instead of two; frames `filler`, `bye`).

## NIT

1. **Item 4, `admit_bye(limit - spent, ..)`** (read): `Duration - Duration` panics on underflow, and `spent` exceeds `limit` whenever the creation wait expires. Say `saturating_sub`. U12 and U25 would catch a literal reading.
2. **Contract, `admit_bye`** (read): behaviour with no current attachment is unstated. It must return at once. If a worker waits to the deadline, every shutdown without a client takes 7 s and `server_exits_when_idle_without_panes` (5 s limit) fails.
3. **Item 4, the 500 ms writer wait** (read): the old code took `completed` from the `output` clone it already held. After `admit_bye` the writer may have detached, so say to capture the completion before calling `admit_bye`.
4. **Contract, lock order** (read): "`gate` alone" contradicts `try_begin_exit`, which must read `live_count` (map, then state) while holding `gate`. If a worker reads `live_count` before taking the gate, a creation that completes in between is killed by the exit decision. State `gate -> map -> state` for `try_begin_exit` only.
5. **Item 5, `completed`** (read): it is set only on `handle`'s normal return. A panic on that thread after `begin_attachment` leaves `prev_writer` unfinished forever, so every later client is refused. A drop guard that sets it removes the case.
6. **"What is guaranteed", second bullet** (read and ran): "a client already retries on that message (`reattach_first_frame` in `tests/pane.rs`)" is not true at head. The helper does not exist yet, nothing under `src/` handles the message, and `pane_survives_detach_and_reattach` (:306) and `output_drained_while_detached` (:352) would fail if refused. No practical impact: 0 refusals in about 1,350 immediate reattaches.
7. **U22 and the B2 disposition** (ran): "checked … by `sigterm_reports_late_killed_pane_before_bye`" is wrong. With the `begin_stop()` line removed from `daemon.rs`, that test and the rest of the suite stay green, because `orderly_shutdown_with` calls `begin_stop` itself.
8. **References** (read):
   - The 2 s handshake write timeout is `listen.rs:150`, not `:193`.
   - The `handle` call is `daemon.rs:111-112`, not `:108`.
   - The test module starts at `session.rs:1013`.
   - Contract readers says `stop` sets `stopping` under `gate`, but `Engine::stop` (:188) is not in the Change list and has no caller at head.

## The two named test gaps

- **`handle`'s refusal path:** yes, add a test before dispatch (S1).
- **`begin_stop()` call in `daemon.rs`:** no test needed; a diff check is enough. Without the line, a `new_pane` arriving between the loop exit and `orderly_shutdown` is created, hung up and reported in order. A deterministic test would have to win a race against the 50 ms daemon poll. Only the claim in NIT 7 needs correcting.

## Checked and found sound

**Concurrency**
- **Exactly once across detach and reattach (ran):** about 1,350 rounds of create, release, detach at a varying 0-95 ms offset, read to EOF, reattach, poll `list`. Every pane's `pane_exited` arrived exactly once across the two connections, split about evenly between the old and the new one. None lost, none doubled.
- **Ownership transfer (read):** a producer holding a stale `Claim` can only send into the old channel. That is either written by the old writer (marked delivered before the next attachment can begin) or fails once the writer is joined, and `release_exit` clears only its own mark.
- **Lock order (read):** no cycle among `output`, map, `state` and `gate`. `begin_attachment` holds no lock while it waits.
- **`admit_bye` (read; U24 ran):** exits and `bye` are queued under one lock, `closing` stops later claims, and a full channel retries. The writer detaches before it drops its receiver, so a dead writer ends the loop early.

**Refusal path (ran, S1 test)**
- `ready` is dropped at return, so the accept loop's `recv()` returns.
- The slot is released even if `release()` were forgotten, because the guard lives inside the closure.
- `prev_writer` is unchanged and nothing is claimed.

**Shutdown and SIGTERM (ran)**
- 200 rounds of SIGTERM followed 0-62 ms later by `new_pane`: 122 created inside the window, 78 refused with `spawn failed`.
- In every round each `pane_created` came before its `pane_exited`, each exit appeared exactly once, `bye` was last, and the server exited 0 within 8 s.
- 150 further rounds with the request sent first gave the same result.

**Tests**
- **Determinism:** my versions of U11, U12, U24 and U25 passed 40 consecutive runs on this Mac (ran; the other unit tests and CI were not run).
- **U9's 64 real panes:** fits a 256-descriptor limit alongside 12 parallel two-pane tests, three runs (ran).
- **I1 and I2 (read, not run):**
  - `process_gone` is true only after the server has reaped the child, so I2's wait is meaningful.
  - The exit is the first frame whether the attach scan or the lifecycle thread sends it.
  - I1's code 3 cannot be replaced by a signal.
- **Other mutants (read):** each of the other 25 is distinguishable by its named test. M-l is caught only by U11's 10 s channel timeout.

**Scope**
- **Existing suites unchanged (ran):** all 31 `tests/pane.rs` tests, the 17 lib tests and every other suite were green against my implementation; `cargo clippy --lib -- -D warnings` was clean on it.
- **Counts and greps (ran):**
  - 31 tests in `tests/pane.rs` and 17 lib tests at head.
  - The `in_flight`, `queue_exit(`, `engine.spawn(`, `process_request(` and `orderly_shutdown` reader lists are complete.
  - No caller of the changed API exists outside `session.rs`, `daemon.rs` and `listen.rs:154`.
- **Size:** about 330 production lines in my version; one worker run is plausible.
