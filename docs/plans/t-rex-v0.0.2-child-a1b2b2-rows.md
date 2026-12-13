# t-rex v0.0.2 child A1b-2b-2 — row updates (rev 4)

**Status:** DRAFT — rev 4, 2026-12-12 (Claude). Second half of the A1b-2b rev 3.3 spec after Neon's review of it (READY WITH FIXES, 4 blocking / 4 should / 4 nit) and Claude's cut into two child specs (not yet put to the operator). This child adds the row diff on top of [`t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md) (2b-1), which must land first and whose landed contract is inlined below. It replaces 2b-1's interim rule ("a changed screen means resync") with `rows` pushes. No open question for the operator; intents pending. Nothing in this child was built or run in this revision: all of it is specified, and the earlier scratch results that apply are listed under "Proven".
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — pushed `rows` updates, 16 ms coalescing, per-client row hashes, bounded update queue, slow-client recovery)
**Split from:** [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (status SPLIT; rev 3.3 history)
**Depends on:** A1b-2b-1 LANDED (on A1b-2a LANDED, on A1b-1 LIVE-VERIFIED)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` after 2b-1 lands; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"; operator decision 2026-12-12, words "go with your recommendation", on the last-screen policy (F); operator answer 2026-12-12, "Yes", on OQ1

## Goal

After this child a subscribed client sees each pane's screen changes pushed as they happen: only the rows that changed, at
most one update per pane every 16 ms, with size, cursor and terminal modes. An update is always whole: one entry in the
client's queue or not sent. A client that falls behind never slows a pane and never grows the server without bound: an
update that cannot be queued is skipped and the next one, computed against the same unchanged baseline, covers it. A
client is told to `resync` in exactly three cases: first announcement of an existing pane, a size change, and one update
larger than 4 MiB (2b-1's "any change" interim case is gone). A pane's last output reaches a subscriber before its
`pane_exited`: as `rows` when the client has a baseline, or as one complete `screen` set when it has none (2b-1); the only
case in which a last screen is lost is a final update or screen over 4 MiB (decisions F and OQ1). A client that never sends
`subscribe` is unchanged.

Out of scope: the UI client (A2), `clean_cell` and containment (B1), scroll-region optimisation (a scroll resends every
visible row), secret-state detection (C), any test-only environment knob.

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

## Contract inherited from A1b-2b-1 (landed; inlined) and A1b-2a (names this child still calls)

All in `src/server/session.rs`. Names are final; this child calls and extends them, it does not redefine them.

```rust
// 2b-1
struct Pane { .., generation: AtomicU64, size_epoch: AtomicU64 }           // generation bumps under the parser lock
fn feed(pane: &Pane, bytes: &[u8]);   fn resize_pane(p: &Pane, rows: u16, cols: u16);   // helpers used by the threads and the tests
struct PaneState { .., reader_done: bool, announced_to: Option<u64> }      // plus 2a's status, in_flight, published, delivered, reaped_at, input_stalled
enum ClaimBy { Direct, Updater };  fn claim_exit_by(&self, pane: &Pane, attachment: Option<u64>, by: ClaimBy) -> Option<Claim>;
fn owed_to_updater(&self, attachment_id: u64) -> bool                          // on PaneState
struct SentState { panes: BTreeMap<u32, PaneSent> }                          // this child adds hasher, start
struct PaneSent { pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64 }   // this child adds size, hashes, cursor, cursor_visible, modes
enum Phase { NeedResync, ResyncSent, Synced }
struct Subscription { sent: Arc<Mutex<SentState>>, permits: Arc<Permits>, stop: Arc<AtomicBool>, updater: Option<JoinHandle<()>> }
enum Seam { Frames, Claim }
fn updater_pass(engine: &Engine, id: u64, sent: &Mutex<SentState>, tx: &SyncSender<OutFrame>, permits: &Arc<Permits>,
                stop: &AtomicBool, before_queue: &dyn Fn(Seam)) -> Duration   // locks `sent` itself, timer starts after the lock
fn updater_loop(..);  fn next_sleep(work: Duration) -> Duration;               // max(16 ms, 3 x work)
consts UPDATE_TICK = 16 ms, UPDATE_ENTRIES = 8, UPDATE_BYTES = 4 MiB, UPDATER_WAIT = 6 s
struct OutFrame { data: Vec<u8>, more: Vec<Vec<u8>>, _permit: Option<UpdatePermit>, exited: Option<Arc<Pane>>, close_after: bool }
struct Permits { entries, bytes };  Permits::reserve(self: &Arc<Self>, bytes) -> Option<UpdatePermit>;  enum Admit { Sent, Deferred };
fn admit_update(tx: &SyncSender<OutFrame>, permits: &Arc<Permits>, frames: Vec<Vec<u8>>) -> Admit;   // one entry or nothing
fn write_entry(w: &mut impl Write, frame: &OutFrame) -> Result<(), wire::WireError>;
fn finish_create_subscribed(engine, id, tx, guard: &CreateGuard, st: &mut SentState) -> Result<(), Value>;
fn send_snapshot_marked(p: &Arc<Pane>, tx: &SyncSender<OutFrame>) -> Result<Mark, Value>;   // Mark { generation, size_epoch }, read in the clone's parser-lock acquisition
fn orderly_shutdown_with_wait(&self, limit: Duration, updater_wait: Duration, seam: &dyn Fn(ShutdownPhase));
```

- Interim rule of 2b-1 (this child **replaces** it): in `Synced`, a changed `generation` or `size_epoch` sets `NeedResync`.
  The 2b-1 exit step treats "`Synced` with a changed `generation`" as no baseline and sends the final screen; this child
  changes that case (item 3, step 3).
- 2b-1's step 1 of `updater_pass` (drop first): a pane with `delivered`, or with `status` set and `in_flight == Some(id)`, is
  removed from `SentState` before anything is built. This child keeps it unchanged and runs its steps after it.
- `in_flight == Some(id)` means a `pane_exited` is queued to attachment `id` and not yet written or failed. `delivered` is
  terminal. `claim_exit_by` holds the `output` lock, refuses a `closing` or non-current attachment, and sets `in_flight` and
  the `queuing` count before it releases the lock; the producer keeps the `Claim` until its send returns.
- The `snapshot` arm of `process_request` has no early `status` check (2b-1, B2): `send_snapshot_marked` decides under
  `sent`. A subscribed snapshot holds `sent` for its whole duration.
- Lock order: **`SentState` -> `output` -> pane map -> one pane's `state` -> that pane's parser**; the reader, input and
  lifecycle threads and the writer never take `SentState`.
- Test helpers already in the `session.rs` test module: `Rig`, `new_guard`, `published_pane` (a real PTY running
  `/bin/cat`), `output`, `attach`, `mark_exited`, `in_flight`, `kinds(rx)`, `exit_frame`, `FailAfter(n)`, and 2b-1's `synced`,
  `drain`. Client helpers in `tests/pane.rs` from 2b-1: `subscribe()`, `read_any(wait)`, `thread_count(pid)`.

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex (after 2b-1): `src/server/session.rs` whole file
(`updater_pass`, `PaneSent`, `send_snapshot_marked`, `finish_create_subscribed`, `admit_update`, the test module);
`src/wire.rs` `MAX_FRAME` (1 MiB); `src/server/pty.rs` `safe_environment` (strips every `T_REX_*` name; a fixture env name
must not start with `T_REX_`); `tests/pane.rs` helpers and `read_reply`; `docs/ui-protocol.md` (2b-1's Live updates
section); `vt100` 0.18.1 `screen.rs`/`cell.rs` (a `Cell` has no public constructor; a screen position is
`Option<&Cell>`; `None` is a blank cell).

## Change

### 1. Sent state grows the baseline

```rust
struct SentState { hasher: std::hash::RandomState, panes: BTreeMap<u32, PaneSent>, start: usize }
struct PaneSent { pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64, size: (u16, u16),
                  hashes: Vec<u64>, cursor: (u16, u16), cursor_visible: bool, modes: Modes }
```

`Modes` gains `PartialEq`. `RandomState::new()` is created once per attachment (random keys: a pane cannot craft a row
whose hash collides with the previous row's and hide a change).

`fn row_hash(h: &RandomState, cells: &[Option<vt100::Cell>]) -> u64`: one `BuildHasher::build_hasher` per row; for each
cell feed the tuple `(contents: &str, width: u8, fg key, bg key, flag bits)` where the width is computed as `cell_data`
does, colours map to `(tag u8, r, g, b)`, flags to one byte, and a `None` cell is hashed as exactly the same tuple a blank
cell has (`("", 1, default, default, 0)`), so the blank baseline and a real blank row agree. `str`'s `Hash` appends a
terminator, which is the field separator.

`send_snapshot_marked` additionally returns what the snapshot sent (size, the row hashes of the same clone, cursor,
`cursor_visible`, modes); the subscribed snapshot path stores all of it, with `generation` and `size_epoch`, and sets
`Synced` (as in 2b-1, only if every send succeeded and the pane has a `PaneSent`).

`finish_create_subscribed` now inserts the pane as `Synced` with a **blank baseline**: hashes of blank rows at the created
size (`row_hash` of an all-`None` row), `generation` 0, `size_epoch` read under the parser lock, cursor `(0,0)`,
`cursor_visible` true, default modes, so the pane's first output is pushed as `rows` (2b-1 inserted `Synced` without the
fields).

### 2. The look

`look(pane)`: one parser-lock acquisition reading `generation`, `size_epoch`, `screen.size()`. If `generation ==
ps.generation` the pane is idle, done. If `size_epoch != ps.size_epoch` set `NeedResync`, done (no clone). Otherwise clone
the visible rows (`Option<vt100::Cell>`, as `send_snapshot` does), cursor, `cursor_visible`, modes, and release the lock.
A size-epoch change between two looks is a resize even if the final size is unchanged (80, 100, 80).

### 3. The updater with rows

Replaces 2b-1's interim `Synced` branch and its exit-step case; everything else of 2b-1's `updater_pass` stays.

1. **Rotation.** `n = st.panes.len()`; if `n == 0` the pass returns at once (Neon N4: no `% 0`); otherwise the visit
   order is the panes' ids ascending, rotated to begin at index `st.start % n`. After the pass, `st.start` is the index of
   the first pane whose update was **deferred** this pass, else 0, so a pane deferred in one tick is served first in the
   next. The stop flag is checked between panes and every 64 rows in steps c and e, so teardown never waits on a big screen.
2. **`Synced`:** **a.** if `permits` already holds `UPDATE_ENTRIES` entries, skip the look (counts as deferred). **b.**
   `look`. **c.** call `before_queue(Seam::Frames)`. Hash each cloned row with `row_hash`; changed rows are those whose
   hash differs from `ps.hashes`. **d.** No changed rows and cursor, `cursor_visible`, modes unchanged: record the new
   `generation` only, done. **e.** Encode the changed rows (`RowData`, the snapshot's serde form) into frames
   `{"t":"rows","pane","size":[rows,cols],"rows":[{y,cells}],"cursor","cursor_visible","modes"}`, split at `MAX_FRAME -
   65536` like the snapshot; changed cursor or modes with no changed rows is one frame with `"rows": []`. **Stop as soon as
   the encoded total passes `UPDATE_BYTES`**: drop what was built, set `NeedResync`, send nothing (case 3 of the three
   resync causes; memory never exceeds the clone plus 4 MiB). **f.** `offer_update`: on `Sent` the baseline (hashes of the
   sent rows, `generation`, `size`, cursor, visible, modes) is replaced; on `Deferred` **nothing changes** (the baseline is
   still what the client has, the next tick's diff is computed against it and supersedes this one, and there is no
   `resync`). A failed reservation, a full channel and a disconnected channel are all `Deferred`.
   `NeedResync` and `ResyncSent` are as in 2b-1: **ordinary updates are produced only in `Synced`**.
3. **Exit step**, after step 2, in every phase (2b-1's, with the `Synced` case changed): if `owed && reader_done`:
   - `phase == Synced`: ready when `ps.generation == pane.generation` (read after `reader_done`, so it is final); a deferred
     update leaves it not ready, so the exit waits for a later tick. Step 2e's over-budget case has just set
     `NeedResync`, which sends the pane to the next case in the same pass.
   - `phase != Synced`: 2b-1's final screen first (OQ1), including rule F over 4 MiB.
   Ready -> `before_queue(Seam::Claim)`, `claim_exit_by(.., Updater)`, `pane_exited`, as in 2b-1.

```rust
fn offer_update(baseline: &mut Baseline, next: Baseline, tx: &SyncSender<OutFrame>, permits: &Arc<Permits>, frames: Vec<Vec<u8>>) -> Admit {
    let admit = admit_update(tx, permits, frames);
    if admit == Admit::Sent { *baseline = next; }
    admit
}
```

(`Baseline` is the group of `PaneSent` fields from `generation` on, so `offer_update` is unit-testable without a pane.)

### 4. Pane exit and final rows — the rules

- A pane announced to the current subscribed attachment: its exit is sent only by the updater (or, after 2b-1's bounded
  wait, by `admit_bye`), after the pass delivered the pane's last output: the rows up to `reader_done`'s final `generation`
  when `Synced`, or the complete final screen when there was no baseline (OQ1). Last output precedes `pane_exited`.
- The only exception (decision F): the final update (or, with no baseline, the final screen) is over 4 MiB: `pane_exited`
  is sent without it and the client keeps the last screen it has.

### 5. Protocol doc, README, CHANGELOG

`docs/ui-protocol.md`: replace 2b-1's interim line; add `rows`: rows frames apply in order; rows are absolute; every frame
repeats size, cursor and modes; one update is one unit (all its frames arrive or none) and the server may skip an update
when the connection is busy (the next one covers it); `resync` is sent only for a newly announced pane, a size change, or
an update larger than 4 MiB; at most one update per pane per 16 ms; scrolls resend every row; **last screen:** a pane's last
output arrives before its `pane_exited` as `rows`, or, if the pane ended while a `resync` was outstanding or unsent, as one
complete `screen` set; the only exception is a final update or screen over 4 MiB, when `pane_exited` arrives without it and
the client keeps the last screen it has and shows the pane as ended; ignore any `rows`, `resync` or `screen` that arrives
for a pane after its `pane_exited`. README one line; CHANGELOG one entry. Protocol version stays 1 (unreleased).

## Proven in a scratch copy (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline)

| Item | Result |
|---|---|
| `offer_update` and the deferral rule | built in an earlier revision with `admit_update`; U21's first half (a deferred offer leaves the baseline unchanged) and mutant M-f were red as named |
| `row5.pl` and `modes.pl` with `stty -echo` before the READY marker, driven through snapshots | the integration check passes five runs in a row (0.31-0.36 s each); with `stty echo` (control) it fails on the cursor row (`[2,0]` versus `[3,0]`: the echoed newline moved the cursor), so the echo-off line is what makes the diff in I3 and I5 stable |
| Everything else (hashing, look, diff, encode, rotation, exit step with rows, blank baseline, U5-U10, U12, U13, U20, U21, I1-I9, I15, mutants M-g..M-l, M-m, M-n, M-u, M-x, M-z, M-aj) | **specified, not built or run.** Treat as a design the worker must make pass. |

Size warning for the dispatcher: production about 230 lines in `session.rs`, 10 unit tests, 8 integration tests, 5 fixtures.

## Tests

### Fixtures (new, mode 0700 copies like the others; none starts an env name with `T_REX_`; every one turns echo off before it prints its READY marker, so the client's later input produces no echo; a pane's cell content is then only what the fixture draws)

- `row5.pl` (proved): `$| = 1; system('stty', '-echo'); print "A\r\nR5_READY\r\n"; <STDIN>; print "\x1b[6;1HB";` then sleep forever.
- `modes.pl` (proved): same prologue with `MODES_READY`; after a line, `print "\x1b[?2004h"`; sleep forever.
- `counter.pl`: `$| = 1; stty -echo; print "CTR_READY\r\n"; <STDIN>;` then for 1..1500 **one** `printf` per value
  `"\x1b[1;1H%08d"` followed by a 2 ms `select` sleep (a split write could show an intermediate number); then
  `"\x1b[3;1HCTR_DONE"`; sleep forever.
- `final.sh`: `#!/bin/sh`, `stty -echo`, `printf 'FINAL_READY\r\n'`, `read line`, `printf 'FINAL\r\n'`, `exit 0`.
- `visible.pl`: `$| = 1; stty -echo; print "VIS_READY\r\n"; <STDIN>;` then writes 16 MiB of numbered, changing visible
  lines (64 bytes each, `\r\n`), and every 256 KiB replaces the file named by env `MARKER_FILE` **atomically** (writes `MARKER_FILE.tmp`, then `rename`s it over
  `MARKER_FILE`, so a reader never sees a partial number; Neon S2) with the number of bytes written so far; at the end prints
  `DONE\r\n`, replaces `MARKER_FILE` the same way with the text `DONE`, sleeps forever.
- `exit-now.sh` already exists (2a). `full-screen.pl`, `cat.sh`, `fill.sh`, `producer.sh` unchanged.

Client helpers in `tests/pane.rs` (2b-1's `subscribe()` and `read_any(wait)` are reused): `read_pushes_for(wait)`; tests
inspect frames directly, there is no client model.

### Integration (`tests/pane.rs`)

Each waits for its fixture's READY marker in a **snapshot** before the measured change (a snapshot or a push, never a
sleep), so no test races the client.

- I1 `subscribed_pane_pushes_rows_only_when_it_changes` — two live `cat.sh` panes; `subscribe`, answer each resync with a
  snapshot containing `READY`; `read_any(500 ms)` is `None` (an idle pane pushes nothing); input `hello\r` to one -> a
  pushed `rows` frame for it contains `hello` and no frame mentions the other pane; no `snapshot` was sent after the first.
- I3 `rows_carry_only_changed_rows` — `row5.pl`; after `R5_READY` in a snapshot, input `\r` -> the push has `y = 5` and no
  `y = 0` (row 0 is `A`, unchanged).
- I4 `updates_coalesced` — `counter.pl`; after `CTR_READY`, trigger; count pushed `rows` frames for the pane until `CTR_DONE`
  is seen in a push; assert count <= elapsed_ms / 16 + 10 and count >= 5 (control: it did update).
- I5 `mode_change_pushed_without_row_change` — `modes.pl`; after `MODES_READY`, `\r` -> a push with `"rows": []` and
  `modes.bracketed_paste == true`.
- I6 `resize_triggers_resync_and_suppresses_rows` — after resync and snapshot, `resize` 30x100 -> a `resync`; then input to
  the pane produces no `rows` for it until a snapshot has been answered; after that snapshot, input -> `rows` (control).
- I8 `slow_subscriber_never_blocks_the_pane_or_the_server` — server with `T_REX_SERVE_WRITE_TIMEOUT_MS=5000`; `visible.pl`
  with env `MARKER_FILE=<tempdir>/progress`; subscribe, answer the resync with a snapshot, trigger. **Stop reading** for
  2 s. Sample the marker's content at 0.5 s and at 2.0 s (reads of the marker are always whole numbers or `DONE`, since it
  is replaced atomically): the second is `DONE` **or** greater than the first and at least 512 KiB (the pane kept being
  drained although the client read nothing, or it already finished); server RSS under 200 MB at 2.0 s. **Resume reading at
  2.0 s regardless of the marker**, draining with `read_any(200 ms)` until the marker reads `DONE` (60 s limit) and then
  until a pushed `rows` frame contains `DONE` (10 s limit): the client was not evicted, and no `resync` was received at any
  point (the skipped updates were superseded, not turned into recovery).
- I9 `final_rows_before_pane_exited` — subscribed, `final.sh` pane; the first raw frame about it is `pane_created`;
  `FINAL_READY` appears in a push (blank baseline, no snapshot needed); input `\r` -> a push containing `FINAL` arrives
  before `pane_exited`, which arrives exactly once.
- I15 `large_repaint_stays_within_the_frame_limit` — a 1000x1000 `full-screen.pl` pane; subscribe, resync, snapshot (until
  `WIDE_READY`); trigger; within 60 s either a `resync` arrives (then a snapshot contains `FILL_READY`) or pushed `rows`
  contain `FILL_READY`; every frame received is at most `MAX_FRAME` bytes. (Whether the repaint arrives as one oversized
  diff or as many affordable ones depends on the runner; the oversized case is tested exactly in U6.)

### Unit (`src/server/session.rs`, module `tests`; panes through `Engine` with a real PTY running `/bin/cat`; every
interleaving is an explicit call order, a hook or a barrier; no test waits for a race to happen)

- U5 `row_hasher_keyed_per_attachment` — two `SentState`s hash the same row differently (over 8 distinct rows at least one
  differs); one `SentState` hashes it the same twice; a `None` cell and a cell holding a space differ; a `None` row and a
  fresh blank row of a real screen hash the same.
- U6 `oversized_diff_becomes_resync_without_full_encode` — an in-process 1000x1000 pane, `feed` one chunk that repaints every
  cell with truecolour styles; `updater_pass` on a `Synced` baseline: phase becomes `NeedResync`, nothing is queued, and
  the instrumented count of bytes encoded never exceeded `UPDATE_BYTES` plus one row's bytes.
- U7 `resize_between_looks_forces_resync` — `Synced` baseline; `resize_pane` 80->100 then 100->80 with no pass between;
  `updater_pass`: phase `NeedResync`, nothing queued (the final size equals the baseline's, so only `size_epoch` detects
  it); control: with no resize, a `feed` produces a `rows` frame.
- U8 `resync_phases_suppress_ordinary_updates` — `NeedResync` pane whose `generation` keeps changing: one pass queues exactly
  one `resync` and the phase is `ResyncSent`; a second pass queues nothing; `feed` more, pass: still nothing; the snapshot
  path (`record_snapshot`, now with hashes) sets `Synced`; `feed`, pass: a `rows` frame (control).
- U9 `rotation_gives_every_pane_a_turn_and_an_empty_state_is_safe` — 12 announced `Synced` panes, all changed before every
  pass, permits that admit 8 per pass, the channel drained between passes: after 3 passes every pane has been sent at least
  one update, and the first pane served in pass 2 is the first one deferred in pass 1; a pass over an empty `SentState`
  returns without panicking (N4).
- U10 `the_pass_holds_the_sequencing_lock_between_clone_and_queue` — `updater_pass` is called with the `Mutex<SentState>`
  itself; the `before_queue(Seam::Frames)` hook asserts `sent.try_lock().is_err()` while the pass is between clone and
  queue, and records that it ran; control: after the pass returns, `try_lock` succeeds. A `snapshot` started on another
  thread from the hook completes only after the pass releases `sent`, and the channel holds the pass's `rows` first, then
  the snapshot's `screen`.
- U12 `final_rows_precede_exit_and_deferred_rows_delay_it` (B3) — announced `Synced` pane; `feed` `FINAL`; set `status` and
  `reader_done`; **all eight permits are held by the test and the channel has free capacity**: the pass defers the rows
  (reservation refused, not a full channel) and sends no `pane_exited`; the pane stays in `SentState`; after the permits
  are released the next pass queues `rows` (containing `FINAL`) then `pane_exited`, exactly once, and drops the pane.
- U13 `oversized_final_diff_reports_exit_without_rows` — as U6, then `status` and `reader_done` set: the same pass sets
  `NeedResync`, takes 2b-1's no-baseline path, finds the screen also over budget, and queues only `pane_exited`
  (decision F), once.
- U20 `new_pane_on_a_subscribed_attachment_starts_from_a_blank_baseline` — `finish_create_subscribed` queues `pane_created`
  first; the entry exists with `Synced` and blank hashes; `feed` `hi`, pass: a `rows` frame containing `hi`; and with
  `status` already set at creation the entry is still announced.
- U21 `a_full_channel_defers_and_a_later_pass_sends_the_cumulative_diff` — `offer_update` on a full channel returns
  `Deferred` and the baseline is unchanged; after a drain the same offer is `Sent` and the baseline is the new one. Then,
  channel of 1 holding a filler: a pass with a changed pane leaves phase `Synced`, baseline unchanged, nothing sent, no
  `resync`; two more `feed`s; after a drain one pass sends a single `rows` frame containing both changes; and with
  `permits` already holding `UPDATE_ENTRIES` entries, the `before_queue` hook is never called (the look was skipped).

Every existing test in `tests/pane.rs` and 2b-1's tests, and the other suites, stay green unchanged. 2b-1's tests that
relied on the interim rule (I1a's control, U27's last two steps) are changed in this child only where the rule changes:
I1a's control becomes "input to a snapshotted pane -> a `rows` frame" (I1), U27's `Synced` branch of the interim rule is
replaced by U8; the worker edits exactly those two assertions and reports them.

## Mutants (each a compiling single-site change, applied once with a count check, run alone against its named test)

| Id | Change | Named test | Status |
|---|---|---|---|
| M-f | `offer_update`: assign the baseline even when `Deferred` | U21 | run, red (earlier scratch) |
| M-g | updater: `Deferred` sets `NeedResync` | U21 | specified |
| M-h | `RandomState::new()` replaced by a fixed-key hasher | U5 | specified |
| M-i | compare the final size instead of `size_epoch` | U7 | specified |
| M-j | check the 4 MiB budget only after encoding everything | U6 | specified |
| M-k | send an over-budget diff as rows | U6 | specified |
| M-l | the pass drops the `SentState` guard before `before_queue(Frames)` on the rows path | U10 | specified |
| M-m | produce updates in `ResyncSent` | U8 | specified |
| M-n | always start the pass at index 0 | U9 | specified |
| M-u | the exit step ignores `generation == pane.generation` | U12 | specified |
| M-x | send every row on each change | I3 | specified |
| M-z | skip frames with no changed rows (cursor or modes only) | I5 | specified |
| M-aj | rotation without the `n == 0` guard (`start % 0`) | U9 | specified |

Neon B3: M-u is red on U12 because the rows are deferred by the **reservation** (all permits held) with channel capacity
free, so the only thing that keeps the exit back is the `generation` test. With a full channel instead, the pre-check for
`UPDATE_ENTRIES` or a failed `try_send` would also hold the exit back and the mutant would survive.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-4; unit tests U5-U10, U12, U13, U20, U21 and helpers; the interim branch of 2b-1 is replaced |
| `tests/pane.rs` | integration tests I1, I3-I6, I8, I9, I15; the I1a control assertion of 2b-1 |
| `tests/fixtures/row5.pl` | new |
| `tests/fixtures/modes.pl` | new |
| `tests/fixtures/counter.pl` | new |
| `tests/fixtures/final.sh` | new |
| `tests/fixtures/visible.pl` | new |
| `docs/ui-protocol.md` | item 5 |
| `README.md` | item 5, one line |
| `CHANGELOG.md` | item 5, one entry |

No `Cargo.toml`, `daemon.rs`, `listen.rs` or `wire.rs` change. `producer.sh`, `fill.sh`, `exit-now.sh`, `exit3.sh`, `cat.sh`
and every existing test unchanged except the two assertions named above.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny check`, on
  the operator's Mac by the worker; CI covers Ubuntu and macOS. One cargo run at a time, started with `nice -n 15`.
- `#![forbid(unsafe_code)]`; no new crate; std `RandomState`; no identifier named `gen`.
- No print macros under `src/server/`; no input, output or cell text in any log or error.
- Lock order `SentState` -> `output` -> pane map -> one pane's state -> parser; the updater pass holds `sent` across its
  `try_send`s only; reader, input and lifecycle threads and the writer never take `SentState`.
- An update is one `OutFrame`; no code path queues part of an update. LF line endings.
- Fixtures: echo off before the READY marker; env names for fixtures never start with `T_REX_`.

## What NOT to do

- Do not push full screens; recovery is `resync` plus `snapshot`. Do not send `resync` for a full channel or a failed
  reservation (only the three listed causes).
- No partial multi-frame updates; no per-frame `try_send` loop.
- No test knob and no new env var; no `sleep` used to win a race in a test.
- No UI client, `clean_cell`, query replies, OSC handling, settings or version bump.
- No fixed-key hasher (`DefaultHasher::new()`).
- Do not edit `producer.sh`, `fill.sh`, `exit-now.sh` or `exit3.sh`.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in the
  t-rex working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `rows` and the last-screen rows text; replaces 2b-1's interim line).
  Readers: `src/wire.rs` (unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs` (unchanged), `tests/pane.rs`
  `read_reply` (a non-`pane_exited` frame is the reply, which is why pushes are opt-in; unchanged), A2's client (future: apply
  `rows` in order, honour `resync`, keep the last screen on the F case).
- `PaneSent`: new fields; writers the subscribed snapshot path, `finish_create_subscribed`, the updater; readers the updater.
  `SentState`: new `hasher`, `start`.
- `send_snapshot_marked` (2b-1): returns the extra fields; one caller, the subscribed `snapshot` arm.
- `OutFrame` producers: unchanged by this child except the updater's `rows` entries (through `admit_update`).
- `updater_pass` (2b-1): its `Synced` branch and exit-step case change; its signature does not.
- Env vars: none added. `MARKER_FILE` is read only by the `visible.pl` fixture.

## Acceptance

```yaml
must:
  - id: M1
    text: "A subscribed client receives, unasked, each pane's changed rows with size, cursor and modes, at most one update per pane per 16 ms and nothing for an idle pane."
  - id: M2
    text: "An update reaches a client whole or not at all; one that cannot be queued is skipped without a resync and the next update, computed against the same baseline, covers it; a resync is sent only for a newly announced pane, a size change, or an update over 4 MiB, and ordinary updates for that pane wait for the client's snapshot."
  - id: M3
    text: "A pane's final rows precede its pane_exited, which is sent exactly once, even when the final rows were deferred; a single final update over 4 MiB is not sent (the program exiting at once) and does not hold the exit back."
  - id: M4
    text: "A slow or stalled subscriber never blocks a pane, the reaper or the writer, holds at most 8 update entries and 4 MiB of update data, leaks no permit, never grows server memory past 200 MB, and is still disconnected by the existing write timeout."
must_not:
  - id: N1
    text: "A skipped update is turned into a resync or loses the baseline, or a deferred update is stored for later."   # mutants M-f, M-g (U21)
  - id: N2
    text: "A push shows older screen content after newer content was sent, hides a changed row, or an attachment's hash keys are predictable."   # mutants M-l (U10); M-h (U5); M-x (I3)
  - id: N3
    text: "Updates are sent for an idle pane, while a pane's resync is outstanding, or omit a cursor or mode change; the updater starves high-numbered panes or panics on an empty state."   # mutants M-m (U8); M-z (I5); M-n, M-aj (U9)
  - id: N4
    text: "A resize (including 80, 100, 80) or an over-budget diff is pushed as rows instead of a resync, an over-budget diff is fully encoded before being rejected, or a frame exceeds MAX_FRAME."   # mutants M-i (U7); M-j, M-k (U6)
  - id: N5
    text: "pane_exited precedes the final rows it owes because those rows were deferred."   # mutant M-u (U12)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    command: "by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests and 2b-1's tests unchanged and green except the two named assertions; on 2b-1's tree the unit tests here do not compile (new fields) and every integration test here fails (no rows are produced, an idle control passes); mutants M-f..M-aj in the table applied (count==1), each red on its named test"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the row-update code thirteen different ways. Each sabotage must be caught by its own test. In plain terms: a client that follows a pane now sees each change as it happens, only the lines that changed and no more than about 60 times a second; a client that falls behind just skips a few updates and catches up on the next one, without slowing any pane or using more memory; and a pane's last output always arrives before the news that it closed, except when that last update would be over 4 MiB."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: "by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the live updates are steady before the UI is built on them."
interface:
  - docs/ui-protocol.md v1 message rows; size on rows (plus 2b-1's set)
  - env MARKER_FILE (read only by the visible.pl test fixture)
```

Pre-fix, stated precisely: on 2b-1's tree a changed pane produces a `resync`, never `rows`, so I1, I3, I4, I5, I8, I9 fail
behaviourally; I6 and I15 can pass (a `resync` is an accepted answer) and are controls for the resync rules; unit tests
U5-U21 here do not compile (new fields), so their red evidence is the mutants.

## Definition of Done

- Items 1-5 present; fixtures and tests as listed; every existing test and 2b-1's tests green, twice, with only the two
  named assertions changed; `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git diff --stat` lists exactly the files in the Files table.
- Every mutant M-f..M-aj in the table applied alone and red on its named test (the worker reports what it ran; Claude
  re-runs).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

In the Where column, "2b" means the rev 3.3 child that this spec and 2b-1 were cut from. The Child column says which half
carries the finding.

### Neon, review of rev 3.3 — this child's share

| Id | Finding (short) | Child | Disposition |
|---|---|---|---|
| Neon B1 | `updater_pass` took a guard from its caller | both | the pass locks inside (2b-1); here U10 and M-l use that shape |
| Neon B3 | U12 never exhausted permits, so M-u stayed green | 2b-2 | applied: U12 holds all eight permits with free channel capacity |
| Neon S2 | `visible.pl` marker written non-atomically; I8 needs `DONE` | 2b-2 | applied: temp + rename; I8 accepts `DONE` or growth to at least 512 KiB |
| Neon S3 | the cut | both | applied: this child's tests all need `rows` frames or hashes |
| Neon N4 | `st.start % n` needs an `n == 0` guard | 2b-2 | applied: item 3 step 1, U9, M-aj |

### Carried from the rev 2 reviews (Astra, Fable), this child's share

| Id | Finding (short) | Where | Disposition |
|---|---|---|---|
| Astra B1 | shutdown can bypass final updates | 2a + 2b | 2a: derived predicate `to_report`; 2b: `owed_to_updater` set in the same `pane.state` acquisition as `status`, `ClaimBy`, the bounded shutdown wait (item 7), U11, U15 |
| Astra B4 | `T_REX_TEST_MARKER` stripped by `pty.rs` | 2b | applied: `MARKER_FILE` |
| Astra B6 | final-screen contract contradicts recovery | 2b | applied: operator decision F recorded; every text restated; OQ1 was asked and answered yes (recorded above), so the second case now sends the final screen; U13, U14, U22, U23 |
| Astra S2 | ordinary updates during resync | 2b | applied: phases, updates only in `Synced`; U8, M-m, M-v |
| Astra S5 | PTY echo defeats tests 3 and 5 | 2b | applied: fixtures turn echo off before READY; proved with a control (echo on fails); rejected: bare `\r` trigger alone (the echoed newline still moves the cursor) |
| Astra S6 | resize and sequencing interleavings nondeterministic | 2b | applied: U7 (explicit resize calls between looks) and U10 (hook with `try_lock`); the knob is removed |
| Astra S7 | tests 8 and 15 timing and masking | 2b | applied: I8 progress file and resume at 2 s; I15 accepts rows or resync and the oversized case is U6 |
| Astra N2 | knob said to catch M-l | 2b | applied: no knob; mutant ids rebuilt |
| Fable B3 | M-o not caught by test 9 | 2b | applied: U15 (shutdown waits while the exit is owed) and U12; I9 is a normal-path guard |
| Fable B4 | test 8 evicts its own client | 2b | applied: reads resume at 2 s regardless of the marker, 2 s stall under the 5 s timeout |
| Fable S4 | tty echo and tests 3, 5 | 2b | same as Astra S5 |
| Fable S6 | mutant bookkeeping | 2b | applied: table rebuilt, each mutant names a deterministic test, M-a/test-8 pairing removed, M-b defined, no knob |
| Fable S7 | more than 8 panes starve high ids and force resyncs | 2b | applied: defer without resync, rotation to the first deferred pane, resync only for three causes; U9, U21, M-n, M-g |
| Fable NIT 1 | pre-fix note on test 13 | 2a + 2b | 2a: honest compile-failure column; 2b: pre-fix paragraph states 13 fails on `subscribe` |
| Fable NIT 2 | `counter.pl` `$| = 1`, one print per value | 2b | applied (fixture text) |
| Fable NIT 3 | hash separator; blank baseline uses the same function | 2b | applied (item 4, U5) |
