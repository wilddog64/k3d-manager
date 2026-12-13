# t-rex v0.0.2 child A1b-2b-1 — subscribe, resync and the final screen (rev 5)

**Status:** DRAFT — rev 5, 2026-12-12 (Claude). First half of the A1b-2b rev 3.3 spec after Neon's review of it, Claude's cut into two child specs (not yet put to the operator) and Fable's and Astra's reviews of rev 4 (rulings in the findings tables). This child is the plumbing and the no-baseline path: it lands and is usable alone, and produces no `rows` frames (interim rule, item 5). The second half, [`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md), adds the row diff and replaces the interim rule. **One open question for the operator: OQ2 (shutdown while a slow snapshot holds the sequencing lock), below; it is not settled and no text here claims more than it says.** Intents pending. **Proven this revision:** the code in this spec is what ran in a scratch clone of t-rex at `05324821` (operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline): `cargo fmt --check` and `cargo clippy --all-targets -- -D warnings` clean; 68 lib tests (47 before plus 21 new) and 38 `tests/pane.rs` tests (34 plus 4 new) green with every other suite; all 26 mutants of this child red on their named test (see "Proven").
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Split from:** [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (status SPLIT; rev 3.3 history). Sibling that landed first: [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md); its contract is inlined below because the worker cannot read it. Next: [`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md).
**Depends on:** A1b-2a LANDED (t-rex `05324821`, branch `v0.0.2`), on top of A1b-1 LIVE-VERIFIED (`04dc0a21`, fixes `d3e3ea50`, `96417514`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"; operator decision 2026-12-12, words "go with your recommendation", on the last-screen policy (F); operator answer 2026-12-12, "Yes", on OQ1

## Goal

After this child a client can send `subscribe` and is then told, per pane, to `resync`: first announcement of an existing
pane, a size change, and (interim, until the rows child lands) any change of the pane's screen. The client answers with
an ordinary `snapshot`, which the server then remembers as the screen that client has. A pane's last output reaches a
subscriber before its `pane_exited` as one complete `screen` set when the client has no current snapshot of it; a final
screen over 4 MiB is not sent (decision F); and shutdown has one further case that the operator has not decided (OQ2).
The server gains the machinery the rows child needs: the per-attachment updater thread with its sleep rule, the bounded
update queue (`Permits`; one update is one channel entry), exit ownership by the updater (`ClaimBy`), the bounded shutdown
wait and the teardown join. A client that never sends `subscribe` keeps A1b-1's protocol (plus the `size` field on
`screen` and 2a's exit fixes).

Out of scope: `rows` frames and row hashing (the rows child), the UI client (A2), `clean_cell` and containment (B1),
secret-state detection (C), any test-only environment knob.

## Operator decisions on the last screen (F, OQ1) and the open question OQ2

- **F** (2026-12-12, operator, words "go with your recommendation"): a pane's last screen may be lost in one case, a single
  update over 4 MiB with the program exiting at once; the client keeps the last screen it has and shows the pane as ended.
- **OQ1** (2026-12-12, operator, answer "Yes" to: "t-rex: send a program's final screen if it exits just after you
  connect or resize?"): when a pane exits while the client has no current snapshot of it (phase `NeedResync` or
  `ResyncSent`, or `Synced` at an older `generation`), the server first pushes the pane's final screen, then
  `pane_exited`. If that final screen is itself over 4 MiB, rule F applies.
- **OQ2 (open, asked of the operator; not settled by this spec):** *t-rex: when the server is shutting down and a client is
  slowly receiving a large screen, may the server give up after 6 seconds and tell the client a pane ended without its last
  small screen?* Code facts: the socket write timeout is per write call (`src/server/listen.rs:162` and `:217-223`), and
  `wire::write_frame` makes separate `write_all` calls per frame (`src/wire.rs:57-70`), so a client that keeps accepting
  data can keep one snapshot, which holds `sent`, going for more than 6 s. The shutdown wait (item 7) then expires and
  2a's `admit_bye` reports every still-owed exit without its final screen. Options: **(a)** accept it: at shutdown a final
  screen can be lost when a snapshot holds the lock for over 6 s; document it next to F; **(b)** wait longer, until the
  attachment's writer finishes or is evicted (shutdown takes as long as a progressing client takes); **(c)** at expiry, drop
  the attachment without sending `bye`, so the client sees a closed connection instead of a pane that ended with no last
  screen. Recommendation: (a), because the server is stopping and every pane process is being killed anyway, and the
  client already has the last screen it was sent. **Until it is answered, no text in this spec says that 4 MiB is the only
  loss.** The code that decides what happens at expiry is one line (`let _updater_drained = self.wait_updater(..)` in
  `orderly_shutdown_with_wait`) and U16's second case pins today's behaviour (a reported exit with no screen); either
  answer is a change to those two places.

Where this spec says "the last screen is sent" it means: except in the over-4 MiB case (F) and the shutdown case (OQ2).

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file.
4. Password prompts are human-only: no input byte, output byte or cell text is logged.


## Cut between 2b-1 and 2b-2 (Claude, 2026-12-12; Neon S3; not yet put to the operator)

| Part | This child (2b-1) | Rows child (2b-2) |
|---|---|---|
| Pane state | `generation`, `size_epoch`, `reader_done`, `announced_to`, `feed`, `resize_pane`, `resize_checked`, `size` from the screen | unchanged |
| Exit ownership | `ClaimBy`, `owed_to_updater`, `detach_output` clears `announced_to` | unchanged |
| Queue | `Permits`, `OutFrame.more`, `write_entry`, `admit_update` | `offer_update`, deferral of rows |
| Per-pane state | `PaneSent {pane, phase, generation, size_epoch}` built only through `PaneSent::new`, `SentState {panes}` | adds `size`, `hashes`, `cursor`, `cursor_visible`, `modes`, `hasher`, `start` |
| Updater | `NeedResync`, `ResyncSent`, the exit step with the final screen, the sleep rule; interim: `Synced` with a changed `generation` becomes `NeedResync` | `look` with clone, `row_hash`, diff, encode, 4 MiB case 3, rotation, `rows`, final rows for `Synced` panes |
| Snapshot | `record_snapshot` marks the pane `Synced` with its `generation` and `size_epoch`; the `snapshot` arm has no early `status` check | records hashes, cursor and modes too |
| Shutdown and teardown | `orderly_shutdown_with_wait`, `WaitingUpdater`, `Subscription` drop joins the updater | unchanged |
| Docs | `subscribe`, `subscribed`, `resync`, `size`, last screen without baseline, interim line | `rows`, the diff rules, replaces the interim line |

Tests that assert `rows` frames or blank hashes are in the rows child; every test here passes and every mutant here goes
red with no `rows` code in the tree (proved, see "Proven").

## Coordinator decisions checked against the code (Claude, 2026-12-12)

| Decision | Verdict | Note |
|---|---|---|
| D. One update is one channel entry | Sound, prototyped | `OutFrame` gains `more: Vec<Vec<u8>>`; the writer writes `data` then each `more` frame. An update is at most 4 MiB, so at most 5 wire frames. `try_send` admits the entry whole or not at all. |
| E. Failed reservation or full channel means "nothing sent, baseline valid; retry next tick" | Sound, prototyped (`admit_update`) | In this child it applies to `resync` and the final screen; the rows child applies it to `rows`. Deferral stores nothing. |
| F. Last screen lost in one case | Sound, recorded | One case only, after OQ1. |
| G. Announce when `announced_to != Some(current id)`; CPU bound | Sound | Duty cycle (item 5): at most 25% of a core per attachment. |
| Test knob | Dropped | Unit tests use an explicit seam and call order. |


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
// consts: CREATE_WAIT = 7 s (one shared shutdown budget), PRIOR_WRITER_WAIT = 1 s
fn claim_exit(&self, pane: &Pane, attachment: Option<u64>) -> Option<Claim>;
fn claim_exit_with(&self, pane: &Pane, attachment: Option<u64>, between: &dyn Fn()) -> Option<Claim>;
fn release_exit(&self, pane: &Pane, attachment_id: u64);
fn wait_creation(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;           // CREATE_WAIT = 7 s
fn admit_bye(&self, limit: Duration, on_wait: &dyn Fn()) -> bool;               // queues every unreported exit, then bye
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

- `in_flight == Some(id)` means a `pane_exited` is queued to attachment `id` and not yet written or failed; any other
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
  lock, calls `on_wait()`, sleeps 5 ms and retries. At the deadline one last pass queues what fits and `bye` if it fits.
  Its inline claim does not look at 2b's `announced_to`: it is the shutdown claim. Exits not queued stay reportable to
  the next attachment.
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
- A reply computed before an exit is claimed must be queued before it (2a, Fable B1): `list` does it under `output`. The
  `resync` and the final `screen` of this child are built and queued by the updater **while it holds `sent`**, and the
  updater is the only sender of a subscribed, announced pane's exit (`Direct` claims are refused for it), so on the normal
  path their order is the updater's own. A `snapshot` reply is queued under `sent` too, and the updater's exit step needs
  `sent`, so the exit follows it. The one gap is shutdown: `admit_bye` claims under `output` without `sent` (after the
  bounded updater wait), so a `resync` or `screen` computed before and queued after `pane_exited` is possible only when
  the 6 s updater wait expired, or on a pane not announced to the attachment. It is behind `bye` or harmless: a client
  must ignore any frame for a pane after its `pane_exited`; the protocol doc says so (item 9). (The gap is also what open
  question OQ2 below is about.)
- Test helpers already in the `session.rs` test module: `Rig` (an `Engine::new()` whose `Drop` calls `stop()`),
  `new_guard`, `published_pane` (a real PTY running `/bin/cat`), `output(id, capacity)` and `attach(engine, id,
  capacity)` (an `OutputAttachment` over a `sync_channel`), `mark_exited`, `in_flight`, `kinds(rx)` (non-blocking),
  `exit_frame`, `FailAfter(n)`. Reuse them. 2a's tests set `OutputAttachment.closing` to false through `output()`;
  nothing else constructs one except `handle` and the test helper `test_attachment` (`session.rs` tests).
- 2a's `claim_exit` becomes a wrapper (item 2): `claim_exit(pane, att)` calls `claim_exit_by(pane, att, ClaimBy::Direct)`,
  so 2a's tests and call sites are untouched. Likewise `orderly_shutdown_with(limit, seam)` stays as a wrapper over the
  new `orderly_shutdown_with_wait(limit, updater_wait, seam)` (Neon N1), so 2a's tests are untouched.


## Change

The code blocks below are the scratch prototype that ran (`cargo clippy -D warnings` clean). Names and shapes are final.

### 1. Pane generation, size epoch, reader done (`src/server/session.rs`)

- `Pane` gains `generation: AtomicU64` and `size_epoch: AtomicU64` (both 0); `PaneState` gains `reader_done: bool` and
  `announced_to: Option<u64>`; `ScreenFrame` gains `size: (u16, u16)`. Helpers (the threads and the tests drive the same
  code):

```rust
struct ReaderDone(Arc<Pane>);                 // Drop: state.reader_done = true; created at the top of reader_loop, so it runs on every exit path
fn feed(pane: &Pane, bytes: &[u8])            // parser lock, process, generation.fetch_add(1) while still holding the lock; reader_loop calls it
fn resize_pane(p: &Pane, rows: u16, cols: u16)  // under the parser lock: set_size, generation += 1, size_epoch += 1; then writes p.size
```

```rust
fn resize_checked(p: &Pane, rows: u16, cols: u16) -> Result<(), Value> {
    let guard = p.state.lock().unwrap_or_else(|e| e.into_inner());
    if guard.status.is_some() {
        return Err(error("pane exited", Some("resize"), Some(p.id)));
    }
    if pty_process::blocking::Pty::resize(&p.pty, pty_process::Size::new(rows, cols)).is_err() {
        return Err(error("spawn failed", Some("resize"), Some(p.id)));
    }
    resize_pane(p, rows, cols);
    drop(guard);
    Ok(())
}
```

  `resize_checked` is the `resize` arm's body after its argument checks. It re-tests `status` under the same `state`
  guard that makes the resize atomic with the exit (Astra S1: the arm's own early check can pass, the lifecycle thread
  sets `status`, the reader finishes, and the updater would read a "final" `generation` that the resize then changes). The
  arm's early check stays as a cheap first answer.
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
pane announced to the current attachment is reported only by the updater (after its final screen) or by `admit_bye` after
the bounded updater wait; never twice, because the first claim sets `in_flight` and `to_report` is then false.

`PaneState::owed_to_updater(att) = announced_to == Some(att) && to_report(att)`. `detach_output(id)` additionally clears
`announced_to` when it equals `Some(id)`, in the same sweep as `in_flight`.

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
        if state.published && state.status.is_none() && state.announced_to != Some(attachment_id) {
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

**Order (Astra B3).** Under `sent`: announce every live pane first, then queue `subscribed`, then release `sent`. A pane
that exits after the announcement is owed to the updater, which blocks on `sent` until `subscribed` is queued and so sends
`subscribed`, then the pane's final screen, then `pane_exited`. (Rev 4 queued `subscribed` first and scanned afterwards;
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
const UPDATER_WAIT: Duration = Duration::from_secs(6);
enum Seam { Frames, Claim, Released }
fn next_sleep(work: Duration) -> Duration { UPDATE_TICK.max(work * 3) }
```

`updater_loop(engine, id, sent, permits, tx, stop)`: until `stop`: `let work = updater_pass(.., &|_| {})`, then sleep
`next_sleep(work)` in slices of at most 4 ms, checking `stop`. `updater_pass` takes the `Mutex<SentState>` itself (Neon
B1), starts its timer after it holds the lock (waiting for a snapshot is not work) and returns the time it worked.
`before_queue` is a test seam, called with `sent` held: `Seam::Frames` before a `resync` or a final screen is queued,
`Seam::Claim` after the exit step judged the pane ready and before `claim_exit_by`, `Seam::Released` on a failed exit send
after `release_exit` and before the claim is dropped. Production passes `&|_| {}`.

```rust
fn final_screen(p: &Arc<Pane>, encoded: &mut usize) -> Result<(Vec<Vec<u8>>, Mark), Over> {
    let mut frames = Vec::new();
    match snapshot_stream(p, true, &mut |data| {
        *encoded += data.len();
        if *encoded > UPDATE_BYTES {
            return Err(SnapErr::Over);
        }
        frames.push(data);
        Ok(())
    }) {
        Ok(mark) => Ok((frames, mark)),
        Err(_) => Err(Over),
    }
}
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
        let (gone, owed, done) = {
            let state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
            (
                state.delivered || (state.status.is_some() && state.in_flight == Some(id)),
                state.owed_to_updater(id),
                state.reader_done,
            )
        };
        if gone {
            st.panes.remove(&pid);
            continue;
        }
        let exit_ready = owed && done;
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
        let (generation, epoch) = look(&pane);
        let baseline = st.panes.get(&pid).is_some_and(|ps| {
            ps.phase == Phase::Synced && ps.generation == generation && ps.size_epoch == epoch
        });
        if !baseline {
            let mut encoded = 0usize;
            match final_screen(&pane, &mut encoded) {
                Err(Over) => {}
                Ok((frames, mark)) => {
                    before_queue(Seam::Frames);
                    if admit_update(tx, permits, frames) == Admit::Sent {
                        if let Some(ps) = st.panes.get_mut(&pid) {
                            record_snapshot(ps, mark);
                        }
                    } else {
                        continue;
                    }
                }
            }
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
2. By phase: `NeedResync` (unless the pane's exit is owed and `reader_done`): one `resync` entry through `admit_update`;
   `Sent` -> `ResyncSent`, `Deferred` -> try again next tick. `ResyncSent`: nothing. `Synced`: **interim rule**, if
   `generation` or `size_epoch` differs from the recorded one, `NeedResync`. No `rows`.
3. **Exit step** (`owed && reader_done`). Baseline = `Synced` at the pane's current `generation` and `size_epoch`. No
   baseline: build the final screen (`final_screen`, which stops at the first frame that takes the total over
   `UPDATE_BYTES`: over budget -> no screen, rule F, ready at once, so an over-budget screen never holds the exit back);
   otherwise `admit_update` the screen as one entry: `Deferred` leaves the pane for a later tick (nothing changed, no
   permit held), `Sent` records the screen as the client's baseline. Ready -> `Seam::Claim`; `claim_exit_by(.., Updater)`:
   `None` and `status` set -> drop the pane at once (shutdown or a closing attachment owns the report); `Some(claim)` ->
   `try_send` `pane_exited` (A1b-1 accounting, no permit) and only then drop the claim. **Failure order (Astra B2):**
   `release_exit` first, then `Seam::Released`, then drop the claim, exactly as the landed `queue_exit` does. Dropping the
   claim first would open a window in which `in_flight` is set and `queuing` is 0, and `admit_bye` could queue `bye` past
   the exit.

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

### 6. Snapshot in a subscribed attachment (Neon B2)

- The `snapshot` arm of `process_request` loses its early `status` check; `snapshot_stream` (the old `send_snapshot` body,
  now taking an `emit` callback and an `allow_exited` flag) decides under the pane's `state` lock, and for a subscribed
  attachment `sent` is already held. The `input`, `resize` and `close_pane` arms keep their checks. `send_snapshot_marked(p,
  tx) -> Result<Mark, Value>` (`Mark { generation, size_epoch }`, read in the clone's parser-lock acquisition) wraps
  `snapshot_stream` with a blocking send per frame; `send_snapshot` calls it. A subscribed `snapshot` locks `sent`, calls
  `send_snapshot_marked`, and only on success records the mark with `record_snapshot` when the pane has a `PaneSent` entry.
  Every `screen` frame gains `size: [rows, cols]` from the clone's `screen.size()`.
- `process_request` returns `Err(error)` for an exited pane; `handle` queues that error afterwards, outside `sent`. So the
  error frame is not ordered by `sent`, which is harmless: the protocol doc says to ignore it. Tests assert the returned
  value (Astra S2, Fable S6).

### 7. Orderly shutdown and teardown

- `orderly_shutdown_with(limit, seam)` stays (2a's tests call it) and becomes a wrapper: `orderly_shutdown_with_wait(limit,
  UPDATER_WAIT, seam)`. `ShutdownPhase::WaitingUpdater` is added (`#[allow(clippy::enum_variant_names)]`: three variants
  share the prefix). New step between the `live_count()` wait and `admit_bye`:

```rust
fn wait_updater(&self, updater_wait: Duration, seam: &dyn Fn(ShutdownPhase)) -> bool {
    let deadline = Instant::now() + updater_wait;
    while self.updater_owes() {
        if Instant::now() >= deadline {
            return false;
        }
        seam(ShutdownPhase::WaitingUpdater);
        thread::sleep(Duration::from_millis(20));
    }
    true
}
```

  `let _updater_drained = self.wait_updater(updater_wait, seam);` is the **only** place that decides what an expired wait
  means (OQ2). Today it ignores the result and goes on to `admit_bye`.
- Why the wait is bounded and why it is safe: a client that stops reading is evicted by the per-write timeout (5 s at most
  per write call), so for a stalled client the updater's claim returns `None` after eviction and nothing is lost that could
  be delivered; the 6 s bound is **not** a bound on a slowly progressing client (the timeout is per write call, OQ2). In
  every case the claim is atomic, so the updater's own later claim is refused and it drops the pane (U16).
- `handle` teardown: `detach_output(id)`, then `drop(sub)` (the `Subscription` drop stops and joins the updater: it holds a
  `tx` clone and only `try_send`s), then 2a's unchanged `release()`, `close_writer()`, `drop(tx)`, join the writer, signal
  `completed`.

### 8. Pane exit and final screen — the rules the code implements

- A pane announced to the current subscribed attachment: its exit is sent only by the updater (or, after the bounded wait,
  by `admit_bye`), after the pane's last screen: the complete final screen when the client has no current snapshot (OQ1),
  nothing extra when it has.
- Exceptions: a final screen over 4 MiB is not sent (F; never retried, so it cannot hold the exit back), and shutdown
  (OQ2, open).
- **A pane in `ResyncSent` at exit.** (a) The snapshot is handled first: it takes `sent`, queues its `screen`, sets
  `Synced`; the exit step then finds a baseline and sends `pane_exited`. (b) The exit step runs first: it queues the final
  screen as one entry and `pane_exited`, and drops the pane; the client's `snapshot` is then answered `error` `pane
  exited` (or `unknown pane`), decided under `sent`. They cannot interleave: both hold `sent`, the final screen is one
  channel entry, the writer writes an entry's frames contiguously.

### 9. Protocol doc, CHANGELOG

`docs/ui-protocol.md`: `subscribe`, `subscribed`, `resync`, and the `size` field on `screen`. A "Live updates" section:
opt-in; `resync` means "discard this pane's screen and send `snapshot`"; it is sent for a newly announced pane, a size
change, and, **in this version**, any change of the pane's screen (the next version adds row updates and replaces the
last case); ordinary updates for that pane are not sent until your `snapshot` is answered; a `snapshot` answered with
`error` `pane exited` or `unknown pane` means the pane ended meanwhile (keep the last screen you have); discard an
incomplete `screen` set when a new part 0 for the same pane arrives or the connection closes; a snapshot in progress
delays every pane's resyncs and exit reports on the connection. **Last screen:** a pane's last output arrives before its
`pane_exited` as one complete `screen` set (the same frames a `snapshot` answer has, sent unasked; replace the pane's
screen with it) when your snapshot is not current. Exceptions: a final screen over 4 MiB (then `pane_exited` arrives
without it; keep the last screen you have and show the pane as ended) and, **pending the operator's answer OQ2**, server
shutdown. Ignore any `resync` or `screen` that arrives for a pane after its `pane_exited`. CHANGELOG one entry. README
unchanged in this child. Protocol version stays 1 (unreleased).

## Proven in a scratch clone (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline, `nice -n 15`, `-j 2`, one cargo command at a time)

A clone of t-rex at `05324821` with this child applied (about 560 lines of production code including the snapshot
refactor, 21 unit tests, 4 integration tests). Real results:

| Check | Result |
|---|---|
| `cargo fmt --check` | clean |
| `cargo clippy --offline --all-targets -- -D warnings` | clean (one fix on the way: `enum_variant_names` on `ShutdownPhase`, now allowed; one dead-field warning on `Over`, now a unit struct with the byte count passed out) |
| `cargo test --offline` (all suites) | lib `68 passed` (47 before), `tests/pane.rs` `38 passed` (34 before), every other suite green: init 6, once 7, runtime 6, socket 9, source 4, static_scan 6, wire 9; 0 failed |
| New unit tests, first run | one hung: `a_pane_created_on_a_subscribed_attachment_is_announced_whole` blocked in a blocking `send` on a full channel (its failed-send case needs a dropped receiver, not a full channel); fixed in the test, no production change |
| Mutants M-a..M-e, M-o, M-p, M-q, M-r, M-s, M-t, M-v, M-w, M-y, M-aa..M-ae, M-af, M-ag, M-ah, M-ai, M-ak, M-al, M-am (26) | each applied alone with a count check of 1 and run on its named test only: **26 of 26 red, each on its named test**, none a compile error |

Not proven here: the I1a control (it passes on this child's interim rule), CI on Ubuntu (this ran on macOS only: the
`thread_count` helper's Linux branch was not run), a `cargo deny check`, and everything in the rows child.

## Tests

No new fixture: `cat.sh` and `exit-now.sh` already exist. Client helpers in `tests/pane.rs`: `Client::read_any(wait) ->
Option<Value>` (one raw frame; `WireError::Timeout` returns `None`, any other error panics; restores the 3 s timeout),
`Client::subscribe()` (sends `subscribe`, returns raw frames up to and including `subscribed`), `thread_count(pid)` (Linux
`/proc/<pid>/task` entries; macOS `ps -M -p <pid>` lines minus the header). Unit helpers: `drain(rx)` (every wire frame of
every entry, writer order), `types`, `screen_text`, `make_sent`, `announce`, `exit_ready`, `run_pass`, `phase_of`,
`big_pane` (a 1000 by 1000 pane), `snapshot_on_thread`.

### Integration (`tests/pane.rs`; 4 new)

- I1a `subscribe_resyncs_existing_panes_once` — two live `cat.sh` panes, READY seen by snapshot first; `subscribe` -> one
  `subscribed`, then exactly one `resync` per pane, `read_any(500 ms)` is `None`; a second `subscribe` -> one `subscribed`
  and `None`; control: snapshot each, input `go\r` to one -> a `resync` for it (the interim rule), never `rows`.
- I11 `unsubscribed_client_gets_no_pushes` — no `subscribe`; input; `read_any(500 ms)` is `None`; then a snapshot shows the
  input (control).
- I13 `subscribed_fast_exit_reports_created_then_exited_then_bye` — subscribed; `exit-now.sh`: raw order `pane_created`,
  `pane_exited` (exactly once, code 3), `bye`; the server exits 0.
- I14 `detach_stops_the_updater_and_reattach_starts_clean` — attach A, `new_pane` a live `cat.sh` (so the server stays up),
  `list`, detach, wait for the thread count to be stable = `base`; attach B, `list`, `subscribe`, detach; the count returns
  to `base` within 3 s (a leaked updater fails the test, it does not hang it); attach C without `subscribe` ->
  `read_any(500 ms)` is `None`; then `subscribe` -> exactly one `resync` for the live pane, then `None`.

### Unit (`src/server/session.rs`, module `tests`; 21 new; panes through `Engine` with a real PTY running `/bin/cat`)

Every test that needs "no baseline" builds the pane as `NeedResync` (or `ResyncSent`), never as a stale `Synced`, except
U14's third case, which says so (Fable S5).

- U1 `update_permits_bounded_and_released_once` — 8 reservations succeed, the 9th is refused; a reservation of
  `UPDATE_BYTES - 10` then 11 is refused and leaves `entries` unchanged; a failed `try_send` (full channel) and a dropped
  receiver with a frame queued both return both counters to 0.
- U2 `batch_admission_is_one_entry_or_nothing` — 15 reply entries in a channel of 16: a 2-frame update is `Sent` and the
  drain ends with exactly its two frames; with 16 entries it is `Deferred`, nothing of it is queued, counters 0; after a
  drain the same update is `Sent`.
- U3 `writer_writes_every_frame_of_an_entry_in_order` — `write_entry` of a 3-frame entry, read back with `wire::read_frame`.
- U11 `queue_exit_defers_only_for_the_announced_pane` — announced to the current attachment: nothing queued, `in_flight`
  stays `None`; announced to an older attachment, and not announced: one `pane_exited` each (control).
- U14 `exit_without_a_baseline_sends_the_final_screen_then_the_exit` (OQ1) — three cases with `FINAL` fed, `status` and
  `reader_done` set: `NeedResync`; `ResyncSent`; `Synced` with a `generation` older than the pane's (the third case is
  the one the rows child changes). Each pass queues `screen` (containing `FINAL`, `size` `[24, 80]`) then `pane_exited`,
  drops the pane, queues no `resync`. Control: `Synced` at the pane's current `generation` and `size_epoch` sends only
  `pane_exited`.
- U14b `a_full_channel_holds_the_final_screen_and_the_exit_back` — channel of 2 holding two fillers: the pass queues
  nothing, the phase is unchanged, no permit is held, `in_flight` is `None`; after a drain the next pass sends `screen`
  then `pane_exited`.
- U14c `an_oversized_final_screen_still_reports_the_exit` (rule F) — a 1000 by 1000 pane (a blank screen of that size
  already encodes to over 4 MiB): `final_screen` returns the over-budget error with `encoded` above `UPDATE_BYTES` and not
  above `UPDATE_BYTES` plus `MAX_FRAME`; a pass over such a pane in `NeedResync`, then in `ResyncSent`, queues only
  `pane_exited`, in that same pass, with no permit held.
- U15 `shutdown_waits_for_the_updater_then_reports_once` — a pane announced to attachment 1 as `NeedResync`;
  `orderly_shutdown` on another thread; the test polls (5 s) until the pane is owed and `reader_done`, asserts nothing
  arrives for 1500 ms (the shutdown is waiting), runs one pass; the thread joins; the frames are `screen`,
  `pane_exited`, `bye`.
- U16 `shutdown_claim_during_the_pass_never_duplicates_the_exit` (Fable B2, Astra B5) — no shutdown thread. A
  `NeedResync` pane with `FINAL`, owed and `reader_done`; the `Seam::Claim` hook calls `admit_bye` once (the shutdown's
  own claim); the frames are exactly `screen`, `pane_exited`, `bye`, and the pane is removed in that same pass (the
  claim returned `None` with `status` set).
- U16b `shutdown_bound_expiry_reports_the_exit_once_and_the_late_pass_drops_the_pane` (pins today's behaviour for OQ2) —
  `orderly_shutdown_with_wait(2 s, 100 ms, ..)` with no pass during the wait: the frames are `pane_exited`, `bye` (no
  `screen`); a later pass queues nothing and drops the pane. This test changes with the answer to OQ2.
- U17 `announcement_follows_the_current_attachment_and_detach_clears_it` — a pane announced to attachment 1; with
  `announce_existing(engine, 2, ..)` (called directly, so the updater thread cannot race the assertion, Fable S1) the pane
  becomes `NeedResync`, a second call leaves a `ResyncSent` pane alone; `detach_output(2)` clears the announcement;
  `detach_output(3)` leaves a pane announced to 2 alone (control).
- U18 `updater_sleeps_three_times_its_work_with_a_floor` — `next_sleep(1 ms)` 16 ms; `next_sleep(20 ms)` 60 ms;
  `next_sleep(0)` 16 ms. (This tests the rule, not the loop: no loop-level duty-cycle claim is made, Fable S7.)
- U23 `the_pass_holds_the_sequencing_lock_it_takes_itself` (Neon B1) — `updater_pass` is called with the `Mutex<SentState>`
  and the test holds no guard; the hook asserts `sent.try_lock().is_err()` on every seam, counts `Frames` calls (the
  resync path and the final-screen path, at least two) and `Claim` calls (exactly one); on the second `Frames` call it
  starts `process_request` `snapshot` for the exiting pane on another thread and checks, after 150 ms, that it has not
  finished; after the pass `try_lock` succeeds, the thread's returned value is `Err` `pane exited`, and the channel holds
  `resync`, `screen`, `pane_exited` in that order.
- U24 `a_pane_created_on_a_subscribed_attachment_is_announced_whole` (Fable S3) — `finish_create_subscribed` queues
  `pane_created` first; the entry is `Synced` at `generation` 0; the pane is published and `announced_to` is the
  attachment; with `FINAL` fed and the pane exited, the next pass sends `screen`, `pane_exited` (the third case of U14
  again; the rows child changes this expectation); a failed send (receiver dropped): published, not announced, no entry.
- U25 `an_exited_or_delivered_pane_is_dropped_before_anything_is_built` (S1) — a `delivered` pane and a pane with `status`
  set and `in_flight == Some(1)`, each `NeedResync`, next to a live `NeedResync` pane: the hook runs once, the only frame is
  the live pane's `resync`, and only the live pane remains.
- U26 `snapshot_is_decided_under_the_sequencing_lock` (Neon B2; Fable B1, Astra B4) — the test holds `sent`; two
  `process_request` `snapshot` calls start on other threads, one for a pane that is **already exited** and one for a live
  pane; after 300 ms neither has returned (so no early check answers the exited pane); after the release the exited pane's
  call returns `Err` `pane exited` and its entry is unchanged, the live pane's call returns `Ok`, its entry is `Synced`,
  and the channel holds one `screen`.
- U26b `a_live_pane_that_exits_while_the_snapshot_waits_gets_the_error` — as above for a live pane that is marked exited
  while the call waits: `Err` `pane exited`, entry unchanged, nothing queued.
- U27 `resync_then_snapshot_then_the_interim_rule` — a `NeedResync` pane: one pass queues one `resync`, phase
  `ResyncSent`; a second pass queues nothing; `feed` more, pass: still nothing; `record_snapshot` sets `Synced`; a pass with
  no change leaves `Synced`; `feed`, pass: `NeedResync`; `resize_pane` on a `Synced` pane: `NeedResync`.
- U28 `a_failed_exit_send_releases_the_pane_before_the_claim_is_dropped` (Astra B2) — channel of 1 holding a filler, a
  ready exit: at `Seam::Released` the test asserts `in_flight` is `None` while `queuing` is still 1; afterwards `queuing` is
  0, the pane is still in `SentState`; after a drain the next pass sends `pane_exited`.
- U29 `a_pane_that_exits_during_subscribe_is_owed_to_the_updater` (Astra B3) — `subscribe_attachment` with a `between`
  hook (after the announcement, before `subscribed`) that marks the pane exited with `reader_done` and calls `queue_exit`:
  `queue_exit` queues nothing; the frames after one pass are `subscribed`, `screen` (containing `FINAL`), `pane_exited`.
- U30 `resize_rechecks_the_exit_under_the_state_guard` (Astra S1) — `resize_checked` on a pane whose `status` is set
  returns `Err` `pane exited` and leaves `generation` and `size_epoch` at 0; on a live pane it returns `Ok`, both become 1
  and `size` is the new size.

Every existing test (34 in `tests/pane.rs`, 47 lib tests, the other suites) stays green unchanged (proved).

## Mutants (each a compiling single-site change, applied once with a count check, run alone against its named test; 26)

All 26 were run on the scratch clone: each is red on its named test and compiled. (M-ac and M-ah drop the guard with
`drop(st)` and re-lock after the hook: that compiles because the pass re-reads `st.panes` after every hook.)

| Id | Change | Named test | Result |
|---|---|---|---|
| M-a | `reserve`: no entry limit | U1 | red |
| M-b | `reserve`: bytes refusal does not roll `entries` back | U1 | red |
| M-c | `admit_update`: a failed `try_send` leaks its permit (`forget`) | U1 | red |
| M-d | `write_entry`: skip the `more` frames | U3 | red |
| M-e | `admit_update`: send only the first frame (`more: vec![]`) | U2 | red |
| M-o | `claim_exit_by(Direct)` ignores `announced_to` | U11 | red |
| M-p | `orderly_shutdown_with_wait` skips the updater wait | U15 | red (the shutdown claims the exit first, so the test never sees the pane owed) |
| M-q | the claim-refused arm sends `pane_exited` anyway (no claim) | U16 | red |
| M-r | subscribe announces only when `announced_to.is_none()` | U17 | red |
| M-s | `next_sleep` without the factor 3 | U18 | red |
| M-t | teardown forgets the `Subscription` (no stop, no join) | I14 | red |
| M-v | `record_snapshot` leaves the phase | U27 | red |
| M-w | `detach_output` does not clear `announced_to` | U17 | red |
| M-y | `next_sleep` without the 16 ms floor | U18 | red |
| M-aa | exit step sends `pane_exited` without the final screen when there is no baseline | U14 | red |
| M-ab | an over-budget final screen is treated as `Deferred` (`continue`) | U14c | red |
| M-ac | the final-screen path drops the `SentState` guard before `before_queue` | U23 | red |
| M-ad | the `snapshot` arm checks `status` before taking `sent` again (B2 undone) | U26 | red |
| M-ae | the drop-first test is disabled (S1 undone) | U25 | red |
| M-af | the interim rule is disabled: `Synced` with a changed `generation` stays `Synced` | U27 | red |
| M-ag | failed exit send: drop the claim, then release (B2 undone) | U28 | red |
| M-ah | the resync path drops the `SentState` guard before `before_queue` | U23 | red |
| M-ai | subscribe queues `subscribed` first, announces after (B3 undone) | U29 | red |
| M-ak | `resize_checked` does not recheck `status` | U30 | red |
| M-al | `finish_create_subscribed` does not set `announced_to` | U24 | red |
| M-am | a refused exit claim does not drop the pane | U16 | red |

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-8; unit tests U1-U3, U11, U14-U18, U23-U30 and helpers; 2a's `claim_exit_with` and `orderly_shutdown_with` become wrappers |
| `tests/pane.rs` | client helpers `read_any`, `subscribe`, `thread_count`; integration tests I1a, I11, I13, I14 |
| `docs/ui-protocol.md` | item 9 |
| `CHANGELOG.md` | item 9, one entry |

No `Cargo.toml`, `daemon.rs`, `listen.rs`, `wire.rs`, `README.md` or fixture change. `producer.sh`, `fill.sh`, `exit-now.sh`,
`exit3.sh`, `cat.sh` and every existing test unchanged.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny check`, on
  the operator's Mac by the worker; CI covers Ubuntu and macOS. One cargo run at a time, started with `nice -n 15` and
  `-j 2`.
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
- No test knob and no new env var; no `sleep` used to win a race in a test (barriers, hooks and call order; U23 and U26
  use a short wait only to show that something has **not** happened yet, each with a positive control after the release).
- Do not decide OQ2: keep `wait_updater`'s result in one place.
- No `rows` frames, no row hashing, no UI client, `clean_cell`, query replies, OSC handling, settings or version bump.
- Do not edit `producer.sh`, `fill.sh`, `exit-now.sh` or `exit3.sh`; do not change A1b-2a's tests or call sites.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in the
  t-rex working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `subscribe`, `subscribed`, `resync`, `size` on `screen`, the last-screen
  text). Readers: `src/wire.rs` (framing, unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs` (unchanged),
  `tests/pane.rs` `read_reply` (treats any non-`pane_exited` frame as the reply, which is why pushes are opt-in;
  unchanged), `snapshot()` (ignores the new `size` field), A2's client (future).
- `OutFrame` producers (each gains `more: vec![], _permit: None`): `queue_json`, `send_snapshot_marked`, `queue_exit`,
  `report_existing_pane`, `finish_create`, `send_list_with`, `Engine::admit_bye` (`pane_exited` and `bye`), the updater
  (new), `subscribe_attachment` and `finish_create_subscribed` (new), and the test literals. Consumer: the writer thread,
  which now calls `write_entry`. Grep `OutFrame {` in `src/server/session.rs`.
- `PaneState`: new `reader_done`, `announced_to`; readers `claim_exit_inner`, `owed_to_updater`, `detach_output`, the
  updater, `announce_existing`, `finish_create_subscribed`. `Pane`: new `generation`, `size_epoch`; writers `feed` (the
  reader thread) and `resize_pane` (via `resize_checked`); readers the updater and the subscribed snapshot.
- `claim_exit` and `claim_exit_with` (2a) callers: `queue_exit`, `report_existing_pane`, `finish_create`, 2a's unit tests;
  both stay as wrappers of `claim_exit_inner`. The shutdown path does not call `claim_exit`: it is inside `admit_bye`.
- `writer_loop` (2a): one `wire::write_frame` call, replaced by `write_entry`; `after_write` unchanged.
- `process_request` gains a parameter: one caller (`handle`); no test called it before this child. Its `snapshot` arm loses
  the early `status` check; the `resize` arm calls `resize_checked`. `orderly_shutdown` public signature unchanged
  (`daemon.rs` calls it); `orderly_shutdown_with` keeps its 2a signature.
- `handle` (2a: refuses on `begin_attachment` false, before anything of this child runs): a refused connection has no
  `SentState` and no updater.
- `send_snapshot` is now a wrapper of `send_snapshot_marked`/`snapshot_stream`, reads `screen.size()` instead of `p.size`
  and adds `size`; `list_items` still reads `p.size`.
- Env vars: none added.

## Acceptance

```yaml
must:
  - id: M1
    text: "A client that sends subscribe is told once per pane to resync (newly announced pane, size change, or, in this version, any screen change), and answers with an ordinary snapshot that the server then treats as the client's current screen; a pane that exits while subscribe is being answered is still reported with its final screen; a client that never subscribes sees A1b-1's protocol plus the size field and gets no pushes."
  - id: M2
    text: "A pane's complete final screen, when the client has no current snapshot of it, is sent before its pane_exited, which is sent exactly once, except that a final screen over 4 MiB is not sent and never holds the exit back (decision F) and except for the shutdown case that the operator has not decided (OQ2); a pane whose snapshot is current sends only pane_exited."
  - id: M3
    text: "Shutdown waits up to 6 s for the updater to report an owed exit, then reports it once and says bye; detach stops the updater thread and clears the announcement; a later attachment is told to resync once per live pane."
  - id: M4
    text: "An update (a resync or a screen set) is admitted to the client's queue whole or not at all, holding at most 8 queue entries and 4 MiB, with no permit leaked, and its frames are written contiguously; the updater pass holds the sequencing lock itself from before it reads a screen until its frames are queued; a snapshot is decided under that lock; a failed exit send releases the pane before its claim is dropped."
must_not:
  - id: N1
    text: "An update is queued in part, or a permit count leaks or is released twice."   # mutants M-a, M-b, M-c, M-e (U1, U2); M-d (U3)
  - id: N2
    text: "The sequencing lock is released before the frames it protects are queued, a snapshot's status is judged before the lock is held, or an already claimed or delivered pane gets a resync or screen built."   # mutants M-ac, M-ah (U23); M-ad (U26); M-ae (U25)
  - id: N3
    text: "The updater's sleep after a pass is shorter than three times its work or than 16 ms; a resync is sent while one is outstanding; a recorded snapshot does not make the pane synced; the interim rule is missing."   # mutants M-s, M-y (U18); M-v, M-af (U27)
  - id: N4
    text: "An unsubscribed client receives pushes; pane_exited is sent twice, sent without the final screen the client lacks, or lost because a failed send released the pane too late or subscribe announced too late; or detach leaves the updater running or a stale announcement behind."   # mutants M-o (U11); M-p (U15); M-q, M-am (U16); M-r, M-w (U17); M-t (I14); M-aa (U14); M-ag (U28); M-ai (U29); M-al (U24)
  - id: N5
    text: "An over-4-MiB final screen is held back forever instead of falling back, a resize passes its exit check and then changes a pane that has been judged final, or the guarantee is stated or implemented differently from decisions F and OQ1."   # mutants M-ab (U14c); M-ak (U30)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    command: "by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green; the unit tests here do not compile on A1b-2a's tree (new types), every integration test here except I11 fails on it (subscribe answered with unknown message) and I11 passes (control); the twenty-six mutants in the table applied (count==1), each red on its named test"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the new subscription code twenty-six different ways. Each sabotage must be caught by its own test. In plain terms: a client that asks to follow a pane is told to refresh its picture of it and, when it does, the server remembers what the client has; a pane that closes right after you connect or resize still sends its last picture before the news that it closed, except when that picture would be over 4 MiB (and except, until you answer a question about server shutdown, when the server is stopping and a client is slow); updates are queued whole or not at all; and disconnecting leaves nothing running."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: "by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the subscription plumbing is steady before the row updates are built on it."
interface:
  - docs/ui-protocol.md v1 messages subscribe, subscribed, resync; size on screen (plus A1b-1's set)
```

Pre-fix, stated precisely: on A1b-2a's tree `subscribe` is answered `unknown message`, so every integration test here except
I11 fails behaviourally; I11 passes and is the opt-in control; the unit tests do not compile there (new types), so their
red evidence is the mutants.

## Definition of Done

- Items 1-9 present; tests as listed; every existing test and every other suite unchanged and green, twice; `cargo fmt
  --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git status --short` and `git diff --stat` list exactly the files in the Files table (this child adds no untracked file).
- Every mutant in the table applied alone and red on its named test (the worker reports what it ran; Claude re-runs).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

In the Where column, "2b" means the rev 3.3 child that this spec and the rows child were cut from. The Child column says
which half carries the finding.

### Fable and Astra, reviews of rev 4 (2b-1 part) — applied in rev 5

| Id | Finding (short) | Child | Disposition |
|---|---|---|---|
| Fable B1 / Astra B4 | M-ad cannot go red on U26 | 2b-1 | applied: U26 holds `sent`, an already exited pane must not answer within 300 ms; M-ad red (run) |
| Fable B2 / Astra B5 | U16 raced its own shutdown, ran `admit_bye` twice, contradicted the removal rule | 2b-1 | applied: no shutdown thread; one `admit_bye` in the hook; a refused claim with `status` set drops the pane at once; M-am (run); U16b pins the expiry case |
| Astra B1 | a slow progressing snapshot lets the wait expire and a small final screen is lost | 2b-1 | OQ2, **not settled**; "only case" wording removed everywhere; the 6 s argument corrected; code isolated in one line |
| Astra B2 | failed exit send dropped the claim before `release_exit` | 2b-1 | applied: release first, `Seam::Released`; U28, M-ag (run) |
| Astra B3 | `subscribed` queued before announcement leaves a gap | 2b-1 | applied: announce, then `subscribed`, under `sent`; U29, M-ai (run) |
| Astra S1 | the resize arm's early status check can pass before the exit | 2b-1 | applied: `resize_checked` rechecks under the state guard; U30, M-ak (run) |
| Astra S2 / Fable S6 | U23 and U26 expected a frame `process_request` does not queue | 2b-1 | applied: tests assert the returned `Err` |
| Astra S3 / Fable S7 | must-not clauses and intent claimed more than the tests show | 2b-1 | applied: M4, N3 and the intent trimmed to U1, U2, U18, U23, U27; no loop-level claim |
| Astra S4 | "atomic" delivery promised beyond the transport | 2b-1 | applied: admission and ordering only; clients discard an incomplete set on disconnect |
| Astra N1, N2 / Fable nits | `Claim.pane_id`, `test_attachment`, 34 tests, `Subscription` dead `permits` field, `Drop`, unnamed instrumentation seam, soften "6 s above 5 s", nonexistent ids in the "every text" paragraph | 2b-1 | applied |
| Fable S1 | U17 raced the updater thread | 2b-1 | applied: `announce_existing` is called directly |
| Fable S2 | `record_snapshot` undefined | 2b-1 | applied: item 4, defined and tested (U27, M-v) |
| Fable S3 | `finish_create_subscribed` had no test | 2b-1 | applied: U24, M-al (run) |
| Fable S4 | `claim_exit_with` fate | 2b-1 | applied: one inner function, two wrappers |
| Fable S5 | pin test set-ups; one `PaneSent` constructor | 2b-1 | applied: `PaneSent::new`; "no baseline" means `NeedResync` except U14 case 3 and U24, which the rows child changes |

### Neon, review of rev 3.3 (4 blocking, 4 should, 4 nit) — applied in rev 4, unchanged

| Id | Finding (short) | Child | Disposition |
|---|---|---|---|
| Neon B1 | `updater_pass` took a guard from its caller | both | the pass locks inside; U23, M-ac, M-ah (run) |
| Neon B2 | early `status` check in the `snapshot` arm | 2b-1 | removed; U26, M-ad (run) |
| Neon B3 | U12 never exhausted permits | 2b-2 | rows child |
| Neon B4 | M-q unreachable after drop-first | 2b-1 | M-q sends without a claim when the claim is refused; U16 runs the shutdown claim from the `Seam::Claim` hook (run) |
| Neon S1 | drop a claimed or delivered pane first | 2b-1 | U25, M-ae (run) |
| Neon S2 | `visible.pl` marker written non-atomically | 2b-2 | rows child |
| Neon S3 | the cut | both | two specs |
| Neon S4 | I14 needs a live pane; one resync on reattach | 2b-1 | I14 (run) |
| Neon N1-N4 | wrapper for `orderly_shutdown_with`; producer list; M-y pairing; stale text and `n == 0` | both | applied (`n == 0` is the rows child's) |

### Carried from the rev 2 reviews (Astra, Fable), this child's share

| Id | Finding (short) | Where | Disposition |
|---|---|---|---|
| Astra B1 | shutdown can bypass final updates | 2a + 2b | 2a: derived predicate `to_report`; 2b: `owed_to_updater` set in the same `pane.state` acquisition as `status`, `ClaimBy`, the bounded shutdown wait (item 7), U11, U15 |
| Astra B2 | publication can lose the last pane's exit | 2a | applied in 2a (creation barrier, publish on failure); 2b's `finish_create_subscribed` follows it (U20) |
| Astra B3 | permits do not make an update atomic | 2b | applied: one update is one `OutFrame` (`more`), admitted whole by `try_send`; U2, U3; prototyped and mutant-tested (M-d, M-e) |
| Astra B5 | `exit3.sh` cannot exercise a fast exit | 2a + 2b | 2a added `exit-now.sh`; 2b's test 13 uses it subscribed |
| Astra B6 | final-screen contract contradicts recovery | 2b | applied: operator decision F recorded; every text restated; OQ1 was asked and answered yes (recorded above), so the second case now sends the final screen; U13, U14, U22, U23 |
| Astra S1 | stale producer can acquire after detach | 2a | applied in 2a (claim under the `output` lock); inherited |
| Astra S2 | ordinary updates during resync | 2b | applied: phases, updates only in `Synced`; U8, M-m, M-v |
| Astra S3 | one-second shutdown wait vs a slow snapshot | 2b | applied: `UPDATER_WAIT` 6 s above the 5 s write timeout, with the argument in item 7; U15, U16; rejected: keeping 1 s |
| Astra S4 | per-pane cost limiter is not an attachment bound | 2b | applied: duty cycle `next_sleep(work) = max(16 ms, 3 x work)`, at most 25% of a core per attachment; U18 |
| Astra S8 | I14 baselines and a stuck join | 2b | applied: completed-request baselines, stable-count polling, bounded poll, M-t fails the test instead of hanging it |
| Astra N1 | Goal cites item 6 for the race fixes | 2b | applied: the Goal names 2a for them; items are cited by their own numbers |
| Astra N2 | knob said to catch M-l | 2b | applied: no knob; mutant ids rebuilt |
| Fable B1 | stale `in_flight = Some(X)` hides an exit | 2a | applied in 2a; inherited contract |
| Fable B2 | M-m not caught by test 13 | 2a | applied in 2a (unit U5 / mutant M-e); here, I13 is a normal-path guard and says so |
| Fable B3 | M-o not caught by test 9 | 2b | applied: U15 (shutdown waits while the exit is owed) and U12; I9 is a normal-path guard |
| Fable S1 | duplicate `pane_exited` after the wait expires | 2b | applied: atomic claim, updater drops a claimed pane; U16, M-q |
| Fable S2 | unpublished forever after a failed send | 2a | applied in 2a; `finish_create_subscribed` publishes on failure |
| Fable S3 | announce only when `announced_to` is `None` | 2b | applied: `!= Some(current)`; U17, M-r; `detach_output` also clears it (U19, M-w) |
| Fable S5 | M-p not a single-site mutant | 2a | applied in 2a; the 2b mutants are all single-site |
| Fable S6 | mutant bookkeeping | 2b | applied: table rebuilt, each mutant names a deterministic test, M-a/test-8 pairing removed, M-b defined, no knob |
| Fable NIT 1 | pre-fix note on test 13 | 2a + 2b | 2a: honest compile-failure column; 2b: pre-fix paragraph states 13 fails on `subscribe` |
| Fable NIT 4 | does the knob sleep count toward the limiter | 2b | moot: no knob |
| Fable NIT 5 | slow snapshot freezes updates and exits | 2b | applied: documented in the protocol doc and item 6 |
| Fable NIT 6 | `Client::read` unwraps on a 3 s timeout | 2b | applied: `read_any` |

