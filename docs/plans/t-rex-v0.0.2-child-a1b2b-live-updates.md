# t-rex v0.0.2 child A1b-2b — live screen updates (rev 3)

**Status:** DRAFT — rev 3.3, 2026-12-12 (Claude; contract section updated to A1b-2a rev 4 after Fable's review of 2a (`send_list`, `Finished`, lock order); earlier, rev 3 after Astra's second review of 2a: `admit_bye` reports exits, `begin_attachment` refuses on timeout, `begin_stop`, `delivered` hides from `list`); the live-update half of the A1b-2 rev 2 spec after both blind reviews of rev 2 (Fable NOT READY 4 blocking / 7 should; Astra `gpt-6.3-astra` NOT READY 6 blocking / 8 should) and the 2a/2b split; batch admission, the defer-on-full rule and the echo-off fixtures are prototyped and mutant-tested in a scratch copy (results below), the rest is specified, not built; one open question for the operator (OQ1); intents pending
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — pushed `rows` updates, 16 ms coalescing, per-client row hashes, per-client updater, bounded update queue, slow-client recovery)
**Split from:** [`t-rex-v0.0.2-child-a1b2-live-updates.md`](t-rex-v0.0.2-child-a1b2-live-updates.md) (status SPLIT; history). Sibling, which must land first: [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md); its contract is inlined below because the worker cannot read it.
**Depends on:** A1b-2a LANDED (exit ownership and publication), on top of A1b-1 LIVE-VERIFIED (t-rex `04dc0a21`, fixes `d3e3ea50`, `96417514`; branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` after 2a lands; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"; operator decision 2026-12-12, words "go with your recommendation", on the last-screen policy (item F below)

## Goal

Today a client sees a pane only by asking (`snapshot`). After this child, a client that sends `subscribe` gets each
pane's screen changes pushed as they happen: only the rows that changed, at most one update per pane every 16 ms, with
size, cursor and terminal modes. An update is always whole: it is one entry in the client's queue or it is not sent. A
client that falls behind never slows a pane and never grows the server without bound: an update that cannot be queued is
simply skipped and the next one, computed against the same unchanged baseline, covers it. A client is told to `resync`
(and answers with an ordinary `snapshot`) in exactly three cases: first announcement of an existing pane, a size change,
and one update larger than 4 MiB. A pane's last output reaches a subscriber before its `pane_exited`: as `rows`, or, when the pane had no baseline (a
`resync` outstanding or unsent), as one complete `screen` set; the only case in which a last screen is lost is a final
update or screen over 4 MiB (decisions F and OQ1). A client that never sends `subscribe` keeps A1b-1's protocol (plus the `size`
field on `screen` and 2a's exit fixes).

Out of scope: the UI client (`t-rex attach`, A2), `clean_cell` and containment (B1), scroll-region optimisation (a
scroll resends every visible row), secret-state detection (C), any test-only environment knob (this revision has none).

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

## Coordinator decisions checked against the code (Claude, 2026-12-12)

| Decision | Verdict | Note |
|---|---|---|
| D. One update is one channel entry | Sound, prototyped | `OutFrame` gains `more: Vec<Vec<u8>>`; the writer writes `data` then each `more` frame. An update is at most 4 MiB, so at most 5 wire frames. `try_send` admits the entry whole or not at all. The bytes of a half-written entry on a dying connection are irrelevant (the connection closes). |
| E. Failed reservation or full channel means "nothing sent, baseline valid; retry next tick" | Sound, prototyped (`offer_update`, mutant MB-f) | Memory: deferral stores nothing (no pending list, baseline untouched), the updater holds one pane's clone and at most 4 MiB encoded at a time, and the queue holds at most 8 update entries and 4 MiB of update bytes, so deferral cannot grow memory. A stalled client is still evicted by the writer's write timeout (`listen.rs:218`, at most 5 s), unchanged; while it lasts, the updater defers each tick and skips the look entirely when `UPDATE_ENTRIES` are held (cheap pre-check, tested in U21). The starting pane rotates (item 5) so high-numbered panes are not starved. |
| F. Last screen lost in one case | Sound, recorded | One case only, after OQ1 (above). |
| G. Announce when `announced_to != Some(current id)`; CPU bound | Sound | Duty cycle (item 5): the updater's work per tick is followed by a sleep of at least three times that work, so one attachment's updater uses at most 25% of a core, on any number of panes. The per-pane limiter of rev 2 is dropped. |
| Test knob `T_REX_SERVE_TEST_UPDATE_DELAY_MS` | Dropped | Rev 2 used it to make test 10 catch the sequencing mutant; Astra S6 showed it is not deterministic. Unit tests with an explicit hook and call order replace it. |

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex (after A1b-2a):
- `src/server/session.rs` whole file. In particular: `PaneState`/`Pane`, `OutFrame`, `OutputAttachment`, `Engine`,
  `detach_output`, `claim_exit`, `release_exit`, `wait_creation`, `orderly_shutdown`, `spawn` (returns `CreateGuard`),
  `finish_create`, `report_existing`, `reader_loop`, `lifecycle_loop`, `queue_exit`, `handle` (writer, scan, teardown),
  `process_request`, `list_items`, `send_snapshot`, and the test module with its helpers (below).
- `src/server/daemon.rs` the loop that calls `orderly_shutdown`; `src/server/listen.rs` the 5 s write timeout.
- `src/wire.rs` `MAX_FRAME` (1 MiB) and `write_frame`/`read_frame`; `src/server/pty.rs` `safe_environment` (strips every
  `T_REX_*` name; a fixture env name must not start with `T_REX_`).
- `tests/pane.rs` helpers (`Server`, `Client`, `fixture`, `rss_kb`), `read_reply` (buffers only `pane_exited`; any other
  frame is the reply, so unsolicited pushes would break A1b-1's tests: pushes are opt-in), `output_drained_while_detached`
  (uses `producer.sh`; leave it alone), `snapshot_frames_never_exceed_max_frame`; fixtures `cat.sh`, `full-screen.pl`,
  `exit-now.sh` (from 2a).
- `docs/ui-protocol.md`; `vt100` 0.18.1 `screen.rs` (`size`, `cell`, `cursor_position`, `hide_cursor`) and `cell.rs`
  (a `Cell` has no public constructor; a screen position is `Option<&Cell>`; `None` is a blank cell).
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
fn orderly_shutdown_with(&self, limit: Duration, seam: &dyn Fn(ShutdownPhase)); // enum ShutdownPhase { WaitingCreation, WaitingExitQueue }
fn spawn(self: &Arc<Self>, ...) -> Result<CreateGuard, &'static str>;           // CreateGuard::pane(), publish(), Drop
fn finish_create(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, guard: &CreateGuard) -> Result<(), Value>;
fn report_existing_pane(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, pane: &Arc<Pane>) -> bool;
fn report_existing(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>);
fn queue_exit(engine: &Engine, pane: Arc<Pane>);
fn after_write(engine: &Engine, pane: &Arc<Pane>);                              // delivered = true, in_flight = None, leave the map
fn writer_loop<W: Write>(engine: &Engine, attachment_id: u64, rx: &Receiver<OutFrame>, w: &mut W, close: &dyn Fn());
fn list_items(engine: &Engine, attachment_id: u64) -> Vec<Value>;
fn send_list(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>) -> Result<(), Value>;   // list reply computed and try_sent under the output lock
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
- A reply computed before an exit is claimed must be queued before it (2a, Fable B1): `list` does it under `output`. Check
  of this child's replies: `rows`, `resync` and the final `screen` are built and queued by the updater **while it holds
  `sent`**, and the updater is the only sender of a subscribed, announced pane's exit (`Direct` claims are refused for it),
  so on the normal path their order is the updater's own order. A `snapshot` reply is queued under `sent` too, and the
  updater's exit step needs `sent`, so the exit follows it. The one gap is shutdown: `admit_bye` claims under `output`
  without `sent` (after the bounded updater wait), so a `rows`, `resync` or `screen` computed before and queued after
  `pane_exited` is possible only when the 6 s updater wait expired or on a pane not announced to the attachment (for a
  snapshot, as in A1b-1). It is behind `bye` or harmless: a client must ignore any frame for a pane after its
  `pane_exited`; the protocol doc says so (item 9).
- Test helpers already in the `session.rs` test module: `Rig` (an `Engine::new()` whose `Drop` calls `stop()`),
  `new_guard`, `published_pane` (a real PTY running `/bin/cat`), `output(id, capacity)` and `attach(engine, id,
  capacity)` (an `OutputAttachment` over a `sync_channel`), `mark_exited`, `in_flight`, `kinds(rx)` (non-blocking),
  `exit_frame`, `FailAfter(n)`. Reuse them. 2a's tests set `OutputAttachment.closing` to false through `output()`;
  nothing else constructs one.
- 2a's `claim_exit` becomes a wrapper (item 2): `claim_exit(pane, att)` calls `claim_exit_by(pane, att, ClaimBy::Direct)`,
  so 2a's tests and call sites are untouched.

## Change

### 1. Pane generation, size epoch, reader done (`src/server/session.rs`)

- `Pane` gains `generation: AtomicU64` and `size_epoch: AtomicU64` (both 0). A helper `fn feed(pane: &Pane, bytes:
  &[u8])` takes the parser lock, calls `process`, and `fetch_add(1)` on `generation` **while holding the lock**;
  `reader_loop` calls it in place of its inline `process`. Another helper `fn resize_pane(p: &Pane, rows: u16, cols:
  u16)` is the `resize` arm's body from `set_size` on: under the parser lock it calls `set_size`, then increments both
  `generation` and `size_epoch`; then (as today, after releasing the lock) it writes `p.size`. Both helpers exist so unit
  tests drive the same code the threads do.
- Every clone of screen state reads `generation`, `size_epoch` and the size from `screen.size()` under the same parser
  lock acquisition; never `p.size` (`resize` writes it after the parser lock is released). `send_snapshot` is changed to
  clone `screen.size()` rows by columns instead of reading `p.size`, so `size` on every frame is exact. A size-epoch
  change between two looks is a resize even if the final size is unchanged (80, 100, 80).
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
Some(current.id)`. (There is no `Shutdown` variant: 2a's `admit_bye` claims inline and never looks at `announced_to`.) `queue_exit` (lifecycle thread), `report_existing_pane`
and `finish_create` use `Direct` (the 2a wrapper). So the exit of a pane announced to the current attachment is reported
only by the updater (after its final rows) or by `admit_bye` after the bounded updater wait; it is never reported twice
because the first claim sets `in_flight` and `to_report` is then false for the second (Fable S1).

`fn owed_to_updater(&self, attachment_id: u64) -> bool` on `PaneState`: `announced_to == Some(attachment_id) &&
to_report(attachment_id)`. This is the derived "still to report by the updater" predicate; there is no separate flag
(decision C): the lifecycle thread's single `pane.state` acquisition that sets `status` is what makes it true (Astra B1).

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
   `announced_to = Some(attachment_id)` (in the same acquisition as the checks) and insert a `PaneSent` with
   `phase = NeedResync`. A second `subscribe` finds every live pane already announced and adds none (Fable S3: a stale
   `Some(older id)` does not block announcement).
5. Release `sent`.

`new_pane` on a subscribed attachment: lock `sent`; `finish_create_subscribed(engine, id, tx, &guard, &mut st)`:
queue `pane_created` (blocking); then, in **one** `pane.state` acquisition, `published = true` and `announced_to =
Some(id)` (even if `status` is already set: the updater will push its output and then its exit); insert a `PaneSent` with
`phase = Synced` and a **blank baseline** (hashes of blank rows at the created size, `generation` 0, `size_epoch` read
under the parser lock, cursor `(0,0)`, `cursor_visible` true, default modes) so the pane's first output is pushed as
`rows`; if the send failed, still publish (2a rule) but do not announce; release `sent`. Unsubscribed attachments call
2a's `finish_create` unchanged and have no `SentState` and no updater.

### 4. Sent state, phases, hashing

```rust
struct SentState { hasher: std::hash::RandomState, panes: BTreeMap<u32, PaneSent>, start: usize }
struct PaneSent { pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64, size: (u16, u16),
                  hashes: Vec<u64>, cursor: (u16, u16), cursor_visible: bool, modes: Modes }
enum Phase { NeedResync, ResyncSent, Synced }
```

`Modes` gains `PartialEq`. `RandomState::new()` is created once per attachment (random keys: a pane cannot craft a row
whose hash collides with the previous row's and hide a change). The `SentState` mutex is the sequencing lock: the updater
pass and the subscribed `snapshot` path take it before cloning the screen and hold it until their frames are queued, so
a frame computed from older state is never queued after one computed from newer state.

`fn row_hash(h: &RandomState, cells: &[Option<vt100::Cell>]) -> u64`: one `BuildHasher::build_hasher` per row; for each
cell feed the tuple `(contents: &str, width: u8, fg key, bg key, flag bits)` where the width is computed as `cell_data`
does, colours map to `(tag u8, r, g, b)`, flags to one byte, and a `None` cell is hashed as exactly the same tuple a blank
cell has (`("", 1, default, default, 0)`), so the blank baseline and a real blank row agree. `str`'s `Hash` appends a
terminator, which is the field separator (Fable NIT).

Phases: `NeedResync` (a `resync` must be sent), `ResyncSent` (sent; waiting for the client's `snapshot`), `Synced`
(baseline valid). **Ordinary updates are produced only in `Synced`** (Astra S2); exit handling runs in every phase.

### 5. The updater (one thread per subscribed attachment)

```rust
const UPDATE_TICK: Duration = Duration::from_millis(16);
const UPDATE_ENTRIES: usize = 8;               // half of FRAME_QUEUE
const UPDATE_BYTES: usize = 4 * 1024 * 1024;
const UPDATER_WAIT: Duration = Duration::from_secs(6);   // above the 5 s maximum write timeout
fn updater_loop(engine: Arc<Engine>, id: u64, sent: Arc<Mutex<SentState>>, permits: Arc<Permits>,
                tx: SyncSender<OutFrame>, stop: Arc<AtomicBool>)
fn updater_pass(engine: &Engine, id: u64, st: &mut SentState, tx: &SyncSender<OutFrame>, permits: &Arc<Permits>,
                stop: &AtomicBool, before_queue: &dyn Fn()) -> Duration   // returns the work time
fn next_sleep(work: Duration) -> Duration { max(UPDATE_TICK, work * 3) }
```

`updater_loop`: until `stop`: lock `sent`, `let work = updater_pass(..., &|| {})`, unlock, sleep `next_sleep(work)` in
slices of at most 4 ms, checking `stop`. **Duty cycle (decision G):** work is followed by at least three times as long a
sleep, so the updater uses at most 25% of one core per attachment however many panes change; the cost is latency, not
memory. `work` excludes time spent waiting for `sent`. `before_queue` is a test seam, called after a pane's screen clone
and before its frames are queued, with `sent` still held; production passes `&|| {}`.

`updater_pass`, per call:
1. `n = st.panes.len()`; visit order is the panes' ids ascending, rotated to begin at index `st.start % n`. After the
   pass, `st.start` = the index of the first pane whose update was **deferred** this pass, else 0, so a pane deferred in
   one tick is served first in the next (Fable S7). The stop flag is checked between panes and every 64 rows in steps
   b and c, so teardown never waits on a big screen.
2. Per pane, by phase:
   - `NeedResync` (not for a pane whose exit is owed and `reader_done`: the exit step below handles it): `admit_update` of `{"t":"resync","pane":N}` (one frame, counted against the update permits). `Sent` ->
     `ResyncSent`; `Deferred` -> stay, retry next tick.
   - `ResyncSent`: nothing (the snapshot path moves it to `Synced`).
   - `Synced`: **a.** if `permits` already holds `UPDATE_ENTRIES` entries, skip the look (counts as deferred). **b.**
     `look(pane)`: one parser-lock acquisition reading `generation`, `size_epoch`, `screen.size()`; if `generation ==
     ps.generation` the pane is idle, done; if `size_epoch != ps.size_epoch` set `NeedResync`, done (no clone); else
     clone the visible rows (`Option<vt100::Cell>`, as `send_snapshot` does), cursor, `cursor_visible`, modes, and
     release the lock. **c.** call `before_queue()`. Hash each cloned row with `row_hash`; changed rows are those whose
     hash differs from `ps.hashes`. **d.** No changed rows and cursor, `cursor_visible`, modes unchanged: record the new
     `generation` only, done. **e.** Encode the changed rows (`RowData`, the snapshot's serde form) into frames
     `{"t":"rows","pane","size":[rows,cols],"rows":[{y,cells}],"cursor","cursor_visible","modes"}`, split at `MAX_FRAME -
     65536` like the snapshot; changed cursor or modes with no changed rows is one frame with `"rows": []`. **Stop as
     soon as the encoded total passes `UPDATE_BYTES`**: drop what was built, set `NeedResync`, send nothing (case 3 of
     the three resync causes; memory never exceeds the clone plus 4 MiB). **f.** `offer_update` (below): on `Sent` the
     baseline (hashes of the sent rows, `generation`, `size`, cursor, visible, modes) is replaced; on `Deferred`
     **nothing changes** — the baseline is still what the client has, the next tick's diff is computed against it and
     supersedes this one, and there is no `resync` (decision E). A failed reservation, a full channel and a
     disconnected channel are all `Deferred`.
3. **Exit step** for the pane, after step 2, in every phase: `let (owed, done) =` under `pane.state`: `owed_to_updater(id)`
   and `reader_done`. If `status` is set and `in_flight == Some(id)` the exit was claimed by someone else (shutdown): drop
   the pane from `SentState`. If `owed && done`:
   - `phase == Synced`: ready when `ps.generation == pane.generation` (read after `reader_done`, so it is final); a deferred
     update leaves it not ready, so the exit waits for a later tick. Step e's over-budget case (rule F) has just set
     `NeedResync`, which sends the pane to the next case in the same pass.
   - `phase != Synced` (no baseline): **final screen first** (OQ1). Step 2's `resync` is skipped for such a pane. Build
     the screen from the parser (one `look`, encoded exactly as a `snapshot` answer, `size` included), stopping as soon
     as the encoded total passes `UPDATE_BYTES`: **over budget -> no screen, rule F, the pane is ready at once** (it must
     never wait, since no reservation of that size can ever succeed). Otherwise `admit_update` the screen frames as one
     entry (`data` is part 0, `more` the rest, one reservation of the encoded total, `before_queue()` called with `sent`
     held): `Deferred` leaves the exit for a later tick (nothing changed, the pane stays in its phase); `Sent` sets the
     baseline to that screen and the phase to `Synced`, and the pane is ready in the same pass.
   When ready:
   `claim_exit_by(pane, Some(id), Updater)`; then `try_send` one `OutFrame` carrying `pane_exited` with `exited:
   Some(pane)` (no permit; A1b-1 accounting), then drop the `Claim`. Failure -> `release_exit`, retry next tick.
   Success -> drop the pane from `SentState`. A claim that returns `None` because the attachment is `closing` ends the
   pass for that pane (the attachment is being torn down; the exit stays reportable to the next one).

`Permits`, `UpdatePermit`, `OutFrame` (proved in the prototype):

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
fn offer_update(baseline: &mut Baseline, next: Baseline, tx, permits, frames) -> Admit {
    let admit = admit_update(tx, permits, frames);
    if admit == Admit::Sent { *baseline = next; }
    admit
}
```

2a's `writer_loop` calls `write_entry` in place of its single `wire::write_frame` (a failure of any frame of an entry
counts as a failed write: the pane is not marked delivered). Every other `OutFrame { .. }` literal in the
file gains `more: vec![], _permit: None`. The permit is released exactly once, by `Drop`, on every path: written, a
failed `try_send`, a writer error, receiver teardown (the receiver drops its queued frames). The field is named `_permit`
because it is held only for its `Drop` (clippy `-D warnings`). Replies keep A1b-1 semantics (blocking `send`); updates
may hold at most 8 of the 16 channel entries; no stronger reply guarantee is claimed (Astra S2 of rev 1).

### 6. Snapshot in a subscribed attachment

`snapshot` on a subscribed attachment takes `sent` first, then clones as before. After **all** its `screen` frames are
queued (A1b-1's blocking sends), it records the pane's `generation`, `size_epoch`, size, row hashes (`row_hash` of the
same clone), cursor, `cursor_visible`, modes and sets `phase = Synced` — only if the pane has a `PaneSent` entry, and
only if every send succeeded. Every `screen` frame gains `size: [rows, cols]`. Unsubscribed: unchanged except `size`. A
snapshot holds `sent` for its whole duration, so every pane's updates and exit reports on that attachment wait for it
(documented in the protocol doc).

### 7. Orderly shutdown and teardown

- 2a's `orderly_shutdown_with(limit, seam)` gains a parameter and a phase: `orderly_shutdown_with(limit: Duration,
  updater_wait: Duration, seam: &dyn Fn(ShutdownPhase))` with `ShutdownPhase::WaitingUpdater` added; the public
  `orderly_shutdown()` calls it with `(CREATE_WAIT, UPDATER_WAIT, &|_| {})`. Order (2a's, with one insertion):
  `begin_stop()`, spawner barrier, `Shutdown` to the lifecycle thread, `wait_creation(limit, ..)`, the `live_count()`
  wait (existing), then **new**: wait up to `updater_wait`, polling every 20 ms and calling `seam(WaitingUpdater)` each
  poll, until no pane satisfies `owed_to_updater(current attachment id)`; then 2a's `admit_bye(limit - spent, ..)`, which
  reports every remaining exit and then `bye`; then the existing 500 ms writer wait. The updater wait is not counted in
  2a's shared 7 s budget (it is its own completion bound; it adds 6 s to the sum in 2a's worst-case table). Why the
  bound is safe: `UPDATER_WAIT` (6 s) exceeds the largest write timeout (5 s), so if the updater has not reported by then,
  either the client was evicted (the claim returns `None`: nothing to deliver) or the client is healthy and the updater
  has long finished; and the claim is atomic, so the updater's own later claim is refused (`to_report` false) and it just
  drops the pane (U16; Fable S1, Astra S3).
- `handle` teardown order, 2a's order with one insertion: `detach_output(id)` (clears `in_flight` and `announced_to`, so a
  later attachment gets the exit through the attach-time scan); then if `sub` is set, store its stop flag and join the
  updater (the updater holds a `tx` clone and only `try_send`s, so the join is prompt); then 2a's unchanged
  `release()`, `close_writer()`, `drop(tx)`, join the writer, signal `completed` (which the next attachment waits for).

### 8. Pane exit and final rows — summary of the rules the code above implements

- A pane announced to the current subscribed attachment: its exit is sent only by the updater (or, after the bounded
  wait, by 2a's `admit_bye`), after the pass delivered the pane's last output: the rows up to `reader_done`'s final
  `generation` when `Synced`, or the complete final screen when there was no baseline (OQ1). Last output precedes
  `pane_exited`.
- The only exception (decision F, the operator's): the final update (or, with no baseline, the final screen) is over
  4 MiB: `pane_exited` is sent without it and the client keeps the last screen it has. An over-budget final screen is
  never retried: it falls back at once (U22), so it cannot hold the exit back.
- **A pane in `ResyncSent` at exit.** The client has been sent `resync` and may already have sent `snapshot` for that pane.
  Two orders are possible, and both are safe. (a) The snapshot is handled first: it takes `sent`, queues all its
  `screen` frames, sets `Synced`, releases `sent`; the updater's exit step then sees a baseline and sends only any
  remaining rows, then `pane_exited`. (b) The exit step runs first: it holds `sent` while it queues the final screen as
  one entry and then `pane_exited`, and drops the pane from `SentState`; the client's `snapshot` is then answered
  `error` `pane exited` (or `unknown pane` once the pane has left the map). The client therefore may receive a `screen`
  it did not ask for, then `pane_exited`, then an `error` for its own request; it keeps the screen it has, shows the pane
  as ended, and ignores the error (the existing `snapshot` rule). The two cannot interleave: `snapshot` holds `sent` for
  its whole duration (item 6) and so does every updater pass, the final screen goes out as one channel entry, and the
  writer writes an entry's frames contiguously, so a pushed screen set is never split by a snapshot's parts and vice
  versa. A snapshot that finds no `PaneSent` entry does not set a phase (item 6), so it cannot revive a dropped pane.
- Shutdown: item 7.

### 9. Protocol doc, README, CHANGELOG

`docs/ui-protocol.md`: `subscribe`, `subscribed`, `rows`, `resync`, and the `size` field on `screen`. A "Live updates"
section: opt-in; `rows` frames apply in order; rows are absolute; every frame repeats size, cursor and modes; one update
is one unit — all its frames arrive or none, and the server may skip an update when your connection is busy (the next one
covers it); `resync` means "discard this pane's screen and send `snapshot`" and is sent only for a newly announced pane,
a size change, or an update larger than 4 MiB; ordinary updates for that pane are not sent until your `snapshot` is
answered; a `snapshot` answered with `error` `pane exited` or `unknown pane` means the pane ended meanwhile (keep the
last screen you have); at most one update per pane per 16 ms; scrolls resend every row; discard an incomplete `screen`
set when a new part 0 for the same pane arrives; a snapshot in progress delays every pane's updates and exit reports on
the connection. **Last screen:** a pane's last output arrives before its `pane_exited`: as `rows`, or, if the pane ended while a `resync` was outstanding or unsent, as one complete `screen` set (the same frames a `snapshot` answer has, sent unasked; replace the pane's screen with it). The only exception is a final update or final screen over 4 MiB: then `pane_exited` arrives without it, and the client keeps the last screen it has and shows the pane as ended. A `snapshot` you sent for a pane that has ended may be answered `error` `pane exited` or `unknown pane` after that screen: ignore it. Ignore any `rows`, `resync` or `screen` that arrives for a pane after its `pane_exited`. README one
line; CHANGELOG one entry. Protocol version stays 1 (unreleased).

## Proven in a scratch copy (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline)

On a scratch copy of t-rex with A1b-2a applied (itself proven: see that spec), the following was built and run:

| Item | Result |
|---|---|
| `OutFrame { more, _permit }`, `Permits`, `UpdatePermit`, `admit_update`, `write_entry`, `offer_update`, writer loop using `write_entry` | compiles; `cargo clippy --all-targets` shows only dead-code warnings for the not-yet-used updater consumers, which the real change removes; `_permit` is the name that avoids the unused-field warning |
| U1 `update_permits_bounded_and_released_once`, U2 `batch_admission_is_one_entry_or_nothing`, U3 `writer_writes_every_frame_of_an_entry_in_order`, U4 `deferred_update_leaves_baseline_valid` | green (lib tests 30 green with 2a's 9) |
| Mutants M-a..M-f (rows below) | each red on its named test: M-a, M-b, M-c on U1; M-d on U3; M-e on U2; M-f on U4. None compile-failed. |
| `row5.pl` and `modes.pl` with `stty -echo` before the READY marker, driven through snapshots | the integration check passes five runs in a row (0.31-0.36 s each); with `stty echo` (control) it fails on the cursor row (`[2,0]` versus `[3,0]`: the echoed newline moved the cursor) — so the echo-off line is what makes the diff in I3 and I5 stable |
| Everything else (updater, hashing, phases, subscribe, exit step, teardown, tests I1-I15 and U5-U21, mutants M-g..M-x) | **specified, not built or run.** Treat as a design the worker must make pass; the mutant table says which were run. |

Size warning for the dispatcher: production about 450 lines in `session.rs`, 21 unit tests, 15 integration tests, 5
fixtures. If Luna cannot finish it in one run, the natural cut is U/I tests 11-15 and the docs into a follow-up, not the
design.

## Tests

### Fixtures (new, mode 0700 copies like the others; none starts an env name with `T_REX_`; every one turns echo off before it prints its READY marker, so the client's later input produces no echo; a pane's cell content is then only what the fixture draws)

- `row5.pl` (proved): `$| = 1; system('stty', '-echo'); print "A\r\nR5_READY\r\n"; <STDIN>; print "\x1b[6;1HB";` then sleep forever.
- `modes.pl` (proved): same prologue with `MODES_READY`; after a line, `print "\x1b[?2004h"`; sleep forever.
- `counter.pl`: `$| = 1; stty -echo; print "CTR_READY\r\n"; <STDIN>;` then for 1..1500 **one** `printf` per value
  `"\x1b[1;1H%08d"` followed by a 2 ms `select` sleep (a split write could show an intermediate number); then
  `"\x1b[3;1HCTR_DONE"`; sleep forever.
- `final.sh`: `#!/bin/sh`, `stty -echo`, `printf 'FINAL_READY\r\n'`, `read line`, `printf 'FINAL\r\n'`, `exit 0`.
- `visible.pl`: `$| = 1; stty -echo; print "VIS_READY\r\n"; <STDIN>;` then writes 16 MiB of numbered, changing visible
  lines (64 bytes each, `\r\n`), and every 256 KiB rewrites the file named by env `MARKER_FILE` with the number of bytes
  written so far; at the end prints `DONE\r\n`, writes the text `DONE` to `MARKER_FILE`, sleeps forever.
- `exit-now.sh` already exists (2a). `full-screen.pl`, `cat.sh`, `fill.sh`, `producer.sh` unchanged.

Client helpers in `tests/pane.rs` (the A1b-1 helpers are unchanged): `subscribe()` (sends `subscribe`, returns raw
frames read until `subscribed`), `read_any(wait) -> Option<Value>` (raw next frame; a read timeout returns `None`, any
other error panics; restores the 3 s timeout), `read_pushes_for(wait)`, tests inspect frames directly, there is no client model. `Client::read` still unwraps on timeout; tests that expect silence use `read_any`
(Fable NIT). `thread_count(pid)` (Linux `/proc/<pid>/task` entries; macOS `ps -M -p <pid>` lines minus the header).

### Integration (`tests/pane.rs`)

Each waits for its fixture's READY marker in a **snapshot** before the measured change (a snapshot or a push, never a
sleep), so no test races the client.

I1. `subscribe_resyncs_existing_panes` — two live `cat.sh` panes; `subscribe` -> raw order: `subscribed` first, then
   exactly one `resync` per pane; `read_any(500 ms)` is `None` (no `rows`); snapshot each; input `go\r` to one -> a
   pushed `rows` frame for it (control).
I2. `rows_pushed_after_input` — `cat.sh`; subscribe, answer the resync with a snapshot containing `READY`; input
   `hello\r` -> a pushed `rows` frame contains `hello`; no `snapshot` sent after the first.
I3. `rows_carry_only_changed_rows` — `row5.pl`; after `R5_READY` in a snapshot, input `\r` -> the push has `y = 5` and
   no `y = 0` (row 0 is `A`, unchanged).
I4. `updates_coalesced` — `counter.pl`; after `CTR_READY`, trigger; count pushed `rows` frames for the pane until
   `CTR_DONE` is seen in a push; assert count <= elapsed_ms / 16 + 10 and count >= 5 (control: it did update).
I5. `mode_change_pushed_without_row_change` — `modes.pl`; after `MODES_READY`, `\r` -> a push with `"rows": []` and
   `modes.bracketed_paste == true`.
I6. `resize_triggers_resync_and_suppresses_rows` — after resync and snapshot, `resize` 30x100 -> a `resync`; then input
   to the pane produces no `rows` for it until a snapshot has been answered; after that snapshot, input -> `rows`
   (control). (The 80, 100, 80 interleaving is U7.)
I7. `idle_pane_pushes_nothing` — `cat.sh`; after `READY` in a snapshot, `read_any(500 ms)` is `None`; then input ->
   `rows` (control).
I8. `slow_subscriber_never_blocks_the_pane_or_the_server` — server with `T_REX_SERVE_WRITE_TIMEOUT_MS=5000`;
   `visible.pl` with env `MARKER_FILE=<tempdir>/progress`; subscribe, answer the resync with a snapshot, trigger.
   **Stop reading** for 2 s. Sample the marker's byte count at 0.5 s and at 2.0 s: the second is greater than the first
   and at least 512 KiB (the pane kept being drained although the client read nothing); server RSS under 200 MB at 2.0 s.
   **Resume reading at 2.0 s regardless of the marker**, draining with `read_any(200 ms)` until the marker reads `DONE`
   (60 s limit) and then until a pushed `rows` frame contains `DONE` (10 s limit): the client was not evicted, and no
   `resync` was received at any point (the skipped updates were superseded, not turned into recovery). The 2 s stall is
   well under the 5 s write timeout on any runner (Fable B4).
I9. `final_rows_before_pane_exited` — subscribed, `final.sh` pane; the first raw frame about it is `pane_created`;
   `FINAL_READY` appears in a push (blank baseline, no snapshot needed); input `\r` -> a push containing `FINAL`
   arrives before `pane_exited`, which arrives exactly once.
I10. `snapshot_and_pushes_never_regress` — `counter.pl` in a 200x200 pane; subscribed; the client sends back-to-back
    `snapshot`s for the whole run while reading everything; the 8-digit row-0 counter, in raw frame order across
    `screen` and `rows`, never decreases. A stress test: correct code never fails it; the mutant is caught by U10.
I11. `unsubscribed_client_gets_no_pushes` — no `subscribe`; input to `cat.sh`; `read_any(500 ms)` is `None`; then
    `snapshot` shows the input (control).
I12. `subscribe_twice_changes_nothing` — subscribe, drain the initial `resync`s, subscribe again: one `subscribed` and
    `read_any(500 ms)` is `None`; then input -> `rows` (control).
I13. `subscribed_fast_exit_reports_created_then_exited_then_bye` — subscribed; `exit-now.sh` as the only pane: raw order
    `pane_created`, `pane_exited` (exactly once), `bye`; the server exits 0. (Pre-fix this fails on `subscribe` ->
    `unknown message`, Fable NIT; the unsubscribed half is 2a's I1.)
I14. `detach_stops_the_updater_and_reattach_starts_clean` — attach A, complete a `list` request, detach, then poll the
    server's thread count every 100 ms until two consecutive readings agree (3 s limit) = `base`; attach B, `list`,
    `subscribe`, wait for `subscribed`, detach; poll up to 3 s for `thread_count == base` (fail with the last count
    otherwise; the poll is bounded, so a leaked updater fails the test instead of hanging it); reattach without
    `subscribe` -> `read_any(500 ms)` is `None`; `subscribe` -> one `resync` per live pane.
I15. `large_repaint_stays_within_the_frame_limit` — a 1000x1000 `full-screen.pl` pane; subscribe, resync, snapshot (until
    `WIDE_READY`); trigger; within 60 s either a `resync` arrives (then a snapshot contains `FILL_READY`) or pushed `rows`
    contain `FILL_READY`; every frame received is at most `MAX_FRAME` bytes. (Whether the repaint arrives as one
    oversized diff or as many affordable ones depends on the runner; the oversized case is tested exactly in U6, Astra S7.)

### Unit (`src/server/session.rs`, module `tests`; panes through `Engine` with a real PTY running `/bin/cat`; every
interleaving is an explicit call order, a hook, or a barrier; no test waits for a race to happen)

Added helpers: `feed`/`resize_pane` (production helpers) to drive panes; `synced(engine, id, pane)` building a `PaneSent`
from a real look; `drain(rx)` collecting every wire frame of every entry in writer order (`data` then `more`).

- U1 `update_permits_bounded_and_released_once` (proved) — 8 reservations succeed, the 9th is refused; the byte limit is
  exactly `UPDATE_BYTES` (a reservation of `UPDATE_BYTES - 10` then 11 is refused and leaves `entries` unchanged: a
  refused batch reserves nothing); a failed `try_send` and a dropped receiver with a frame queued both return both
  counters to 0.
- U2 `batch_admission_is_one_entry_or_nothing` (proved) — channel of 16 with 15 reply entries: a 2-frame update is `Sent`
  and the writer-order drain ends with exactly its two frames; with 16 entries it is `Deferred`, nothing of it is in the
  channel and both counters are 0; after one drain the same update is `Sent` (control).
- U3 `writer_writes_every_frame_of_an_entry_in_order` (proved) — `write_entry` of a 3-frame entry into a `Vec`, read back
  with `wire::read_frame`: three frames, in order.
- U4 `deferred_update_leaves_baseline_valid` (proved) — `offer_update` on a full channel returns `Deferred` and the
  baseline is unchanged; after a drain the same offer is `Sent` and the baseline is the new one.
- U5 `row_hasher_keyed_per_attachment` — two `SentState`s hash the same row differently (over 8 distinct rows at least one
  differs); one `SentState` hashes it the same twice; a `None` cell and a cell holding a space differ; a `None` row and a
  fresh blank row of a real screen hash the same (the blank baseline agrees with a real blank row).
- U6 `oversized_diff_becomes_resync_without_full_encode` — an in-process 1000x1000 pane, `feed` one chunk that repaints
  every cell with truecolour styles; `updater_pass` on a `Synced` baseline: phase becomes `NeedResync`, nothing is queued,
  and the instrumented count of bytes encoded never exceeded `UPDATE_BYTES` plus one row's bytes.
- U7 `resize_between_looks_forces_resync` — `Synced` baseline; `resize_pane` 80->100 then 100->80 with no pass between;
  `updater_pass`: phase `NeedResync`, nothing queued (the final size equals the baseline's, so only `size_epoch`
  detects it); control: with no resize, a `feed` produces a `rows` frame.
- U8 `resync_phases_suppress_ordinary_updates` — `NeedResync` pane whose `generation` keeps changing: one pass queues
  exactly one `resync` and the phase is `ResyncSent`; a second pass queues nothing; `feed` more, pass: still nothing;
  `record_snapshot` (the snapshot path's recording function) sets `Synced`; `feed`, pass: a `rows` frame (control).
- U9 `rotation_gives_every_pane_a_turn` — 12 announced `Synced` panes, all changed before every pass, permits that admit
  8 per pass, the channel drained between passes: after 3 passes every pane has been sent at least one update, and the
  first pane served in pass 2 is the first one deferred in pass 1.
- U10 `sequencing_lock_is_held_between_clone_and_queue` — the `before_queue` hook asserts `sent.try_lock()` fails
  (WouldBlock) while the pass is between clone and queue, and records that it ran; control: after the pass returns,
  `try_lock` succeeds.
- U11 `queue_exit_defers_only_for_the_announced_pane` — `announced_to == Some(current)`: `queue_exit` queues nothing and
  `in_flight` stays `None`; `announced_to == Some(older)` and `None`: one `pane_exited` is queued (control).
- U12 `final_rows_precede_exit_and_a_deferred_update_delays_it` — announced `Synced` pane; `feed` `FINAL`; set `status`
  and `reader_done`; with a full channel the pass defers the rows and sends no exit; after a drain the next pass queues
  `rows` (containing `FINAL`) then `pane_exited`, exactly once, and drops the pane from `SentState`.
- U13 `oversized_final_diff_reports_exit_without_rows` — as U6, then `status` and `reader_done` set: the pass queues only
  `pane_exited` (decision F), once.
- U14 `exit_without_a_baseline_sends_the_final_screen_then_the_exit` (OQ1) — phases `NeedResync` and `ResyncSent`, each
  with `FINAL` fed, `status` and `reader_done` set: the pass queues no `resync`, then one entry whose frames are `screen`
  (containing `FINAL`, `size` present), then `pane_exited`, once, in that order, and drops the pane. With a full channel the
  pass queues nothing, the phase is unchanged and no permit is held; after a drain the next pass sends screen then exit.
- U15 `shutdown_waits_for_the_updater_then_reports_once` — a pane announced to attachment 1 (channel of 16, no updater
  thread); `orderly_shutdown` on another thread (its SIGHUP ends the child); the test polls (5 s limit) until the pane is
  `owed_to_updater` and `reader_done`, then asserts `kinds(rx, 1500 ms)` is empty (the shutdown is waiting); runs one
  `updater_pass`; the thread joins; the frames are exactly `pane_exited`, `bye`.
- U16 `shutdown_bound_expiry_never_duplicates_the_exit` — same set-up with `orderly_shutdown_with(limit, 100 ms, seam)` and no pass
  during the wait: the frames are `pane_exited`, `bye`; then one `updater_pass` queues nothing and the pane leaves
  `SentState`.
- U17 `announce_when_not_announced_to_the_current_attachment` — a live pane with `announced_to == Some(1)` (a stale
  attachment): subscribing as attachment 2 announces it (phase `NeedResync`); a second subscribe announces nothing new.
- U18 `updater_sleeps_three_times_its_work` — `next_sleep(1 ms)` is 16 ms; `next_sleep(20 ms)` is 60 ms; `next_sleep(0)`
  is 16 ms.
- U19 `detach_clears_the_announcement` — after `detach_output(1)` a pane's `announced_to` (was `Some(1)`) is `None`; it is
  left alone when it was `Some(2)` (control).
- U20 `new_pane_on_a_subscribed_attachment_starts_from_a_blank_baseline` — `finish_create_subscribed` queues
  `pane_created` first; the entry exists with `Synced` and blank hashes; `feed` `hi`, pass: a `rows` frame containing
  `hi`; and with `status` already set at creation the entry is still announced.
- U21 `full_channel_defers_and_a_later_pass_sends_the_cumulative_diff` — channel of 1 holding a filler: a pass with a
  changed pane leaves phase `Synced`, baseline unchanged, nothing sent, no `resync`; two more `feed`s; after a drain one
  pass sends a single `rows` frame containing both changes; and with `permits` already holding `UPDATE_ENTRIES`
  entries, the `before_queue` hook is never called (the look was skipped).
- U22 `oversized_final_screen_still_reports_the_exit` — a `NeedResync` pane (and, second case, `ResyncSent`) whose screen
  encodes to over 4 MiB (an in-process 1000x1000 pane filled as in U6), `status` and `reader_done` set: the pass queues only
  `pane_exited` (rule F), once, in that same pass, with no permit held; control: the same pane with a small screen sends
  `screen` then `pane_exited` (U14).
- U23 `final_screen_is_queued_with_the_sequencing_lock_held` — the `before_queue` hook, called on the final-screen path,
  asserts `sent.try_lock().is_err()`; a `snapshot` run on another thread between the clone and the queueing (the hook
  blocks on a channel until the test has started it) completes only after the pass releases `sent`, and the frames in
  the channel are the pushed screen set, `pane_exited`, then the snapshot's answer `error` `pane exited`, never mixed.

Every existing test in `tests/pane.rs` (33 after 2a) and the other suites stays green unchanged.

## Mutants (each a compiling single-site change, applied once with a count check, run alone against its named test)

"Run" means executed on the scratch copy (see "Proven"); "specified" means designed to go red on the named test but not
yet executed — the worker runs them all; Claude re-runs them at verify.

| Id | Change | Named test | Status |
|---|---|---|---|
| M-a | `reserve`: no entry limit | U1 | run, red |
| M-b | `reserve`: bytes refusal does not roll `entries` back | U1 | run, red |
| M-c | `admit_update`: a failed `try_send` leaks its permit (`forget`) | U1 | run, red |
| M-d | `write_entry`: skip the `more` frames | U3 | run, red |
| M-e | `admit_update`: send only the first frame (`more: vec![]`) | U2 | run, red |
| M-f | `offer_update`: assign the baseline even when `Deferred` | U4 | run, red |
| M-g | updater: `Deferred` sets `NeedResync` | U21 | specified |
| M-h | `RandomState::new()` replaced by a fixed-key hasher | U5 | specified |
| M-i | compare the final size instead of `size_epoch` | U7 | specified |
| M-j | check the 4 MiB budget only after encoding everything | U6 | specified |
| M-k | send an over-budget diff as rows | U6 | specified |
| M-l | drop the `SentState` guard before `before_queue` | U10 | specified |
| M-m | produce updates in `ResyncSent` | U8 | specified |
| M-n | always start the pass at index 0 | U9 | specified |
| M-o | `claim_exit_by(Direct)` ignores `announced_to` | U11 | specified |
| M-p | `orderly_shutdown_with` skips the updater wait | U15 | specified |
| M-q | the exit step claims without checking `owed_to_updater` | U16 | specified |
| M-r | subscribe announces only when `announced_to.is_none()` | U17 | specified |
| M-s | `next_sleep` without the factor 3 | U18 | specified |
| M-t | teardown neither sets the stop flag nor joins | I14 | specified |
| M-u | the exit step ignores `generation == pane.generation` | U12 | specified |
| M-v | the snapshot path records the baseline but leaves the phase | U8 | specified |
| M-w | `detach_output` does not clear `announced_to` | U19 | specified |
| M-x | send every row on each change | I3 | specified |
| M-y | no 16 ms floor (sleep only `work * 3`) | I4 | specified |
| M-z | skip frames with no changed rows (cursor or modes only) | I5 | specified |
| M-aa | exit step sends `pane_exited` without the final screen when `phase != Synced` | U14 | specified |
| M-ab | an over-budget final screen is treated as `Deferred` (the exit waits forever) instead of falling back | U22 | specified |
| M-ac | the final-screen path drops the `SentState` guard before `before_queue` | U23 | specified |

## Where to cut this into two Luna runs (not split yet)

- **2b-1, plumbing and the no-baseline path** (lands green and usable alone): item 1 (`generation`, `size_epoch`,
  `reader_done`, `size` on `screen`), item 2 (`ClaimBy`), item 3 (`subscribe`, `subscribed`, announcement), the `Permits`,
  `OutFrame.more`, `write_entry`, `admit_update` pieces, item 4's `Phase` and `PaneSent` without hashes, item 5 limited to
  `NeedResync`, `ResyncSent`, the exit step and the duty cycle, item 6 (snapshot -> `Synced`), item 7, and the docs for
  those messages. Interim rule that makes it self-contained: in `Synced`, any `generation` change sets `NeedResync` (the
  client is told to `resync`, no `rows` are produced). Tests: U1-U3, U8, U11, U13 (no oversized diff yet: the over-budget
  final screen only), U14-U19, U20, U22, U23; I1, I6, I7, I11, I12, I13, I14; mutants M-a..M-e, M-m, M-o..M-s, M-v, M-w,
  M-aa..M-ac.
- **2b-2, rows**: `row_hash`, `look`, diff and encode, `offer_update` and deferral, the 4 MiB case 3, rotation, `rows`
  frames, final rows for `Synced` panes, the `rows` doc; replaces the interim line. Tests: U4-U7, U9, U10, U12, U21;
  I2-I5, I8-I10, I15; mutants M-f..M-l, M-n, M-t, M-u, M-x..M-z. Each part keeps the other's tests untouched and green.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-8; unit tests U1-U23 and helpers; 2a's `claim_exit` becomes a wrapper |
| `tests/pane.rs` | client helpers, integration tests 1-15 |
| `tests/fixtures/row5.pl` | new |
| `tests/fixtures/modes.pl` | new |
| `tests/fixtures/counter.pl` | new |
| `tests/fixtures/final.sh` | new |
| `tests/fixtures/visible.pl` | new |
| `docs/ui-protocol.md` | item 9 |
| `README.md` | item 9, one line |
| `CHANGELOG.md` | item 9, one entry |

No `Cargo.toml`, `daemon.rs`, `listen.rs` or `wire.rs` change (the knob is gone, so `daemon.rs` need not read anything).
`producer.sh`, `fill.sh`, `exit-now.sh`, `exit3.sh` and every existing test unchanged.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny
  check`, on the operator's Mac by the worker; CI covers Ubuntu and macOS.
- `#![forbid(unsafe_code)]`; no new crate; std `RandomState`; no identifier named `gen` (edition 2024 keyword).
- No print macros under `src/server/`; no input, output or cell text in any log or error.
- Lock order `SentState` -> `output` -> pane map -> one pane's state -> parser; no lock held across a send except
  `SentState` held by the connection thread across its blocking sends and by the updater across its `try_send`s; reader,
  input and lifecycle threads and the writer never take `SentState` and never wait on a client.
- An update is one `OutFrame`; there is no code path that queues part of an update. LF line endings.
- Fixtures: echo off before the READY marker; env names for fixtures never start with `T_REX_`.

## What NOT to do

- Do not push full screens; recovery is `resync` plus `snapshot`. Do not send `resync` for a full channel or a failed
  reservation (only the three listed causes).
- No partial multi-frame updates; no per-frame `try_send` loop.
- No test knob and no new env var; no `sleep` used to win a race in a test (barriers, hooks and call order only).
- No UI client, `clean_cell`, query replies, OSC handling, settings or version bump.
- No fixed-key hasher (`DefaultHasher::new()`).
- Do not edit `producer.sh`, `fill.sh`, `exit-now.sh` or `exit3.sh`; do not change A1b-2a's tests or call sites.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in
  the t-rex working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `subscribe`, `subscribed`, `rows`, `resync`, `size` on `screen`, the
  last-screen text). Readers: `src/wire.rs` (framing, unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs`
  (unchanged), `tests/pane.rs` `read_reply` (:170-179 at `96417514`; treats any non-`pane_exited` frame as the reply, which is why
  pushes are opt-in; unchanged), `snapshot()` (ignores the new `size` field), A2's client (future: subscribe, honour
  `resync`, the two snapshot errors, discard incomplete `screen` sets, keep the last screen on the F case).
- `OutFrame` producers (each gains `more: vec![], _permit: None`): `queue_json`, `send_snapshot` (two literals),
  `queue_exit`, `report_existing_pane`, `Engine::admit_bye` (`pane_exited` and `bye`, 2a), the updater (new).
  Consumer: the writer thread in `handle`, which now calls `write_entry`. Grep `OutFrame {` in `src/server/session.rs`.
- `PaneState`: new `reader_done`, `announced_to`; readers `claim_exit_by`, `owed_to_updater`, `detach_output`, the
  updater's exit step, `subscribe`. `Pane`: new `generation`, `size_epoch`; writers `feed` (reader), `resize_pane`;
  readers the updater and the subscribed snapshot.
- `claim_exit` (2a) callers: `queue_exit`, `report_existing_pane`, `finish_create`, 2a's unit tests; the wrapper keeps
  them unchanged. They receive a `Claim` (they already hold it until their send returns). The shutdown path no longer
  calls `claim_exit`: it is inside 2a's `admit_bye`, unchanged by this child.
- `writer_loop` (2a): one `wire::write_frame` call, replaced by `write_entry`; `after_write` unchanged.
- `daemon.rs` (changed by 2a: `try_begin_exit`, `begin_stop`): unchanged by this child.
- `process_request` gains a parameter: one caller (`handle`). `orderly_shutdown` public signature unchanged
  (`daemon.rs` calls it); `orderly_shutdown_with` is module-private plus test seam and gains the `updater_wait` parameter (2a's tests that call it
  with `(limit, seam)` are updated to pass `UPDATER_WAIT` in the middle).
- `handle` (2a: refuses on `begin_attachment` false, before anything of this child runs): `subscribe` and the updater start
  only after a successful attach, so a refused connection has no `SentState` and no updater.
- `Modes` gains `PartialEq`; `send_snapshot` reads `screen.size()` instead of `p.size` and adds `size`; `list_items` still
  reads `p.size`.
- Env vars: none added (the rev-2 knob is removed). `MARKER_FILE` is read only by the `visible.pl` fixture.

## Acceptance

```yaml
must:
  - id: M1
    text: A subscribed client receives, unasked, each pane's changed rows with size, cursor and modes, at most one update per pane per 16 ms and nothing for an idle pane; a client that never subscribes sees A1b-1's protocol (plus the size field).
  - id: M2
    text: An update reaches a client whole or not at all; one that cannot be queued is skipped without a resync and the next update, computed against the same baseline, covers it; a resync is sent only for a newly announced pane, a size change, or an update over 4 MiB, and ordinary updates for that pane wait for the client's snapshot.
  - id: M3
    text: A pane's final rows precede its pane_exited, which is sent exactly once, except that a single final update, or with no baseline a final screen, over 4 MiB is not sent (the program exiting at once); a pane that exits while its resync is outstanding or unsent has its complete final screen sent first; the client keeps the last screen it has and shows the pane as ended.
  - id: M4
    text: A slow or stalled subscriber never blocks a pane, the reaper or the writer, holds at most 8 update entries and 4 MiB of update data in its queue, leaks no permit, never grows server memory past 200 MB, and is still disconnected by the existing write timeout; one attachment's updater uses at most a quarter of a core.
must_not:
  - id: N1
    text: An update is queued in part (some of its frames and not others), a permit count leaks or is released twice, or a skipped update is turned into a resync or loses the baseline.   # mutants: M-a, M-b, M-c, M-e (U1, U2); M-d (U3); M-f (U4); M-g (U21)
  - id: N2
    text: A push shows older screen content after newer content was sent, hides a changed row, or an attachment's hash keys are predictable.   # mutants: M-l (U10); M-h (U5); M-x (I3)
  - id: N3
    text: Updates are sent more often than once per 16 ms per pane, for an idle pane, while a pane's resync is outstanding, or omit a cursor or mode change; the updater exceeds its duty cycle or starves high-numbered panes.   # mutants: M-y (I4); M-z (I5); M-m (U8); M-v (U8); M-s (U18); M-n (U9)
  - id: N4
    text: A resize (including 80, 100, 80) or an over-budget diff is pushed as rows instead of a resync, an over-budget diff is fully encoded before being rejected, or a frame exceeds MAX_FRAME.   # mutants: M-i (U7); M-j, M-k (U6)
  - id: N5
    text: An unsubscribed client receives pushes; pane_exited precedes the final rows it owes, is sent twice, or is lost across detach or shutdown; or detach leaves the updater running or a stale announcement behind.   # mutants: M-o (U11); M-u (U12); M-p (U15); M-q (U16); M-r (U17); M-w (U19); M-t (I14)
  - id: N6
    text: The final-screen guarantee is stated or implemented differently from decisions F and OQ1, that is a pane without a baseline exits with no final screen, an over-4-MiB final screen holds the exit back, a snapshot's parts mix with the pushed screen, or the docs promise the screen in the over-4-MiB case.   # mutants M-aa (U14), M-ab (U22), M-ac (U23); checked by U13 and the docs/ui-protocol.md text
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5, N6]
    command: by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green; unit tests U1-U23 do not compile on A1b-2a's tree (new types), every integration test except I11 fails on it (subscribe answered with unknown message) and I11 passes (control); mutants M-a..M-ac applied (count==1), each red on its named test
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the live-update code twenty-nine different ways. Each sabotage must be caught by its own test. In plain terms: an attached client now sees each pane's screen change as it happens, only the lines that changed and no more than about 60 times a second; a client that falls behind just skips a few updates and catches up on the next one, without slowing any pane or using more memory; and a pane's last output always arrives before the news that it closed (even if it closes right after you connect or resize, you get its final screen first), except when that last screen would be over 4 MiB."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the live updates are steady before the UI is built on them."
interface:
  - docs/ui-protocol.md v1 messages subscribe, subscribed, rows, resync; size on screen and rows (plus A1b-1's set)
  - env MARKER_FILE (read only by the visible.pl test fixture)
```

Pre-fix, stated precisely: on A1b-2a's tree `subscribe` is answered `unknown message`, so every integration test except
I11 fails behaviourally (I13's subscribed half fails on the `subscribe`, not on a race); I11 passes and is the opt-in
control; unit tests U1-U23 do not compile there (new types), so their red evidence is the mutants. Each mutant is caught
by its named test and not by an earlier failure.

## Definition of Done

- Items 1-9 present; fixtures and tests as listed; the 33 existing `tests/pane.rs` tests and every other suite unchanged
  and green, twice; `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git diff --stat` lists exactly the files in the Files table (no `Cargo.*`, `daemon.rs`, `listen.rs`, `wire.rs`).
- Every mutant M-a..M-ac applied alone and red on its named test (the worker reports what it ran; Claude re-runs).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in (A1b-2 rev 2 reviews; the same table is in A1b-2a)

Every finding id of both blind reviews of rev 2 appears once. "2a" = applied in the sibling spec, "2b" = applied here,
"rejected" = not applied, with the reason.

| Id | Finding (short) | Where | Disposition |
|---|---|---|---|
| Astra B1 | shutdown can bypass final updates | 2a + 2b | 2a: derived predicate `to_report`; 2b: `owed_to_updater` set in the same `pane.state` acquisition as `status`, `ClaimBy`, the bounded shutdown wait (item 7), U11, U15 |
| Astra B2 | publication can lose the last pane's exit | 2a | applied in 2a (creation barrier, publish on failure); 2b's `finish_create_subscribed` follows it (U20) |
| Astra B3 | permits do not make an update atomic | 2b | applied: one update is one `OutFrame` (`more`), admitted whole by `try_send`; U2, U3; prototyped and mutant-tested (M-d, M-e) |
| Astra B4 | `T_REX_TEST_MARKER` stripped by `pty.rs` | 2b | applied: `MARKER_FILE` |
| Astra B5 | `exit3.sh` cannot exercise a fast exit | 2a + 2b | 2a added `exit-now.sh`; 2b's test 13 uses it subscribed |
| Astra B6 | final-screen contract contradicts recovery | 2b | applied: operator decision F recorded; every text restated; OQ1 was asked and answered yes (recorded above), so the second case now sends the final screen; U13, U14, U22, U23 |
| Astra S1 | stale producer can acquire after detach | 2a | applied in 2a (claim under the `output` lock); inherited |
| Astra S2 | ordinary updates during resync | 2b | applied: phases, updates only in `Synced`; U8, M-m, M-v |
| Astra S3 | one-second shutdown wait vs a slow snapshot | 2b | applied: `UPDATER_WAIT` 6 s above the 5 s write timeout, with the argument in item 7; U15, U16; rejected: keeping 1 s |
| Astra S4 | per-pane cost limiter is not an attachment bound | 2b | applied: duty cycle `next_sleep(work) = max(16 ms, 3 x work)`, at most 25% of a core per attachment; U18 |
| Astra S5 | PTY echo defeats tests 3 and 5 | 2b | applied: fixtures turn echo off before READY; proved with a control (echo on fails); rejected: bare `\r` trigger alone (the echoed newline still moves the cursor) |
| Astra S6 | resize and sequencing interleavings nondeterministic | 2b | applied: U7 (explicit resize calls between looks) and U10 (hook with `try_lock`); the knob is removed |
| Astra S7 | tests 8 and 15 timing and masking | 2b | applied: I8 progress file and resume at 2 s; I15 accepts rows or resync and the oversized case is U6 |
| Astra S8 | I14 baselines and a stuck join | 2b | applied: completed-request baselines, stable-count polling, bounded poll, M-t fails the test instead of hanging it |
| Astra N1 | Goal cites item 6 for the race fixes | 2b | applied: the Goal names 2a for them; items are cited by their own numbers |
| Astra N2 | knob said to catch M-l | 2b | applied: no knob; mutant ids rebuilt |
| Fable B1 | stale `in_flight = Some(X)` hides an exit | 2a | applied in 2a; inherited contract |
| Fable B2 | M-m not caught by test 13 | 2a | applied in 2a (unit U5 / mutant M-e); here, I13 is a normal-path guard and says so |
| Fable B3 | M-o not caught by test 9 | 2b | applied: U15 (shutdown waits while the exit is owed) and U12; I9 is a normal-path guard |
| Fable B4 | test 8 evicts its own client | 2b | applied: reads resume at 2 s regardless of the marker, 2 s stall under the 5 s timeout |
| Fable S1 | duplicate `pane_exited` after the wait expires | 2b | applied: atomic claim, updater drops a claimed pane; U16, M-q |
| Fable S2 | unpublished forever after a failed send | 2a | applied in 2a; `finish_create_subscribed` publishes on failure |
| Fable S3 | announce only when `announced_to` is `None` | 2b | applied: `!= Some(current)`; U17, M-r; `detach_output` also clears it (U19, M-w) |
| Fable S4 | tty echo and tests 3, 5 | 2b | same as Astra S5 |
| Fable S5 | M-p not a single-site mutant | 2a | applied in 2a; the 2b mutants are all single-site |
| Fable S6 | mutant bookkeeping | 2b | applied: table rebuilt, each mutant names a deterministic test, M-a/test-8 pairing removed, M-b defined, no knob |
| Fable S7 | more than 8 panes starve high ids and force resyncs | 2b | applied: defer without resync, rotation to the first deferred pane, resync only for three causes; U9, U21, M-n, M-g |
| Fable NIT 1 | pre-fix note on test 13 | 2a + 2b | 2a: honest compile-failure column; 2b: pre-fix paragraph states 13 fails on `subscribe` |
| Fable NIT 2 | `counter.pl` `$| = 1`, one print per value | 2b | applied (fixture text) |
| Fable NIT 3 | hash separator; blank baseline uses the same function | 2b | applied (item 4, U5) |
| Fable NIT 4 | does the knob sleep count toward the limiter | 2b | moot: no knob |
| Fable NIT 5 | slow snapshot freezes updates and exits | 2b | applied: documented in the protocol doc and item 6 |
| Fable NIT 6 | `Client::read` unwraps on a 3 s timeout | 2b | applied: `read_any` |
| Fable NIT 7 | test 14: compare with the count after A's detach | 2b | applied: `base` from A's detach |
