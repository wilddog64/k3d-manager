# t-rex v0.0.2 child A1b-2a — exit ownership, delivery and publication (fixes races that exist today)

**Status:** DRAFT — rev 3, 2026-12-12 (Claude); rev 2 got a second blind review from Astra (`gpt-6.3-astra`): NOT READY, 4 blocking / 4 should / 2 nit, all folded in below; rev 3 is prototyped end to end in a scratch copy with real results (below); not yet reviewed again; intents pending operator approval
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — live updates; this child is its first half)
**Split from:** [`t-rex-v0.0.2-child-a1b2-live-updates.md`](t-rex-v0.0.2-child-a1b2-live-updates.md) (status SPLIT; kept as history). Its other half is [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md), which depends on this child's landed contract.
**Reviews:** rev 1 [`r1`](../assets/2026-12-12-t-rex-a1b2a-r1-astra-review.md), rev 2 [`r2`](../assets/2026-12-12-t-rex-a1b2a-r2-astra-review.md) (Astra)
**Depends on:** A1b-1, LIVE-VERIFIED (t-rex `04dc0a21`, fixes `d3e3ea50`, `96417514`; branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` at `96417514`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents" (the A1b-2 request); the split into 2a and 2b is Claude's, for the operator to confirm with the intents

## Goal

Races exist in A1b-1 today, independent of any live-update feature; each is reachable with plain `new_pane`, `list`,
detach and reattach, SIGTERM or shutdown. After this child, with no protocol change, no new message, field or env var,
and no updater or `subscribe`:

1. A pane's `pane_exited` is written to a client **at most once, unconditionally**, and is **never lost after a failed
   write**; it never precedes that attachment's own `pane_created`; a stale owner can neither hide an exit nor be
   cleared by the wrong attachment; `list` never shows a pane whose exit is delivered or queued to the asking client.
2. `bye` is admitted only when nothing is left to report, or when a stated deadline has passed.
3. The server does not decide to exit, and shutdown does not drop a published exit, while a creation is in progress;
   once the decision (or SIGTERM) is taken, new creations are refused.

Out of scope: everything in A1b-2b (subscribe, `rows`, `resync`, the updater, sent state, permits).

## What is guaranteed, said plainly

- After the writer's write of a complete `pane_exited` frame returns success the pane is marked **delivered**
  (terminal): no attachment is ever sent that exit again. If the socket accepted the bytes and the client died before
  reading them, the exit is not retried. A write that fails or fails part way leaves the pane **not delivered** and
  reportable to the next attachment.
- **Ownership never moves while the old writer may still write.** The next connection's handler waits (at most
  `PRIOR_WRITER_WAIT`, 1 s) for the previous attachment's writer to finish. If it has not finished, the new connection
  is **refused** with the existing `{"t":"error","msg":"another client is attached"}`, its slot is released, and it does
  not attach, scan or claim; a client already retries on that message (`reattach_first_frame` in `tests/pane.rs`).
  The wait is not extended or forgotten: `prev_writer` still names the unfinished writer, so the next attempt waits for
  that same one. This is why the at-most-once guarantee has no exception.
- Visible change: a client that reconnects at once may see the existing refusal once more than before (only when the old
  writer is stuck for over 1 s), and its first frame may be delayed by milliseconds. The teardown order in `handle`
  is unchanged.
- At shutdown frames may still be dropped (A1b-1 allows it): only when the shared 7 s deadline passes (item 4).

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan). 2. Works with no agent and no
settings file. 4. Password prompts are human-only: no input byte, output byte or cell text is logged.

## Coordinator decisions checked against the code (Claude, 2026-12-12)

| Decision | Verdict | What changed |
|---|---|---|
| A. `in_flight: Option<u64>`; readers compare to the current attachment id | Sound, with additions | Claims are made while holding the `output` lock and checking the attachment is current (no late acquisition). Terminal `PaneState.delivered`, set by the writer after a complete write, makes `to_report` and `list_items` false for a retained `Arc<Pane>` and for the interval before map removal. |
| B. Publication barrier | Sound | `creating` is taken under `gate` together with the `stopping` check **before** the `SpawnRequest` is sent. `Engine::begin_stop()` sets `stopping` under the gate unconditionally; `try_begin_exit(require_created)` is the daemon's decision, refusing while `creating > 0`. |
| C. One critical section; derived predicate | Sound | `to_report(att)` = status set, published, not delivered, `in_flight != Some(att)`. No `exit_pending` flag. |
| New 1. `bye` and exits | Sound, **one mechanism** | `admit_bye` is the only place that queues exits at shutdown and `bye`: one bounded loop under the `output` lock. Producers outside the lock (lifecycle thread, `finish_create`, attach scan) carry a counted `Claim` taken under the same lock; `admit_bye` waits for the count to reach 0, then queues every unreported exit with `try_send`, then `bye`; a full channel means release, wait, retry. |
| New 2. Ownership transfer | Sound, **refusal not fallback** | `begin_attachment` waits for the previous completion, and on timeout returns false without touching `prev_writer`; `handle` refuses the connection. The rev 2 fallback (attach anyway) is removed. |

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex at `96417514`:
- `src/server/session.rs` whole file (1068 lines): `PaneState`/`Pane` :41-54, `OutFrame` :55-59, `OutputAttachment`
  :61-65, `Engine` :128-137, `live_count` :174, `detach_output` :205-225, `orderly_shutdown` :226-295, `spawn`
  :298-336, `spawn_loop` :345-388, `lifecycle_loop` :433-503, `queue_exit` :520-552, `handle` :554-662 (writer :576-598;
  scan :599-630; teardown :654-661, with the comment that the handler releases the slot before the closer),
  `process_request` :663-821 (`list` :668-688), constants :24-26, test module :1024-1068.
- `src/server/daemon.rs` :115-133 (the loop; the signal path skips the exit decision); `src/server/listen.rs` :184-207
  (slot, closer, `ready_rx.recv()` blocks the accept loop until `ready()`), :193 handshake write timeout 2 s, :217-222
  `write_timeout_ms` (default and maximum 5000).
- `tests/pane.rs`: `read_reply` :170-179, `pane_survives_detach_and_reattach` :306, `snapshot_tolerates_pushed_pane_exited`
  :769, `sigterm_reports_late_killed_pane_before_bye` :806; fixtures `exit3.sh`, `cat.sh`.
- `docs/ui-protocol.md` :20-34. k3d-manager `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` §2 (Finished panes), §4.

## The contract this child lands (2b builds on exactly this; do not rename)

All in `src/server/session.rs`, private unless marked:

```rust
struct PaneState { status: Option<Value>, in_flight: Option<u64>, published: bool, delivered: bool,
                   reaped_at: Option<Instant>, input_stalled: bool }
impl PaneState { fn to_report(&self, att: u64) -> bool {
    self.status.is_some() && self.published && !self.delivered && self.in_flight != Some(att) } }
struct OutputAttachment { id: u64, closing: bool, tx: SyncSender<OutFrame>, completed: Completion }
type Completion = Arc<(Mutex<bool>, Condvar)>;
struct QueuingGuard(Arc<AtomicUsize>);                       // Drop: fetch_sub(1)
struct Claim { output: OutputAttachment, status: Value, _queuing: QueuingGuard }
const CREATE_WAIT: Duration = Duration::from_secs(7);        // the one shared shutdown budget (creation wait + bye admission)
const PRIOR_WRITER_WAIT: Duration = Duration::from_secs(1);
// Engine gains: creating: AtomicUsize, queuing: Arc<AtomicUsize>, gate: Mutex<()>,
//               prev_writer: Mutex<Option<Completion>>, #[cfg(test)] spawn_probe: Mutex<Option<SpawnProbe>>
impl Engine {
    fn claim_exit(&self, pane: &Pane, attachment: Option<u64>) -> Option<Claim>;
    fn claim_exit_with(&self, pane: &Pane, attachment: Option<u64>, between: &dyn Fn()) -> Option<Claim>;
    fn release_exit(&self, pane: &Pane, attachment_id: u64);
    fn wait_creation(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;
    fn admit_bye(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;   // true = nothing outstanding, every unreported exit queued
    fn begin_attachment(&self, attachment: OutputAttachment, limit: Duration, on_wait: &dyn Fn()) -> bool; // false = refused, nothing changed
    pub fn begin_stop(&self);                                           // stopping = true under gate, unconditionally
    pub fn try_begin_exit(&self, require_created: bool) -> bool;        // daemon decision; sets stopping itself
    fn orderly_shutdown_with(&self, limit: Duration, seam: &dyn Fn(ShutdownPhase));   // orderly_shutdown() = (CREATE_WAIT, no seam)
    fn spawn(self: &Arc<Self>, rows: u16, cols: u16, env: Vec<(String, String)>, cwd: Option<String>) -> Result<CreateGuard, &'static str>;
}
enum ShutdownPhase { WaitingCreation, WaitingExitQueue }
struct CreateGuard { engine: Arc<Engine>, pane: Option<Arc<Pane>> }     // pane(), publish(), Drop publishes then decrements
fn finish_create(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, guard: &CreateGuard) -> Result<(), Value>;
fn report_existing_pane(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, pane: &Arc<Pane>) -> bool;
fn report_existing(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>);
fn queue_exit(engine: &Engine, pane: Arc<Pane>);
fn after_write(engine: &Engine, pane: &Arc<Pane>);                       // delivered = true, in_flight = None, leave the map
fn writer_loop<W: Write>(engine: &Engine, attachment_id: u64, rx: &Receiver<OutFrame>, w: &mut W, close: &dyn Fn());
fn list_items(engine: &Engine, attachment_id: u64) -> Vec<Value>;
fn process_request(engine: &Arc<Engine>, attachment_id: u64, kind: Option<&str>, v: &Value, tx: &SyncSender<OutFrame>) -> Result<(), Value>;
```

Meaning, which 2b relies on:
- `in_flight == Some(id)`: a `pane_exited` was queued to attachment `id` and not yet written or failed. `delivered` is
  terminal and set only by `after_write`; `in_flight` is set only inside `claim_exit_with` and `admit_bye`.
- `claim_exit_with`: under the `output` lock; refuses if no current attachment, it is `closing`, or `att` is not
  current; runs `between()` (test seam); under the pane `state` refuses unless `to_report(current id)`; sets
  `in_flight`; increments `queuing` before the `output` lock is released; returns the `Claim`. The producer keeps the
  `Claim` until its send has returned. `release_exit` clears only `Some(attachment_id)`.
- `admit_bye(limit, on_wait)`: loop; each pass takes the `output` lock; if `queuing == 0` or the deadline has passed:
  for every pane with `to_report(current id)` set `in_flight` and `try_send` its `pane_exited` (on failure release it
  and stop the pass: the channel is full); if every exit was queued set `closing` and `try_send` `bye` (a full channel
  undoes `closing`); success returns `queuing == 0`. Otherwise release the lock, call `on_wait()`, sleep 5 ms, retry. At
  the deadline one last pass queues what fits, sets `closing`, queues `bye` if it fits, and returns false. So `bye` is
  admitted only when nothing is left to report, or at the deadline.
- `begin_attachment`: clones `prev_writer`; waits (5 ms polls, `on_wait` each) until it is completed or `limit` passes;
  on timeout returns false and changes nothing (no attach, `prev_writer` unchanged); on success stores the new
  `completed` in `prev_writer`, attaches, returns true. `completed` is set by `handle` after it joined its writer.
- `try_begin_exit(require_created)`: under `gate`: false if `creating > 0`; else `require_created ? (was_created &&
  live_count == 0) : !was_created`; on true sets `stopping`. `spawn` checks `stopping` and increments `creating` under the
  same `gate`. `begin_stop` is the unconditional version.
- Lock order: `gate` alone; `output` -> pane map -> one pane's `state` -> parser. `after_write` takes `state`, releases
  it, then the map.

## Change

### 1. State (`session.rs`)
`in_flight: bool` -> `Option<u64>`; new `published`, `delivered` (false in `spawn_loop`'s initialiser :362-371);
`to_report`; `OutputAttachment.closing` (set only by `admit_bye`); aliases `Completion`, test-only `SpawnProbe`
(clippy `type_complexity`). `detach_output`'s sweep clears only `Some(attachment_id)`.

### 2. Claiming (`claim_exit_with`, `release_exit`)
As the contract. Replaces three copies of "lock state; if in_flight skip; else set in_flight" (`orderly_shutdown`
:256-268, `queue_exit` :526-536, `handle` :605-617). No claim can follow a detach (it holds `output`, which
`detach_output` takes to un-current the attachment before it sweeps).

### 3. Creation barrier and publication
`spawn(self: &Arc<Self>, ..) -> Result<CreateGuard, _>` begins with the gate block (refuse if `stopping`, else
`creating += 1`), builds the `CreateGuard`, and every early `Err` drops it (counter returns). A `#[cfg(test)]` probe is
called with the current `creating` immediately **after the `SpawnRequest` send succeeds and before the reply is
awaited**. `finish_create` queues `pane_created` (blocking), then `guard.publish()` (even if that send failed), then
`report_existing_pane`; `Drop` publishes, then decrements. `report_existing` replaces the attach-time scan in `handle`.

### 4. Shutdown, `admit_bye`, daemon (`orderly_shutdown_with`, `daemon.rs`)
`orderly_shutdown_with(limit, seam)`: `begin_stop()`; spawner barrier; `Shutdown` to the lifecycle thread; record
`spent` = the time `wait_creation(limit, ..)` took; the existing live-pane wait (`kill_after() + 3 s`); then
`admit_bye(limit - spent, ..)` (one shared budget: the creation wait and bye admission together never exceed `limit`);
then the existing 500 ms writer wait. The old per-pane reporting loop is **removed** (it is inside `admit_bye`).
`daemon.rs`: the exit condition becomes `signaled || (has_created && try_begin_exit(true)) || (idle_due &&
try_begin_exit(false))`, and `engine.begin_stop()` is called right after the loop, **before** `accept_thread.join()`,
on every path (so a SIGTERM no longer leaves a window in which `spawn` is accepted).

Outcomes when the deadline passes (deadline only; there is no other case in which an exit is dropped):
- creation still pending: the unpublished pane is skipped and `bye` is queued; the guard still publishes it on drop, so a
  later attachment is sent its exit (U12).
- `admit_bye` deadline with a producer outstanding or a full channel: exits that did not fit are not queued (their
  `in_flight` is released, `delivered` false: the next attachment reports them), `bye` is queued if it fits, `closing`
  is set (U14, U24). A1b-1 already permits dropping frames at shutdown.

Worst-case table. Completion bounds are the waits this spec adds or keeps; socket timeouts are per operation and can
repeat when `write_all` makes partial progress, so no wall-clock maximum is claimed.

| Wait | Kind | Bound |
|---|---|---|
| handshake write | socket timeout, per write | 2 s |
| frame write | socket timeout, per write (`T_REX_SERVE_WRITE_TIMEOUT_MS`, max) | 5 s |
| next connection waits for the previous writer (blocks the accept loop) | completion bound, new | 1 s, then refusal |
| spawner barrier, accept-thread join | existing, no bound added | - |
| creation wait + `admit_bye` | completion bound, new, one shared deadline | 7 s total |
| live-pane wait (`kill_after()` default 2 s, max 10 s, plus 3 s) | existing | 5 s default, 13 s max |
| writer completion | existing | 0.5 s |
| sum of the completion bounds | arithmetic only | 12.5 s default, 20.5 s with the largest kill interval, plus up to 1 s in the accept loop |

Why `PRIOR_WRITER_WAIT` is 1 s: before the previous handler joins its writer it has already shut the socket
(`close_writer`), so a pending write fails at once and the join takes milliseconds; a longer wait only delays the
accept loop (its blocking is the reason: `ready()` fires after the attach and the scan, so a second client's handshake
answer waits behind it, and the client's handshake timeout is 2 s). A timeout now costs one refusal and retry, not a
duplicate, so there is no reason to wait longer. `ready()` stays after the scan because shutdown after the accept join
must find the attachment to report and say `bye` to (`sigterm_reports_late_killed_pane_before_bye`, :806); signalling
it earlier would let SIGTERM skip a connection that is mid-attach.

### 5. Delivery and the writer (`writer_loop`, `after_write`, `handle`)
`writer_loop` is the old writer thread body: a failed write (including a partial one) closes and stops; a complete
`pane_exited` write calls `after_write` (delivered, clear `in_flight`, leave the map, in that order, `state` released
before the map is locked); `detach_output` at the end. `handle`: at its top
```rust
if !engine.begin_attachment(OutputAttachment { id, closing: false, tx: tx.clone(), completed: completed.clone() },
                            PRIOR_WRITER_WAIT, &|| {}) {
    let mut w = writer;
    let _ = wire::write_frame(&mut w, br#"{"t":"error","msg":"another client is attached"}"#);
    release(); closer(); return;           // `ready` is dropped unused: the accept loop's recv() returns
}
```
then spawn `writer_loop`, `report_existing`, `ready()`; the teardown order (`detach_output`, `release()`,
`close_writer()`, `drop(tx)`, join the writer, set `completed`) is unchanged.

### 6. `list` and queue_exit
`list_items` hides a pane when `s.delivered || s.in_flight == Some(attachment_id)` (the interval between
`delivered = true` and map removal is covered). `queue_exit(engine, pane)` (lifecycle thread) claims with `None`,
`try_send`s, releases on failure. `process_request` gains `attachment_id`; `new_pane` is `Ok(guard) =>
finish_create(..)`.

### 7. Protocol doc, CHANGELOG
`docs/ui-protocol.md`: one paragraph **after the whole message table and the Screen paragraph**: "On the attachment that
created a pane, `pane_exited` for it follows its `pane_created`. A pane's `pane_exited` is written to a client at most
once: once a complete frame has been written it is not sent again, even if the client never read it; if a write fails,
the next client to attach is sent it. A client that reconnects while the previous connection is still closing may be
refused with `another client is attached` and should retry." `CHANGELOG.md` one line. Protocol version stays 1.

## Proven in a scratch copy (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline)

| Check | Result |
|---|---|
| `cargo fmt --check`; `cargo clippy --all-targets -- -D warnings` | clean |
| `cargo test`, all suites, three consecutive runs | green each time: lib 42 (17 existing + 25 new), `tests/pane.rs` 33 (31 + 2), every other suite unchanged |
| Unit tests on `96417514` | do not compile (the new API does not exist); pre-fix column = compile failure. I1, I2 pass on `96417514` (normal-path guards) |
| Mutants M-a..M-z (26) | all red on their named test; none compile-failed or timed out |

Size: about 400 added and 160 removed production lines in `session.rs` (after `cargo fmt`), 6 in `daemon.rs`, 25 unit
tests, 2 integration tests, 1 fixture. It is the largest A1b-2 child and still one Luna run in the prototype's shape; if
the worker reports it does not fit, the cut is item 5's refusal plus `begin_attachment` (U18, M-r, M-t, M-u) into a
follow-up, which leaves ownership transfer open, so prefer not to cut.

## Tests

Fixture (mode 0700 copy like the others): `exit-now.sh` — `#!/bin/sh` then `exit 3`.

Unit tests (`session.rs` test module, gains `use super::*;`). Helpers: `Rig` (engine whose `Drop` calls `stop()`),
`new_guard`, `published_pane` (real PTY running `/bin/cat`), `output`/`attach`, `mark_exited`, `in_flight`, `kinds(rx)`
(non-blocking), `exit_frame`, `FailAfter(n)`. **No test sleeps to win a race or observes silence over a time window**:
interleavings are call order, hooks (`between`, `on_wait`, `seam`, probe) or channels blocked on with a long timeout.

U1. `stale_owner_cannot_hide_exit` — stale `in_flight = Some(1)`; attach 2; `list_items(2)` shows it; `report_existing(2)`
    queues one `pane_exited`; `in_flight == Some(2)`; `list_items(2)` then hides it.
U2. `late_acquisition_refused_after_detach` — after `detach_output(1)` a claim for 1 is `None` (also after attach 2);
    claim for 2 succeeds (control); a later claim for 1 leaves `Some(2)`.
U3. `failed_send_clears_only_its_own_claim` — `release_exit` for 1 leaves `Some(2)`; for 2 clears.
U4. `list_hides_only_the_current_attachments_claim` — `in_flight = Some(1)`: listed for 2, not for 1.
U5. `exit_waits_for_publication_and_follows_created` — unpublished guard: `queue_exit` queues nothing; after
    `finish_create`: `pane_created`, `pane_exited`.
U6. `pane_published_even_when_created_send_fails` — receiver dropped: `finish_create` is `Err`, pane `published` before the
    guard drops; attach 2 reports it.
U7. `dropping_the_guard_publishes_the_pane` — guard dropped without `finish_create`: published.
U8. `full_channel_releases_the_claim` — capacity 1 plus filler: `queue_exit` leaves `in_flight == None`; after draining a
    second `queue_exit` delivers one `pane_exited`, `Some(1)`.
U9. `creation_is_counted_from_the_request_and_returns_to_zero` — the probe, run after the request is submitted, records
    `creating == 1` **and calls `engine.try_begin_exit(false)`, which must be false and leave `stopping` unset**; after
    the guard drops `creating == 0`; with 64 panes `spawn` is `Err` and `creating == 0` (Astra S3).
U10. `creation_wait_is_counted_and_bounded` — no guard: true at limit 0; with a guard and 60 ms: false after >= 60 ms,
    `on_wait` ran; after the drop true.
U11. `shutdown_waits_for_creation_then_reports_exit_once` — guard held, attachment 1; `orderly_shutdown_with(30 s, seam)`
    on another thread, the seam sending on a channel at `WaitingCreation`; the test blocks on it (10 s limit); then
    `kinds(rx)` is empty; `finish_create`, drop the guard, join; frames `pane_created`, `pane_exited`, `bye`.
U12. `shutdown_bound_expiry_drops_the_unpublished_exit_but_not_for_later_attachments` — guard held,
    `orderly_shutdown_with(80 ms)`: frames exactly `bye`; drop the guard (published); `detach_output(1)`; attach 2:
    `report_existing(2)` queues `pane_exited`.
U13. `bye_waits_for_an_exit_being_queued` — a `Claim` held; `admit_bye(10 s, hook)`; the hook enqueues the exit and drops
    the claim; returns true, hook ran once, frames `pane_exited`, `bye`; afterwards a claim on another exited pane is `None`.
U14. `bye_is_admitted_after_the_bound_and_says_so` — a `Claim` never released; `admit_bye(40 ms)` returns false, frames
    exactly `bye`; `in_flight == Some(1)` until `detach_output(1)` clears it; attach 2 reports it.
U15. `claim_check_and_claim_are_one_step` — `between` asserts `engine.output.try_lock().is_err()`.
U16. `delivered_exit_is_never_claimed_again` — claim, `after_write`, pane left the map, detach, attach 2: a stale
    `claim_exit(&pane, None)` is `None`, `report_existing(2)` queues nothing.
U17. `writer_marks_delivered_only_after_a_complete_write` — `writer_loop` with `FailAfter(5)`: closed, `delivered` false,
    `to_report(2)` true, still in the map; then with a `Vec<u8>`: delivered, left the map (the test detaches first so the
    channel closes).
U18. `next_attachment_waits_for_the_previous_writer_and_is_refused_on_timeout` — attachment 1 begins (true); attachment 2
    with an `on_wait` that completes 1: true after one wait, current is 2, `prev_writer` is 2's; attachment 3 with 40 ms
    and nothing completing: **false, current stays 2, `prev_writer` still 2's completion**; attachment 4 then waits for the
    same completion (hook completes 2): true, current 4. (Astra B3: timeout never transfers ownership.)
U19. `exit_decision_counts_creations_as_live` — with a guard held `try_begin_exit` is false for both modes, even after
    `mark_exited`; after the drop true and sets `stopping`; `spawn` is `Err`, `creating == 0`.
U20. `idle_decision_needs_no_creation_and_no_pane` — fresh engine true; with a pane false.
U21. `list_hides_a_delivered_pane_before_it_leaves_the_map` — `delivered = true` set by hand, the pane still in the map:
    `list_items` is empty for attachments 1 and 2 (Astra B1); control: before it, one item.
U22. `stopping_refuses_creation_even_while_one_is_in_progress` — guard held, `begin_stop()`, `spawn` is `Err`, `creating`
    unchanged; after the drop 0; a fresh engine: `begin_stop()` then `spawn` is `Err`, `creating == 0` (Astra B2; the
    daemon call site is a one-line change checked in the diff, and by `sigterm_reports_late_killed_pane_before_bye`).
U23. `bye_follows_every_unreported_exit` — two exited published panes, nobody claimed: `admit_bye` returns true, frames
    `pane_exited`, `pane_exited`, `bye`.
U24. `full_channel_never_loses_an_exit_to_bye` — Astra's sequence: capacity 1 with a filler; `queue_exit` fails and
    releases (`in_flight == None`, `queuing == 0`); `admit_bye(10 s, hook)` where the hook drains the channel into a list:
    returns true after two waits; the drained frames in order are `filler`, `pane_exited`, `bye`; `in_flight == Some(1)`.
U25. `creation_wait_and_bye_admission_share_one_deadline` — guard held, a `Claim` held, `orderly_shutdown_with(60 ms)`:
    every phase the seam saw is `WaitingCreation` (admission got a zero budget, so it never waited) and frames are
    exactly `bye`. (Astra S2.)

Integration (`tests/pane.rs`):
I1. `fast_exit_reports_created_then_exited_then_bye` — `exit-now.sh` as the only pane; raw reads: `pane_created`,
    `pane_exited` (code 3), `bye`; the server exits 0 within 8 s.
I2. `exit_while_detached_reported_once_on_reattach` — a live `cat.sh` pane and an `exit3.sh` pane waiting for `GO_FILE`;
    the client sends `detach` and **reads until EOF on its socket (8 s limit) before** `GO_FILE` is created, so the exit
    cannot reach the first client; wait for the child to be gone; `reattach_first_frame` retries up to **8 s** on
    `another client is attached` (the 1 s writer wait and the 3 s read timeout fit inside); the first frame is
    `pane_exited` (code 3); raw `list` then returns `panes` with only the live pane. (Astra S4.)

Every existing test (31 in `tests/pane.rs`, other suites) stays green unchanged.

## Mutants (each a compiling single-site change on the fix, count-checked, run alone against its named test)

| Id | Change | Test | Result |
|---|---|---|---|
| M-a | `to_report`: `in_flight != Some(att)` -> `in_flight.is_none()` | U1 | red |
| M-b | `claim_exit_with`: attachment-mismatch test -> `false` | U2 | red |
| M-c | `release_exit` clears unconditionally | U3 | red |
| M-d | `list_items`: hide on `in_flight.is_some()` | U4 | red |
| M-e | `to_report`: drop `published` | U5 | red |
| M-f | `finish_create`: publish only if the send succeeded | U6 | red |
| M-g | `CreateGuard::drop`: no `publish()` | U7 | red |
| M-h | `queue_exit`: no `release_exit` on a failed send | U8 | red |
| M-i | `claim_exit_with`: does not set `in_flight` | U8 | red |
| M-j | `creating` incremented after the reply is received instead of before the request | U9 | red |
| M-k | `wait_creation`: `while false` | U10 | red |
| M-l | `orderly_shutdown_with`: no `wait_creation` | U11 | red |
| M-m | claim check made on a cloned copy, `output` lock released before `between()` | U15 | red |
| M-n | `admit_bye`: act without checking `queuing` (`if true`) | U13 | red |
| M-o | `claim_exit_with`: ignore `closing` | U13 | red |
| M-p | `to_report`: drop `!delivered` | U16 | red |
| M-q | `writer_loop`: ignore a failed write | U17 | red |
| M-r | `begin_attachment`: do not wait (`while false`) | U18 | red |
| M-s | `try_begin_exit`: ignore `creating` | U19 | red |
| M-t | `begin_attachment`: attach after the wait expired (`break` for `return false`) | U18 | red |
| M-u | `begin_attachment`: replace `prev_writer` before waiting | U18 | red |
| M-v | `list_items`: ignore `delivered` | U21 | red |
| M-w | `begin_stop`: no store | U22 | red |
| M-x | `admit_bye`: admit `bye` after a failed exit send (`if true`) | U24 | red |
| M-y | `admit_bye`: report no exits | U23 | red |
| M-z | `orderly_shutdown_with`: pass the full `limit` to `admit_bye` | U25 | red |

The worker re-runs them on its tree and Claude re-runs them at verify.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-6; unit tests U1-U25 and helpers |
| `src/server/daemon.rs` | item 4, the exit-decision lines and one `begin_stop()` call |
| `tests/pane.rs` | I1, I2 and the `reattach_first_frame` helper |
| `tests/fixtures/exit-now.sh` | new (untracked) |
| `docs/ui-protocol.md` | item 7, one paragraph after the table |
| `CHANGELOG.md` | item 7, one line |

No `Cargo.toml`, `listen.rs`, `wire.rs` or README change.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny
  check`; CI covers Ubuntu and macOS. `#![forbid(unsafe_code)]`; no new crate; no print macros under `src/server/`; no
  input, output or cell text in any log or error. LF line endings.
- Lock order in the contract. No lock is held across a blocking send or wait; `admit_bye` holds `output` only across
  non-blocking `try_send`s. `in_flight` is set only in `claim_exit_with` and `admit_bye`; `delivered` only in `after_write`.
- Tests: hooks and channels, never sleeps, decide interleavings.

## What NOT to do

- No protocol change beyond the doc paragraph and the existing refusal message; no knob.
- No updater, `subscribe`, `rows`, `resync`, permits or `OutFrame` field change (2b).
- Do not change the 2 s kill escalation, the write timeout, `listen.rs`, or the order of `handle`'s teardown steps.
- Do not add an `exit_pending` flag, a fallback that attaches after a timeout, or a sleep to win a race in a test.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`.

## Contract readers

Changed: `PaneState.in_flight` (type), `published`, `delivered` (new), `OutputAttachment.closing` (new), `queue_exit`,
`process_request` signatures, `Engine::spawn` return type, the writer thread body, the connection handler's start (refusal),
the daemon's exit decision and signal path. Greps on `96417514`:
- `in_flight` — all in `session.rs`: :43, :221-222, :259-262 and :283, :368, :529-532 and :549, :609-612 and :627, :676.
  Nothing outside this file.
- `OutputAttachment {` literals: `handle` :565-569. Writer thread :576-598 (now `writer_loop`/`after_write`).
- `queue_exit(` — def :520, one caller :491. `engine.spawn(` — one caller :698. `process_request(` — def :663, one
  caller :644. `orderly_shutdown` — one caller `daemon.rs:131`, signature unchanged.
- `live_count`, `was_created`, `stopping` — `daemon.rs:119-120` (changes), `session.rs:240`, `spawn` :303 and
  `spawn_loop` :353-355 (unchanged), `stop`/`orderly_shutdown` (set under `gate`).
- `handle(` — `daemon.rs:108` via `listen.rs:serve_clients`'s callback: `ready` may now be dropped unused (accept loop's
  `ready_rx.recv()` :207 returns `Err`, which it ignores) and `release` is called before `closer` on the refusal path.
- `serve_clients` blocks on `ready_rx.recv()` (:207): the new wait extends that block by at most `PRIOR_WRITER_WAIT`.
- `docs/ui-protocol.md` :20-34 (one paragraph after the table). Protocol readers: `src/wire.rs`, `src/client/connect.rs`,
  `tests/wire.rs` (unchanged), `tests/pane.rs` `read_reply` :170-179 (unchanged), A2's client (future; must retry on the
  refusal, as `reattach_first_frame` does).
- Env vars and files: none read or written by this change.

## Acceptance

```yaml
must:
  - id: M1
    text: A pane's pane_exited is written to a client at most once, with no exception, and is never lost after a failed write (including a half-written frame); a stale owner can neither hide an exit from a later attachment, show a queued or delivered pane in the list, nor be cleared by the wrong attachment; a retained reference to a delivered pane can never deliver it again.
  - id: M2
    text: On the attachment that created a pane, pane_created precedes pane_exited; a pane becomes reportable to later attachments even when its pane_created could not be sent.
  - id: M3
    text: bye is admitted only when no exit is being queued and every unreported exit has been queued, or when the shared 7 s deadline of the creation wait and bye admission has passed (with the stated outcome); a last pane that exits at once yields pane_created, pane_exited, bye.
  - id: M4
    text: The server does not decide to exit while a creation is in progress, and after the decision, on SIGTERM and in shutdown, new creations are refused; a new connection never attaches while the previous attachment's writer may still write (it is refused with another client is attached after 1 s).
must_not:
  - id: N1
    text: A claim for an attachment that is no longer current changes a pane's in_flight mark, a failed send clears a newer owner's mark, a stale mark hides an exit, a claimed exit is left claimed after its send failed, or the claim's attachment check is made outside the lock that protects it.   # mutants M-a, M-b, M-c, M-d, M-h, M-i, M-m
  - id: N2
    text: pane_exited is queued for an unpublished pane, a pane stays unreported because its pane_created send failed or its guard dropped without finish_create, or the creation counter is taken after the pane is visible or after the request is submitted.   # mutants M-e, M-f, M-g, M-j
  - id: N3
    text: shutdown proceeds past a creation in progress inside the bound, queues bye while an exit is being queued, after a failed exit send, or without reporting a pending exit, lets a claim succeed after bye, uses more than one shared deadline, or the decision to exit ignores a creation in progress; spawn is accepted after begin_stop.   # mutants M-k, M-l, M-n, M-o, M-s, M-w, M-x, M-y, M-z
  - id: N4
    text: A delivered exit is claimed again or listed, a failed or partial write marks the pane delivered, or a new connection attaches, scans or claims while the previous writer is unfinished (including after the wait expired), or a refused attempt forgets the unfinished writer.   # mutants M-p, M-q, M-r, M-t, M-u, M-v
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    command: by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green; unit tests U1-U25 do not compile on 96417514 (compile failure recorded as the pre-fix column); mutants M-a..M-z applied (count==1), each red on its named test
    intent: "On my Mac, Claude runs all of t-rex's tests and then sabotages the new exit-handling code twenty-six different ways; each sabotage must be caught by its own test, which proves the tests can really see the bugs. In plain terms: when a pane closes, its 'closed' message is written to the screen client at most once, with no exception, and is never lost if the connection broke before it was written; it never arrives before the 'created' message and never shows up in the pane list after it was delivered; the server never says goodbye while a closed-message is still waiting to be queued; a new pane being started keeps the server alive and, once the server is shutting down, no new pane is accepted; and a client that reconnects too fast is told to retry instead of being attached while the old connection is still finishing. The one thing it does not promise: if the connection accepted the bytes and the client crashed before reading them, that closed-message is not sent again."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the exit handling is steady before live screen updates are built on top of it."
interface:
  - src/server/session.rs claim_exit, claim_exit_with, release_exit, wait_creation, admit_bye, begin_attachment, begin_stop, try_begin_exit, finish_create, report_existing, writer_loop, after_write, list_items, queue_exit (module-private except begin_stop and try_begin_exit; unit-test seams)
  - docs/ui-protocol.md v1 messages unchanged (ordering, at-most-once and retry paragraph added)
```

## Definition of Done

- Change items 1-7 present; U1-U25, I1, I2 present and green; the 31 existing `tests/pane.rs` tests and every other
  suite unchanged and green, twice.
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git diff --stat` lists exactly `src/server/session.rs`, `src/server/daemon.rs`, `tests/pane.rs`, `docs/ui-protocol.md`,
  `CHANGELOG.md`; `git status --short` shows exactly one untracked file, `tests/fixtures/exit-now.sh`.
- Mutants M-a..M-z each applied alone and red on the named test.
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings — rev 2 to rev 3 (Astra review of A1b-2a rev 2)

| Id | Finding (short) | Disposition |
|---|---|---|
| B1 | delivered pane reappears in `list` before map removal | Applied: `list_items` hides `delivered`; U21, M-v |
| B2 | SIGTERM skips the creation gate | Applied: `begin_stop()` under the gate, called by `orderly_shutdown_with` and by the daemon before the accept join on every path; U22, M-w; the daemon line is a diff check plus the existing SIGTERM test |
| B3 | six-second fallback duplicates delivery | Applied, simpler than rev 2: a timeout refuses the connection and changes nothing, the fallback and its "duplicate possible" text are removed everywhere; bound lowered 6 s -> 1 s (reason in item 4); U18, M-t, M-u |
| B4 | shutdown can lose a claimed exit to `bye` without a bound expiring | Applied: the reporting loop is folded into `admit_bye`; `bye` only after every exit is queued, a full channel waits; drop outcome only at the deadline; U24, U23, M-x, M-y |
| S1 | `ready()` blocks the accept loop | Kept the order and named why (shutdown must find the attachment), short bound, documented in item 4 and Contract readers |
| S2 | shutdown budget incomplete | Applied: one shared 7 s deadline (U25, M-z) and the worst-case table separating socket timeouts from completion bounds, no wall-clock claim |
| S3 | U9 does not prove counting starts before the request | Applied: probe after the request is submitted, with a `try_begin_exit` check; M-j moved after the reply |
| S4 | I2 detach barrier and timeouts | Applied: read until EOF before `GO_FILE`; reconnect loop 8 s |
| N1 | stale test references | Applied: references renumbered (U9, U12/U14, U18) |
| N2 | stale source reference | Applied: `pane_survives_detach_and_reattach` is at `tests/pane.rs:306` |

## Review findings — earlier rounds (one line per id; the 2b spec carries the 2b dispositions)

Astra rev 1 of 2a: B1 `bye` before a claimed exit -> counted `Claim` + `admit_bye`; B2 stale pane re-delivery -> `delivered`;
B3 detach vs old writer -> `begin_attachment`; S1 7 s not a bound -> stated outcomes; S2 daemon kills a replacement ->
`try_begin_exit`; S3 U9 scheduling -> seams; S4 I2 wrong connection -> retry on refusal; S5 more mutants -> M-g, M-j, M-m,
M-n, M-o; NIT 1 protocol sentence after the table; NIT 2 `git status --short` in DoD.
A1b-2 rev 2 (Astra, Fable): the 2a ones are applied here (Astra B1 `to_report`, B2 creation barrier and publication, B5
`exit-now.sh`, S1 late acquisition, N1 goal wording; Fable B1 ids compared, B2 U5, S2 publish regardless, S5 mutants
M-a, M-c, NIT 1 honest pre-fix column); the rest (Astra B3, B4, B6, S2-S8, N2; Fable B3, B4, S1, S3, S4, S6, S7, NIT 2-7)
belong to 2b and are in its table.
