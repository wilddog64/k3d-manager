# t-rex v0.0.2 child A1b-2b-1a — subscribe, resync, the updater and the shutdown drain (rev 7)

**Status:** DRAFT — rev 7, 2026-12-12 (Claude). First of three children cut from the A1b-2b rev 3.3 spec. **The split of rev 6 (2b-1) into this child (2b-1a) and the final-screen child (2b-1b) is Claude's decision, accepted by the coordinator, not yet put to the operator.** This child must be correct landed alone: it sends `pane_exited` for a pane with no baseline **without** a final screen, and nothing in it promises a final screen (that is [`t-rex-v0.0.2-child-a1b2b1b-final-screen.md`](t-rex-v0.0.2-child-a1b2b1b-final-screen.md)). It adds the opt-in `subscribe`, the `resync` protocol, the per-attachment updater thread with its duty cycle and bounded queue, exit ownership by the updater, announcement of ended panes, the interim rule (a changed screen means `resync`), and the shutdown fixes that Astra's rev 5 review found in 2a's behaviour: one drain bound `SHUTDOWN_DRAIN`, `bye` only when everything was reported, no 500 ms writer cut-off. The rows child ([`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md)) is parked. **One open question for the operator: OQ2 (how long shutdown may wait for a slow client that is still receiving), below; the constant is 30 s and is the operator's to set.** Intents pending. **Size: 577 lines added, 47 removed (net 530) of production code against `05324821`, above the 420 the coordinator asked for; see "Size".** **Proven this revision:** the code in this spec is the first commit of a scratch clone of t-rex at `05324821`, kept at `/private/tmp/claude-501/s/637390814052/scratchpad/trex-p1/` (operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline): see "Proven".
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Split from:** [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (status SPLIT; rev 3.3 history) and [`t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md) (rev 6, split in rev 7). Sibling that landed first: [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md); its contract is inlined below because the worker cannot read it. Next: 2b-1b, then 2b-2.
**Depends on:** A1b-2a LANDED (t-rex `05324821`, branch `v0.0.2`), on top of A1b-1 LIVE-VERIFIED (`04dc0a21`, fixes `d3e3ea50`, `96417514`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"

## Goal

After this child a client can send `subscribe` and is then told, per pane, to `resync`: first announcement of an existing
pane (live **or already ended**), a size change, and (interim, until the rows child lands) any change of the pane's screen.
The client answers with an ordinary `snapshot`, which the server then remembers as the screen that client has. A pane that
ends is reported with `pane_exited` by the updater, exactly once, retried when the channel is full; **no final screen is
sent in this child** (2b-1b adds it, and a pane that exits right after a resync or a resize simply reports `pane_exited`
here, as A1b-1 and 2a do). Shutdown waits one bounded time, `SHUTDOWN_DRAIN`, for the updater and for a client that is
still receiving, says `bye` only when every exit was reported, and otherwise closes without `bye` (OQ2 asks the operator for
the length of that time). The server gains the machinery the next children need: the per-attachment updater thread with
its sleep rule, the bounded update queue (`Permits`; one update is one channel entry), exit ownership by the updater
(`ClaimBy`), the bounded drain, a test-settable drain bound (`T_REX_SERVE_DRAIN_MS`) and the teardown join. A client that
never sends `subscribe` keeps A1b-1's protocol (plus the `size` field on `screen` and 2a's exit fixes).

Out of scope: the final screen (2b-1b), `rows` frames and row hashing (the rows child), the UI client (A2), `clean_cell`
and containment (B1), secret-state detection (C).

## The open question OQ2 (and what the earlier decisions F and OQ1 mean for this child)

- **F and OQ1 are not part of this child.** The operator's decisions of 2026-12-12 (F: "go with your recommendation";
  OQ1: "Yes") are about the final screen and are implemented by 2b-1b. Here a pane that has no baseline when it exits
  reports `pane_exited` only, which is what A1b-1 does today.
- **OQ2 (open, asked of the operator; not settled by this spec):** *t-rex: how long may shutdown wait for a slow client that
  is still receiving? Proposed 30 s, then close without goodbye and whatever was left is lost.* Code facts (coordinator
  check, 2026-12-12): `try_begin_exit(true)` ends the server as soon as the last live pane ends, so "shutting down" is what
  happens when a user closes their last program; 2a's `orderly_shutdown_with` then waited 500 ms for the writer after it
  admitted `bye`; the socket write timeout is per write call (`src/server/listen.rs:162` and `:217-223`) and
  `wire::write_frame` makes separate `write_all` calls per frame (`src/wire.rs:57-70`), so a client that keeps accepting
  data is never evicted and can take far longer than 500 ms to receive a large reply (a `snapshot` of a big pane is several
  MiB). Rev 6 replaced rev 5's 6 s updater wait and the 500 ms writer wait (one problem with two constants) by **one**
  constant, `SHUTDOWN_DRAIN`, used for the wait for the updater to report every owed exit and, after `bye` is admitted, for
  the wait for the writer to finish. A healthy client finishes at once; a stalled one is still evicted by the per-write
  timeout; the bound matters only for a slow client that keeps progressing. If the bound runs out with an exit
  outstanding (claimed and not queued, owed to the updater, or refused by a full channel), the server does **not** send
  `bye`: the process exits and the client sees a lost connection; what was not yet written is lost. `CREATE_WAIT` (7 s) and
  the kill waits are unchanged. **Proposal: 30 s; the operator sets the number.** The default is the one constant
  `SHUTDOWN_DRAIN`; tests set the bound with the environment variable `T_REX_SERVE_DRAIN_MS` (item 7), which does not
  change the default.

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file.
4. Password prompts are human-only: no input byte, output byte or cell text is logged.

## The three-way cut (Claude, 2026-12-12; accepted by the coordinator; not yet put to the operator)

| Part | 2b-1a (this child) | 2b-1b (final screen) | Rows child (2b-2, parked) |
|---|---|---|---|
| Pane state | `generation`, `size_epoch`, `announced_to`, `feed`, `resize_pane`, `size` from the screen | `reader_done`, `ReaderDone`, `resize_checked` | adds baseline fields |
| Exit ownership | `ClaimBy`, `owed_to_updater`, `updater_owes`, `detach_output` clears `announced_to`, announcement of ended panes | exit step waits for `reader_done` | unchanged |
| Queue | `Permits`, `OutFrame.more`, `write_entry`, `admit_update` | uses it for the final screen | `offer_update` |
| Updater | `NeedResync`, `ResyncSent`, exit step (claim, `pane_exited`, release on failure), sleep rule, interim rule | the no-baseline half of the exit step: `final_screen` | `look` with clone, diff, `rows` |
| Snapshot | `Mark`, `snapshot_stream`, `send_snapshot_marked`, `record_snapshot` (`Synced` after a snapshot), `size` field | decided under the sequencing lock, `allow_exited`, `Over` | records hashes |
| Shutdown | `SHUTDOWN_DRAIN`, `T_REX_SERVE_DRAIN_MS`, `admit_bye`, `close_without_bye`, `WaitingUpdater` | the reader's quiet-poll cut-off | unchanged |
| Docs | `subscribe`, `subscribed`, `resync`, `size`, lost connection, interim line | last screen, F, OQ1 | `rows` |

**Where this differs from the coordinator's proposal (to be confirmed):** the coordinator listed `Mark`, `record_snapshot`
and the `snapshot_stream` refactor under 2b-1b. They are in this child because the `Synced` phase (and with it the interim
rule, I1a's control and every later `resync`) needs a recorded snapshot; without them a client would receive one `resync`
per pane and never another. The reader's quiet-poll cut-off and `reader_done` are in 2b-1b because nothing in this child
reads `reader_done` (a field written and never read fails `-D warnings`).

## Coordinator decisions checked against the code (Claude, 2026-12-12)

| Decision | Verdict | Note |
|---|---|---|
| D. One update is one channel entry | Sound, prototyped | `OutFrame` gains `more: Vec<Vec<u8>>`; the writer writes `data` then each `more` frame. An update is at most 4 MiB, so at most 5 wire frames. `try_send` admits the entry whole or not at all. |
| E. Failed reservation or full channel means "nothing sent, baseline valid; retry next tick" | Sound, prototyped (`admit_update`) | In this child it applies to `resync`; 2b-1b applies it to the final screen, the rows child to `rows`. Deferral stores nothing. |
| F. Last screen lost in one case | Not in this child | Decision F and OQ1 belong to 2b-1b. |
| G. Announce when `announced_to != Some(current id)`; CPU bound | Sound | Duty cycle (item 5): at most 25% of a core per attachment. |
| Test knob | One, for one test | Unit tests use an explicit seam and call order. The single environment variable `T_REX_SERVE_DRAIN_MS` exists so that the integration test can drive a real stalled shutdown to the bound (coordinator ruling 3, rev 7); parsed and range-checked like `T_REX_SERVE_KILL_AFTER_MS`, default `SHUTDOWN_DRAIN`. |

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex (after A1b-2a):
- `src/server/session.rs` whole file. In particular: `PaneState`/`Pane`, `OutFrame`, `OutputAttachment`, `Engine`,
  `detach_output`, `claim_exit`, `release_exit`, `wait_creation`, `orderly_shutdown_with`, `spawn` (returns
  `CreateGuard`), `finish_create`, `report_existing`, `reader_loop`, `lifecycle_loop`, `queue_exit`, `handle` (writer,
  scan, teardown), `process_request` (the `snapshot` arm), `list_items`, `send_list_with`, `send_snapshot`, and the test
  module with its helpers.
- `src/server/daemon.rs` the loop that calls `orderly_shutdown`; `src/server/listen.rs` the 5 s write timeout.
- `src/wire.rs` `MAX_FRAME` (1 MiB) and `write_frame`/`read_frame`.
- `tests/pane.rs` helpers (`Server`, `Client`, `fixture`), `read_reply` (buffers only `pane_exited`; any other frame is
  the reply, so unsolicited pushes would break A1b-1's tests: pushes are opt-in), `snapshot_frames_never_exceed_max_frame`;
  fixtures `cat.sh`, `exit-now.sh` (from 2a).
- `docs/ui-protocol.md`; `vt100` 0.18.1 `screen.rs` (`size`, `cell`, `cursor_position`) (a `Cell` has no public
  constructor; a screen position is `Option<&Cell>`).
- k3d-manager `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` §2-§4.


## Contract inherited from A1b-2a rev 4 (landed; inlined)

All in `src/server/session.rs`. Names are final; this child calls them, it does not redefine them.

```rust
struct PaneState { status: Option<Value>, in_flight: Option<u64>, published: bool, delivered: bool,
                   reaped_at: Option<Instant>, input_stalled: bool }
impl PaneState { fn to_report(&self, attachment_id: u64) -> bool }   // status set && published && !delivered && in_flight != Some(attachment_id)
struct OutputAttachment { id: u64, closing: bool, tx: SyncSender<OutFrame>, completed: Completion }
struct QueuingGuard(Arc<AtomicUsize>);                                // Drop: fetch_sub(1)
struct Claim { output: OutputAttachment, status: Value, pane_id: u32, _queuing: QueuingGuard }
// Engine: creating: AtomicUsize, queuing: Arc<AtomicUsize>, gate: Mutex<()>, prev_writer: Mutex<Option<Completion>>
// consts: CREATE_WAIT = 7 s (the creation wait only; rev 6: no longer shared with bye admission), PRIOR_WRITER_WAIT = 1 s
fn claim_exit(&self, pane: &Pane, attachment: Option<u64>) -> Option<Claim>;
fn claim_exit_with(&self, pane: &Pane, attachment: Option<u64>, between: &dyn Fn()) -> Option<Claim>;
fn release_exit(&self, pane: &Pane, attachment_id: u64);
fn wait_creation(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;           // CREATE_WAIT = 7 s
fn admit_bye(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;               // 2a: queues every unreported exit, then bye even at the bound; rev 6 changes this (item 7)
fn begin_attachment(&self, attachment: OutputAttachment, limit: Duration, on_wait: &dyn Fn()) -> bool;   // false = refused, nothing changed
pub fn begin_stop(&self);                                                       // stopping = true under gate; daemon calls it
pub fn try_begin_exit(&self, require_created: bool) -> bool;                    // daemon.rs calls it
fn orderly_shutdown_with(&self, limit: Duration, seam: &dyn Fn(ShutdownPhase)); // enum ShutdownPhase { WaitingCreation, WaitingExitQueue }; 2a tests call it
fn spawn(self: &Arc<Self>, ...) -> Result<CreateGuard, &'static str>;           // CreateGuard::pane(), publish(), Drop
fn finish_create(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, guard: &CreateGuard) -> Result<(), Value>;
fn report_existing_pane(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, pane: &Arc<Pane>) -> bool;
fn report_existing(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>);
fn queue_exit(engine: &Engine, pane: Arc<Pane>);
fn after_write(engine: &Engine, pane: &Arc<Pane>);                              // delivered = true, in_flight = None, leave the map
fn writer_loop<W: Write>(engine: &Engine, attachment_id: u64, rx: &Receiver<OutFrame>, w: &mut W, close: &dyn Fn());
fn list_items(engine: &Engine, attachment_id: u64) -> Vec<Value>;
fn send_list(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>) -> Result<(), Value>;   // calls send_list_with; list reply computed and try_sent under the output lock
fn send_list_with(..)                                                          // builds an OutFrame literal
struct Finished(Completion);                                                    // drop guard: handle's completed flag, also on a panic
fn process_request(engine: &Arc<Engine>, attachment_id: u64, kind: Option<&str>, v: &Value, tx: &SyncSender<OutFrame>) -> Result<(), Value>;
```

- `in_flight == Some(id)` means a `pane_exited` is claimed or queued to attachment `id`: from the claim (before the send,
  while `queuing` counts it) until it is written or the send fails (Astra rev 5 nit: it is not only "queued"); any other
  value means "not in flight for the current attachment". `delivered` is terminal: set only by `after_write`, after the
  writer wrote a complete frame; once true no claim succeeds.
- `claim_exit_with` holds the `output` lock; refuses if there is no current attachment, it is `closing`, or the requested
  attachment is not current; runs `between()` (test seam); takes the pane's `state`; refuses unless `to_report(current
  id)`; sets `in_flight = Some(current id)`; increments `queuing` before releasing the `output` lock; returns a `Claim`
  whose `_queuing` guard decrements on drop. **A producer keeps the `Claim` until its send has returned** and then drops
  it; `release_exit` clears only `Some(attachment_id)`; `detach_output(id)` clears only `Some(id)`.
- `admit_bye(limit, on_wait)` is the only place that queues exits and `bye` at shutdown: a loop; each pass takes the
  `output` lock; if `queuing == 0` (or the deadline passed) it sets `in_flight` and `try_send`s `pane_exited` for every
  pane with `to_report(current id)` (a failed send releases the pane and ends the pass: channel full), and only when
  every exit was queued sets `closing` and `try_send`s `bye` (a full channel undoes `closing`); otherwise it releases the
  lock, calls `on_wait()`, sleeps 5 ms and retries. **2a's deadline rule (changed by this child, item 7):** at the deadline
  one last pass queued what fit and then `bye`, even with a claimed exit outstanding (`queuing != 0`) or an exit the
  channel refused. Its inline claim does not look at 2b's `announced_to`: it is the shutdown claim. Exits not queued stay
  reportable to the next attachment.
- A pane is `published` once its creating connection thread has attempted `pane_created` (success or failure), or its
  `CreateGuard` dropped; an unpublished pane is never reported. `creating` counts accepted creations from before the
  spawn request; `orderly_shutdown_with` waits for `creating == 0` (7 s) before it looks at panes and, if the bound
  expires, skips unpublished panes. The daemon's exit decision is `try_begin_exit`, which refuses while `creating > 0`.
- The next attachment's handler (`begin_attachment`) waits, up to 1 s, for the previous attachment's `completed` flag
  (set after its writer is joined) before it attaches and scans; on timeout `handle` refuses the connection with the
  existing `another client is attached` error and nothing changes (no attach, `prev_writer` unchanged), so delivery
  ownership never moves while the old writer may still write; the writer body is `writer_loop`, whose single
  `wire::write_frame` call this child replaces by `write_entry` (item 5).
- Lock order, extended here: **`SentState` -> `output` -> pane map -> one pane's `state` -> that pane's parser**
  (`gate` is taken alone except in `try_begin_exit`: `gate` -> map -> `state`; `after_write` takes `state`, releases it,
  then the map; `send_list` and `admit_bye` hold `output` only across non-blocking `try_send`s).
- A reply computed before an exit is claimed must be queued before it (2a, Fable B1): `list` does it under `output`. The `resync` of this child is built and queued by the updater **while it holds `sent`**, and the
  updater is the only sender of a subscribed, announced pane's exit (`Direct` claims are refused for it), so on the normal path its order is the updater's own. A `snapshot` reply is queued under `sent` too, and the updater's exit step needs
  `sent`, so the exit follows it. The one gap is shutdown: `admit_bye` claims under `output` without `sent` (after the
  updater wait, which now ends with no `bye` and no `admit_bye` call when the drain bound runs out), so a `resync` or `screen` (a snapshot reply) computed before and queued after `pane_exited` is possible only on a pane not announced to the attachment. It
  is harmless: a client must ignore any frame for a pane after its `pane_exited`; the protocol doc says so (item 9).
- Test helpers already in the `session.rs` test module: `Rig` (an `Engine::new()` whose `Drop` calls `stop()`),
  `new_guard`, `published_pane` (a real PTY running `/bin/cat`), `output(id, capacity)` and `attach(engine, id,
  capacity)` (an `OutputAttachment` over a `sync_channel`), `mark_exited`, `in_flight`, `kinds(rx)` (non-blocking),
  `exit_frame`, `FailAfter(n)`. Reuse them. 2a's tests set `OutputAttachment.closing` to false through `output()`;
  nothing else constructs one except `handle` and the test helper `test_attachment` (`session.rs` tests).
- 2a's `claim_exit` becomes a wrapper (item 2): `claim_exit(pane, att)` calls `claim_exit_by(pane, att, ClaimBy::Direct)`,
  so 2a's tests and call sites are untouched. Likewise `orderly_shutdown_with(limit, seam)` stays as a wrapper over the
  new `orderly_shutdown_with_wait(limit, drain, seam)` (Neon N1). **2a tests that change (four, listed with reasons in "Tests")** because `bye` semantics and the drain are not 2a's.


## Change

The code blocks below are the scratch prototype that ran (`cargo clippy -D warnings` clean), the first commit of the kept clone. Names and shapes are final.

### 1. Pane generation and size epoch (`src/server/session.rs`)

- `Pane` gains `generation: AtomicU64` and `size_epoch: AtomicU64` (both 0); `PaneState` gains `announced_to:
  Option<u64>`; `ScreenFrame` gains `size: (u16, u16)`. Helpers (the threads and the tests drive the same code):

```rust
fn feed(pane: &Pane, bytes: &[u8])            // parser lock, process, generation.fetch_add(1) while still holding the lock; reader_loop calls it
fn resize_pane(p: &Pane, rows: u16, cols: u16)  // under the parser lock: set_size, generation += 1, size_epoch += 1; then writes p.size
```

  `reader_loop` is 2a's, with its parser call replaced by `feed`; its 200 ms cut-off after reaping is **unchanged** here
  (2b-1b changes it, with `reader_done`). The `resize` arm keeps its landed shape: early `status` check, the state lock,
  the PTY resize, then `resize_pane` instead of the inline `set_size` (2b-1b adds the recheck under the guard).
- Every read of screen state takes `generation`, `size_epoch` and the size from `screen.size()` (a `NonZeroU16` pair;
  convert with `.get()`) under the same parser lock acquisition; never `p.size`. `look(pane)` returns `(generation,
  size_epoch)` under the parser lock.

### 2. Who may report an exit: `ClaimBy`

```rust
enum ClaimBy { Direct, Updater }
```

One inner function; both 2a names stay and wrap it (Fable S4: `claim_exit_with` is called by 2a's test
`claim_check_and_claim_are_one_step`, and a copy of the body would leave it dead code under `-D warnings` and blind to
`announced_to`):

```rust
fn claim_exit_with(&self, pane, attachment, between) -> Option<Claim>   // = claim_exit_inner(pane, attachment, ClaimBy::Direct, between)
fn claim_exit_by(&self, pane, attachment, by: ClaimBy) -> Option<Claim> // = claim_exit_inner(pane, attachment, by, &|| {})
fn claim_exit(&self, pane, attachment) -> Option<Claim>                 // unchanged: claim_exit_with(.., &|| {})
```

```rust
fn claim_exit_inner(
    &self,
    pane: &Pane,
    attachment: Option<u64>,
    by: ClaimBy,
    between: &dyn Fn(),
) -> Option<Claim> {
    let output = self.output.lock().unwrap_or_else(|e| e.into_inner());
    let current = output.as_ref()?;
    if current.closing || attachment.is_some_and(|id| id != current.id) {
        return None;
    }
    between();
    let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
    if !state.to_report(current.id) {
        return None;
    }
    match by {
        ClaimBy::Direct if state.announced_to == Some(current.id) => return None,
        ClaimBy::Updater if state.announced_to != Some(current.id) => return None,
        _ => {}
    }
    state.in_flight = Some(current.id);
    let status = state.status.clone()?;
    self.queuing.fetch_add(1, Ordering::AcqRel);
    Some(Claim {
        output: current.clone(),
        status,
        pane_id: pane.id,
        _queuing: QueuingGuard(self.queuing.clone()),
    })
}
```

`queue_exit` (lifecycle thread), `report_existing_pane` and `finish_create` stay on the `Direct` wrapper. The exit of a
pane announced to the current attachment is reported only by the updater (after the updater's own turn) or by `admit_bye` after
the updater wait; never twice, because the first claim sets `in_flight` and `to_report` is then false.

`PaneState::owed_to_updater(att) = announced_to == Some(att) && to_report(att)`. `detach_output(id)` additionally clears
`announced_to` when it equals `Some(id)`, in the same sweep as `in_flight`.

**`updater_owes` (Astra rev 5 S1; the shutdown wait predicate).** It is on `Engine`, takes the locks in the stated order
(`output` -> pane map -> one pane's `state`, never a parser), looks up the **current** attachment and counts every owed
exit (a pane that is announced to the attachment and still reportable is owed to the updater, and shutdown waits for it):

```rust
fn updater_owes(&self) -> bool {
    let output = self.output.lock().unwrap_or_else(|e| e.into_inner());
    let Some(att) = output.as_ref() else {
        return false;
    };
    self.panes
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .values()
        .any(|p| {
            p.state
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .owed_to_updater(att.id)
        })
}
```

A pane that is not published, is delivered, is in flight to this attachment, or is announced to another attachment is not
owed (U35 pins each case).

### 3. Subscribe and announcement

`handle` owns `let mut sub: Option<Subscription> = None;` and passes `&mut sub` to `process_request` (new last parameter).

```rust
struct Subscription { sent: Arc<Mutex<SentState>>, stop: Arc<AtomicBool>, updater: Option<thread::JoinHandle<()>> }
impl Drop for Subscription { /* stop.store(true); join the updater */ }
fn start_subscription(engine: &Arc<Engine>, attachment_id: u64, tx: &SyncSender<OutFrame>) -> Subscription
```

(`Permits` is created inside `start_subscription` and moved into the updater thread; `Subscription` does not keep it, so
there is no dead field. The `Drop` makes an unwinding `handle` stop and join its updater.) `{"t":"subscribe"}`: first
time only, `start_subscription`; then lock `sent` and call `subscribe_attachment` (below). `new_pane` on a subscribed
attachment locks `sent` and calls `finish_create_subscribed`; an unsubscribed attachment calls 2a's `finish_create`.

```rust
fn announce_existing(engine: &Engine, attachment_id: u64, st: &mut SentState) {
    let panes: Vec<_> = engine
        .panes
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .values()
        .cloned()
        .collect();
    for pane in panes {
        let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
        if state.published
            && !state.delivered
            && state.in_flight != Some(attachment_id)
            && state.announced_to != Some(attachment_id)
        {
            state.announced_to = Some(attachment_id);
            drop(state);
            st.panes.insert(
                pane.id,
                PaneSent::new(pane.clone(), Phase::NeedResync, 0, 0),
            );
        }
    }
}
fn subscribe_attachment(
    engine: &Engine,
    attachment_id: u64,
    tx: &SyncSender<OutFrame>,
    st: &mut SentState,
    between: &dyn Fn(),
) -> Result<(), Value> {
    announce_existing(engine, attachment_id, st);
    between();
    tx.send(OutFrame {
        data: encode(&json!({"t":"subscribed"})),
        more: vec![],
        _permit: None,
        exited: None,
        close_after: false,
    })
    .map_err(|_| error("spawn failed", Some("subscribe"), None))
}
fn finish_create_subscribed(
    engine: &Engine,
    attachment_id: u64,
    tx: &SyncSender<OutFrame>,
    guard: &CreateGuard,
    st: &mut SentState,
) -> Result<(), Value> {
    let result = tx
        .send(OutFrame {
            data: encode(&json!({"t":"pane_created","pane":guard.pane().id})),
            more: vec![],
            _permit: None,
            exited: None,
            close_after: false,
        })
        .map_err(|_| error("spawn failed", Some("new_pane"), None));
    let pane = guard.pane();
    {
        let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
        state.published = true;
        if result.is_ok() {
            state.announced_to = Some(attachment_id);
        }
    }
    if result.is_ok() {
        let (_, epoch) = look(pane);
        st.panes.insert(
            pane.id,
            PaneSent::new(pane.clone(), Phase::Synced, 0, epoch),
        );
    } else {
        let _ = report_existing_pane(engine, attachment_id, tx, pane);
    }
    result
}
```

**What is announced (Astra rev 5 B3, coordinator ruling 3).** Every pane that is `published`, not `delivered`, not in
flight to this attachment and not already announced to it, **whether or not it has ended** (rev 5 required
`status.is_none()`). An ended pane that is announced is owed to the updater like any other: the updater sends `pane_exited` and
**retries on a full channel** (U14b, U33), so a direct
exit that a full channel refused before the subscription is no longer stranded while another pane keeps the daemon alive
(U33 builds exactly that: a ready exit refused by a full channel, then `announce_existing`, then a pass on the full channel and a pass after the drain). The rule is
shorter than rev 5's: there is no separate "exited before or after" case.

**Known limits, stated (Astra rev 5 B3).** (1) An **unsubscribed** attachment has no updater: a direct exit refused by a
full channel is reported at the next attachment, and `list` shows the pane with its status in the meantime; this is 2a's
behaviour and does not change. (2) A direct claim that is **in flight at the instant of announcement** (`in_flight ==
Some(id)`, between its claim and its `try_send`) is not announced, and if that `try_send` is then refused the exit is
reported at the next attachment, as in (1); the window is the time between one claim and its send, and closing it would
need the subscribe path to hold `output` across the lifecycle thread's send (not done).

**Order (Astra B3).** Under `sent`: announce every live pane first, then queue `subscribed`, then release `sent`. A pane
that exits after the announcement is owed to the updater, which blocks on `sent` until `subscribed` is queued and so
sends `subscribed`, then `pane_exited`. (Rev 4 queued `subscribed` first and scanned afterwards;
a pane exiting between the two had its exit sent directly and skipped by the scan.) A second `subscribe` finds every live
pane announced and adds none, and still answers `subscribed`. A stale `announced_to = Some(older id)` does not block
announcement. `finish_create_subscribed` publishes the pane and sets `announced_to` in **one** `state` acquisition, even
when `status` is already set; on a failed send it still publishes (2a) but does not announce, and reports the exit through
2a's `report_existing_pane`. New panes start `Synced` at `generation` 0 (interim rule: the first output makes them
`NeedResync`; the rows child gives them a blank baseline).

### 4. Sent state and phases

```rust
#[derive(Default)] struct SentState { panes: BTreeMap<u32, PaneSent> }
struct PaneSent { pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64 }
impl PaneSent { fn new(pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64) -> Self }   // the only constructor
enum Phase { NeedResync, ResyncSent, Synced }                                                       // Clone, Copy, PartialEq, Debug
fn record_snapshot(ps: &mut PaneSent, mark: Mark)    // generation, size_epoch from the mark; phase = Synced
```

**Every test and every production site builds a `PaneSent` through `PaneSent::new`, never a struct literal** (Fable S5:
the rows child adds seven fields). The `SentState` mutex is the sequencing lock: the updater pass and the subscribed
`snapshot` path hold it from before they read the screen until their frames are queued.

### 5. The updater (one thread per subscribed attachment)

```rust
const UPDATE_TICK: Duration = Duration::from_millis(16);
const UPDATE_ENTRIES: usize = 8;               // half of FRAME_QUEUE
const UPDATE_BYTES: usize = 4 * 1024 * 1024;
const SHUTDOWN_DRAIN: Duration = Duration::from_secs(30);   // OQ2: the operator sets this number
enum Seam { Frames, Claim, Released }
fn next_sleep(work: Duration) -> Duration { UPDATE_TICK.max(work * 3) }
```

`updater_loop(engine, id, sent, permits, tx, stop)`: until `stop`: `let work = updater_pass(.., &|_| {})`, then sleep
`next_sleep(work)` in slices of at most 4 ms, checking `stop`. `updater_pass` takes the `Mutex<SentState>` itself (Neon
B1), starts its timer after it holds the lock (waiting for a snapshot is not work) and returns the time it worked.
`before_queue` is a test seam, called with `sent` held: `Seam::Frames` before a `resync` is queued,
`Seam::Claim` after the exit step judged the pane ready and before `claim_exit_by`, `Seam::Released` on a failed exit send
after `release_exit` and before the claim is dropped. Production passes `&|_| {}`.

```rust
fn updater_pass(
    engine: &Engine,
    id: u64,
    sent: &Mutex<SentState>,
    tx: &SyncSender<OutFrame>,
    permits: &Arc<Permits>,
    stop: &AtomicBool,
    before_queue: &dyn Fn(Seam),
) -> Duration {
    let mut st = sent.lock().unwrap_or_else(|e| e.into_inner());
    let started = Instant::now();
    let ids: Vec<u32> = st.panes.keys().copied().collect();
    for pid in ids {
        if stop.load(Ordering::Acquire) {
            break;
        }
        let Some(pane) = st.panes.get(&pid).map(|ps| ps.pane.clone()) else {
            continue;
        };
        let (gone, owed) = {
            let state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
            (
                state.delivered || (state.status.is_some() && state.in_flight == Some(id)),
                state.owed_to_updater(id),
            )
        };
        if gone {
            st.panes.remove(&pid);
            continue;
        }
        let exit_ready = owed;
        let phase = st.panes[&pid].phase;
        match phase {
            Phase::NeedResync if !exit_ready => {
                before_queue(Seam::Frames);
                let frame = encode(&json!({"t":"resync","pane":pid}));
                if admit_update(tx, permits, vec![frame]) == Admit::Sent
                    && let Some(ps) = st.panes.get_mut(&pid)
                {
                    ps.phase = Phase::ResyncSent;
                }
            }
            Phase::Synced => {
                let (generation, epoch) = look(&pane);
                if let Some(ps) = st.panes.get_mut(&pid)
                    && (generation != ps.generation || epoch != ps.size_epoch)
                {
                    ps.phase = Phase::NeedResync;
                }
            }
            _ => {}
        }
        if !exit_ready {
            continue;
        }
        before_queue(Seam::Claim);
        match engine.claim_exit_by(&pane, Some(id), ClaimBy::Updater) {
            None => {
                let exited = pane
                    .state
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .status
                    .is_some();
                if exited {
                    st.panes.remove(&pid);
                }
            }
            Some(claim) => {
                let frame = OutFrame {
                    data: encode(&json!({"t":"pane_exited","pane":pid,"status":claim.status})),
                    more: vec![],
                    _permit: None,
                    exited: Some(pane.clone()),
                    close_after: false,
                };
                match claim.output.tx.try_send(frame) {
                    Ok(()) => {
                        drop(claim);
                        st.panes.remove(&pid);
                    }
                    Err(_) => {
                        engine.release_exit(&pane, id);
                        before_queue(Seam::Released);
                        drop(claim);
                    }
                }
            }
        }
    }
    started.elapsed()
}
```

How it reads, in order, per pane (rotation is the rows child's):
1. **Drop first (S1).** If `delivered`, or `status` is set and `in_flight == Some(id)`, remove the pane and go on: nothing
   is built for it.
2. By phase: `NeedResync` (unless the pane's exit is owed): one `resync` entry through `admit_update`; `Sent` ->
   `ResyncSent`, `Deferred` -> try again next tick. `ResyncSent`: nothing (one outstanding `resync` at most, U38).
   `Synced`: **interim rule**, if `generation` or `size_epoch` differs from the recorded one, `NeedResync`. No `rows`.
3. **Exit step** (`owed`). No screen is built: `Seam::Claim`, then `claim_exit_by(.., Updater)`: `None` and `status` set ->
   drop the pane at once (shutdown or a closing attachment owns the report); `Some(claim)` -> `try_send` `pane_exited`
   (A1b-1 accounting, no permit) and only then drop the claim. A full channel is retried on the next tick (U14b).
   **Failure order (Astra B2):** `release_exit` first, then `Seam::Released`, then drop the claim, exactly as the landed
   `queue_exit` does. Dropping the claim first would open a window in which `in_flight` is set and `queuing` is 0, and
   `admit_bye` could queue `bye` past the exit.

`Permits`, `UpdatePermit`, `OutFrame`, `write_entry`, `admit_update` (as in rev 4, now compiled and tested):

```rust
struct OutFrame { data: Vec<u8>, more: Vec<Vec<u8>>, _permit: Option<UpdatePermit>, exited: Option<Arc<Pane>>, close_after: bool }
#[derive(Default)] struct Permits { entries: AtomicUsize, bytes: AtomicUsize }
struct UpdatePermit { permits: Arc<Permits>, bytes: usize }
impl Permits { fn reserve(self: &Arc<Self>, bytes: usize) -> Option<UpdatePermit>; }   // CAS entries < UPDATE_ENTRIES, then CAS bytes; rolls entries back if bytes fail
impl Drop for UpdatePermit { /* bytes.fetch_sub(self.bytes); entries.fetch_sub(1) */ }
fn write_entry(w: &mut impl Write, frame: &OutFrame) -> Result<(), wire::WireError>   // data, then each of more
enum Admit { Sent, Deferred }                                                         // PartialEq, Debug
fn admit_update(tx: &SyncSender<OutFrame>, permits: &Arc<Permits>, frames: Vec<Vec<u8>>) -> Admit   // reserve total bytes; one try_send of the whole entry
```

2a's `writer_loop` calls `write_entry` in place of its single `wire::write_frame`. **Every** `OutFrame { .. }` literal in
the file gains `more: vec![], _permit: None` (13 literals at `05324821`, test helpers included; the grep `OutFrame {`
also matches the struct, `exit_frame`'s return type and one more). The permit is released exactly once, by `Drop`.
**What "atomic" means here (Astra S4):** an update is admitted to the client's queue whole or not at all, and the writer
writes an entry's frames contiguously; it is not a transport guarantee. A connection that dies after the first frame of an
entry leaves the client a prefix; clients discard an incomplete `screen` set when the connection closes or a new part 0
arrives (protocol doc, item 9). Updates may hold at most 8 of the 16 channel entries.

### 6. Snapshot in a subscribed attachment

- `send_snapshot` becomes a wrapper of `send_snapshot_marked(p, tx) -> Result<Mark, Value>` over `snapshot_stream(p, emit)`
  (the old `send_snapshot` body with an `emit` callback; `Mark { generation, size_epoch }` is read in the clone's
  parser-lock acquisition; `SnapErr { Exited, Failed }`; the exited check stays under the pane's `state` guard as landed).
  Every `screen` frame gains `size: [rows, cols]` from the clone's `screen.size()`.
- The `snapshot` arm of `process_request` keeps its early `status` check as landed. For a **subscribed** attachment it then
  locks `sent`, calls `send_snapshot_marked` (a pane that exits while it waits gets `Err` `pane exited` from the check under
  the guard) and only on success records the mark with `record_snapshot` when the pane has a `PaneSent` entry; an
  unsubscribed attachment calls `send_snapshot` as before. **A snapshot in progress holds `sent`** (the connection thread
  blocks in `tx.send` while it writes), so it delays the updater's `resync`s and exit reports for every pane on the
  connection; the protocol doc says so, and a shutdown that arrives meanwhile is bounded by `SHUTDOWN_DRAIN` (item 7;
  I16 drives exactly this).
- `process_request` returns `Err(error)` for an exited pane; `handle` queues that error afterwards, outside `sent`; the
  protocol doc says to ignore it. Tests assert the returned value.

### 7. Orderly shutdown and teardown (Astra rev 5 B1, B2; coordinator rulings 1 and 2; env bound, rev 7)

**One bound.** `SHUTDOWN_DRAIN` (item 5; 30 s in the prototype, OQ2; `T_REX_SERVE_DRAIN_MS` overrides it, parsed as `u64` and accepted only in 100 to 600000, anything else falls back to the constant, exactly like `T_REX_SERVE_KILL_AFTER_MS`) replaces both rev 5's 6 s `UPDATER_WAIT` and 2a's
fixed 500 ms writer wait. It is **one total**: a single `drain_deadline = now + drain` is taken after the creation wait
and the kill wait (both unchanged: `CREATE_WAIT` 7 s, `kill_after() + 3000 ms`), and the three steps below share it:
the updater wait, the `bye` admission and the writer's completion. `orderly_shutdown_with(limit, seam)` stays as a wrapper
(`orderly_shutdown_with_wait(limit, shutdown_drain(), seam)`); `ShutdownPhase::WaitingUpdater` is added
(`#[allow(clippy::enum_variant_names)]`: three variants share the prefix).

```rust
fn wait_updater(&self, deadline: Instant, seam: &dyn Fn(ShutdownPhase)) -> bool {
    while self.updater_owes() {
        if Instant::now() >= deadline {
            return false;
        }
        seam(ShutdownPhase::WaitingUpdater);
        thread::sleep(Duration::from_millis(20));
    }
    true
}
fn orderly_shutdown_with(&self, limit: Duration, seam: &dyn Fn(ShutdownPhase)) {
    self.orderly_shutdown_with_wait(limit, shutdown_drain(), seam);
}
fn orderly_shutdown_with_wait(
    &self,
    limit: Duration,
    drain: Duration,
    seam: &dyn Fn(ShutdownPhase),
) {
    self.begin_stop();
    let (barrier_tx, barrier_rx) = mpsc::channel();
    let _ = self.spawn_tx.send(SpawnRequest {
        id: 0,
        rows: 0,
        cols: 0,
        env: vec![],
        cwd: None,
        reply: barrier_tx,
    });
    let _ = barrier_rx.recv();
    let _ = self.life_tx.send(LifeMessage::Shutdown);
    let _ = self.wait_creation(limit, &|| seam(ShutdownPhase::WaitingCreation));
    let deadline = Instant::now() + kill_after() + Duration::from_millis(3000);
    while self.live_count() > 0 && Instant::now() < deadline {
        thread::sleep(Duration::from_millis(20));
    }
    let drain_deadline = Instant::now() + drain;
    let output = self
        .output
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clone();
    let said_bye = self.wait_updater(drain_deadline, seam)
        && self.admit_bye(
            drain_deadline.saturating_duration_since(Instant::now()),
            &|| seam(ShutdownPhase::WaitingExitQueue),
        );
    if !said_bye {
        self.close_without_bye();
        return;
    }
    if let Some(output) = output {
        let (done, cv) = &*output.completed;
        let done = done.lock().unwrap_or_else(|e| e.into_inner());
        let _ = cv
            .wait_timeout_while(
                done,
                drain_deadline.saturating_duration_since(Instant::now()),
                |done| !*done,
            )
            .unwrap_or_else(|e| e.into_inner());
    }
}
fn close_without_bye(&self) {
    if let Some(att) = self
        .output
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .as_mut()
    {
        att.closing = true;
    }
}
fn shutdown_drain() -> Duration {
    std::env::var("T_REX_SERVE_DRAIN_MS")
        .ok()
        .and_then(|s| s.parse::<u64>().ok())
        .filter(|n| (100..=600_000).contains(n))
        .map_or(SHUTDOWN_DRAIN, Duration::from_millis)
}
```

**`bye` means "everything was reported" (B2).** `admit_bye` now keeps trying until its limit (the remaining drain) while a
claimed exit is outstanding (`queuing != 0`) or an exit could not be queued (full channel). It sends `bye` only when
every reportable exit was queued **and** `queuing == 0`; if the limit expires with either outstanding it sets `closing`
(no later claim can succeed), sends **no** `bye` and returns `false`. The full body, as run:

```rust
fn admit_bye(&self, limit: Duration, on_wait: &dyn Fn()) -> bool {
    let deadline = Instant::now() + limit;
    loop {
        let mut output = self.output.lock().unwrap_or_else(|e| e.into_inner());
        let Some(att) = output.as_mut() else {
            return true;
        };
        let expired = Instant::now() >= deadline;
        if self.queuing.load(Ordering::Acquire) == 0 || expired {
            let panes: Vec<_> = self
                .panes
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .values()
                .cloned()
                .collect();
            let mut all_queued = true;
            for pane in panes {
                let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
                if !state.to_report(att.id) {
                    continue;
                }
                let status = state.status.clone().unwrap();
                state.in_flight = Some(att.id);
                let frame = OutFrame {
                    data: encode(&json!({"t":"pane_exited","pane":pane.id,"status":status})),
                    more: vec![],
                    _permit: None,
                    exited: Some(pane.clone()),
                    close_after: false,
                };
                if att.tx.try_send(frame).is_err() {
                    state.in_flight = None;
                    all_queued = false;
                    break;
                }
            }
            if expired && !all_queued {
                on_wait();
            }
            if all_queued && self.queuing.load(Ordering::Acquire) == 0 {
                att.closing = true;
                match att.tx.try_send(OutFrame {
                    data: encode(&json!({"t":"bye"})),
                    more: vec![],
                    _permit: None,
                    exited: None,
                    close_after: true,
                }) {
                    Ok(()) => return true,
                    Err(_) => att.closing = expired,
                }
            }
            if expired {
                att.closing = true;
                return false;
            }
        }
        drop(output);
        on_wait();
        thread::sleep(Duration::from_millis(5));
    }
}
```

`orderly_shutdown_with_wait` calls `admit_bye` only when the updater wait succeeded; if the drain bound runs out with an
owed exit still with the updater, it calls `close_without_bye` and returns: no `pane_exited`, no
`bye`. In every "no `bye`" case the process then exits (`daemon.rs:134-137`: `orderly_shutdown` returns, the socket file is
removed, the process ends), so the client sees a **lost connection**, not a clean goodbye, and whatever the writer had not
yet written is lost. **Proven end to end (rev 7, I16):** a real server with `T_REX_SERVE_DRAIN_MS=300` and a subscribed client that keeps reading a large `snapshot` too slowly to finish: the connection is closed with no `bye`, the process exits with status 0 and the socket file is gone. Control (I17): the same client with a 120 s bound receives `pane_exited` then `bye` and the connection closes.

**The seam for the last guard (rev 7, coordinator ruling 2).** When the limit has expired and an exit was refused, `admit_bye` calls `on_wait()` once more before deciding about `bye` (production passes the `WaitingExitQueue` phase hook, so nothing else changes). U32 frees a channel slot there and asserts that `bye` is still not queued, which turns M-ap red; it is three lines.

**The writer's completion (B1).** After a successful `bye` admission the function waits on the attachment's `completed`
condition for the **rest** of the drain bound (not 500 ms). The updater has already queued the exit; `bye` is
queued behind it; a client that takes more than 500 ms to read what was queued before the exit now still receives the exit and `bye` (U31: a writer that sleeps 300 ms per write, over 600 ms in all, and the receiving side sees the exit and `bye` in order). A test with no writer thread never completes `completed`, so a test that calls the 30 s wrapper must either use
a short `drain` through `orderly_shutdown_with_wait` or complete the attachment itself (the four changed 2a tests and U15).

**Why the bound is safe (rewritten).** A client that stops reading is evicted by the per-write timeout (5 s at most per
write call), so for a stalled client the updater's claim returns `None` after eviction and the wait ends at once. The
bound matters only for a client that keeps progressing slowly; for it the server waits up to `SHUTDOWN_DRAIN` in all, and
then ends the connection without `bye`. In every case the claim is atomic, so the updater's own later claim is refused
and it drops the pane (U16).

- `handle` teardown: `detach_output(id)`, then `drop(sub)` (the `Subscription` drop stops and joins the updater: it holds a
  `tx` clone and only `try_send`s), then 2a's unchanged `release()`, `close_writer()`, `drop(tx)`, join the writer, signal
  `completed`.

### 8. Pane exit — the rules the code implements

- A pane announced to the current subscribed attachment (live **or already ended**, item 3): its exit is sent only by the
  updater, once, retried on a full channel; no screen is sent with it. At shutdown `admit_bye` runs only after the updater
  wait succeeded, so it finds nothing owed.
- Exception: shutdown when `SHUTDOWN_DRAIN` runs out (OQ2, open): then no `bye` is sent and the connection is lost.
- **A pane in `ResyncSent` at exit.** The client's `snapshot` takes `sent`; if the exit step ran first the pane is gone
  and the snapshot is answered `error` `pane exited` or `unknown pane`; if the snapshot ran first it records `Synced` and
  the exit step then reports. They cannot interleave: both hold `sent`.

### 9. Protocol doc, CHANGELOG

`docs/ui-protocol.md`: `subscribe`, `subscribed`, `resync`, and the `size` field on `screen`. A "Live updates" section:
opt-in; **`resync` means "your picture of this pane is stale: keep showing it, mark it stale, and send `snapshot`; replace
it when the complete `screen` set for that snapshot has arrived"**; it is sent for a newly announced pane, a size change,
and, **in this version**, any change of the pane's screen (the next version adds row updates and replaces the last case);
ordinary updates for that pane are not sent until your `snapshot` is answered; a `snapshot` answered with `error` `pane
exited` or `unknown pane` means the pane ended meanwhile (keep the last screen you have); discard an incomplete `screen`
set when a new part 0 for the same pane arrives or the connection closes; a snapshot in progress delays every pane's
resyncs and exit reports on the connection. **Exits and goodbye:** every pane that ends is reported with `pane_exited`
exactly once; `bye` means every pane exit was reported; if the server's shutdown bound (`SHUTDOWN_DRAIN`, **pending the
operator's answer OQ2**) runs out first, the connection closes **without `bye`**: treat a lost connection as "the server
stopped; anything not yet shown is lost". Ignore any `resync` or `screen` that arrives for a pane after its `pane_exited`.
Nothing here promises a last screen. CHANGELOG one entry. **README (Astra rev 5 nit; coordinator accepted 2026-12-12):**
the parent's Children section asks each child to update the README; this child adds a protocol feature with no
command-line surface, so its README line is written once, by the rows child that completes the feature; the exception is
recorded in the parent. Protocol version stays 1 (unreleased).

## Size

Production code in the first commit of the kept clone, against `05324821`, `src/server/session.rs` above the test module:
**577 lines added, 47 removed (net 530)** (the same count for the whole of rev 6 was 648 added, 67 removed; 2b-1b is
75 added, 24 removed over this child). **This child is above the 420 the coordinator asked for.** Function sizes (lines):
`updater_pass` 92, `snapshot_stream` 128 (the landed `send_snapshot` body, re-shaped, so mostly not new), `admit_bye` 63 (changed, not all new), `orderly_shutdown_with_wait` 50, `claim_exit_inner` 32,
`finish_create_subscribed` 35, `announce_existing` 24, `start_subscription` 22, `admit_update` 21, `updater_loop` 18,
`subscribe_attachment` 18, `updater_owes` 16, `wait_updater` 10, `close_without_bye` 10, `shutdown_drain` 7.

**Proposed further cut, not made (the coordinator decides):** the shutdown part is independent of subscription. It fixes
two defects of **2a's own shutdown** (Astra rev 5 B1, B2: the 500 ms writer cut-off and `bye` past a claimed exit) and
applies to an unsubscribed client too. Move `SHUTDOWN_DRAIN`, `shutdown_drain`, `T_REX_SERVE_DRAIN_MS`, `admit_bye`'s new
rule, `close_without_bye`, the writer wait, the four changed 2a tests and U31, U32 and I16/I17 into a small child "2a-fix:
bye means everything was reported" (an estimate of 70 to 100 production lines from the function sizes above, **not built**, and it can land before everything
else); the updater part (`wait_updater`, `updater_owes`, `WaitingUpdater`) stays here. That would leave this child at about
430 to 460 net production lines, still over 420 (an estimate); the next cut would be `finish_create_subscribed` (35) with `new_pane` on a subscribed attachment,
which the rows child needs anyway.

## Proven in a fresh scratch clone (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline, `nice -n 15`, `-j 2`, one cargo command at a time; cargo started with the three credential variables unset, nothing printed from the environment)

The kept clone `/private/tmp/claude-501/s/637390814052/scratchpad/trex-p1/` holds two commits on top of `05324821`:
`2b-1a` (this child) and `2b-1b` (the next child). Each stage was run separately. Good copies for the mutant runner are
`mutants/a/` (this child) and `mutants/full/` (both); the runner is `mutants/run_mutants.py`, which takes its root from its
own location, takes `--stage a|b`, and exits non-zero if a mutant survives, does not compile, runs no test, or its text is
not found exactly once.

| Check (this child = first commit `a4c66b1` of the clone, tree at that commit) | Result |
|---|---|
| `cargo fmt --check` | clean |
| `cargo clippy --offline -j 2 --all-targets -- -D warnings` | clean |
| `cargo test --offline -j 2`, all suites | lib 70 passed (47 landed + 23 new); `tests/pane.rs` 41 passed (34 + 7 new); init 6, once 7, runtime 6, socket 9, source 4, static_scan 6, wire 9; 0 failed |
| `python3 mutants/run_mutants.py --stage a` | 33 mutants, all red on their named tests, exit 0 (rerun after the last test edit, see the clone's `mut-a2.txt` in the scratchpad; first run had one survivor, M-ai, fixed by U29's added assertions) |
| Hang hunt (coordinator ruling 4; each run under a hard 120 s limit with a sampler ready; **run on the whole-feature tree, 2b-1a plus 2b-1b**, since that is the code the operator will end up running) | final lib suite run 50 times: 50 passed, no failure, no hang; the seven new integration tests of this child (I1a, I11, I14, I15, I16, I17 and `subscribed_fast_exit_reports_created_then_exited_then_bye`) run 20 times each in one binary: 20 of 20 passed, no hang. The one lib hang seen in rev 6 was not reproduced in 80 lib runs of mine over rev 6 (30) and rev 7 (50), so its cause is **unproven** |
| Stalled-shutdown tests | I16 about 1 s, I17 about 9 s on this Mac; neither depends on a sleep beating a timer |


**Not proven here:** the cause of the one hang the coordinator saw in rev 6 (not reproduced, see the table), the hang hunt
on this child's tree alone (it ran on the whole-feature tree), CI on Ubuntu (this ran on macOS only: the `thread_count` helper's Linux branch was not
run), a `cargo deny check`, and everything in 2b-1b and the rows child.

## Tests

No new fixture: `cat.sh`, `exit-now.sh` and `exit1s.sh` already exist. Client helpers in `tests/pane.rs`: `read_one(stream,
wait) -> Option<Value>` behind `Client::read_any(wait)` (waits `wait` for the **first byte only**, then finishes the frame
with the 3 s timeout; a timeout returns `None`, any other error panics), `Client::subscribe()` (sends `subscribe`, returns raw
frames up to and including `subscribed`), `thread_count(pid)` (Linux `/proc/<pid>/task` entries; macOS `ps -M -p <pid>` lines
minus the header), `slow_drain(stream, limit)` (reads 64 KiB at most per 5 ms, splits frames by their length prefix, keeps the
first 24 bytes of each as its head, returns `(heads, eof, total_bytes)`), `slow_client_shutdown(drain_ms, limit)`. Unit
helpers: `drain(rx)` (every wire frame of every entry, writer order), `types`, `make_sent`, `announce`, `exit_ready` (here
just `mark_exited`), `run_pass`, `phase_of`, `snapshot_on_thread`.

### Integration (`tests/pane.rs`; 7 new)

- I1a `subscribe_resyncs_existing_panes_once` — two live `cat.sh` panes, READY seen by snapshot first; `subscribe` -> one
  `subscribed`, then exactly one `resync` per pane, `read_any(500 ms)` is `None`; a second `subscribe` -> one `subscribed`
  and `None`; control: snapshot each, input `go\r` to one -> a `resync` for it (the interim rule), never `rows`.
- I11 `unsubscribed_client_gets_no_pushes` — no `subscribe`; input; `read_any(500 ms)` is `None`; then a snapshot shows the
  input (control).
- I13 `subscribed_fast_exit_reports_created_then_exited_then_bye` — subscribed; `exit-now.sh`: raw order `pane_created`,
  `pane_exited` (exactly once, code 3), `bye`; the server exits 0.
- I15 `read_one_keeps_framing_across_a_split_header_and_body` (Astra rev 5 S4) — the helper behind `Client::read_any`
  waits the short timeout for the **first byte only**, then finishes the frame with the 3 s timeout (a `Cursor` over the
  first byte chained to the stream), so a timeout can no longer leave a half-read frame. The test writes one frame to a
  socket pair in four parts (1, 2, 5 and the rest of the bytes) 150 ms apart and calls `read_one(.., 50 ms)`: it must
  return the whole frame. (On rev 5's `read_any`, which set the timeout on `wire::read_frame`, the first part alone makes
  it return `None` with one byte consumed.)
- I14 `detach_stops_the_updater_and_reattach_starts_clean` — attach A, `new_pane` a live `cat.sh` (so the server stays up),
  `list`, detach, wait for the thread count to be stable = `base`; attach B, `list`, `subscribe`, detach; the count returns
  to `base` within 3 s (a leaked updater fails the test, it does not hang it); attach C without `subscribe` ->
  `read_any(500 ms)` is `None`; then `subscribe` -> exactly one `resync` for the live pane, then `None`.
- I11 `unsubscribed_client_gets_no_pushes` — no `subscribe`; input; `read_any(500 ms)` is `None`; then a snapshot shows the
  input (control).
- I13 `subscribed_fast_exit_reports_created_then_exited_then_bye` — subscribed; `exit-now.sh`: raw order `pane_created`,
  `pane_exited` (exactly once, code 3), `bye`; the server exits 0.
- I15 `read_one_keeps_framing_across_a_split_header_and_body` (Astra rev 5 S4) — the helper behind `Client::read_any`
  waits the short timeout for the **first byte only**, then finishes the frame with the 3 s timeout (a `Cursor` over the
  first byte chained to the stream), so a timeout can no longer leave a half-read frame. The test writes one frame to a
  socket pair in four parts (1, 2, 5 and the rest of the bytes) 150 ms apart and calls `read_one(.., 50 ms)`: it must
  return the whole frame. (On rev 5's `read_any`, which set the timeout on `wire::read_frame`, the first part alone makes
  it return `None` with one byte consumed.)
- I14 `detach_stops_the_updater_and_reattach_starts_clean` — attach A, `new_pane` a live `cat.sh` (so the server stays up),
  `list`, detach, wait for the thread count to be stable = `base`; attach B, `list`, `subscribe`, detach; the count returns
  to `base` within 3 s (a leaked updater fails the test, it does not hang it); attach C without `subscribe` ->
  `read_any(500 ms)` is `None`; then `subscribe` -> exactly one `resync` for the live pane, then `None`.
- I13 `subscribed_fast_exit_reports_created_then_exited_then_bye` — subscribed; `exit-now.sh`: raw order `pane_created`,
  `pane_exited` (exactly once, code 3), `bye`; the server exits 0.
- I15 `read_one_keeps_framing_across_a_split_header_and_body` (Astra rev 5 S4) — the helper behind `Client::read_any`
  waits the short timeout for the **first byte only**, then finishes the frame with the 3 s timeout (a `Cursor` over the
  first byte chained to the stream), so a timeout can no longer leave a half-read frame. The test writes one frame to a
  socket pair in four parts (1, 2, 5 and the rest of the bytes) 150 ms apart and calls `read_one(.., 50 ms)`: it must
  return the whole frame. (On rev 5's `read_any`, which set the timeout on `wire::read_frame`, the first part alone makes
  it return `None` with one byte consumed.)
- I14 `detach_stops_the_updater_and_reattach_starts_clean` — attach A, `new_pane` a live `cat.sh` (so the server stays up),
  `list`, detach, wait for the thread count to be stable = `base`; attach B, `list`, `subscribe`, detach; the count returns
  to `base` within 3 s (a leaked updater fails the test, it does not hang it); attach C without `subscribe` ->
  `read_any(500 ms)` is `None`; then `subscribe` -> exactly one `resync` for the live pane, then `None`.
- I14 `detach_stops_the_updater_and_reattach_starts_clean` — attach A, `new_pane` a live `cat.sh` (so the server stays up),
  `list`, detach, wait for the thread count to be stable = `base`; attach B, `list`, `subscribe`, detach; the count returns
  to `base` within 3 s (a leaked updater fails the test, it does not hang it); attach C without `subscribe` ->
  `read_any(500 ms)` is `None`; then `subscribe` -> exactly one `resync` for the live pane, then `None`.
- I15 `read_one_keeps_framing_across_a_split_header_and_body` (Astra rev 5 S4) — the helper behind `Client::read_any`
  waits the short timeout for the **first byte only**, then finishes the frame with the 3 s timeout (a `Cursor` over the
  first byte chained to the stream), so a timeout can no longer leave a half-read frame. The test writes one frame to a
  socket pair in four parts (1, 2, 5 and the rest of the bytes) 150 ms apart and calls `read_one(.., 50 ms)`: it must
  return the whole frame. (On rev 5's `read_any`, which set the timeout on `wire::read_frame`, the first part alone makes
  it return `None` with one byte consumed.)
- I14 `detach_stops_the_updater_and_reattach_starts_clean` — attach A, `new_pane` a live `cat.sh` (so the server stays up),
  `list`, detach, wait for the thread count to be stable = `base`; attach B, `list`, `subscribe`, detach; the count returns
  to `base` within 3 s (a leaked updater fails the test, it does not hang it); attach C without `subscribe` ->
  `read_any(500 ms)` is `None`; then `subscribe` -> exactly one `resync` for the live pane, then `None`.
- I16 `stalled_shutdown_closes_without_bye_and_the_process_exits` (coordinator ruling 3) — a real server started with
  `T_REX_SERVE_DRAIN_MS=300`; a subscribed client creates a 1000 by 1000 pane running `exit1s.sh` (it exits half a second
  after the test creates its `GO_FILE`), sends `snapshot` and then creates the file, and from then on reads **slowly**
  (at most 64 KiB per 5 ms) without ever stopping. The snapshot of that pane is eleven frames of up to 1 MiB each, so it takes the client
  about 9 s to receive (I17 measured 9.2 s); the pane exits after 0.5 s, the server starts shutting down while the snapshot is still being written,
  the drain bound (0.3 s) runs out, and the test asserts: some bytes did arrive, no frame whose head contains `"bye"`
  arrived, the connection ended (EOF or reset, not the test's own time limit), the process exited with status 0 within
  15 s, and the socket file is gone. It does not depend on fine timing: the transfer takes about 30 times the bound.
- I17 `slow_client_within_a_long_bound_gets_screen_exit_and_bye` (the positive control of I16) — the same client and
  pane with `T_REX_SERVE_DRAIN_MS=120000`: the last two frames are the `pane_exited` (head contains `"status"`) and `bye`,
  `screen` frames arrived before them, the connection ended, exit status 0, socket gone. (About 9 s.)

### Unit (`src/server/session.rs`, module `tests`; 23 new; panes through `Engine` with a real PTY running `/bin/cat`)

Every test that needs "no baseline" builds the pane as `NeedResync` (or `ResyncSent`), never as a stale `Synced`.

- U1 `update_permits_bounded_and_released_once` — 8 reservations succeed, the 9th is refused; a reservation of
  `UPDATE_BYTES - 10` then 11 is refused and leaves `entries` unchanged; a failed `try_send` (full channel) and a dropped
  receiver with a frame queued both return both counters to 0.
- U2 `batch_admission_is_one_entry_or_nothing` — 15 reply entries in a channel of 16: a 2-frame update is `Sent` and the
  drain ends with exactly its two frames; with 16 entries it is `Deferred`, nothing of it is queued, counters 0; after a
  drain the same update is `Sent`.
- U3 `writer_writes_every_frame_of_an_entry_in_order` — `write_entry` of a 3-frame entry, read back with `wire::read_frame`.
- U11 `queue_exit_defers_only_for_the_announced_pane` — announced to the current attachment: nothing queued, `in_flight`
  stays `None`; announced to an older attachment, and not announced: one `pane_exited` each (control).
- U14 `exit_without_a_baseline_sends_only_the_exit` — three cases with `LAST` fed and the pane exited: `NeedResync`;
  `ResyncSent`; `Synced` at an older `generation`. Each pass queues exactly `pane_exited` (no `screen`, no `resync`) and
  drops the pane. (2b-1b's `exit_without_a_baseline_sends_the_final_screen_then_the_exit` replaces it.)
- U14b `a_full_channel_holds_the_exit_back` — channel of 2 holding two fillers: the pass queues nothing, `in_flight` is
  `None`, `queuing` is 0; after a drain the next pass sends `pane_exited`.
- U15 `shutdown_waits_for_the_updater_then_reports_once` — a pane announced to attachment 1 as `NeedResync`;
  `orderly_shutdown` on another thread; the test polls (5 s) until the pane is owed, asserts nothing arrives for 1500 ms (the
  shutdown is waiting), runs one pass, **completes the attachment** (`complete(&completed)`, standing in for the writer
  thread a real connection has); the thread joins; the frames are `pane_exited`, `bye`.
- U16 `shutdown_claim_during_the_pass_never_duplicates_the_exit` — no shutdown thread. A `NeedResync` pane, owed; the
  `Seam::Claim` hook calls `admit_bye` once (the shutdown's own claim); the frames are exactly `pane_exited`, `bye`, and the
  pane is removed in that same pass (the claim returned `None` with `status` set).
- U16b `drain_expiry_with_an_owed_exit_closes_without_bye_and_the_late_pass_sends_no_exit` —
  `orderly_shutdown_with_wait(2 s, 100 ms, ..)` with no pass during the wait: nothing is queued (no `pane_exited`, no
  `bye`); a later pass queues no `pane_exited` and no `bye`.
- U17 `announcement_follows_the_current_attachment_and_detach_clears_it` — a pane announced to attachment 1; with
  `announce_existing(engine, 2, ..)` (called directly, so the updater thread cannot race the assertion, Fable S1) the pane
  becomes `NeedResync`, a second call leaves a `ResyncSent` pane alone; `detach_output(2)` clears the announcement;
  `detach_output(3)` leaves a pane announced to 2 alone (control).
- U18 `updater_sleeps_three_times_its_work_with_a_floor` — `next_sleep(1 ms)` 16 ms; `next_sleep(20 ms)` 60 ms;
  `next_sleep(0)` 16 ms. (This tests the rule, not the loop: no loop-level duty-cycle claim is made, Fable S7.)
- U23 `the_pass_holds_the_sequencing_lock_it_takes_itself` (Neon B1) — `updater_pass` is called with the `Mutex<SentState>` and
  the test holds no guard; two `NeedResync` panes and one exited pane; the hook asserts `sent.try_lock().is_err()` on every
  seam, counts `Frames` calls (exactly two) and `Claim` calls (exactly one); on the second `Frames` call it starts
  `process_request` `snapshot` for the first pane on another thread and checks, after 150 ms, that it has not finished; after
  the pass `try_lock` succeeds, the thread's returned value is `Ok`, and the channel holds `resync`, `resync`, `pane_exited`,
  `screen` in that order (the snapshot's screen is queued after the pass). M-ah.
- U24 `a_pane_created_on_a_subscribed_attachment_is_announced_whole` — `finish_create_subscribed` queues `pane_created`
  first; the entry is `Synced` at `generation` 0; the pane is published and `announced_to` is the attachment; once exited the
  next pass sends `pane_exited`; a failed send (receiver dropped): published, not announced, no entry. M-al.
- U25 `an_exited_or_delivered_pane_is_dropped_before_anything_is_built` (S1) — a `delivered` pane and a pane with `status`
  set and `in_flight == Some(1)`, each `NeedResync`, next to a live `NeedResync` pane: the hook runs once, the only frame is
  the live pane's `resync`, and only the live pane remains.
- U27 `resync_then_snapshot_then_the_interim_rule` — a `NeedResync` pane: one pass queues one `resync`, phase
  `ResyncSent`; a second pass queues nothing; `feed` more, pass: still nothing; `record_snapshot` sets `Synced`; a pass with
  no change leaves `Synced`; `feed`, pass: `NeedResync`; `resize_pane` on a `Synced` pane: `NeedResync`.
- U28 `a_failed_exit_send_releases_the_pane_before_the_claim_is_dropped` (Astra B2) — channel of 1 holding a filler, a
  ready exit: at `Seam::Released` the test asserts `in_flight` is `None` while `queuing` is still 1; afterwards `queuing` is
  0, the pane is still in `SentState`; after a drain the next pass sends `pane_exited`.
- U29 `a_pane_that_exits_during_subscribe_is_owed_to_the_updater` — `subscribe_attachment` with a `between` hook (after the
  announcement, before `subscribed`) that marks the pane exited and calls `queue_exit`: inside the hook `queue_exit` queued
  nothing (`in_flight` is `None`, the channel is empty); the frames after one pass are `subscribed`, `pane_exited`. M-ai.
- U31 `shutdown_waits_for_a_slow_writer_to_finish_exit_and_bye` (Astra rev 5 B1; ruling 2) — an exited pane owed to the
  updater, one pass queues `pane_exited`; a writer thread whose `Write` sleeps 300 ms per call runs `writer_loop` over the
  channel; `orderly_shutdown_with_wait(2 s, 10 s, ..)` returns after more than 600 ms; **read immediately, before joining
  the writer**, the bytes written contain `pane_exited` then `bye`. (With a 500 ms wait the function returns early and the
  bytes are incomplete: M-an.)
- U32 `full_channel_at_expiry_closes_without_bye_and_keeps_the_exit_for_the_next_attach` (B2; ruling 2, rev 7) — a channel
  of 1 holding a filler, an exited pane never queued: `admit_bye(Duration::ZERO, ..)` returns `false`; **the `on_wait`
  seam, called once at expiry after the refused exit, drains the filler (frees a slot)**; all frames seen are the filler
  alone (no `pane_exited`, no `bye`); `in_flight` is `None`; `closing` is set; after `detach_output(1)` a new attachment's
  `report_existing` sends `pane_exited`. With the guard removed the freed slot would take a `bye` (M-ap).
- U33 `announcement_takes_an_ended_undelivered_pane_and_the_updater_retries_the_full_channel` (B3) — an exited pane with `LAST`
  fed; a channel of 1 holding a filler; `queue_exit` is refused (`in_flight` `None`); `announce_existing` takes the pane
  (`NeedResync`, `announced_to` set); a pass on the full channel sends nothing; after the filler is drained one pass sends
  `pane_exited`; the pane then leaves `SentState`. M-ar.
- U34 `announcement_leaves_delivered_and_in_flight_panes_alone` — the positive controls of U33: a `delivered` pane, a pane in
  flight to the attachment and an unpublished pane are not announced. M-as, M-at.
- U35 `updater_owes_counts_every_owed_exit` (S1) — no attachment: `false`; announced but live: `false`; exited and announced:
  `true`; in flight to the attachment: `false`; announced to attachment 2 while 1 is current: `false`.
- U38 `updater_resyncs_once_until_the_snapshot_is_taken` (Astra rev 5 S3, N3) — a `NeedResync` pane, three passes with no
  snapshot: exactly one `resync`, phase `ResyncSent`. M-ba.

**Existing tests that change (the coordinator asked for the list).** Four of 2a's landed tests:

| Landed test | Change | Reason |
|---|---|---|
| C1 `bye_is_admitted_after_the_bound_and_says_so` -> `no_bye_when_the_bound_expires_with_a_claimed_exit_outstanding` | asserts no `bye` (empty channel), `in_flight` still `Some(1)`, `closing` set, return `false`; the re-attach check stays | ruling 2: `bye` means everything was reported; the old test pinned `bye` past a held claim |
| C2 `creation_wait_and_bye_admission_share_one_deadline` -> `creation_wait_and_the_drain_are_separate_bounds` | `orderly_shutdown_with_wait(60 ms, 200 ms, ..)`; the phases include both `WaitingCreation` and `WaitingExitQueue`; the run takes at least 250 ms; the channel stays empty | the creation limit and the bye admission no longer share a deadline; the drain bounds the admission |
| C3 `shutdown_waits_for_creation_then_reports_exit_once` | calls `orderly_shutdown_with_wait(30 s, 300 ms, ..)` instead of `orderly_shutdown_with(30 s, ..)`; assertions unchanged | the test has no writer thread, so the writer wait would last the whole drain |
| C4 `shutdown_bound_expiry_drops_the_unpublished_exit_but_not_for_later_attachments` | `orderly_shutdown_with_wait(80 ms, 300 ms, ..)`; assertions unchanged | same |

Every other existing test (34 in `tests/pane.rs`, the rest of the 47 lib tests, the other suites) stays green unchanged
(proved). **Sleep-dependence check (coordinator ruling 1):** every new unit test was read for a pass that depends on a sleep
beating another timer. None of this child's tests does: U31's and C2's lower bounds only get longer under a late timer; U33,
U32, U35, U38 are call-order tests; I15 passes however late the timers fire; I16's transfer lasts about 30 times its bound and I17's bound is more than 10 times its transfer. The only test in rev 6 that raced a timer (the reader test) is in 2b-1b and was
rewritten there.

## Mutants (each a compiling single-site change, applied once with a count check, run alone against its named test; 33)

All 33 were run on the kept clone with `python3 mutants/run_mutants.py --stage a` (exit status 0): each is red on its named
test and compiled. (M-ah drops the guard with `drop(st)` and re-locks after the hook: that compiles because the pass
re-reads `st.panes` after every hook.)

| Id | Change | Named test | Result |
|---|---|---|---|
| M-a | `reserve`: no entry limit | U1 | red |
| M-b | `reserve`: bytes refusal does not roll `entries` back | U1 | red |
| M-c | `admit_update`: a failed `try_send` leaks its permit (`forget`) | U1 | red |
| M-d | `write_entry`: skip the `more` frames | U3 | red |
| M-e | `admit_update`: send only the first frame (`more: vec![]`) | U2 | red |
| M-o | `claim_exit_by(Direct)` ignores `announced_to` | U11 | red |
| M-p | `orderly_shutdown_with_wait` skips the updater wait (`said_bye = true && ..`) | U15 | red (the shutdown claims the exit first, so the test never sees the pane owed) |
| M-q | the claim-refused arm sends `pane_exited` anyway (no claim) | U16 | red |
| M-r | announcement only when `announced_to.is_none()` | U17 | red |
| M-s | `next_sleep` without the factor 3 | U18 | red |
| M-t | teardown forgets the `Subscription` (no stop, no join) | I14 | red |
| M-v | `record_snapshot` leaves the phase | U27 | red |
| M-w | `detach_output` does not clear `announced_to` | U17 | red |
| M-y | `next_sleep` without the 16 ms floor | U18 | red |
| M-ae | the drop-first test is disabled (S1 undone) | U25 | red |
| M-af | the interim rule is disabled: `Synced` with a changed `generation` stays `Synced` | U27 | red |
| M-ag | failed exit send: drop the claim, then release (B2 undone) | U28 | red |
| M-ah | the resync path drops the `SentState` guard before `before_queue` | U23 | red |
| M-ai | subscribe queues `subscribed` first, announces after (B3 undone) | U29 | red (rev 7: the hook asserts that `queue_exit` queued nothing before `subscribed`) |
| M-al | `finish_create_subscribed` does not set `announced_to` | U24 | red |
| M-am | a refused exit claim does not drop the pane | U16 | red |
| M-an | the writer wait after `bye` is 500 ms again (B1 undone) | U31 | red |
| M-ao | `admit_bye` sends `bye` at the bound with a claim outstanding (`if all_queued {`) | C1 | red |
| M-ap | `admit_bye` sends `bye` even though the channel refused an exit (`if self.queuing.load(Ordering::Acquire) == 0 {`) | U32 | red (rev 7: the `on_wait` seam at expiry frees a slot, so the `bye` would otherwise fit) |
| M-aq | an expired updater wait still goes on to `admit_bye` (`!wait_updater(..) \| true`) | U16b | red |
| M-ar | `announce_existing` takes only live panes again (B3 undone) | U33 | red |
| M-as | `announce_existing` also takes a pane in flight to the attachment | U34 | red |
| M-at | `announce_existing` also takes a delivered pane | U34 | red |
| M-ax | an expired updater wait returns without `close_without_bye` | U16b | red |
| M-ay | the expiry in `admit_bye` does not set `closing` | C1 | red |
| M-az | `release_exit` clears `in_flight` whoever owns it (N1: double or foreign release) | `failed_send_clears_only_its_own_claim` (2a) | red |
| M-ba | the updater sets `NeedResync` again after sending a `resync` (N3: a second outstanding `resync`) | U38 | red |
| M-bb | an unsubscribed attachment gets a subscription on `new_pane` (N4: unsolicited pushes) | I11 | red |

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-8; unit tests U1-U3, U11, U14-U18, U23-U25, U27-U29, U31-U35, U38 and helpers; 2a's `claim_exit_with` and `orderly_shutdown_with` become wrappers; `admit_bye`, `orderly_shutdown_with_wait`, `shutdown_drain`; four 2a tests C1-C4 change ("Tests") |
| `tests/pane.rs` | client helpers `read_one` (behind `Client::read_any`), `subscribe`, `thread_count`, `slow_drain`, `slow_client_shutdown`; integration tests I1a, I11, I13, I14, I15, I16, I17 |
| `docs/ui-protocol.md` | item 9 |
| `CHANGELOG.md` | item 9, one entry |

No `Cargo.toml`, `daemon.rs`, `listen.rs`, `wire.rs`, `README.md` (exception, item 9) or fixture change. `producer.sh`, `fill.sh`, `exit-now.sh`,
`exit1s.sh`, `exit3.sh`, `cat.sh` and every existing test except C1-C4 unchanged.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny check`, on
  the operator's Mac by the worker; CI covers Ubuntu and macOS. One cargo run at a time, started with `nice -n 15` and
  `-j 2`, **with credential variables inherited from the login shell unset (`env -u ..`); never
  print or dump the environment; a test of `T_REX_SERVE_DRAIN_MS` asserts on that one value only.**
- `#![forbid(unsafe_code)]`; no new crate; no identifier named `gen` (edition 2024 keyword).
- No print macros under `src/server/`; no input, output or cell text in any log or error.
- Lock order `SentState` -> `output` -> pane map -> one pane's state -> parser; no lock held across a send except
  `SentState` held by the connection thread across its blocking sends and by the updater pass across its `try_send`s;
  reader, input and lifecycle threads and the writer never take `SentState` and never wait on a client.
- An update is one `OutFrame`; no code path queues part of an update. LF line endings.
- Build a `PaneSent` only through `PaneSent::new`.

## What NOT to do

- Do not send `resync` for a full channel or a failed reservation (only the listed causes).
- No partial multi-frame updates; no per-frame `try_send` loop.
- No final screen, no `reader_done`, no change of the reader's 200 ms rule, no `resize_checked`: they are 2b-1b's.
- One environment variable only (`T_REX_SERVE_DRAIN_MS`), parsed and range-checked like `T_REX_SERVE_KILL_AFTER_MS`; no
  other test knob; no `sleep` used to win a race in a test (barriers, hooks and call order; U23 uses a short wait only to
  show that something has **not** happened yet, with a positive control after the release).
- Do not decide OQ2: `SHUTDOWN_DRAIN` is the **only** shutdown bound this child adds (one constant; no second constant for
  the updater or the writer); its value is the operator's.
- Do not send `bye` while a claimed or unqueued exit is outstanding, and do not send `pane_exited` after the drain ran out.
- No `rows` frames, no row hashing, no UI client, `clean_cell`, query replies, OSC handling, settings or version bump.
- Do not edit `producer.sh`, `fill.sh`, `exit-now.sh`, `exit1s.sh` or `exit3.sh`; do not change A1b-2a's tests or call sites
  except C1-C4.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in the
  t-rex working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `subscribe`, `subscribed`, `resync`, `size` on `screen`, the goodbye text).
  Readers: `src/wire.rs` (framing, unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs` (unchanged),
  `tests/pane.rs` `read_reply` (treats any non-`pane_exited` frame as the reply, which is why pushes are opt-in;
  unchanged), `snapshot()` (ignores the new `size` field), A2's client (future; the reader of "lost connection means the
  server stopped").
- `OutFrame` producers (each gains `more: vec![], _permit: None`): `queue_json`, `send_snapshot_marked`, `queue_exit`,
  `report_existing_pane`, `finish_create`, `send_list_with`, `Engine::admit_bye` (`pane_exited` and `bye`), the updater
  (new), `subscribe_attachment` and `finish_create_subscribed` (new), and the test literals. Consumer: the writer thread,
  which now calls `write_entry`. Grep `OutFrame {` in `src/server/session.rs`.
- `PaneState`: new `announced_to`; readers `claim_exit_inner`, `owed_to_updater`, `detach_output`, the updater,
  `announce_existing`, `finish_create_subscribed`. `Pane`: new `generation`, `size_epoch`; writers `feed` (the reader thread)
  and `resize_pane` (the `resize` arm); readers the updater and the subscribed snapshot.
- `claim_exit` and `claim_exit_with` (2a) callers: `queue_exit`, `report_existing_pane`, `finish_create`, 2a's unit tests;
  both stay as wrappers of `claim_exit_inner`. The shutdown path does not call `claim_exit`: it is inside `admit_bye`.
- `writer_loop` (2a): one `wire::write_frame` call, replaced by `write_entry`; `after_write` unchanged.
- `process_request` gains a parameter: one caller (`handle`); no test called it before this child. Its `snapshot` arm keeps
  its early `status` check and, for a subscribed attachment, records the snapshot; the `resize` arm calls `resize_pane`.
- Rev 7 shutdown readers and writers (by grep at `05324821`, `src/server/session.rs`): `admit_bye` (`:391`) writer of the
  `bye` rule; callers: `orderly_shutdown_with` (`:472`, becomes `orderly_shutdown_with_wait`) and 2a's unit tests (`grep -n
  "admit_bye(" src/server/session.rs`: C1, U16's hook, 2a's `bye_waits_for_an_exit_being_queued` and
  `full_channel_never_loses_an_exit_to_bye`, which stay green). The 500 ms wait on `output.completed` (`:476-479`) becomes the
  remaining drain. `orderly_shutdown` (`:484`) keeps its signature; its one external caller is `src/server/daemon.rs:134`,
  unchanged. `orderly_shutdown_with(` callers in tests: C2, C3, C4 and the 2a shutdown tests (`grep -n
  "orderly_shutdown_with(" src/server/session.rs`). `output.completed` (`:77`, `:352`, `:885-905`, test helper `:1330`):
  the writer of the flag is `handle` via `Finished`; the reader is the shutdown wait. `T_REX_SERVE_DRAIN_MS`: new; reader
  `shutdown_drain` only; writer: `tests/pane.rs` I16/I17 through `Server::start`; `T_REX_SERVE_KILL_AFTER_MS`
  (`session.rs:841` at `05324821`) is the model and is untouched. No document lists either variable today (grep of README,
  docs, CHANGELOG found none), so none is added there.
- `tests/pane.rs` `Client::read_any` is new in this child (no landed reader): I1a, I11, I13, I14 and I15 use `read_one`.
- Env vars: one added, `T_REX_SERVE_DRAIN_MS`.

## Acceptance

```yaml
must:
  - id: M1
    text: "A client that sends subscribe is told once per pane to resync (newly announced pane, live or already ended, size change, or, in this version, any screen change), and answers with an ordinary snapshot that the server then treats as the client's current screen; a pane that exits while subscribe is being answered is still reported, exactly once, after subscribed; a client that never subscribes sees A1b-1's protocol plus the size field and gets no pushes."
  - id: M2
    text: "Every pane that ends is reported with pane_exited exactly once; for a subscribed attachment the updater reports it and retries when the channel is full, including a pane that had ended and been refused before the subscription; no final screen is sent or promised in this version."
  - id: M3
    text: "Shutdown waits, within one bound (SHUTDOWN_DRAIN, 30 s proposed, OQ2; settable for tests with T_REX_SERVE_DRAIN_MS), for the updater to report every owed exit and for the writer to finish: a client that takes longer than 500 ms still receives the exit and bye in order; bye is sent only when every exit was reported; when the bound runs out with an exit outstanding, or with a slow client still receiving, the connection closes without bye, the process exits and the socket file is removed; detach stops the updater thread and clears the announcement; a later attachment is told to resync once per live pane."
  - id: M4
    text: "An update (a resync) is admitted to the client's queue whole or not at all, holding at most 8 queue entries and 4 MiB, with no permit leaked, and its frames are written contiguously; the updater pass holds the sequencing lock itself from before it reads a screen until its frames are queued; a recorded snapshot makes the pane synced; a failed exit send releases the pane before its claim is dropped."
must_not:
  - id: N1
    text: "An update is queued in part, or a permit count leaks or is released twice, or a failed send releases a claim it does not own."   # mutants M-a, M-b, M-c, M-e (U1, U2); M-d (U3); M-az (failed_send_clears_only_its_own_claim)
  - id: N2
    text: "The sequencing lock is released before the frames it protects are queued, or an already claimed or delivered pane gets a resync built."   # mutants M-ah (U23); M-ae (U25)
  - id: N3
    text: "The updater's sleep after a pass is shorter than three times its work or than 16 ms; a second resync is sent while one is outstanding; a recorded snapshot does not make the pane synced; the interim rule is missing."   # mutants M-s, M-y (U18); M-v, M-af (U27); M-ba (U38)
  - id: N4
    text: "An unsubscribed client receives pushes; pane_exited is sent twice or lost because a failed send released the pane too late or subscribe announced too late; or detach leaves the updater running or a stale announcement behind."   # mutants M-o (U11); M-p (U15); M-q, M-am (U16); M-r, M-w (U17); M-t (I14); M-ag (U28); M-ai (U29); M-al (U24); M-bb (I11)
  - id: N5
    text: "bye is sent while a claimed or unqueued exit is outstanding, or a pane_exited is sent after the drain bound ran out; the writer is cut off 500 ms after bye while the client is still receiving; an ended pane that a full channel refused is left unreported after subscribe; the read_any helper loses framing after a partial timeout; or a stalled shutdown does not end the connection and the process."   # mutants M-an (U31); M-ao, M-ay (C1); M-ap (U32); M-aq, M-ax (U16b); M-ar, M-as, M-at (U33, U34); I15; I16, I17
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    command: "by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green except C1-C4; the unit tests here do not compile on A1b-2a's tree (new types), every integration test here except I11 fails on it (subscribe answered with unknown message, I16/I17 cannot subscribe) and I11 passes (control); the mutants in the table applied with the kept runner (count==1), each red on its named test"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the new subscription and shutdown code 33 different ways. Each sabotage must be caught by its own test. In plain terms: a client that asks to follow a pane is told to refresh its picture of it and, when it does, the server remembers what the client has; a pane that closes is reported once, even if the first try failed because the client was busy; when the last program closes, a slow client that keeps receiving still gets the news and the goodbye, and if the client is too slow for the wait (you set the wait, proposed 30 s) the server closes the connection without a goodbye and exits cleanly; updates are queued whole or not at all; and disconnecting leaves nothing running."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: "by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the subscription and shutdown plumbing is steady before later work is built on it."
interface:
  - docs/ui-protocol.md v1 messages subscribe, subscribed, resync; size on screen (plus A1b-1's set); goodbye text
```

Pre-fix, stated precisely: on A1b-2a's tree `subscribe` is answered `unknown message`, so every integration test here except
I11 and I15 fails behaviourally (I15 tests a test helper; it is red on the pre-helper tree only by not compiling); I11
passes and is the opt-in control; the unit tests do not compile there (new types), so their red evidence is the mutants.

## Definition of Done

- Items 1-9 present; `SHUTDOWN_DRAIN` is the single shutdown bound; tests as listed; every existing test and every other
  suite unchanged and green, twice, except C1-C4 changed exactly as listed; `cargo fmt --check`, `cargo clippy
  --all-targets -- -D warnings`, `cargo deny check` pass.
- `git status --short` and `git diff --stat` list exactly the files in the Files table (this child adds no untracked file).
- Every mutant in the table applied alone and red on its named test (the worker reports what it ran; Claude re-runs with the
  kept runner: `python3 mutants/run_mutants.py --stage a` exits 0).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

This child carries the 2b-1 findings that are about subscribe, the updater and shutdown; the final-screen findings are in
2b-1b. Dispositions that were applied in rev 6 and are unchanged in rev 7 keep their rev 6 ids.

### Rev 7 (coordinator rulings after rev 6)

| Id | Finding / ruling (short) | Disposition |
|---|---|---|
| Rev 7 r1 | flaky reader test (fails once in 30 runs, a 40 ms writer against a 50 ms quiet poll) | moved to 2b-1b with the reader rule; rewritten there with the parser lock held |
| Rev 7 r2 | M-ap must go red | applied: `on_wait` seam at expiry after a refused exit, U32 frees a slot there, `admit_bye(Duration::ZERO, ..)`; M-ap red |
| Rev 7 r3 | stalled shutdown on a real server | applied: `T_REX_SERVE_DRAIN_MS`, I16, I17 |
| Rev 7 r4 | the unexplained hang | see "Proven": 50 lib runs and 20 integration runs, each under a hard limit, results recorded |
| Rev 7 r5 | split into 2b-1a and 2b-1b | done, Claude's decision; **2b-1a is 530 net production lines, above 420** |
| Rev 7 r6 | README exception | accepted, item 9; recorded in the parent by the coordinator |
| M-ai survived in stage a (found while splitting) | without the final screen the subscribed-first order is not visible in the frames | applied: U29's hook asserts `queue_exit` queued nothing before `subscribed` |

### Astra, review of rev 5 (2b-1 part) — applied in rev 6, carried

| Id | Finding (short) | Disposition |
|---|---|---|
| Astra B1 | writer cut off 500 ms after `bye` | applied: one `SHUTDOWN_DRAIN`; U31, M-an |
| Astra B2 | `bye` past a claimed or unqueued exit | applied: C1, C2, U32, M-ao, M-ay, M-aq, M-ax, M-ap |
| Astra B3 | an ended pane refused by a full channel stays unreported | applied: ended panes are announced; U33, U34, M-ar, M-as, M-at; known limits stated |
| Astra S1 | `updater_owes` unspecified | applied: item 2, U35 (the `reader_done` part is 2b-1b's) |
| Astra S3 | N1, N3, N4 mutants missing | applied: M-az, M-ba with U38, M-bb |
| Astra S4 | `read_any` loses framing | applied: I15 |
| Astra N1, N2, N3 | F wording; README; `in_flight` wording | applied |

### Fable and Astra, reviews of rev 4 (2b-1 part) — carried from rev 5

| Id | Finding (short) | Disposition |
|---|---|---|
| Astra B2 | failed exit send dropped the claim before `release_exit` | applied: U28, M-ag |
| Astra B3 | `subscribed` queued before announcement leaves a gap | applied: U29, M-ai |
| Astra S3 / Fable S7 | must-not clauses and intent claimed more than the tests show | applied |
| Astra S4 | "atomic" delivery promised beyond the transport | applied: admission and ordering only |
| Fable B2 / Astra B5 | U16 raced its own shutdown | applied: no shutdown thread; M-am |
| Fable S1 | U17 raced the updater thread | applied: `announce_existing` is called directly |
| Fable S2 | `record_snapshot` undefined | applied: item 4 (U27, M-v) |
| Fable S3 | `finish_create_subscribed` had no test | applied: U24, M-al |
| Fable S4 | `claim_exit_with` fate | applied: one inner function, two wrappers |
| Fable S5 | pin test set-ups; one `PaneSent` constructor | applied |

The Neon (rev 3.3) and carried rev 2 tables are in the rev 6 file's history
(`t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md`, which is now the SPLIT note).
