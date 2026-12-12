# t-rex v0.0.2 child A1b-2a — exit ownership, delivery and publication (fixes races that exist today)

**Status:** DRAFT — rev 2, 2026-12-12 (Claude); rev 1 got a blind review from Astra (`gpt-6.3-astra`): NOT READY, 3 blocking / 5 should / 2 nit, all folded in below; rev 2 is prototyped end to end in a scratch copy with real results (below); not yet reviewed again; intents pending operator approval
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — live updates; this child is its first half)
**Split from:** [`t-rex-v0.0.2-child-a1b2-live-updates.md`](t-rex-v0.0.2-child-a1b2-live-updates.md) (status SPLIT; kept as history). Its other half is [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md), which depends on this child's landed contract.
**Review of rev 1:** [`docs/assets/2026-12-12-t-rex-a1b2a-r1-astra-review.md`](../assets/2026-12-12-t-rex-a1b2a-r1-astra-review.md)
**Depends on:** A1b-1, LIVE-VERIFIED (t-rex `04dc0a21`, fixes `d3e3ea50`, `96417514`; branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` at `96417514`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents" (the A1b-2 request); the split into 2a and 2b is Claude's, for the operator to confirm with the intents

## Goal

Races exist in A1b-1 today, independent of any live-update feature. Reviewers found them in the A1b-2 spec; each is
reachable with plain `new_pane`, `list`, detach and reattach, or with shutdown:

1. **A stale owner hides an exit.** `PaneState.in_flight` is a `bool`. A producer that cloned attachment X's output can
   set it after X detached and cleared it; attachment Y then skips the exit (and `list` hides the pane) although nothing
   will ever write it.
2. **An exit can be written before its `pane_created`**, and a fast-exiting last pane can lose both: the daemon sees no
   live panes, `orderly_shutdown` runs before the connection thread has queued `pane_created`, and `bye` closes the
   writer; a replacement pane that is being created can be killed by that shutdown.
3. **A claimed exit can be left behind `bye`** (the claim and the enqueue are separate events), **delivered twice**
   (map membership is the only record of delivery, and a retained pane reference or a detach racing the old writer
   re-delivers it), or **cleared by the wrong owner**.

After this child: a pane's `pane_exited` is delivered to an attachment **at most once after a complete write**, and is
**never lost after a failed write** (it stays reportable to the next attachment); it never precedes the attachment's
own `pane_created` for that pane; `bye` is never queued while an exit is being queued; a stale owner can neither hide an
exit nor be cleared by the wrong attachment; and the server does not decide to exit, and shutdown does not drop a
published exit, while a creation is in progress (shutdown waits at most 7 s, and the spec says what happens then).
**No protocol change, no new message, no new field, no new env var, no updater, no `subscribe`.** `docs/ui-protocol.md`
gains one ordering sentence.

Out of scope: everything in A1b-2b (subscribe, `rows`, `resync`, the updater, sent state, permits).

## What is guaranteed, said plainly (Astra B3; replaces rev 1's "exactly once")

- After the writer's write of a complete `pane_exited` frame returns success, the pane is marked **delivered** and no
  attachment, present or later, is ever sent that exit again. If the socket accepted the bytes but the client died
  before reading them, the exit is **not** retried: delivery is **at most once after a successful write**.
- A write that fails, or fails part way (a half-written frame counts as failed), leaves the pane **not delivered**; the
  attachment's claim is cleared and the exit is reportable to the next attachment. It is **never lost after a failed
  write**.
- At server shutdown frames may still be dropped (A1b-1 allows it: `try_send`, 500 ms wait). With the new waits an exit
  of a published pane is queued before `bye` unless a bound expires; the outcomes are in item 4.
- Visible behaviour for a client that detaches and reconnects at once: unchanged order of events (the slot is released
  before the socket is closed, as `handle` does today). The one new thing: the **next attachment's handler waits, up to
  6 s, for the previous attachment's writer to finish** before it attaches and scans, so a client reconnecting
  immediately sees its handshake complete and its first frame delayed by that wait, normally a few milliseconds
  (the writer's socket was shut down by the closer, so its pending write fails at once). If the wait expires (not
  expected), the new attachment proceeds and a duplicate exit becomes possible; this is stated in the protocol doc
  as "at most once" only when the previous connection has finished.

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file.
4. Password prompts are human-only: no input byte, output byte or cell text is logged.

## Coordinator decisions checked against the code (Claude, 2026-12-12)

| Decision | Verdict | What changed |
|---|---|---|
| A. `in_flight: Option<u64>`; readers compare to the current attachment id | Sound, with additions | Late **acquisition** is closed by making every claim while holding the `output` lock and checking the attachment is still current (`claim_exit_with`). Late **delivery** (Astra B2) needs a terminal state: `PaneState.delivered`, set by the writer after a complete write; `to_report` is false once it is set, so a retained `Arc<Pane>` can never re-claim. |
| B. Publication barrier | Sound, three changes since rev 1 | (1) The creation count is taken under a `gate` mutex **before** the `SpawnRequest` is sent, together with the `stopping` check. (2) The daemon's no-live-panes decision is **restored** (rev 1 dropped it): `Engine::try_begin_exit(require_created)` takes the same gate, refuses while `creating > 0`, and sets `stopping` itself, so an accepted creation keeps the server alive and, once the decision is taken, `spawn` refuses new creations as today (Astra S2). SIGTERM and the idle path still shut down regardless. (3) The wait bound has a stated outcome (Astra S1). |
| C. One critical section; derived predicate | Sound | `PaneState::to_report(att)` = status set, published, **not delivered**, `in_flight != Some(att)`. No `exit_pending` flag. The updater-side wait is 2b. |
| New 1. Claim and enqueue are one step as far as `bye` is concerned (Astra B1) | Sound, **smaller than directed** | Direction: hold the `output` lock across claim and `try_send` for non-blocking producers, and a counted guard for blocking ones. One mechanism covers both: every successful claim returns a `Claim` that carries a counted `QueuingGuard` (incremented **inside the claim, under the `output` lock**); the producer drops it after its send returns. `admit_bye` takes the `output` lock, and admits `bye` only when the count is 0, then sets `closing` on the attachment under the same lock, after which `claim_exit_with` refuses. Holding the lock across `try_send` adds nothing once the count exists, and would make the non-blocking producers hold the lock during an encode. |
| New 2. Ownership must not move while the old writer may still complete a write (Astra B3) | Sound, resolved outside the writer thread | `Engine.prev_writer` holds the previous attachment's completion handle; `begin_attachment` (called at the top of `handle`) waits for it, bounded 6 s, before `attach_output` and the scan. The teardown order in `handle` is unchanged, so what a client sees on detach is unchanged apart from the first frame of the next attachment possibly waiting a few ms. |

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex at `96417514`:
- `src/server/session.rs` whole file (1068 lines). In particular: `PaneState`/`Pane` :41-54, `OutFrame` :55-59,
  `OutputAttachment` :61-65, `Engine` :128-137, `live_count` :174, `detach_output` :205-225, `orderly_shutdown` :226-295,
  `spawn` :298-336, `spawn_loop` :345-388, `lifecycle_loop` :433-503 (sets `status` at :487, calls `queue_exit` at
  :491), `queue_exit` :520-552, `handle` :554-662 (writer :576-598 removes a pane from the map after its exit frame is
  written; attach-time scan :599-630; teardown :654-661, including the comment that the handler releases the slot
  before it calls the closer), `process_request` :663-821 (`list` :668-688, `new_pane` :690-703), constants :24-26, test
  module :1024-1068.
- `src/server/daemon.rs` :115-133 (the loop that decides to exit and calls `orderly_shutdown`); `src/server/listen.rs`
  :184-207 (the slot, the closer, `ready`) and :218 (write timeout).
- `tests/pane.rs` helpers :141-245 (`read_reply` :170-179 buffers any `pane_exited` it meets while waiting for a reply),
  `pane_survives_detach_and_reattach` :190-210 (its retry loop accepts a successful handshake, which is not enough:
  the server checks attachment availability after the handshake), `snapshot_tolerates_pushed_pane_exited` :769,
  `sigterm_reports_late_killed_pane_before_bye` :806; fixtures `exit3.sh` (waits for `$GO_FILE`, then `exit 3`), `cat.sh`.
- `docs/ui-protocol.md` :20-34 (the message table, then a paragraph).
- k3d-manager `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` §2 (Finished panes), §4.

## The contract this child lands (2b builds on exactly this; do not rename)

All in `src/server/session.rs`, private to the module unless marked:

```rust
struct PaneState { status: Option<Value>, in_flight: Option<u64>, published: bool, delivered: bool,
                   reaped_at: Option<Instant>, input_stalled: bool }
impl PaneState {
    fn to_report(&self, attachment_id: u64) -> bool {
        self.status.is_some() && self.published && !self.delivered && self.in_flight != Some(attachment_id)
    }
}
struct OutputAttachment { id: u64, closing: bool, tx: SyncSender<OutFrame>, completed: Completion }
type Completion = Arc<(Mutex<bool>, Condvar)>;
struct QueuingGuard(Arc<AtomicUsize>);                       // Drop: fetch_sub(1)
struct Claim { output: OutputAttachment, status: Value, _queuing: QueuingGuard }
const CREATE_WAIT: Duration = Duration::from_secs(7);
const PRIOR_WRITER_WAIT: Duration = Duration::from_secs(6);
// Engine gains: creating: AtomicUsize, queuing: Arc<AtomicUsize>, gate: Mutex<()>,
//               prev_writer: Mutex<Option<Completion>>, #[cfg(test)] spawn_probe: Mutex<Option<SpawnProbe>>
impl Engine {
    fn claim_exit(&self, pane: &Pane, attachment: Option<u64>) -> Option<Claim>;
    fn claim_exit_with(&self, pane: &Pane, attachment: Option<u64>, between: &dyn Fn()) -> Option<Claim>;
    fn release_exit(&self, pane: &Pane, attachment_id: u64);
    fn wait_creation(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;
    fn admit_bye(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;          // true = quiet when admitted
    fn begin_attachment(&self, attachment: OutputAttachment, limit: Duration, on_wait: &dyn Fn()) -> bool;
    pub fn try_begin_exit(&self, require_created: bool) -> bool;                // daemon calls it
    fn orderly_shutdown_with(&self, limit: Duration, seam: &dyn Fn(ShutdownPhase));   // orderly_shutdown() = (CREATE_WAIT, no seam)
    fn spawn(self: &Arc<Self>, rows: u16, cols: u16, env: Vec<(String, String)>, cwd: Option<String>)
        -> Result<CreateGuard, &'static str>;
}
enum ShutdownPhase { WaitingCreation, WaitingExitQueue }
struct CreateGuard { engine: Arc<Engine>, pane: Option<Arc<Pane>> }   // pane(), publish(), Drop publishes then decrements
fn finish_create(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, guard: &CreateGuard) -> Result<(), Value>;
fn report_existing_pane(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, pane: &Arc<Pane>) -> bool;
fn report_existing(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>);
fn queue_exit(engine: &Engine, pane: Arc<Pane>);
fn after_write(engine: &Engine, pane: &Arc<Pane>);                  // delivered = true, in_flight = None, leave the map
fn writer_loop<W: Write>(engine: &Engine, attachment_id: u64, rx: &Receiver<OutFrame>, w: &mut W, close: &dyn Fn());
fn list_items(engine: &Engine, attachment_id: u64) -> Vec<Value>;
fn process_request(engine: &Arc<Engine>, attachment_id: u64, kind: Option<&str>, v: &Value, tx: &SyncSender<OutFrame>) -> Result<(), Value>;
```

Meaning, which 2b relies on:
- `in_flight == Some(id)`: a `pane_exited` was queued to attachment `id` and has not been written or failed. Any other
  value means "not in flight for the current attachment". `delivered` is terminal: once true, no claim succeeds.
- `claim_exit_with(pane, att, between)`: takes the `output` lock; refuses if there is no current attachment, it is
  `closing`, or `att` is not the current one; runs `between()` (a test seam; production passes `&|| {}`); takes the
  pane's `state`; refuses unless `to_report(current id)`; sets `in_flight = Some(current id)`; increments `queuing`
  **before releasing the `output` lock**; returns the `Claim`. `release_exit` clears only `Some(attachment_id)`.
- `admit_bye(limit, on_wait)`: loops: under the `output` lock, if `queuing == 0` or the limit has passed, sets
  `closing = true` on the current attachment, `try_send`s `bye` (`close_after: true`) and returns whether `queuing` was
  0; otherwise releases the lock, calls `on_wait()` and sleeps 5 ms.
- `try_begin_exit(require_created)`: under `gate`: false if `creating > 0`; then `require_created ? (was_created &&
  live_count == 0) : !was_created`; on true sets `stopping`. `spawn` checks `stopping` and increments `creating` under
  the same `gate`.
- Lock order: `gate` alone; `output` -> pane map -> one pane's `state` -> that pane's parser; `after_write` takes the
  pane's `state`, releases it, then the map (never nested).

## Change

### 1. `PaneState`, `OutputAttachment` (`src/server/session.rs`)

`in_flight: bool` becomes `Option<u64>`; new `published: bool` and `delivered: bool` (false in `spawn_loop`'s
initialiser, :362-371); `to_report` (above); `OutputAttachment` gains `closing: bool` (false; set only by `admit_bye`
under the `output` lock). Type aliases `Completion` and (test-only) `SpawnProbe` keep clippy's `type_complexity` quiet.

### 2. Claiming an exit

```rust
fn claim_exit_with(&self, pane: &Pane, attachment: Option<u64>, between: &dyn Fn()) -> Option<Claim> {
    let output = self.output.lock().unwrap_or_else(|e| e.into_inner());
    let current = output.as_ref()?;
    if current.closing || attachment.is_some_and(|id| id != current.id) { return None; }
    between();
    let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
    if !state.to_report(current.id) { return None; }
    state.in_flight = Some(current.id);
    let status = state.status.clone()?;
    self.queuing.fetch_add(1, Ordering::AcqRel);
    Some(Claim { output: current.clone(), status, _queuing: QueuingGuard(self.queuing.clone()) })
}
fn release_exit(&self, pane: &Pane, attachment_id: u64) {
    let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
    if state.in_flight == Some(attachment_id) { state.in_flight = None; }
}
```

Old: three copies of "lock state; if in_flight skip; else set in_flight" (`orderly_shutdown` :256-268, `queue_exit`
:526-536, `handle` :605-617). `detach_output(id)` keeps its structure; its sweep becomes `if state.in_flight ==
Some(attachment_id) { state.in_flight = None; }`. Why a claim cannot follow a detach: a claim holds `output` while it
checks the attachment is current, and `detach_output` takes `output` to un-current it before sweeping. Why `bye` cannot
overtake a claimed exit (Astra B1): the claim's `queuing` increment happens under the `output` lock, and `admit_bye`
looks at `queuing` under the same lock; so either the claim happened first (and `admit_bye` waits for its producer to
finish the send and drop the `Claim`) or `admit_bye` ran first (and set `closing`, so the claim is refused).

### 3. Creation barrier and publication

`spawn` (now `self: &Arc<Self>`, returns `Result<CreateGuard, _>`) begins with:

```rust
{
    let _gate = self.gate.lock().unwrap_or_else(|e| e.into_inner());
    if self.stopping.load(Ordering::Acquire) { return Err("spawn failed"); }
    self.creating.fetch_add(1, Ordering::AcqRel);
}
let mut guard = CreateGuard { engine: self.clone(), pane: None };
```

so every later early `return Err` (limit, channel errors, spawner error) drops the guard and the count falls. After the
map insert and `ever_created.store(true)`: `guard.pane = Some(pane); Ok(guard)`. A `#[cfg(test)]` probe is called just
before the map insert with the current `creating` value (U8). `CreateGuard::publish` sets `published = true` under
`pane.state`; `Drop` publishes, then decrements.

`finish_create` queues `pane_created` (blocking), then `guard.publish()`, then `report_existing_pane` (a claim, a
blocking `send` of the exit, `release_exit` on failure; the `Claim` and so its `queuing` count live until the send
returns), and returns the `pane_created` result after publication, so a pane is published **even when that send
failed**. `process_request`'s `new_pane` arm is `Ok(guard) => finish_create(engine, attachment_id, tx, &guard)`; the
guard drops at the end of the arm. `report_existing` replaces the inline attach-time scan in `handle` and calls
`report_existing_pane` per pane, stopping at the first failure.

### 4. `queue_exit`, `orderly_shutdown`, `admit_bye`, and what happens when a bound expires

```rust
fn queue_exit(engine: &Engine, pane: Arc<Pane>) {      // lifecycle thread; status argument removed
    let Some(claim) = engine.claim_exit(&pane, None) else { return; };
    if claim.output.tx.try_send(OutFrame { /* pane_exited */ exited: Some(pane.clone()), .. }).is_err() {
        engine.release_exit(&pane, claim.output.id);
    }
}
```

`orderly_shutdown()` calls `orderly_shutdown_with(CREATE_WAIT, &|_| {})`. `orderly_shutdown_with(limit, seam)`: set
`stopping` under `gate`; the spawner barrier and `LifeMessage::Shutdown` as today; `wait_creation(limit, &||
seam(WaitingCreation))`; the existing `live_count()` wait; the reporting loop (per pane: `claim_exit(&pane,
Some(output.id))`, `try_send`, `release_exit` on failure, the `Claim` dropped per iteration); then `admit_bye(limit,
&|| seam(WaitingExitQueue))`; then the existing 500 ms wait for the writer.

Outcomes when a bound expires (Astra S1; the spec no longer says "never"):
- `wait_creation` returns false (a creation is still pending after 7 s, for example a client reading just fast enough
  that its `pane_created` send is slow): shutdown proceeds, **skips** that pane (unpublished), and queues `bye`. The
  pane's exit is not delivered by this server (it is exiting; A1b-1 already allows dropping frames at shutdown). The
  guard still publishes it when the stuck thread unwinds, and any attachment that is still served gets it (U10).
- `admit_bye` returns false (an exit producer still holds a `Claim` after 7 s): `bye` is queued anyway and `closing` set;
  the producer's frame, if it lands behind `bye`, is not written (the writer stops at `close_after`); its pane keeps
  `in_flight == Some(X)` until `detach_output(X)` clears it, and `delivered` stays false, so the next attachment still
  reports it (U12).
- The bound is the same 7 s as the creation wait, above the 5 s maximum write timeout; a send stuck on a stalled client
  ends first by eviction in practice, but `write_all` can make progress in steps, so the bound is explicit and tested
  with a short injected limit (U10, U12).

### 5. Delivery state and the writer (Astra B2, B3)

The writer thread's body moves into `writer_loop` (so it can be tested with a failing `Write`):

```rust
fn after_write(engine: &Engine, pane: &Arc<Pane>) {
    { let mut s = pane.state.lock().unwrap_or_else(|e| e.into_inner()); s.delivered = true; s.in_flight = None; }
    let mut map = engine.panes.lock().unwrap_or_else(|e| e.into_inner());
    if map.get(&pane.id).is_some_and(|q| Arc::ptr_eq(q, pane)) { map.remove(&pane.id); }
}
fn writer_loop<W: Write>(engine: &Engine, attachment_id: u64, rx: &Receiver<OutFrame>, w: &mut W, close: &dyn Fn()) {
    while let Ok(frame) = rx.recv() {
        if wire::write_frame(w, &frame.data).is_err() { close(); break; }     // partial write = failed
        if let Some(pane) = &frame.exited { after_write(engine, pane); }
        if frame.close_after { close(); break; }
    }
    engine.detach_output(attachment_id);
}
```

`handle` spawns `writer_loop(&writer_engine, attachment_id, &rx, &mut w, &*writer_close)`. `handle`'s teardown order is
**unchanged** (`detach_output`, `release()`, `close_writer()`, `drop(tx)`, join the writer, signal `completed`).

Ownership transfer: at the top of `handle`, in place of `engine.attach_output(..)`, call
`engine.begin_attachment(OutputAttachment { id, closing: false, tx, completed }, PRIOR_WRITER_WAIT, &|| {})`:

```rust
fn begin_attachment(&self, attachment: OutputAttachment, limit: Duration, on_wait: &dyn Fn()) -> bool {
    let prior = self.prev_writer.lock().unwrap_or_else(|e| e.into_inner()).replace(attachment.completed.clone());
    let mut finished = true;
    if let Some(prior) = prior {
        let deadline = Instant::now() + limit;
        while !*prior.0.lock().unwrap_or_else(|e| e.into_inner()) {
            if Instant::now() >= deadline { finished = false; break; }
            on_wait();
            thread::sleep(Duration::from_millis(5));
        }
    }
    self.attach_output(attachment);
    finished
}
```

So attachment Y does not scan until attachment X's `handle` has joined X's writer (`completed` is set after that join):
X's writer either finished its write (`delivered` set, pane left the map) or failed (`delivered` false, claim cleared by
`detach_output`), and only then does Y's scan decide. X's closer has already shut the socket (item 5, unchanged order),
so a pending write fails at once; the join is bounded by the 5 s write timeout in any case, and the wait by 6 s. If the
wait expires the new attachment proceeds (liveness over the duplicate).

### 6. Daemon decision and `list`

`daemon.rs` loop (:118-124) becomes:

```rust
let has_created = engine.was_created();
let idle_due = !has_created && start.elapsed() >= Duration::from_secs(idle_secs());
let signaled = stop.load(Ordering::Relaxed);
let _ = child.load(Ordering::Relaxed);
if signaled || (has_created && engine.try_begin_exit(true)) || (idle_due && engine.try_begin_exit(false)) { break; }
```

`try_begin_exit` (contract above) makes "no live panes and no creation in progress" and "set `stopping`" one step, so an
accepted creation keeps the server alive and a creation arriving after the decision is refused by `spawn` as today.
`process_request` gains `attachment_id`; the `list` arm is `queue_json(tx, json!({"t":"panes","panes":list_items(engine,
attachment_id)}))`, with `list_items` the old body hiding a pane only when `in_flight == Some(attachment_id)`.

### 7. Protocol doc, CHANGELOG

`docs/ui-protocol.md`: one paragraph **after the whole message table and its following Screen paragraph** (Astra NIT 1:
not inside the table), reading: "On the attachment that created a pane, `pane_exited` for it follows its `pane_created`.
A pane's `pane_exited` is sent to a client at most once: once a complete frame has been written it is not sent again,
even if the client never read it; if a write fails, the next client to attach is sent it." `CHANGELOG.md` one line.
Protocol version stays 1.

## Proven in a scratch copy (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline)

The whole change (production, daemon, 20 unit tests, 2 integration tests, 1 fixture) was built on a scratch copy of
`96417514`. Results, not forecasts:

| Check | Result |
|---|---|
| `cargo fmt --check`; `cargo clippy --all-targets -- -D warnings` | clean (clippy first flagged two `type_complexity` fields; the two type aliases fix it) |
| `cargo test`, all suites, three consecutive runs | green each time: lib 37 (17 existing + 20 new), `tests/pane.rs` 33 (31 + 2; 18.7 s, 18.8 s, 18.7 s), every other suite unchanged |
| Unit tests on `96417514` | do not compile (E0599/E0609: `claim_exit`, `try_begin_exit`, `creating`, ... do not exist). Pre-fix column = compile failure; the behavioural evidence is the mutants. |
| Integration tests I1, I2 on `96417514` | green (the races are not reachable from a socket on a normal run); they guard the normal path |
| Mutants M-a..M-s on the fix | all 19 red on their named test, none compile-failed, none timed out (one earlier draft of U15 hung under M-q because the engine kept a sender; the test now detaches first) |

Size: about 200 lines of production change in `session.rs` plus 5 in `daemon.rs`, 20 unit tests, 2 integration tests,
1 fixture. Still one Luna run; if it does not fit, the cut is item 5's `begin_attachment` (U16) into a follow-up, which
leaves Astra B3 open, so prefer not to cut.

## Tests

Fixture added (mode 0700 copy, like the others): `exit-now.sh` — `#!/bin/sh` then `exit 3`, nothing else. (Not `exit3.sh`,
which waits for `$GO_FILE` and so cannot exit before publication.) No new fixture prints a READY marker, so no echo
control is needed here.

Unit tests (`src/server/session.rs`, in the existing `#[cfg(test)] mod tests`, which gains `use super::*;`). Helpers:
`Rig` (an `Engine::new()` whose `Drop` calls `engine.stop()`), `new_guard` (`engine.spawn(24, 80, [("SHELL","/bin/cat")],
None)`: a real PTY running `/bin/cat`, alive until `stop`), `published_pane`, `output(id, capacity)` (builds an
`OutputAttachment` over a `sync_channel`), `attach` (that plus `attach_output`), `mark_exited` (sets `status`), `in_flight`,
`kinds(rx)` (non-blocking: the `t` of every queued frame), `exit_frame`, `FailAfter(n)` (a `Write` that errors after n
bytes). **No test sleeps to win a race and none observes silence over a time window**: each interleaving is a call
order, a `between`/`on_wait`/`seam` hook, or a channel the test blocks on with a long timeout (failure, not silence,
ends the test).

U1. `stale_owner_cannot_hide_exit` — exited, published pane with `in_flight = Some(1)`; attach 2; `list_items(2)` shows
    it; `report_existing(2)` queues one `pane_exited`; `in_flight == Some(2)`; `list_items(2)` then hides it (control).
U2. `late_acquisition_refused_after_detach` — attach 1, `detach_output(1)`: `claim_exit(pane, Some(1))` is `None`;
    attach 2: it is still `None` and `in_flight` stays `None`; `claim_exit(pane, Some(2))` succeeds (control) and sets
    `Some(2)`; a further claim for 1 is `None` and leaves `Some(2)`.
U3. `failed_send_clears_only_its_own_claim` — `in_flight = Some(2)`; `release_exit(pane, 1)` leaves it;
    `release_exit(pane, 2)` clears it.
U4. `list_hides_only_the_current_attachments_claim` — `in_flight = Some(1)`: `list_items(2)` has the pane, `list_items(1)`
    does not.
U5. `exit_waits_for_publication_and_follows_created` — a guard (unpublished) and attachment 1; `mark_exited`;
    `queue_exit` queues nothing and `in_flight` stays `None`; `finish_create` is `Ok`; a second `queue_exit` adds
    nothing; frames: `pane_created`, `pane_exited`.
U6. `pane_published_even_when_created_send_fails` — attachment 1 with its receiver dropped; `mark_exited`;
    `finish_create` is `Err`; **before the guard drops** the pane is `published` and `in_flight == None`;
    `detach_output(1)`, attach 2, `report_existing(2)` queues one `pane_exited`.
U7. `dropping_the_guard_publishes_the_pane` — a guard is dropped without `finish_create`: the pane is `published`
    (Astra S5; `Drop` publication, independent of `finish_create`).
U8. `full_channel_releases_the_claim` — attachment 1 of capacity 1 holding a filler; `queue_exit` leaves `in_flight ==
    None`; after draining, a second `queue_exit` delivers one `pane_exited` and `in_flight == Some(1)`.
U9. `creation_is_counted_from_the_request_and_returns_to_zero` — the test probe, called just before the map insert,
    records `creating == 1`; after the guard drops, `creating == 0`; with the pane map at `PANE_LIMIT` (64 panes
    created through `published_pane`), `spawn` returns `Err` and `creating` is 0 again (Astra S5: a failed spawn
    returns the counter).
U10. `creation_wait_is_counted_and_bounded` — no guard: `wait_creation(0, ..)` is true; with a guard: `wait_creation(60
    ms, ..)` is false after at least 60 ms and `on_wait` ran; after the drop it is true.
U11. `shutdown_waits_for_creation_then_reports_exit_once` — a guard held (pane unpublished, child alive), attachment 1
    (capacity 16); `orderly_shutdown_with(30 s, seam)` on another thread, the seam sending on a channel when the phase
    is `WaitingCreation`; the test blocks on that channel (10 s limit: failure, not silence); at that point
    `kinds(rx)` is empty; then `finish_create`, drop the guard, join; frames: `pane_created`, `pane_exited`, `bye`.
    (Astra S3: the test is inside the wait by construction, and a mutant that skips the wait never calls the seam, so
    the channel receive times out.)
U12. `shutdown_bound_expiry_drops_the_unpublished_exit_but_not_for_later_attachments` — a guard held; attachment 1;
    `orderly_shutdown_with(80 ms, ..)` returns; frames exactly `bye`; the pane is unpublished; drop the guard (now
    published); `detach_output(1)`; attach 2; `report_existing(2)` queues `pane_exited` (Astra S1: the stated outcome).
U13. `bye_waits_for_an_exit_being_queued` — an exited, published pane; attachment 1; a `Claim` held (the producer is
    "between claim and enqueue"); `admit_bye(10 s, hook)` where the hook, on its first call, `try_send`s the pane's
    exit frame and drops the `Claim`; `admit_bye` returns true, the hook ran once, frames: `pane_exited`, `bye`; after
    `bye`, a claim on a second exited pane returns `None` (the attachment is `closing`). (Astra B1, S3, S5.)
U14. `bye_is_admitted_after_the_bound_and_says_so` — a `Claim` held and never released; `admit_bye(40 ms, ..)` returns
    false and the frames are exactly `bye`; the pane keeps `in_flight == Some(1)` until `detach_output(1)` clears it,
    after which attach 2's `report_existing` reports it.
U15. `claim_check_and_claim_are_one_step` — `claim_exit_with(pane, Some(1), between)` where `between` asserts
    `engine.output.try_lock().is_err()` (the `output` lock is held between the attachment check and the claim) and
    records that it ran; the claim succeeds. (Astra S5: the lock-protection mutant.)
U16. `delivered_exit_is_never_claimed_again` — exited, published pane claimed by attachment 1; `after_write` (the
    writer's step); the pane left the map; `detach_output(1)`; attach 2; a stale `claim_exit(&pane, None)` is `None`;
    `report_existing(2)` queues nothing. (Astra B2: a retained `Arc<Pane>`.)
U17. `writer_marks_delivered_only_after_a_complete_write` — `writer_loop` over a channel holding one exit frame, with
    `FailAfter(5)` as the writer: `close` was called, `delivered` is false, `to_report(2)` is true, the pane is still in
    the map (a half-written frame is a failed write); then with a `Vec<u8>` sink: `delivered` is true and the pane left
    the map. (Astra B3.)
U18. `next_attachment_waits_for_the_previous_writer` — `begin_attachment` for attachment 1; then for attachment 2 with
    1's `completed` still false and an `on_wait` hook that, on its first call, sets 1's `completed`; it returns true,
    the hook ran once, and 2 is the current attachment; a third call with a 40 ms limit and nothing ever completing
    returns false and still attaches. (Astra B3: ownership does not move while the old writer may still write.)
U19. `exit_decision_counts_creations_as_live` — `try_begin_exit(true)` is false with no pane ever created; with a guard
    held it is false for both modes, even after `mark_exited` on that pane; after the guard drops it is true and sets
    `stopping`; `spawn` then returns `Err` and `creating` stays 0. (Astra S2.)
U20. `idle_decision_needs_no_creation_and_no_pane` — a fresh engine: `try_begin_exit(false)` is true; an engine with a
    pane: false.

Integration (`tests/pane.rs`):
I1. `fast_exit_reports_created_then_exited_then_bye` — `exit-now.sh` as the only pane; raw reads after `new_pane` (not
    `read_reply`, which would hide the order): `pane_created`, `pane_exited` (same pane, `code` 3), `bye`; the server
    exits 0 within 8 s.
I2. `exit_while_detached_reported_once_on_reattach` — a `cat.sh` pane stays alive; an `exit3.sh` pane waits for
    `GO_FILE`; the client detaches, the file is created, the child is gone (poll `kill(pid, 0)`); a helper
    `reattach_first_frame` reconnects in a loop of up to 5 s and **retries when the first frame is `error` `another
    client is attached`** (a handshake alone is not an attachment; Astra S4); the first frame is `pane_exited` for the
    finished pane (code 3); then raw `list` -> raw read: the reply is `panes` (a duplicate exit would show here as a
    second `pane_exited`) and lists only the live pane.

Every existing test in `tests/pane.rs` (31) and the other suites stays green unchanged.

## Mutants (each a compiling single-site change on the fix, applied once with a count check, run alone against its named test)

| Id | Change in `session.rs` | Named test | Result |
|---|---|---|---|
| M-a | `to_report`: `self.in_flight != Some(attachment_id)` -> `self.in_flight.is_none()` | U1 | red |
| M-b | `claim_exit_with`: the attachment-mismatch test becomes `false` | U2 | red |
| M-c | `release_exit`: clears `in_flight` unconditionally | U3 | red |
| M-d | `list_items`: hide when `in_flight.is_some()` | U4 | red |
| M-e | `to_report`: drop `&& self.published` | U5 | red |
| M-f | `finish_create`: `publish()` only if the `pane_created` send succeeded | U6 | red |
| M-g | `CreateGuard::drop`: no `publish()` | U7 | red |
| M-h | `queue_exit`: drop the `release_exit` on a failed `try_send` | U8 | red |
| M-i | `claim_exit_with`: do not set `in_flight` | U8 | red |
| M-j | counter taken after the map insert instead of before the request (one move: the `fetch_add` leaves `spawn`'s gate block and follows `ever_created.store`) | U9 | red |
| M-k | `wait_creation`: `while false` | U10 | red |
| M-l | `orderly_shutdown_with`: drop the `wait_creation` call | U11 | red |
| M-m | `claim_exit_with`: validate the attachment against a cloned copy and release the `output` lock before `between()` (the claim check outside the lock) | U15 | red |
| M-n | `admit_bye`: admit `bye` without checking `queuing` (`if true`) | U13 | red |
| M-o | `claim_exit_with`: ignore `closing` | U13 | red |
| M-p | `to_report`: drop `&& !self.delivered` | U16 | red |
| M-q | `writer_loop`: ignore a failed write (`.is_err() && false`) | U17 | red |
| M-r | `begin_attachment`: do not wait for the previous writer (`while false`) | U18 | red |
| M-s | `try_begin_exit`: ignore `creating` (`if false`) | U19 | red |

Results above were produced on the scratch copy; the worker re-runs them on its tree and Claude re-runs them at
verify. Each is run alone against its named test and reverted. A mutant whose named test could block (M-q) must not
hang: U17 detaches the attachment first so the channel closes.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-6 (`handle`, `process_request`, `list_items`, writer, shutdown); unit tests U1-U20 and helpers |
| `src/server/daemon.rs` | item 6, the exit-decision lines only |
| `tests/pane.rs` | I1, I2 and the `reattach_first_frame` helper |
| `tests/fixtures/exit-now.sh` | new (untracked: the worker cannot stage it; the Definition of Done lists it) |
| `docs/ui-protocol.md` | item 7, one paragraph after the table |
| `CHANGELOG.md` | item 7, one line |

No `Cargo.toml`, `listen.rs`, `wire.rs` or README change. `exit3.sh`, `exit1s.sh`, `producer.sh` and every existing test
unchanged.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny
  check`, on the operator's Mac by the worker; CI covers Ubuntu and macOS.
- `#![forbid(unsafe_code)]`; no new crate; no print macros under `src/server/`; no input, output or cell text in any log
  or error. LF line endings.
- Lock order in the contract above. No lock is held across a send or a wait except the `output` lock inside
  `claim_exit_with` and `admit_bye` (both only read/write fields and call a non-blocking `try_send` in `admit_bye`).
  `claim_exit_with` is the only place `in_flight` is set; `after_write` is the only place `delivered` is set.
- Unit tests build panes through `Engine` with a real PTY running `/bin/cat`; they set `status`, `in_flight` and
  `delivered` only through the helpers or to model a stale owner (U1, U3, U4). Hooks and channels, never sleeps, decide
  interleavings.

## What NOT to do

- No protocol change: no new message, field, env var or knob; `docs/ui-protocol.md` gets the one paragraph only.
- No updater, `subscribe`, `rows`, `resync`, permits or `OutFrame` field change; those are A1b-2b.
- Do not change the 2 s kill escalation, the write timeout, or the order of `handle`'s teardown steps.
- Do not add an `exit_pending` flag, a second place that sets `in_flight`, or a sleep to win a race in a test.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in
  the t-rex working tree.

## Contract readers

Contract changed: `PaneState.in_flight` (type), `PaneState.published` and `.delivered` (new), `OutputAttachment.closing`
(new), `queue_exit` and `process_request` signatures, `Engine::spawn` return type, the writer thread body, the daemon's
exit decision. Greps run on `96417514`:

- `in_flight` — all in `src/server/session.rs`: :43 (field; type changes), :221-222 (`detach_output` sweep; `==
  Some(id)`), :259-262 and :283 (`orderly_shutdown`; replaced by `claim_exit`/`release_exit`), :368 (`spawn_loop`
  initialiser; `None`, plus `published: false, delivered: false`), :529-532 and :549 (`queue_exit`; replaced), :609-612
  and :627 (attach-time scan; replaced by `report_existing`), :676 (`list`; compares the current id). Nothing outside
  this file.
- `OutputAttachment {` literals: `handle` :565-569 (gains `closing: false`, now built for `begin_attachment`).
- Writer thread :576-598 (writes frames; removed the pane from the map; **now** `writer_loop`/`after_write` sets
  `delivered`), `detach_output` callers :594 (the writer, via `writer_loop`) and :654 (teardown).
- `queue_exit(` — definition :520, one caller :491 (`lifecycle_loop`); loses its `status` argument.
- `engine.spawn(` returning a pane — one caller :698; `daemon.rs:110` and `pty.rs:92` are `thread::scope::spawn` and
  `Command::spawn`, unrelated.
- `process_request(` — definition :663, one caller :644 (`handle`); gains `attachment_id`.
- `orderly_shutdown` — public; one caller `src/server/daemon.rs:131`; signature unchanged.
- `live_count`, `was_created`, `stopping` — `daemon.rs:119-120` (**changes**: replaced by `try_begin_exit`),
  `session.rs:240`; `stopping` is read in `spawn` (:303) and `spawn_loop` (:353-355; unchanged) and set in
  `stop`/`orderly_shutdown` (now under `gate`).
- `status` readers (`input`, `resize`, `close_pane`, `snapshot`, `send_snapshot`, `live_count`): :183, :714, :756, :793,
  :811, :824; unchanged.
- `listen.rs:184-207` (slot release, closer, `ready`): unchanged; `ready()` is called after the new wait and the scan.
- `docs/ui-protocol.md` :20-34 (writer: this child, one paragraph after the table). Protocol readers: `src/wire.rs`,
  `src/client/connect.rs`, `tests/wire.rs` (unchanged), `tests/pane.rs` `read_reply` :170-179 (unchanged; it still
  buffers a `pane_exited`), A2's client (future).
- Env vars and files: none read or written by this change.

## Acceptance

```yaml
must:
  - id: M1
    text: A pane's pane_exited is sent to a client at most once after a complete write, and is never lost after a failed write (including a half-written frame); a stale owner from an earlier attachment can neither hide an exit from a later attachment, show a queued pane in that attachment's list, nor be cleared by the wrong attachment; a retained reference to an already delivered pane can never deliver it again.
  - id: M2
    text: On the attachment that created a pane, pane_created precedes pane_exited; a pane becomes reportable to later attachments even when its pane_created could not be sent.
  - id: M3
    text: bye is never queued while an exit is being queued, and no exit is claimed after bye is admitted; shutdown waits for creations in progress and for exits being queued, each bounded at 7 s, with the stated outcome when a bound expires; a last pane that exits at once yields pane_created, pane_exited, bye.
  - id: M4
    text: The server does not decide to exit while a creation is in progress, and after it has decided, new creations are refused; the next attachment does not scan for exits until the previous attachment's writer has finished (bounded at 6 s).
must_not:
  - id: N1
    text: A claim for an attachment that is no longer current changes a pane's in_flight mark, a failed send clears a newer owner's mark, a stale mark hides an exit or a pane from a newer attachment, a claimed exit is left claimed after its send failed, or the claim's attachment check is made outside the lock that protects it.   # mutants: M-a (U1), M-b (U2), M-c (U3), M-d (U4), M-h (U8), M-i (U8), M-m (U15)
  - id: N2
    text: pane_exited is queued for an unpublished pane, a pane stays unreported because its pane_created send failed or its guard dropped without finish_create, or the creation counter is taken after the pane is visible or not returned after a failed spawn.   # mutants: M-e (U5), M-f (U6), M-g (U7), M-j (U9)
  - id: N3
    text: shutdown proceeds past a creation in progress inside the bound, queues bye while an exit is being queued or lets a claim succeed after bye, or the decision to exit ignores a creation in progress.   # mutants: M-k (U10), M-l (U11), M-n (U13), M-o (U13), M-s (U19)
  - id: N4
    text: A delivered exit is claimed again, a failed or partial write marks the pane delivered, or the next attachment scans while the previous writer may still complete a write.   # mutants: M-p (U16), M-q (U17), M-r (U18)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    command: by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green; unit tests U1-U20 do not compile on 96417514 (compile failure recorded as the pre-fix column); mutants M-a..M-s applied (count==1), each red on its named test
    intent: "On my Mac, Claude runs all of t-rex's tests and then sabotages the new exit-handling code nineteen different ways; each sabotage must be caught by its own test, which proves the tests can really see the bugs. In plain terms: when a pane closes, its 'closed' message is delivered to the screen client at most once and is never lost if the connection broke before it was written; it never arrives before the 'created' message; the server never says goodbye while a closed-message is still being queued; and a new pane being started keeps the server alive. The one thing it does not promise: if the connection accepted the bytes and the client crashed before reading them, that closed-message is not sent again."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the exit handling is steady before live screen updates are built on top of it."
interface:
  - src/server/session.rs claim_exit, claim_exit_with, release_exit, wait_creation, admit_bye, begin_attachment, try_begin_exit, finish_create, report_existing, writer_loop, after_write, list_items, queue_exit (module-private except try_begin_exit; unit-test seams)
  - docs/ui-protocol.md v1 messages unchanged (ordering and at-most-once paragraph added)
```

## Definition of Done

- All of "Change" items 1-7 present; U1-U20, I1, I2 present and green; the 31 existing `tests/pane.rs` tests and every
  other suite unchanged and green, twice.
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git diff --stat` lists exactly `src/server/session.rs`, `src/server/daemon.rs`, `tests/pane.rs`,
  `docs/ui-protocol.md`, `CHANGELOG.md`, and `git status --short` shows exactly one untracked file,
  `tests/fixtures/exit-now.sh` (Astra NIT 2); nothing under `Cargo.*`, `listen.rs`, `wire.rs`.
- Mutants M-a..M-s each applied alone and red on the named test (the worker reports what it ran; Claude re-runs them).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in — rev 1 to rev 2 (Astra review of A1b-2a rev 1)

Every Astra id of the rev 1 review appears once.

| Id | Finding (short) | Disposition |
|---|---|---|
| B1 | shutdown can queue `bye` before a claimed exit | Applied, smaller than directed: a `Claim` carries a counted guard taken under the `output` lock; `admit_bye` waits for it and sets `closing`; items 2 and 4; U13, U14; M-n, M-o. Rejected as stated: holding the `output` lock across `try_send` for non-blocking producers (the guard gives the same guarantee for blocking and non-blocking producers with one mechanism). |
| B2 | stale pane reference can deliver an already-written exit again | Applied: terminal `delivered` flag set by `after_write`, checked by `to_report`; item 5; U16; M-p. Map membership is no longer the record of delivery. |
| B3 | detach can release ownership while the old writer still delivers | Applied outside the writer thread: `begin_attachment` waits (6 s) for the previous attachment's writer to finish before the next attaches and scans; teardown order unchanged; a partial write counts as failed (`writer_loop`); the guarantee is stated as at most once after a successful write and never lost after a failed one, and "exactly once" is removed from M1, the protocol sentence and the intent; items 5, 7; U17, U18; M-q, M-r. |
| S1 | seven seconds is not an upper bound on creation completion | Applied: the outcome when `wait_creation` or `admit_bye` expires is stated (item 4), N3 and M3 say "inside the bound"; U12, U14 use short injected limits through `orderly_shutdown_with`/`admit_bye`. |
| S2 | the daemon can terminate a successfully spawning replacement pane | Applied (decision B restored): `try_begin_exit` refuses while `creating > 0` and sets `stopping` under the same gate `spawn` uses; `daemon.rs` is in Files again; U19, U20; M-s. |
| S3 | U9 depends on scheduling and misses B1's interval | Applied: U11 blocks on a channel fed by a phase seam (the test is inside the wait by construction; a mutant that skips the wait never calls it), U13 covers claim-to-enqueue with an `on_wait` hook; no silence windows. |
| S4 | I2 can accept the wrong connection or hide duplicate exits | Applied: `reattach_first_frame` retries on `error` `another client is attached`; the exit and the `list` reply are raw reads. |
| S5 | mutant suite misses counter placement, Drop publication, lock protection, bye-with-claim | Applied: M-j (U9, with a failed-spawn counter check), M-g (U7), M-m (U15), M-n/M-o (U13). |
| NIT 1 | protocol sentence interrupts the Markdown table | Applied: the paragraph goes after the table and the Screen paragraph (item 7). |
| NIT 2 | `git diff --stat` omits the new untracked fixture | Applied: Definition of Done requires `git status --short` to show exactly the one untracked fixture. |

## Review findings folded in — A1b-2 rev 2 reviews (unchanged from rev 1 of this spec; the same table is in A1b-2b)

Every finding id of both blind reviews of the A1b-2 rev 2 spec appears once. "2a" = applied here, "2b" = applied in the
sibling spec, "rejected" = not applied, with the reason.

| Id | Finding (short) | Where | Disposition |
|---|---|---|---|
| Astra B1 | shutdown can bypass final updates (status visible before the exit is recorded) | 2a + 2b | 2a: derived predicate `to_report`, one critical section (decision C); 2b: the updater-side wait and the exit rule |
| Astra B2 | publication can lose the last pane's exit | 2a | applied: creation counted before the spawn request under a gate, `wait_creation` in `orderly_shutdown`, publish even on failure, daemon decision restored; U9-U12, U19, I1 |
| Astra B3 | permits do not make an update atomic | 2b | one update is one channel entry |
| Astra B4 | `T_REX_TEST_MARKER` stripped by `pty.rs` | 2b | marker env renamed `MARKER_FILE` |
| Astra B5 | `exit3.sh` cannot exercise a fast exit | 2a + 2b | 2a: new `exit-now.sh`, unit tests make the order explicit (I1, U5, U11); 2b: subscribed variant |
| Astra B6 | final-screen contract contradicts recovery | 2b | operator decision 2026-12-12 recorded; one open question listed |
| Astra S1 | stale producer can acquire after detach (late acquisition) | 2a | applied: claim under the `output` lock (U2) |
| Astra S2 | ordinary updates during resync | 2b | phases `NeedResync`/`ResyncSent` suppress updates |
| Astra S3 | one-second shutdown wait vs a slow snapshot | 2b | wait bound above the write timeout; argument in 2b |
| Astra S4 | per-pane cost limiter is not an attachment bound | 2b | attachment-wide duty cycle |
| Astra S5 | PTY echo defeats tests 3 and 5 | 2b | fixtures turn echo off before READY (proved, with an echo-on control) |
| Astra S6 | resize and sequencing interleavings are nondeterministic | 2b | unit tests with explicit calls and a hook |
| Astra S7 | tests 8 and 15 timing and masking | 2b | progress file, reads resume, controlled oversized diff in a unit test |
| Astra S8 | test 14 baselines and a stuck join | 2b | completed-request baselines, bounded poll |
| Astra N1 | Goal cites item 6 for the race fixes | 2a | the race fixes are this child's items 2-6; the Goal names them |
| Astra N2 | knob said to catch M-l | 2b | the knob is removed; seams replace it |
| Fable B1 | stale `in_flight = Some(X)` can hide an exit forever | 2a | applied: ids compared by every reader (`to_report`, `list_items`), claims under the `output` lock; U1, U2 include "set after detach, send succeeds, never written" |
| Fable B2 | M-m not caught by test 13 | 2a | the unpublished case is caught by unit U5 (M-e); I1 is a normal-path guard; rejected: a test-only delay before `pane_created` (a seam by call order is deterministic and needs no knob) |
| Fable B3 | M-o not caught by test 9 | 2b | unit test with the exit pending while shutdown runs; no knob |
| Fable B4 | test 8 evicts its own client | 2b | the client resumes reading at 2 s regardless of the marker |
| Fable S1 | duplicate `pane_exited` after the wait expires | 2b | the claim is one critical section; the updater forgets a claimed pane |
| Fable S2 | unpublished forever after a failed `pane_created` send | 2a | applied: publish regardless; U6, U7; rejected alternative: mark all panes published at attach (a pane mid-creation must stay unreported) |
| Fable S3 | announce only when `announced_to` is `None` | 2b | announce when `announced_to != Some(current)` |
| Fable S4 | tty echo and tests 3, 5 | 2b | same as Astra S5 |
| Fable S5 | M-p is not a single-site mutant | 2a | replaced by M-a (compare to current id) and M-c (release unconditionally) |
| Fable S6 | mutant bookkeeping (M-a/test 8, M-b, knob text) | 2b | the 2b mutant table is rebuilt; no knob |
| Fable S7 | more than 8 panes starve high ids and force resyncs | 2b | defer on a failed admission, rotate the start pane, resync only for the three listed causes |
| Fable NIT 1 | pre-fix note: test 13 subscribed half is red | 2a + 2b | 2a states its pre-fix column honestly (compile failure; I1/I2 green); 2b notes the subscribed half |
| Fable NIT 2 | `counter.pl` needs `$| = 1`, one print per value | 2b | applied |
| Fable NIT 3 | hash separator; blank baseline uses the same function | 2b | applied |
| Fable NIT 4 | does the knob sleep count toward the limiter | 2b | moot: no knob |
| Fable NIT 5 | a slow snapshot freezes updates and exits (doc line) | 2b | protocol doc line |
| Fable NIT 6 | `Client::read` unwraps on a 3 s timeout | 2b | timeout-tolerant `read_any` helper |
| Fable NIT 7 | test 14: compare with the count after A's detach | 2b | applied |
