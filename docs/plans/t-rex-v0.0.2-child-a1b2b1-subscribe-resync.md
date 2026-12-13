# t-rex v0.0.2 child A1b-2b-1 — subscribe, resync and the final screen (rev 4)

**Status:** DRAFT — rev 4, 2026-12-12 (Claude). First half of the A1b-2b rev 3.3 spec after Neon's review of it (READY WITH FIXES, 4 blocking / 4 should / 4 nit; rulings applied below and in the findings table) and Claude's cut into two child specs (not yet put to the operator). This child is the plumbing and the no-baseline path: it lands and is usable alone, and produces no `rows` frames (interim rule, item 5). The second half, [`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md), adds the row diff and replaces the interim rule. No open question for the operator (OQ1 and F are answered, recorded below); intents pending. Real proof this revision: the claim that the early `status` check in the `snapshot` arm exists was read from the code (item 6); nothing else was built this round, so B1, B3, B4 and S1 are specified, not run (the "Proven" section says exactly what was run when).
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Split from:** [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (status SPLIT; rev 3.3 history). Sibling that must land first: [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md); its contract is inlined below because the worker cannot read it. Next: [`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md).
**Depends on:** A1b-2a LANDED, on top of A1b-1 LIVE-VERIFIED (t-rex `04dc0a21`, fixes `d3e3ea50`, `96417514`; branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` after 2a lands; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"; operator decision 2026-12-12, words "go with your recommendation", on the last-screen policy (F); operator answer 2026-12-12, "Yes", on OQ1

## Goal

After this child a client can send `subscribe` and is then told, per pane, to `resync`: first announcement of an existing
pane, a size change, and (interim, until the rows child lands) any change of the pane's screen. The client answers with
an ordinary `snapshot`, which this child also makes a recording point: the server remembers that the client has that
screen. A pane's last output reaches a subscriber before its `pane_exited` as one complete `screen` set when the pane has
no baseline; the only case in which a last screen is lost is one over 4 MiB (decisions F and OQ1). The server gains the
whole machinery the rows child needs: the per-attachment updater thread with its duty cycle, the bounded update queue
(`Permits`, one update is one channel entry), exit ownership by the updater (`ClaimBy`), the bounded shutdown wait and
the teardown join. A client that never sends `subscribe` keeps A1b-1's protocol (plus the `size` field on `screen` and
2a's exit fixes).

Out of scope: `rows` frames and row hashing (the rows child), the UI client (A2), `clean_cell` and containment (B1),
secret-state detection (C), any test-only environment knob.

## Operator decisions on the last screen (F and OQ1), and what they mean for every text

- **F** (2026-12-12, operator, words "go with your recommendation"): a pane's last screen may be lost in one case, a single
  update over 4 MiB with the program exiting at once; the client keeps the last screen it has and shows the pane as ended.
- **OQ1** (2026-12-12, operator, answer "Yes" to: "t-rex: send a program's final screen if it exits just after you
  connect or resize?"): when a pane exits while it has no baseline (phase `NeedResync` or `ResyncSent`: first
  announcement, size change, over-budget update), the server first pushes the pane's final screen, then `pane_exited`.
  If that final screen is itself over 4 MiB, rule F applies.

So the **only** case in which a last screen is lost is a final update or final screen over 4 MiB. Every text (Goal, item
5 step 3, item 8, item 9, `docs/ui-protocol.md`, M3, N6, the intents, U12-U14, U22, U23) says exactly that; do not state
it more strongly or more weakly anywhere.

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file.
4. Password prompts are human-only: no input byte, output byte or cell text is logged.

## Cut between 2b-1 and 2b-2 (Claude, 2026-12-12; Neon S3)

| Part | This child (2b-1) | Rows child (2b-2) |
|---|---|---|
| Pane state | `generation`, `size_epoch`, `reader_done`, `announced_to`, `feed`, `resize_pane`, `size` from the screen | unchanged |
| Exit ownership | `ClaimBy`, `owed_to_updater`, `detach_output` clears `announced_to` | unchanged |
| Queue | `Permits`, `OutFrame.more`, `write_entry`, `admit_update` | `offer_update`, deferral of rows |
| Per-pane state | `PaneSent {pane, phase, generation, size_epoch}`, `SentState {panes}` | adds `size`, `hashes`, `cursor`, `cursor_visible`, `modes`, `hasher`, `start` |
| Updater | `NeedResync`, `ResyncSent`, the exit step with the final screen, the duty cycle; interim: `Synced` with a changed `generation` becomes `NeedResync` | `look`, `row_hash`, diff, encode, 4 MiB case 3, rotation, `rows`, final rows for `Synced` panes |
| Snapshot | marks the pane `Synced` with its `generation` and `size_epoch`; `process_request` no longer checks `status` early | records hashes, cursor and modes too |
| Shutdown and teardown | `orderly_shutdown_with_wait`, `WaitingUpdater`, updater join | unchanged |
| Docs | `subscribe`, `subscribed`, `resync`, `size`, last screen without baseline, interim line | `rows`, the diff rules, replaces the interim line |

Tests that assert `rows` frames or blank hashes (rev 3.3's U4-U10, U12, U13, U20, U21 and I1-I10, I12, I15) are in the
rows child; every test here passes and every mutant here goes red with no `rows` code in the tree.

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
struct Claim { output: OutputAttachment, status: Value, _queuing: QueuingGuard }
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
  must ignore any frame for a pane after its `pane_exited`; the protocol doc says so (item 9).
- Test helpers already in the `session.rs` test module: `Rig` (an `Engine::new()` whose `Drop` calls `stop()`),
  `new_guard`, `published_pane` (a real PTY running `/bin/cat`), `output(id, capacity)` and `attach(engine, id,
  capacity)` (an `OutputAttachment` over a `sync_channel`), `mark_exited`, `in_flight`, `kinds(rx)` (non-blocking),
  `exit_frame`, `FailAfter(n)`. Reuse them. 2a's tests set `OutputAttachment.closing` to false through `output()`;
  nothing else constructs one.
- 2a's `claim_exit` becomes a wrapper (item 2): `claim_exit(pane, att)` calls `claim_exit_by(pane, att, ClaimBy::Direct)`,
  so 2a's tests and call sites are untouched. Likewise `orderly_shutdown_with(limit, seam)` stays as a wrapper over the
  new `orderly_shutdown_with_wait(limit, updater_wait, seam)` (Neon N1), so 2a's tests are untouched.

## Change

### 1. Pane generation, size epoch, reader done (`src/server/session.rs`)

- `Pane` gains `generation: AtomicU64` and `size_epoch: AtomicU64` (both 0). A helper `fn feed(pane: &Pane, bytes:
  &[u8])` takes the parser lock, calls `process`, and `fetch_add(1)` on `generation` **while holding the lock**;
  `reader_loop` calls it in place of its inline `process`. Another helper `fn resize_pane(p: &Pane, rows: u16, cols:
  u16)` is the `resize` arm's body from `set_size` on: under the parser lock it calls `set_size`, then increments both
  `generation` and `size_epoch`; then (as today, after releasing the lock) it writes `p.size`. Both helpers exist so unit
  tests drive the same code the threads do.
- Every read of screen state takes `generation`, `size_epoch` and the size from `screen.size()` under the same parser
  lock acquisition; never `p.size` (`resize` writes it after the parser lock is released). `send_snapshot` is changed to
  clone `screen.size()` rows by columns instead of reading `p.size`, so `size` on every frame is exact.
- `PaneState` gains `reader_done: bool`, set by a drop guard created at the top of `reader_loop`, so it is set on every
  exit path including a panic in `process`; and `announced_to: Option<u64>`: the subscribed attachment whose updater owns
  this pane's exit report. All read and written only under `pane.state`.

### 2. Who may report an exit: `ClaimBy`

```rust
enum ClaimBy { Direct, Updater }
fn claim_exit_by(&self, pane: &Pane, attachment: Option<u64>, by: ClaimBy) -> Option<Claim>
```

Same body as 2a's `claim_exit_with` (so it also refuses a `closing` attachment and returns a `Claim` whose guard the
producer holds until its send returns) plus one test after `to_report`, under the same `pane.state` acquisition:
`Direct` is refused when `state.announced_to == Some(current.id)`; `Updater` is refused unless `announced_to ==
Some(current.id)`. (There is no `Shutdown` variant: 2a's `admit_bye` claims inline and never looks at `announced_to`.)
`queue_exit` (lifecycle thread), `report_existing_pane` and `finish_create` use `Direct` (the 2a wrapper). So the exit of
a pane announced to the current attachment is reported only by the updater (after its final screen) or by `admit_bye`
after the bounded updater wait; it is never reported twice because the first claim sets `in_flight` and `to_report` is
then false for the second.

`fn owed_to_updater(&self, attachment_id: u64) -> bool` on `PaneState`: `announced_to == Some(attachment_id) &&
to_report(attachment_id)`. The lifecycle thread's single `pane.state` acquisition that sets `status` is what makes it
true; there is no separate flag.

`detach_output(id)` additionally clears `announced_to` when it equals `Some(id)` on every pane, in the same sweep as
`in_flight`.

### 3. Subscribe and announcement (`process_request`, `handle`)

`handle` owns `let mut sub: Option<Subscription> = None;` and passes `&mut sub` to `process_request` (new last
parameter).

```rust
struct Subscription { sent: Arc<Mutex<SentState>>, permits: Arc<Permits>, stop: Arc<AtomicBool>, updater: Option<thread::JoinHandle<()>> }
```

`{"t":"subscribe"}`, in order, on the connection thread:
1. First time only: create `SentState::new()`, `Permits::default()`, the stop flag; start the updater thread (item 5) with
   clones of `engine`, `attachment_id`, `tx`, `sent`, `permits`, `stop`.
2. Lock `sent` (the updater blocks on it).
3. Queue `{"t":"subscribed"}` with a blocking `send` (so `subscribed` precedes the first `resync`).
4. For every pane, under its `state`: if `published && status.is_none() && announced_to != Some(attachment_id)` set
   `announced_to = Some(attachment_id)` (same acquisition as the checks) and insert a `PaneSent` with `phase =
   NeedResync`. A second `subscribe` finds every live pane already announced and adds none (a stale `Some(older id)` does
   not block announcement).
5. Release `sent`.

`new_pane` on a subscribed attachment: lock `sent`; `finish_create_subscribed(engine, id, tx, &guard, &mut st)`: queue
`pane_created` (blocking); then, in **one** `pane.state` acquisition, `published = true` and `announced_to = Some(id)`
(even if `status` is already set: the updater will push the pane's final screen and then its exit); insert a `PaneSent`
with `phase = Synced`, `generation` 0 and `size_epoch` read under the parser lock; if the send failed, still publish (2a
rule) but do not announce; release `sent`. (Interim rule, item 5: the pane's first output makes it `NeedResync`, so the
client is told to `resync`; the rows child replaces this by a blank baseline.) Unsubscribed attachments call 2a's
`finish_create` unchanged and have no `SentState` and no updater.

### 4. Sent state and phases

```rust
struct SentState { panes: BTreeMap<u32, PaneSent> }
struct PaneSent { pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64 }
enum Phase { NeedResync, ResyncSent, Synced }
```

Phases: `NeedResync` (a `resync` must be sent), `ResyncSent` (sent; waiting for the client's `snapshot`), `Synced` (the
client has the screen the server recorded at `generation`/`size_epoch`). The `SentState` mutex is the sequencing lock:
the updater pass and the subscribed `snapshot` path hold it from before they read the screen until their frames are
queued, so a frame computed from older state is never queued after one computed from newer state.

### 5. The updater (one thread per subscribed attachment)

```rust
const UPDATE_TICK: Duration = Duration::from_millis(16);
const UPDATE_ENTRIES: usize = 8;               // half of FRAME_QUEUE
const UPDATE_BYTES: usize = 4 * 1024 * 1024;
const UPDATER_WAIT: Duration = Duration::from_secs(6);   // above the 5 s maximum write timeout
enum Seam { Frames, Claim }
fn updater_loop(engine: Arc<Engine>, id: u64, sent: Arc<Mutex<SentState>>, permits: Arc<Permits>,
                tx: SyncSender<OutFrame>, stop: Arc<AtomicBool>)
fn updater_pass(engine: &Engine, id: u64, sent: &Mutex<SentState>, tx: &SyncSender<OutFrame>, permits: &Arc<Permits>,
                stop: &AtomicBool, before_queue: &dyn Fn(Seam)) -> Duration   // returns the work time
fn next_sleep(work: Duration) -> Duration { max(UPDATE_TICK, work * 3) }
```

**`updater_pass` takes the `SentState` mutex itself** (Neon B1): it locks `sent` on entry, starts its work timer after the
lock is acquired (waiting for a snapshot is not work), and releases the guard only on return. `updater_loop` does not
lock around the call: until `stop`, `let work = updater_pass(.., &|_| {})`, then sleep `next_sleep(work)` in slices of
at most 4 ms, checking `stop`. A test hook therefore sees the real lock: `before_queue` is called with `sent` held, so a
seam can assert `sent.try_lock().is_err()`. **Duty cycle (decision G):** work is followed by at least three times as long
a sleep, so the updater uses at most 25% of one core per attachment. `before_queue(Seam::Frames)` is called after a
pane's screen clone and before its frames are queued; `before_queue(Seam::Claim)` is called by the exit step after the
pane is judged ready and before `claim_exit_by`; production passes `&|_| {}`.

`updater_pass`, per call, for each pane of `st.panes` in id order (rotation is the rows child's):
1. **Drop first (S1).** At the top of the per-pane loop, before step 2: if `pane.state.delivered`, or `status` is set and
   `in_flight == Some(id)` (the exit was already claimed by shutdown or delivered), remove the pane from `SentState` and
   go to the next pane. No `resync` or `screen` is ever built for such a pane. The stop flag is checked between panes.
2. Per pane, by phase:
   - `NeedResync` (not for a pane whose exit is owed and whose `reader_done` is set: the exit step handles it):
     `admit_update` of `{"t":"resync","pane":N}` (one frame, counted against the update permits; `before_queue(Frames)`
     first). `Sent` -> `ResyncSent`; `Deferred` -> stay, retry next tick.
   - `ResyncSent`: nothing (the snapshot path moves it to `Synced`).
   - `Synced`: **interim rule.** One parser-lock acquisition reads `generation`, `size_epoch`; if either differs from the
     pane's recorded values, set `NeedResync` (the next tick sends the `resync`); otherwise nothing. No clone, no `rows`.
3. **Exit step**, after step 2, in every phase: under `pane.state` read `owed_to_updater(id)` and `reader_done`. If `owed
   && reader_done` and the pane has a **baseline** (`phase == Synced` and the recorded `generation` equals the pane's
   current one, read after `reader_done` so it is final, and `size_epoch` equal): ready at once (nothing changed since
   the client's snapshot). Otherwise (**no baseline**: any other phase, or `Synced` with a changed `generation`): **final
   screen first** (OQ1). Step 2's `resync` is skipped for such a pane. Build the screen from the parser (one clone,
   encoded exactly as a `snapshot` answer, `size` included), stopping as soon as the encoded total passes
   `UPDATE_BYTES`: **over budget -> no screen, rule F, the pane is ready at once** (no reservation of that size can ever
   succeed, so it must never wait). Otherwise `before_queue(Frames)`, then `admit_update` the screen frames as one entry
   (`data` is part 0, `more` the rest, one reservation of the encoded total): `Deferred` leaves the exit for a later tick
   (nothing changed, the pane stays in its phase, no permit held); `Sent` sets the phase to `Synced` with the screen's
   `generation` and `size_epoch`, and the pane is ready in the same pass. When ready: `before_queue(Seam::Claim)`;
   `claim_exit_by(pane, Some(id), Updater)`; then `try_send` one `OutFrame` carrying `pane_exited` with `exited:
   Some(pane)` (no permit; A1b-1 accounting), then drop the `Claim`. A send failure -> `release_exit`, retry next tick.
   Success -> drop the pane from `SentState`. A claim that returns `None` (the attachment is `closing`, or someone else
   claimed first) ends the pass for that pane and, when `status` is set and `in_flight` is not `Some(id)`, drops it.

`Permits`, `UpdatePermit`, `OutFrame`, `write_entry`, `admit_update` (proved in a scratch copy, see "Proven"):

```rust
struct OutFrame { data: Vec<u8>, more: Vec<Vec<u8>>, _permit: Option<UpdatePermit>, exited: Option<Arc<Pane>>, close_after: bool }
#[derive(Default)] struct Permits { entries: AtomicUsize, bytes: AtomicUsize }
struct UpdatePermit { permits: Arc<Permits>, bytes: usize }
impl Permits {
    fn reserve(self: &Arc<Self>, bytes: usize) -> Option<UpdatePermit>;   // CAS entries < UPDATE_ENTRIES, then CAS bytes+bytes <= UPDATE_BYTES, rolling entries back if bytes fail
}
impl Drop for UpdatePermit { fn drop(&mut self) { bytes.fetch_sub(self.bytes); entries.fetch_sub(1); } }
fn write_entry(w: &mut impl Write, frame: &OutFrame) -> Result<(), wire::WireError> {
    wire::write_frame(w, &frame.data)?;
    for extra in &frame.more { wire::write_frame(w, extra)?; }
    Ok(())
}
enum Admit { Sent, Deferred }
fn admit_update(tx: &SyncSender<OutFrame>, permits: &Arc<Permits>, mut frames: Vec<Vec<u8>>) -> Admit {
    let total: usize = frames.iter().map(Vec::len).sum();
    let Some(permit) = permits.reserve(total) else { return Admit::Deferred; };
    let data = frames.remove(0);
    match tx.try_send(OutFrame { data, more: frames, _permit: Some(permit), exited: None, close_after: false }) {
        Ok(()) => Admit::Sent,
        Err(_) => Admit::Deferred,      // the OutFrame comes back inside the error and is dropped here: the permit is released by Drop
    }
}
```

2a's `writer_loop` calls `write_entry` in place of its single `wire::write_frame` (a failure of any frame of an entry
counts as a failed write: the pane is not marked delivered). **Every** `OutFrame { .. }` literal in the file gains `more:
vec![], _permit: None`: grep `OutFrame {` in the A1b-2a scratch copy finds 15, including the test helpers `exit_frame`,
`full_channel_releases_the_claim` and two more test literals (Neon N2). The permit is released exactly once, by `Drop`, on
every path: written, a failed `try_send`, a writer error, receiver teardown. The field is named `_permit` because it is
held only for its `Drop` (clippy `-D warnings`). Replies keep A1b-1 semantics (blocking `send`); updates may hold at most
8 of the 16 channel entries; no stronger reply guarantee is claimed.

### 6. Snapshot in a subscribed attachment (Neon B2)

- Remove the early `status` check in `process_request`'s `snapshot` arm (at `96417514`, unchanged by A1b-2a: the `if p.state.lock()...status.is_some()
  { return Err(error("pane exited", Some("snapshot"), ..)) }` block before `send_snapshot`; `send_snapshot` repeats the
  same test inside, under the pane's `state` lock, and that one stays). The decision is made once, by `send_snapshot`,
  after `sent` is held when the attachment is subscribed: with the early check, the arm could judge "alive" or "exited"
  before taking `sent`, so the reply and the exit report could be decided in the opposite order from the one `sent`
  enforces. The `input`, `resize` and `close_pane` arms keep their checks (they do not queue screen frames and do not
  touch `sent`); the worker greps `status.is_some()` in `process_request` and keeps only those three.
- `snapshot` on a subscribed attachment takes `sent` first, then calls a variant `send_snapshot_marked(p, tx) ->
  Result<Mark, Value>` where `Mark { generation, size_epoch }` is read in the same parser-lock acquisition as the clone.
  After **all** `screen` frames are queued (A1b-1's blocking sends) and only if every send succeeded and the pane has a
  `PaneSent` entry, it stores the `Mark` and sets `phase = Synced`. An unsubscribed `snapshot` calls `send_snapshot` as
  before. Every `screen` frame gains `size: [rows, cols]`. A snapshot holds `sent` for its whole duration, so the updater's
  resyncs, final screens and exit reports on that attachment wait for it (documented in the protocol doc).

### 7. Orderly shutdown and teardown

- New `fn orderly_shutdown_with_wait(&self, limit: Duration, updater_wait: Duration, seam: &dyn Fn(ShutdownPhase))`
  with `ShutdownPhase::WaitingUpdater` added. 2a's `orderly_shutdown_with(limit, seam)` becomes a wrapper that calls it with
  `(limit, UPDATER_WAIT, seam)`; the public `orderly_shutdown()` is unchanged. Order (2a's, with one insertion):
  `begin_stop()`, spawner barrier, `Shutdown` to the lifecycle thread, `wait_creation(limit, ..)`, the `live_count()` wait
  (existing), then **new**: wait up to `updater_wait`, polling every 20 ms and calling `seam(WaitingUpdater)` each poll,
  until no pane satisfies `owed_to_updater(current attachment id)`; then 2a's `admit_bye(limit - spent, ..)`, which
  reports every remaining exit and then `bye`; then the existing 500 ms writer wait. The updater wait is not counted in
  2a's shared 7 s budget. Why the bound is safe: `UPDATER_WAIT` (6 s) exceeds the largest write timeout (5 s), so if the
  updater has not reported by then, either the client was evicted (the claim returns `None`) or the client is healthy and
  the updater has long finished; and the claim is atomic, so the updater's own later claim is refused and it drops the
  pane (U16). 2a's tests that call `orderly_shutdown_with(limit, seam)` are not edited.
- `handle` teardown order, 2a's with one insertion: `detach_output(id)` (clears `in_flight` and `announced_to`, so a later
  attachment gets the exit through the attach-time scan); then if `sub` is set, set its stop flag and join the updater
  (it holds a `tx` clone and only `try_send`s, so the join is prompt); then 2a's unchanged `release()`,
  `close_writer()`, `drop(tx)`, join the writer, signal `completed`.

### 8. Pane exit and final screen — the rules the code above implements

- A pane announced to the current subscribed attachment: its exit is sent only by the updater (or, after the bounded wait,
  by 2a's `admit_bye`), after the pane's last screen: the complete final screen when the pane has no baseline (OQ1), or
  nothing extra when the client's snapshot is current. Last output precedes `pane_exited`.
- The only exception (decision F): the final screen is over 4 MiB: `pane_exited` is sent without it and the client keeps
  the last screen it has. An over-budget final screen is never retried: it falls back at once (U14 second case), so it
  cannot hold the exit back.
- **A pane in `ResyncSent` at exit.** Two orders are possible and both are safe. (a) The snapshot is handled first: it
  takes `sent`, queues its `screen` frames, sets `Synced`; the updater's exit step then finds a baseline and sends
  `pane_exited`. (b) The exit step runs first: it holds `sent` while it queues the final screen as one entry and then
  `pane_exited`, and drops the pane; the client's `snapshot` is then answered `error` `pane exited` (or `unknown pane`
  once the pane has left the map), decided by `send_snapshot` under `sent` (item 6). The two cannot interleave: `snapshot`
  and the pass hold `sent`, the final screen is one channel entry, and the writer writes an entry's frames contiguously.
  A snapshot that finds no `PaneSent` entry does not set a phase.
- Shutdown: item 7.

### 9. Protocol doc, README, CHANGELOG

`docs/ui-protocol.md`: `subscribe`, `subscribed`, `resync`, and the `size` field on `screen`. A "Live updates" section:
opt-in; `resync` means "discard this pane's screen and send `snapshot`"; it is sent for a newly announced pane, a size
change, and, **in this version**, any change of the pane's screen (the next version adds row updates and replaces the
last case); ordinary updates for that pane are not sent until your `snapshot` is answered; a `snapshot` answered with
`error` `pane exited` or `unknown pane` means the pane ended meanwhile (keep the last screen you have); discard an
incomplete `screen` set when a new part 0 for the same pane arrives; a snapshot in progress delays every pane's resyncs
and exit reports on the connection. **Last screen:** a pane's last output arrives before its `pane_exited` as one complete
`screen` set (the same frames a `snapshot` answer has, sent unasked; replace the pane's screen with it) when the client's
snapshot is not current. The only exception is a final screen over 4 MiB: then `pane_exited` arrives without it, and the
client keeps the last screen it has and shows the pane as ended. A `snapshot` you sent for a pane that has ended may be
answered `error` `pane exited` or `unknown pane` after that screen: ignore it. Ignore any `resync` or `screen` that
arrives for a pane after its `pane_exited`. CHANGELOG one entry. README unchanged in this child. Protocol version stays 1
(unreleased).

## Proven in a scratch copy (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline)

| Item | Result |
|---|---|
| `OutFrame { more, _permit }`, `Permits`, `UpdatePermit`, `admit_update`, `write_entry`, writer loop using `write_entry` | built in an earlier revision on a scratch copy of A1b-2a; compiles; `_permit` avoids the unused-field warning |
| U1, U2, U3 (below) and mutants M-a..M-e | green and red as named, in that earlier scratch run (30 lib tests green with 2a's 9) |
| The early `status` check in the `snapshot` arm of `process_request` | read from t-rex `96417514` and the A1b-2a scratch copy (`src/server/session.rs`, the `Some("snapshot")` arm of `process_request` calls `status.is_some()` before `send_snapshot`, which repeats it) |
| Everything else (updater with the self-locking pass, `ClaimBy`, announcement, exit step, drop-first, `orderly_shutdown_with_wait`, teardown, U11, U14-U18, U23, U25-U27, I1a, I11, I13, I14, mutants M-o..M-ac, M-ad..M-ah) | **specified, not built or run.** Treat as a design the worker must make pass; the mutant table says which ran. |

Size warning for the dispatcher: production about 330 lines in `session.rs`, 13 unit tests, 4 integration tests, no new
fixture. The rows child is the other half.

## Tests

No new fixture: `cat.sh` and `exit-now.sh` already exist. Client helpers in `tests/pane.rs` (the A1b-1 helpers are
unchanged): `subscribe()` (sends `subscribe`, returns raw frames read until `subscribed`), `read_any(wait) -> Option<Value>`
(raw next frame; a read timeout returns `None`, any other error panics; restores the 3 s timeout), `thread_count(pid)`
(Linux `/proc/<pid>/task` entries; macOS `ps -M -p <pid>` lines minus the header).

### Integration (`tests/pane.rs`)

Each waits for its READY marker in a **snapshot** before the measured change (never a sleep).

- I1a `subscribe_resyncs_existing_panes_once` — two live `cat.sh` panes; `subscribe` -> raw order: `subscribed` first, then
  exactly one `resync` per pane; `read_any(500 ms)` is `None`; a second `subscribe` -> one more `subscribed` and
  `read_any(500 ms)` is `None`; control: snapshot each pane, then input `go\r` to one -> a `resync` for it (the interim
  rule), never a `rows` frame.
- I11 `unsubscribed_client_gets_no_pushes` — no `subscribe`; input to `cat.sh`; `read_any(500 ms)` is `None`; then
  `snapshot` shows the input (control).
- I13 `subscribed_fast_exit_reports_created_then_exited_then_bye` — subscribed; `exit-now.sh` as the only pane: raw order
  `pane_created`, then `pane_exited` exactly once, then `bye`; the server exits 0. (Pre-fix this fails on `subscribe` ->
  `unknown message`; the unsubscribed half is 2a's I1.)
- I14 `detach_stops_the_updater_and_reattach_starts_clean` — attach A, `new_pane` a live `cat.sh` (so the server stays up,
  S4), complete a `list` request, detach, then poll the server's thread count every 100 ms until two consecutive readings
  agree (3 s limit) = `base`; attach B, `list`, `subscribe`, wait for `subscribed`, detach; poll up to 3 s for
  `thread_count == base` (fail with the last count otherwise; the poll is bounded, so a leaked updater fails the test
  instead of hanging it); attach C **without** `subscribe` -> `read_any(500 ms)` is `None`; then `subscribe` -> exactly one
  `resync` for the live pane (the announcement was cleared by B's detach).

### Unit (`src/server/session.rs`, module `tests`; panes through `Engine` with a real PTY running `/bin/cat`; every
interleaving is an explicit call order, a hook or a barrier; no test waits for a race to happen)

Added helpers: `feed`/`resize_pane` (production helpers); `synced(engine, id, pane)` building a `PaneSent`; `drain(rx)`
collecting every wire frame of every entry in writer order (`data` then `more`).

- U1 `update_permits_bounded_and_released_once` (proved) — 8 reservations succeed, the 9th is refused; the byte limit is
  exactly `UPDATE_BYTES` (a reservation of `UPDATE_BYTES - 10` then 11 is refused and leaves `entries` unchanged); a
  failed `try_send` and a dropped receiver with a frame queued both return both counters to 0.
- U2 `batch_admission_is_one_entry_or_nothing` (proved) — channel of 16 with 15 reply entries: a 2-frame update is `Sent`
  and the writer-order drain ends with exactly its two frames; with 16 entries it is `Deferred`, nothing of it is in the
  channel and both counters are 0; after one drain the same update is `Sent` (control).
- U3 `writer_writes_every_frame_of_an_entry_in_order` (proved) — `write_entry` of a 3-frame entry into a `Vec`, read back
  with `wire::read_frame`: three frames, in order.
- U11 `queue_exit_defers_only_for_the_announced_pane` — `announced_to == Some(current)`: `queue_exit` queues nothing and
  `in_flight` stays `None`; `announced_to == Some(older)` and `None`: one `pane_exited` is queued (control).
- U14 `exit_without_a_baseline_sends_the_final_screen_then_the_exit` (OQ1) — three cases, each with `FINAL` fed, `status`
  and `reader_done` set: `NeedResync`; `ResyncSent`; `Synced` with a `generation` older than the pane's. Each pass queues
  no `resync`, then one entry whose frames are `screen` (containing `FINAL`, `size` present), then `pane_exited`, once, in
  that order, and drops the pane. Control: a `Synced` pane whose recorded `generation` equals the pane's sends only
  `pane_exited`. With a full channel the pass queues nothing, the phase is unchanged and no permit is held; after a drain
  the next pass sends screen then exit. **Second part (rule F):** a `NeedResync` pane (then `ResyncSent`) whose screen
  encodes to over 4 MiB (an in-process 1000x1000 pane filled with truecolour styles via `feed`): the pass queues only
  `pane_exited`, once, in that same pass, with no permit held, and the instrumented encoded byte count never exceeded
  `UPDATE_BYTES` plus one row's bytes.
- U15 `shutdown_waits_for_the_updater_then_reports_once` — a pane announced to attachment 1 (channel of 16, no updater
  thread); `orderly_shutdown` on another thread (its SIGHUP ends the child); the test polls (5 s limit) until the pane is
  `owed_to_updater` and `reader_done`, then asserts `kinds(rx)` stays empty for 1500 ms (the shutdown is waiting); runs one
  `updater_pass`; the thread joins; the frames are the pane's final `screen` (the pane has no baseline), `pane_exited`,
  `bye`, with `pane_exited` once.
- U16 `shutdown_claim_during_the_pass_never_duplicates_the_exit` — same set-up with `orderly_shutdown_with_wait(limit,
  100 ms, seam)`; the `before_queue` hook, on `Seam::Claim`, runs `admit_bye` (the shutdown's own claim) on the test thread
  and records that it ran; the pass then finds `claim_exit_by` refused and queues no second `pane_exited`: the frames are
  the pane's final `screen` (it has no baseline, so the pass queued it before `Seam::Claim`), exactly one `pane_exited`,
  then `bye`; the pane leaves `SentState`. A second case: no pass during the wait expiry; the
  frames are `pane_exited`, `bye`; one `updater_pass` afterwards queues nothing and drops the pane.
- U17 `announcement_follows_the_current_attachment_and_detach_clears_it` — a live pane with `announced_to == Some(1)` (a
  stale attachment): subscribing as attachment 2 announces it (phase `NeedResync`) and a second subscribe announces nothing
  new; after `detach_output(2)` its `announced_to` is `None`; `detach_output(1)` leaves a pane announced to 2 alone
  (control).
- U18 `updater_sleeps_three_times_its_work_with_a_floor` — `next_sleep(1 ms)` is 16 ms; `next_sleep(20 ms)` is 60 ms;
  `next_sleep(0)` is 16 ms. (Deterministic: it pairs with mutant M-y, Neon N3.)
- U23 `the_pass_holds_the_sequencing_lock_it_takes_itself` (B1) — `updater_pass` is called with the `Mutex<SentState>` itself
  and no guard held by the test; the `before_queue` hook asserts `sent.try_lock().is_err()` on both seams and counts its
  calls (at least one `Frames` call on the resync path and one on the final-screen path); control: after the pass returns,
  `try_lock` succeeds. Then, for the final-screen path, a `snapshot` is run (`process_request` on another thread) after the
  hook has started and blocked on a channel; it completes only after the pass releases `sent`, and the frames in the channel
  are the pushed `screen` set, `pane_exited`, then the snapshot's answer `error` `pane exited`, never mixed.
- U25 `an_exited_or_delivered_pane_is_dropped_before_anything_is_built` (S1) — a pane with `delivered = true`, and a pane
  with `status` set and `in_flight == Some(1)`, each in `NeedResync`: a pass queues nothing for either (no `resync`, no
  `screen`), and both leave `SentState`; the hook is never called; control: a live `NeedResync` pane gets its `resync`.
- U26 `snapshot_is_decided_under_the_sequencing_lock` (B2) — `sent` is locked by the test; `process_request` `snapshot` runs
  on another thread and blocks; the test sets `status` and `reader_done` and releases `sent`: the reply is `error` `pane
  exited` and the pane's `PaneSent` is unchanged (not `Synced`); control: the same with a live pane replies with the
  `screen` set and the pane ends `Synced` with the screen's `generation`.
- U27 `resync_then_snapshot_then_the_interim_rule` — a `NeedResync` pane: one pass queues exactly one `resync`, phase
  `ResyncSent`; a second pass queues nothing; `feed` more, pass: still nothing; the snapshot path (`record_snapshot`) sets
  `Synced`; `feed`, pass: phase `NeedResync` (interim rule); `resize_pane` on a `Synced` pane: `NeedResync`.

Every existing test in `tests/pane.rs` (33 after 2a) and the other suites stays green unchanged.

## Mutants (each a compiling single-site change, applied once with a count check, run alone against its named test)

"Run" means executed on a scratch copy; "specified" means designed to go red on the named test but not yet executed. The
worker runs them all; Claude re-runs them at verify.

| Id | Change | Named test | Status |
|---|---|---|---|
| M-a | `reserve`: no entry limit | U1 | run, red (earlier scratch) |
| M-b | `reserve`: bytes refusal does not roll `entries` back | U1 | run, red |
| M-c | `admit_update`: a failed `try_send` leaks its permit (`forget`) | U1 | run, red |
| M-d | `write_entry`: skip the `more` frames | U3 | run, red |
| M-e | `admit_update`: send only the first frame (`more: vec![]`) | U2 | run, red |
| M-o | `claim_exit_by(Direct)` ignores `announced_to` | U11 | specified |
| M-p | `orderly_shutdown_with_wait` skips the updater wait | U15 | specified |
| M-q | the exit step sends `pane_exited` straight from `status`, without calling `claim_exit_by` (B4) | U16 | specified |
| M-r | subscribe announces only when `announced_to.is_none()` | U17 | specified |
| M-s | `next_sleep` without the factor 3 | U18 | specified |
| M-t | teardown neither sets the stop flag nor joins | I14 | specified |
| M-v | the snapshot path records the baseline but leaves the phase | U27 | specified |
| M-w | `detach_output` does not clear `announced_to` | U17 | specified |
| M-y | `next_sleep` without the 16 ms floor (sleep only `work * 3`) | U18 | specified |
| M-aa | exit step sends `pane_exited` without the final screen when there is no baseline | U14 | specified |
| M-ab | an over-budget final screen is treated as `Deferred` (the exit waits forever) instead of falling back | U14 (second part) | specified |
| M-ac | the final-screen path drops the `SentState` guard before `before_queue` | U23 | specified |
| M-ad | the `snapshot` arm checks `status` before `send_snapshot` again (B2 undone) | U26 | specified |
| M-ae | the drop-first test at the top of the loop is removed (S1 undone) | U25 | specified |
| M-af | the interim rule is removed: a `Synced` pane with a changed `generation` stays `Synced` | U27 | specified |
| M-ah | the pass releases `sent` before `before_queue(Frames)` on the resync path | U23 | specified |

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-8; unit tests U1-U3, U11, U14-U18, U23, U25-U27 and helpers; 2a's `claim_exit` and `orderly_shutdown_with` become wrappers |
| `tests/pane.rs` | client helpers, integration tests I1a, I11, I13, I14 |
| `docs/ui-protocol.md` | item 9 |
| `CHANGELOG.md` | item 9, one entry |

No `Cargo.toml`, `daemon.rs`, `listen.rs`, `wire.rs`, `README.md` or fixture change. `producer.sh`, `fill.sh`, `exit-now.sh`,
`exit3.sh`, `cat.sh` and every existing test unchanged (2a's tests that call `orderly_shutdown_with(limit, seam)` and
`claim_exit` are not edited: both are wrappers).

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny check`, on
  the operator's Mac by the worker; CI covers Ubuntu and macOS. One cargo run at a time, started with `nice -n 15`.
- `#![forbid(unsafe_code)]`; no new crate; no identifier named `gen` (edition 2024 keyword).
- No print macros under `src/server/`; no input, output or cell text in any log or error.
- Lock order `SentState` -> `output` -> pane map -> one pane's state -> parser; no lock held across a send except
  `SentState` held by the connection thread across its blocking sends and by the updater pass across its `try_send`s;
  reader, input and lifecycle threads and the writer never take `SentState` and never wait on a client.
- An update is one `OutFrame`; there is no code path that queues part of an update. LF line endings.

## What NOT to do

- Do not send `resync` for a full channel or a failed reservation (only the listed causes).
- No partial multi-frame updates; no per-frame `try_send` loop.
- No test knob and no new env var; no `sleep` used to win a race in a test (barriers, hooks and call order only).
- No `rows` frames, no row hashing, no UI client, `clean_cell`, query replies, OSC handling, settings or version bump.
- Do not edit `producer.sh`, `fill.sh`, `exit-now.sh` or `exit3.sh`; do not change A1b-2a's tests or call sites.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in the
  t-rex working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `subscribe`, `subscribed`, `resync`, `size` on `screen`, the last-screen
  text). Readers: `src/wire.rs` (framing, unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs` (unchanged),
  `tests/pane.rs` `read_reply` (treats any non-`pane_exited` frame as the reply, which is why pushes are opt-in;
  unchanged), `snapshot()` (ignores the new `size` field), A2's client (future: subscribe, honour `resync`, the two snapshot
  errors, discard incomplete `screen` sets, keep the last screen on the F case).
- `OutFrame` producers (each gains `more: vec![], _permit: None`): `queue_json`, `send_snapshot` (two literals),
  `queue_exit`, `report_existing_pane`, `finish_create`, `send_list_with`, `Engine::admit_bye` (`pane_exited` and `bye`,
  2a), the updater (new), and the test literals (`exit_frame`, `full_channel_releases_the_claim` and the others). Consumer:
  the writer thread, which now calls `write_entry`. Grep `OutFrame {` in `src/server/session.rs` (15 in the A1b-2a scratch copy, tests included).
- `PaneState`: new `reader_done`, `announced_to`; readers `claim_exit_by`, `owed_to_updater`, `detach_output`, the updater's
  exit step, `subscribe`. `Pane`: new `generation`, `size_epoch`; writers `feed` (reader), `resize_pane`; readers the
  updater and the subscribed snapshot.
- `claim_exit` (2a) callers: `queue_exit`, `report_existing_pane`, `finish_create`, 2a's unit tests; the wrapper keeps them
  unchanged. The shutdown path does not call `claim_exit`: it is inside 2a's `admit_bye`, unchanged by this child.
- `writer_loop` (2a): one `wire::write_frame` call, replaced by `write_entry`; `after_write` unchanged.
- `process_request` gains a parameter: one caller (`handle`); its `snapshot` arm loses the early `status` check (B2).
  `orderly_shutdown` public signature unchanged (`daemon.rs` calls it); `orderly_shutdown_with` stays with its 2a
  signature and calls the new `orderly_shutdown_with_wait`.
- `handle` (2a: refuses on `begin_attachment` false, before anything of this child runs): `subscribe` and the updater start
  only after a successful attach, so a refused connection has no `SentState` and no updater.
- `send_snapshot` reads `screen.size()` instead of `p.size` and adds `size`; `list_items` still reads `p.size`.
- Env vars: none added.

## Acceptance

```yaml
must:
  - id: M1
    text: "A client that sends subscribe is told once per pane to resync (newly announced pane, size change, or, in this version, any screen change), and answers with an ordinary snapshot that the server then treats as the client's current screen; a client that never subscribes sees A1b-1's protocol plus the size field and gets no pushes."
  - id: M2
    text: "A pane's complete final screen, when the client has no current snapshot of it, is sent before its pane_exited, which is sent exactly once, except that a final screen over 4 MiB is not sent and never holds the exit back; a pane whose snapshot is current sends only pane_exited."
  - id: M3
    text: "Shutdown waits up to 6 s for the updater to report an owed exit, then reports it once and says bye; detach stops the updater thread and clears the announcement; a later attachment is told to resync once per live pane."
  - id: M4
    text: "An update (resync or screen set) reaches the client whole or not at all, holds at most 8 queue entries and 4 MiB, leaks no permit, and a slow client never blocks a pane; one attachment's updater uses at most a quarter of a core; the updater pass holds the sequencing lock itself from before it reads a screen until its frames are queued; a snapshot is decided under that lock."
must_not:
  - id: N1
    text: "An update is queued in part, or a permit count leaks or is released twice."   # mutants M-a, M-b, M-c, M-e (U1, U2); M-d (U3)
  - id: N2
    text: "The sequencing lock is released before the frames it protects are queued, or a snapshot's status check is made before it holds the lock, or an already claimed or delivered pane gets a resync or screen built."   # mutants M-ac, M-ah (U23); M-ad (U26); M-ae (U25)
  - id: N3
    text: "The updater runs more often than once per 16 ms, or sleeps less than three times its work; a resync is sent while one is outstanding; the interim rule is missing."   # mutants M-s, M-y (U18); M-v, M-af (U27)
  - id: N4
    text: "An unsubscribed client receives pushes; pane_exited is sent twice, sent without the final screen the client lacks, or lost across detach or shutdown; or detach leaves the updater running or a stale announcement behind."   # mutants M-o (U11); M-p (U15); M-q (U16); M-r, M-w (U17); M-t (I14); M-aa (U14)
  - id: N5
    text: "An over-4-MiB final screen is held back forever instead of falling back, the guarantee is stated or implemented differently from decisions F and OQ1, or a snapshot's parts mix with a pushed screen."   # mutants M-ab (U14 second part), M-ac (U23)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    command: "by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green; unit tests U1-U27 here do not compile on A1b-2a's tree (new types), every integration test here except I11 fails on it (subscribe answered with unknown message) and I11 passes (control); the twenty-one mutants in the table applied (count==1), each red on its named test"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the new subscription code twenty-one different ways. Each sabotage must be caught by its own test. In plain terms: a client that asks to follow a pane is told to refresh its picture of it and, when it does, the server remembers what the client has; a pane's last picture arrives before the news that it closed (even if it closes right after you connect or resize), except when that picture would be over 4 MiB; a client that falls behind never slows a pane or makes the server use more memory; and disconnecting leaves nothing running."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: "by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the subscription plumbing is steady before the row updates are built on it."
interface:
  - docs/ui-protocol.md v1 messages subscribe, subscribed, resync; size on screen (plus A1b-1's set)
```

Pre-fix, stated precisely: on A1b-2a's tree `subscribe` is answered `unknown message`, so every integration test here
except I11 fails behaviourally; I11 passes and is the opt-in control; unit tests U1-U27 do not compile there (new types),
so their red evidence is the mutants. Each mutant is caught by its named test and not by an earlier failure.

## Definition of Done

- Items 1-9 present; tests as listed; the 33 existing `tests/pane.rs` tests and every other suite unchanged and green,
  twice; `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git diff --stat` lists exactly the files in the Files table.
- Every mutant in the table applied alone and red on its named test (the worker reports what it ran; Claude re-runs).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

In the Where column, "2b" means the rev 3.3 child that this spec and the rows child were cut from. Test names in the
Disposition column are rev 3.3's; the Child column says which half carries the finding (the unit test of the same name is
in this file when Child is 2b-1 or both and the test is listed above).

### Neon, review of rev 3.3 (4 blocking, 4 should, 4 nit) — applied in rev 4

| Id | Finding (short) | Child | Disposition |
|---|---|---|---|
| Neon B1 | `updater_pass` took a guard from its caller, so the lock seam proved nothing | both | applied: `updater_pass` takes `&Mutex<SentState>`, locks inside, starts the work timer after the lock; U23 (seam `try_lock` fails) and M-ac, M-ah; the rows child's U10 and M-l follow the same shape |
| Neon B2 | early `status` check in the `snapshot` arm decides outside `sent` | 2b-1 | applied: item 6 removes it; `send_snapshot` decides under `sent`; U26, M-ad; the three other arms keep theirs |
| Neon B3 | U12 never exhausted permits, so M-u stayed green | 2b-2 | applied in the rows child (U12 exhausts permits with free channel capacity) |
| Neon B4 | M-q (claim without `owed_to_updater`) is not reachable after drop-first | 2b-1 | applied: M-q sends from `status` without `claim_exit_by`; U16 runs the shutdown claim from the `Seam::Claim` hook |
| Neon S1 | drop a claimed or delivered pane first | 2b-1 | applied: item 5 step 1; U25, M-ae |
| Neon S2 | `visible.pl` marker written non-atomically; I8 needs `DONE` | 2b-2 | applied in the rows child (temp + rename; I8 accepts `DONE`) |
| Neon S3 | the cut: each child its own tests, mutants, intents | both | applied: two specs; each test and mutant sits where it can pass and go red; this child has no `rows` code |
| Neon S4 | I14 needs a live pane; assert one resync on reattach | 2b-1 | applied: I14 |
| Neon N1 | keep `orderly_shutdown_with(limit, seam)` as a wrapper | 2b-1 | applied: `orderly_shutdown_with_wait`; the 2a-test-edit contradiction is gone |
| Neon N2 | list `finish_create`, `send_list_with` and test literals among `OutFrame` producers | 2b-1 | applied: Contract readers |
| Neon N3 | pair M-y with a deterministic test | 2b-1 | applied: U18 |
| Neon N4 | stale "one open question" text; `st.start % n` needs an `n == 0` guard | both | applied: Status; the guard is the rows child's (rotation) |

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
