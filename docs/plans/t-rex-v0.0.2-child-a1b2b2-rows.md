# t-rex v0.0.2 child A1b-2b-2 — row updates (rev 5)

**Status:** DRAFT — rev 5, 2026-12-12 (Claude). Second half of the A1b-2b rev 3.3 spec after Neon's review of it, Claude's cut into two child specs (not yet put to the operator) and Fable's and Astra's reviews of rev 4. This child adds the row diff on top of [`t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md) (2b-1), which must land first and whose landed contract (rev 5, **built and tested in a scratch clone**) is inlined below. It replaces 2b-1's interim rule ("a changed screen means resync") with `rows` pushes. **One open question, inherited from 2b-1: OQ2 (how long shutdown may wait for a slow client that is still receiving; reworded in 2b-1 rev 6, 30 s proposed); not settled.** **PARKED (coordinator, 2026-12-12): this child is revised and prototyped on the landed part 1 (2b-1), after part 1 has landed; it is not revised in 2b-1's rev 6. Astra's review of rev 5 (NOT READY) is recorded below as OPEN findings only.** **Stale until then:** this file's inlined copy of 2b-1's contract and OQ2 text still say `UPDATER_WAIT` 6 s and the 500 ms writer wait; 2b-1 rev 6 replaces both with the single `SHUTDOWN_DRAIN`. Intents pending. **Nothing in this child has been built or run:** the prototype stopped after 2b-1 (the warm Mac, one cargo command at a time), so every test, mutant and code shape here is specified, not proved; the "Proven" section lists the few earlier scratch results that apply.

**STALE (rev 8, 2026-12-12):** this spec is written against rev 7's design (the per-attachment updater thread, `Permits`, `ClaimBy`, `in_flight`, `owed_to_updater`). Those no longer exist: exit reporting is one reporter per attachment ([`t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md`](t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md)), `subscribe` and `resync` are 2b-1b, the final screen is 2b-1c. The rows work (the row encoder, diff, deferral, rotation, the 4 MiB case, the blank baseline) must be re-based on the reporter before review; it is not dispatchable as written. Depends on: A1b-2b-1a, 2b-1b and 2b-1c LANDED. Astra S5 (client text for rows) stays open here.
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — pushed `rows` updates, 16 ms coalescing, per-client row hashes, bounded update queue, slow-client recovery)
**Split from:** [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (status SPLIT; rev 3.3 history)
**Depends on:** A1b-2b-1a LANDED and A1b-2b-1b LANDED (rev 7 split of the former 2b-1 into [`t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md) and [`t-rex-v0.0.2-child-a1b2b1c-final-screen.md`](t-rex-v0.0.2-child-a1b2b1c-final-screen.md); wherever this file says "2b-1" it means the two together, and its "landed contract" text is rev 5 and stale); on A1b-2a LANDED, on A1b-1 LIVE-VERIFIED. **README (rev 7, coordinator 2026-12-12): this child writes the README line for the whole live-updates feature (2b-1a and 2b-1b add none); the exception is recorded in the parent.** **Astra's S5 (rows child) stays OPEN here; 2b-1b's protocol text already keeps the displayed screen on `resync` (mark stale, keep showing until the replacement arrives).**
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` after 2b-1 lands; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"; operator decision 2026-12-12, words "go with your recommendation", on the last-screen policy (F); operator answer 2026-12-12, "Yes", on OQ1

## Goal

After this child a subscribed client sees each pane's screen changes pushed as they happen: only the rows that changed, at
most one update per pane every 16 ms, with size, cursor and terminal modes. An update is admitted whole: one entry in the
client's queue or not sent. A client that falls behind never makes a pane wait and never grows the server's update queue
past 8 entries and 4 MiB: an update that cannot be queued is skipped and the next one, computed against the same
unchanged baseline, covers it. A client is told to `resync` in exactly three cases: first announcement of an existing
pane, a size change, and one update larger than 4 MiB (2b-1's "any change" interim case is gone). A pane's last output
reaches a subscriber before its `pane_exited`: as `rows` when the client has a baseline, or as one complete `screen` set
when it has none (2b-1); a final update or screen over 4 MiB is not sent (decision F) and shutdown has the undecided case
OQ2. A client that never sends `subscribe` is unchanged.

Out of scope: the UI client (A2), `clean_cell` and containment (B1), re-using unchanged rows across a scroll (a scroll
makes every row whose text changed a changed row; rows that happen to be identical are not sent), secret-state detection
(C), any test-only environment knob.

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


## Contract inherited from A1b-2b-1 rev 5 (landed; inlined) and A1b-2a (names this child still calls)

All in `src/server/session.rs`. Names are final (they compile; see 2b-1 "Proven"); this child calls and extends them.

```rust
// 2b-1
struct Pane { .., generation: AtomicU64, size_epoch: AtomicU64 }           // generation bumps under the parser lock
fn feed(pane: &Pane, bytes: &[u8]);   fn resize_pane(p: &Pane, rows: u16, cols: u16);   fn resize_checked(p: &Pane, rows: u16, cols: u16) -> Result<(), Value>;
fn look(pane: &Pane) -> (u64, u64);                                              // (generation, size_epoch) under the parser lock
struct PaneState { .., reader_done: bool, announced_to: Option<u64> }      // plus 2a's status, in_flight, published, delivered, reaped_at, input_stalled
enum ClaimBy { Direct, Updater };  fn claim_exit_by(&self, pane: &Pane, attachment: Option<u64>, by: ClaimBy) -> Option<Claim>;   // wraps claim_exit_inner, as claim_exit_with does
fn owed_to_updater(&self, attachment_id: u64) -> bool                          // on PaneState
struct SentState { panes: BTreeMap<u32, PaneSent> }                          // Default; this child adds hasher, start
struct PaneSent { pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64 }   // this child adds size, hashes, cursor, cursor_visible, modes
impl PaneSent { fn new(pane: Arc<Pane>, phase: Phase, generation: u64, size_epoch: u64) -> Self }   // the only constructor 2b-1 uses; unchanged signature here
enum Phase { NeedResync, ResyncSent, Synced }
fn record_snapshot(ps: &mut PaneSent, mark: Mark);                               // generation, size_epoch, phase = Synced
struct Mark { generation: u64, size_epoch: u64 }
fn snapshot_stream(p: &Arc<Pane>, allow_exited: bool, emit: &mut dyn FnMut(Vec<u8>) -> Result<(), SnapErr>) -> Result<Mark, SnapErr>;   // the old send_snapshot body
fn send_snapshot_marked(p: &Arc<Pane>, tx: &SyncSender<OutFrame>) -> Result<Mark, Value>;
fn final_screen(p: &Arc<Pane>, encoded: &mut usize) -> Result<(Vec<Vec<u8>>, Mark), Over>;   // stops at the first frame that takes the total over UPDATE_BYTES
fn announce_existing(engine: &Engine, attachment_id: u64, st: &mut SentState);
fn subscribe_attachment(engine, attachment_id, tx, st: &mut SentState, between: &dyn Fn()) -> Result<(), Value>;   // announce, between(), then `subscribed`
fn finish_create_subscribed(engine, id, tx, guard: &CreateGuard, st: &mut SentState) -> Result<(), Value>;
struct Subscription { sent: Arc<Mutex<SentState>>, stop: Arc<AtomicBool>, updater: Option<JoinHandle<()>> }   // Drop stops and joins
enum Seam { Frames, Claim, Released }
fn updater_pass(engine: &Engine, id: u64, sent: &Mutex<SentState>, tx: &SyncSender<OutFrame>, permits: &Arc<Permits>,
                stop: &AtomicBool, before_queue: &dyn Fn(Seam)) -> Duration   // locks `sent` itself, timer starts after the lock
fn updater_loop(..);  fn next_sleep(work: Duration) -> Duration;               // max(16 ms, 3 x work)
consts UPDATE_TICK = 16 ms, UPDATE_ENTRIES = 8, UPDATE_BYTES = 4 MiB, UPDATER_WAIT = 6 s
struct OutFrame { data: Vec<u8>, more: Vec<Vec<u8>>, _permit: Option<UpdatePermit>, exited: Option<Arc<Pane>>, close_after: bool }
struct Permits { entries, bytes };  Permits::reserve(self: &Arc<Self>, bytes) -> Option<UpdatePermit>;  enum Admit { Sent, Deferred };
fn admit_update(tx: &SyncSender<OutFrame>, permits: &Arc<Permits>, frames: Vec<Vec<u8>>) -> Admit;   // one entry or nothing
fn write_entry(w: &mut impl Write, frame: &OutFrame) -> Result<(), wire::WireError>;
fn orderly_shutdown_with_wait(&self, limit: Duration, updater_wait: Duration, seam: &dyn Fn(ShutdownPhase));   // wait_updater's result is ignored (OQ2)
```

- 2b-1's `updater_pass` order per pane: drop first (a `delivered` pane, or `status` set with `in_flight == Some(id)`, is
  removed before anything is built); then the phase step (`NeedResync` -> a `resync` entry, `ResyncSent` -> nothing,
  `Synced` -> the interim rule); then the exit step. **This child replaces the `Synced` arm of the phase step and the
  "baseline" test of the exit step**; everything else stays.
- The exit step's failure order is `release_exit`, `Seam::Released`, then drop the `Claim` (2b-1, Astra B2); a refused claim
  with `status` set drops the pane at once.
- `in_flight == Some(id)` means a `pane_exited` is queued to attachment `id` and not yet written or failed. `delivered` is
  terminal. `claim_exit_inner` holds the `output` lock, refuses a `closing` or non-current attachment, and sets `in_flight`
  and the `queuing` count before it releases the lock; the producer keeps the `Claim` until its send returns.
- The `snapshot` arm of `process_request` has no early `status` check (2b-1, B2): `snapshot_stream` decides under the pane's
  `state`, with `sent` held for a subscribed attachment. `process_request` returns `Err(error)` and `handle` queues it
  afterwards.
- Lock order: **`SentState` -> `output` -> pane map -> one pane's `state` -> that pane's parser**; the reader, input and
  lifecycle threads and the writer never take `SentState`.
- Test helpers in the `session.rs` test module: `Rig`, `new_guard`, `published_pane` (a real PTY running `/bin/cat`),
  `output`, `attach`, `mark_exited`, `in_flight`, `kinds(rx)`, `exit_frame`, and 2b-1's `drain`, `types`, `screen_text`,
  `make_sent`, `announce`, `exit_ready`, `run_pass`, `phase_of`, `big_pane`, `snapshot_on_thread`. Client helpers in
  `tests/pane.rs` from 2b-1: `subscribe()`, `read_any(wait)`, `thread_count(pid)`.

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

`SentState` is no longer `Default`-derived (the hasher is created once per attachment, `RandomState::new()`; a pane cannot
craft a row whose hash collides with the previous row's and hide a change) — it gets `SentState::new()`, and 2b-1's
`SentState::default()` calls in tests become `SentState::new()` (**a named edit of 2b-1's tests**, below).
**`PaneSent::new(pane, phase, generation, size_epoch)` keeps its 2b-1 signature** and fills the new fields with defaults
(`size` read from the pane, `hashes` empty, cursor `(0, 0)`, visible, default modes), so 2b-1's tests that build panes
through it compile unchanged; a pane in `Synced` with empty `hashes` is treated as "every row differs" (a stale baseline).
`PaneSent::blank(pane, epoch)` builds the blank baseline of a new pane. `Modes` gains `PartialEq`.

`row_hash<H: BuildHasher>(h: &H, cells: &[Option<vt100::Cell>]) -> u64` (generic so a mutant can swap the hasher at one
site, Fable nit): one `build_hasher` per row; for each cell feed the tuple `(contents: &str, width: u8, fg key, bg key, flag
bits)` where the width is computed as `cell_data` does, colours map to `(tag u8, r, g, b)`, flags to one byte, and a `None`
cell is hashed as exactly the same tuple a blank cell has (`("", 1, default, default, 0)`), so the blank baseline and a
real blank row agree (in vt100 0.18.1 `screen.cell()` is `None` only out of bounds; an in-bounds blank is `Some` with
empty contents; both hash the same). `str`'s `Hash` appends a terminator, which is the field separator.

`snapshot_stream` additionally reports what it sent (size, the row hashes of the same clone, cursor, `cursor_visible`,
modes) in an extended `Mark`; `record_snapshot` stores all of it and sets `Synced`.

`finish_create_subscribed` now inserts the pane `Synced` with a **blank baseline**: hashes of blank rows at the created
size, `generation` 0, `size_epoch` read under the parser lock, cursor `(0,0)`, visible, default modes, so the pane's first
output is pushed as `rows`. (A size clamped at creation is not known to the client until the first `rows` frame, because
`pane_created` carries no size; one line in the protocol doc.)

### 2. The look

`look_clone(pane)`: one parser-lock acquisition reading `generation`, `size_epoch`, `screen.size()`. If `generation ==
ps.generation` the pane is idle, done. If `size_epoch != ps.size_epoch` set `NeedResync`, done (no clone). Otherwise clone
the visible rows (`Option<vt100::Cell>`), cursor, `cursor_visible`, modes, and release the lock. A size-epoch change
between two looks is a resize even if the final size is unchanged (80, 100, 80).

### 3. The updater with rows

Replaces 2b-1's interim `Synced` branch and its baseline test; the drop-first, `NeedResync`, `ResyncSent` steps and the
whole claim and send part of the exit step stay.

1. **Rotation.** `n = st.panes.len()`; if `n == 0` the pass returns at once (no `% 0`); otherwise the visit order is the
   panes' ids ascending, rotated to begin at index `st.start % n`. After the pass, `st.start` is the index of the first
   pane whose update was **deferred**, else 0. The stop flag is checked between panes and every 64 rows in steps c and e.
2. **`Synced` (only phase that produces rows):** **a.** if `permits` already holds `UPDATE_ENTRIES` entries, skip the look
   (deferred). **b.** `look_clone`. **c.** `before_queue(Seam::Frames)`; hash each cloned row with `row_hash`; changed rows
   are those whose hash differs from `ps.hashes`. **d.** No changed rows and cursor, `cursor_visible`, modes unchanged:
   record the new `generation` only, done. **e.** Encode the changed rows into frames `{"t":"rows","pane","size":[rows,cols],
   "rows":[{y,cells}],"cursor","cursor_visible","modes"}` split at `MAX_FRAME - 65536`; changed cursor or modes with no
   changed rows is one frame with `"rows": []`. **Stop as soon as the encoded total passes `UPDATE_BYTES`**: drop what was
   built, set `NeedResync`, send nothing (resync cause 3). **f.** `offer_update`: on `Sent` the baseline is replaced; on
   `Deferred` **nothing changes** and no `resync` is sent. A failed reservation, a full channel and a disconnected channel
   are all `Deferred`.
3. **The update phase ends at the first `Deferred` (Astra B3).** Once any pane's `resync`, `rows` entry or final screen was
   `Deferred` in this pass, **no later pane in the visit order starts step 2 or builds a final screen** (they would take
   the capacity the deferred pane is waiting for, and the deferred pane's turn comes first in the next pass through
   rotation, forever starved by a stream of smaller updates). Later panes still go through drop-first and through the part
   of the exit step that needs no permit: a pane with a baseline whose `generation` has caught up sends `pane_exited` at
   once. `st.start` is the first deferred pane.
4. **Exit step** (`owed && reader_done`): `phase == Synced` and `ps.generation == pane.generation` (read after
   `reader_done`) -> ready (the rows for the last output went out in step 2 of this or an earlier pass); a deferred update
   leaves it not ready. Step 2e's over-budget case has set `NeedResync`, which sends the pane to 2b-1's no-baseline path in
   the same pass (final screen, or rule F over 4 MiB). `phase != Synced` is 2b-1's path unchanged. **2b-1's third U14 case
   (`Synced` at an older `generation`) now sends the missing rows, then `pane_exited`.**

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
  wait, by `admit_bye`), after the pass delivered the pane's last output: the rows up to `reader_done`'s final
  `generation` when `Synced`, or the complete final screen when there was no baseline (OQ1).
- Exceptions: a final update or screen over 4 MiB (F), and shutdown (OQ2, open).

### 5. Protocol doc, README, CHANGELOG

`docs/ui-protocol.md`: replace 2b-1's interim line; add `rows`: rows frames apply in order; rows are absolute; every frame
repeats size, cursor and modes; one update is admitted whole (all its frames are queued together or none, and the writer
writes them contiguously) and the server may skip an update when the connection is busy (the next one covers it);
`resync` is sent only for a newly announced pane, a size change, or an update larger than 4 MiB; at most one update per
pane per 16 ms; rows that did not change are not resent, and a scroll changes every row whose text changed; **last
screen:** a pane's last output arrives before its `pane_exited` as `rows`, or, if the pane ended while a `resync` was
outstanding or unsent, as one complete `screen` set; exceptions: a final update or screen over 4 MiB (the client keeps the
last screen it has) and shutdown (pending OQ2); ignore any `rows`, `resync` or `screen` that arrives for a pane after its
`pane_exited`; a size clamped at creation is first seen in the first `rows` frame. README one line; CHANGELOG one entry.
Protocol version stays 1 (unreleased).

## Proven in a scratch clone (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline)

| Item | Result |
|---|---|
| 2b-1 (this child's base) | built and run: see that spec's "Proven" (fmt, clippy, 68 lib and 38 pane tests, 26 of 26 mutants red) |
| `offer_update` and the deferral rule | built in an earlier revision on a 2a scratch copy with `admit_update`; U21's first half and mutant M-f were red as named |
| `row5.pl` and `modes.pl` with `stty -echo` before the READY marker, driven through snapshots | the integration check passed five runs in a row (0.31-0.36 s each); with `stty echo` (control) it failed on the cursor row (`[2,0]` versus `[3,0]`) |
| Everything else here (hashing, `look_clone`, diff, encode, rotation, the stall rule, rows exit step, blank baseline, the tests and mutants below) | **specified, not built or run.** Treat as a design the worker must make pass. |

Size warning for the dispatcher: production about 250 lines in `session.rs`, 12 unit tests, 8 integration tests, 5 fixtures.

## Tests

### Fixtures (new, mode 0700 copies like the others; none starts an env name with `T_REX_`; every one turns echo off before it prints its READY marker, so the client's later input produces no echo; a pane's cell content is then only what the fixture draws)

- `row5.pl` (proved): `$| = 1; system('stty', '-echo'); print "A\r\nR5_READY\r\n"; <STDIN>; print "\x1b[6;1HB";` then sleep forever.
- `modes.pl` (proved): same prologue with `MODES_READY`; after a line, `print "\x1b[?2004h"`; sleep forever.
- `counter.pl`: `$| = 1; stty -echo; print "CTR_READY\r\n"; <STDIN>;` then for 1..1500 **one** `printf` per value
  `"\x1b[1;1H%08d"` followed by a 2 ms `select` sleep (a split write could show an intermediate number); then
  `"\x1b[3;1HCTR_DONE"`; sleep forever.
- `final.sh`: `#!/bin/sh`, `stty -echo`, `printf 'ENDING_READY\r\n'`, `read line`, `printf 'LASTWORDS\r\n'`, `exit 0` (the READY marker and the final text share no characters, so a push containing the marker can never satisfy a check for the final text; Fable S4).
- `visible.pl`: `$| = 1; stty -echo; print "VIS_READY\r\n"; <STDIN>;` then writes 16 MiB of numbered, changing visible
  lines (64 bytes each, `\r\n`), and every 256 KiB replaces the file named by env `MARKER_FILE` **atomically** (writes `MARKER_FILE.tmp`, then `rename`s it over
  `MARKER_FILE`, so a reader never sees a partial number; Neon S2) with the number of bytes written so far; at the end prints
  `DONE\r\n`, replaces `MARKER_FILE` the same way with the text `DONE`, sleeps forever.
- `exit-now.sh` already exists (2a). `full-screen.pl`, `cat.sh`, `fill.sh`, `producer.sh` unchanged.


Client helpers in `tests/pane.rs` (2b-1's `subscribe()` and `read_any(wait)` are reused): `read_pushes_for(wait)`; a
**push-tolerant snapshot reader** `snapshot_through_pushes(pane)`: sends `snapshot`, collects frames until the `last` part
of a `screen` for that pane arrives, and returns every other frame (`resync`, `rows`) separately, so a subscribed test
never trips `Client::snapshot`'s "every frame is a `screen`" assertion (Fable S3). Tests wait for their READY marker
**before** `subscribe` unless they read raw frames.

### Changes to 2b-1's tests (the complete list; nothing else of 2b-1 is edited)

| 2b-1 test | Change here | Why |
|---|---|---|
| U14 `exit_without_a_baseline_sends_the_final_screen_then_the_exit`, third case (`Synced` at an older `generation`) | now expects `rows` (containing `FINAL`) then `pane_exited`; the other cases and the control are unchanged | the rows path owns that case |
| U24 `a_pane_created_on_a_subscribed_attachment_is_announced_whole`, the `FINAL` step | now expects `rows` then `pane_exited` (blank baseline at `generation` 0) | same |
| U27 `resync_then_snapshot_then_the_interim_rule`, the step "`feed`, pass: `NeedResync`" | now expects a `rows` frame and phase `Synced`; the `resize_pane` step stays `NeedResync` | the interim rule is replaced |
| I1a control "input to a snapshotted pane -> `resync`" | now "-> a `rows` frame" (it is I1's body) | same |
| every `SentState::default()` call in 2b-1's tests | `SentState::new()` | the hasher |
| `PaneSent::new` callers | none (signature kept) | — |

Mutants of 2b-1 whose named test is changed above keep their meaning: M-af (the interim rule) goes away with the rule and
is retired here, M-v and M-ae stay red on U27 and U25.

### Integration (`tests/pane.rs`; 8 new)

Each waits for its fixture's READY marker in a **snapshot** before the measured change, so no test races the client.

- I1 `subscribed_pane_pushes_rows_only_when_it_changes` — two live `cat.sh` panes; `subscribe`, answer each resync with a
  snapshot containing `READY`; `read_any(500 ms)` is `None` (an idle pane pushes nothing); input `hello\r` to one -> a
  pushed `rows` frame for it contains `hello` and no frame mentions the other pane; no `snapshot` was sent after the
  first.
- I3 `rows_carry_only_changed_rows` — `row5.pl`; after `R5_READY` in a snapshot, input `\r` -> the push has `y = 5` and no
  `y = 0`.
- I4 `updates_coalesced` — `counter.pl`; trigger; count pushed `rows` frames for the pane until `CTR_DONE` is seen in a
  push; count <= elapsed_ms / 16 + 10 and >= 5 (control: it did update).
- I5 `mode_change_pushed_without_row_change` — `modes.pl`; `\r` -> a push with `"rows": []` and `modes.bracketed_paste ==
  true`.
- I6 `resize_triggers_resync_and_suppresses_rows` — after resync and snapshot, `resize` 30x100 -> a `resync`; then input
  produces no `rows` for the pane until a snapshot has been answered; after that snapshot, input -> `rows` (control).
- I8 `slow_subscriber_never_blocks_the_pane_or_the_server` — server with `T_REX_SERVE_WRITE_TIMEOUT_MS=5000`; `visible.pl`
  with env `MARKER_FILE=<tempdir>/progress`; subscribe, answer the resync with a snapshot, trigger. **Stop reading** for
  2 s. Sample the marker at 0.5 s and 2.0 s (a missing marker counts as 0; the marker is replaced atomically, so a read is
  a whole number or `DONE`): the second is `DONE` **or** greater than the first and at least 512 KiB (the pane kept being
  drained although the client read nothing); the server's RSS at 2.0 s is under 200 MB **for this workload** (one pane,
  this fixture), measured as RSS above the RSS before the trigger plus 200 MB (Astra B4: it is not a universal server
  limit, and this child makes no such claim). **Resume reading at 2.0 s regardless of the marker**, in **one loop**
  (60 s limit) that drains with `read_any(200 ms)` and records two independent facts, "a `rows` frame containing `DONE`
  was seen" and "the marker reads `DONE`", and ends when both hold (Fable S2, Astra S2: the pushed `DONE` can arrive
  before the marker is replaced). The client was not evicted, and no `resync` arrived after the first one.
- I9 `final_rows_before_pane_exited` — subscribed, `final.sh` pane; the first raw frame about it is `pane_created`;
  `ENDING_READY` appears in a push (blank baseline, no snapshot needed); input `\r` -> a push containing `LASTWORDS`
  arrives before `pane_exited`, which arrives exactly once.
- I15 `large_repaint_stays_within_the_frame_limit` — a 1000x1000 `full-screen.pl` pane; subscribe, resync; **loop up to 60
  s**: answer every `resync` with `snapshot_through_pushes`, record every `rows` frame, until `FILL_READY` has been seen in
  a snapshot or in a `rows` push (the repaint arrives in several chunks, so an early snapshot may precede it); every frame
  received is at most `MAX_FRAME` bytes. (The oversized case is tested exactly in U6.)

### Unit (`src/server/session.rs`, module `tests`; 12 new; panes through `Engine` with a real PTY running `/bin/cat`)

- U5 `row_hasher_keyed_per_attachment` — two `SentState::new()` hash the same row differently (over 8 distinct rows at least
  one differs); one hashes it the same twice; a `None` cell and a cell holding a space differ; a `None` row and a fresh
  blank row of a real screen hash the same.
- U6 `oversized_diff_becomes_resync_without_full_encode` — an in-process 1000x1000 pane, `feed` one chunk that repaints every
  cell with truecolour styles; `updater_pass` on a `Synced` baseline: phase `NeedResync`, nothing queued, and the encoder's
  returned byte count never exceeded `UPDATE_BYTES` plus one row's bytes.
- U7 `resize_between_looks_forces_resync` — `Synced` baseline; `resize_pane` 80->100 then 100->80 with no pass between; the
  pass: `NeedResync`, nothing queued; control: no resize, a `feed` produces a `rows` frame.
- U8 `resync_phases_suppress_ordinary_updates` — a `NeedResync` pane whose `generation` keeps changing: one pass queues one
  `resync`, phase `ResyncSent`; a second pass queues nothing; `feed` more, pass: still nothing; `record_snapshot` sets
  `Synced`; `feed`, pass: a `rows` frame (control).
- U9 `rotation_gives_every_pane_a_turn_and_an_empty_state_is_safe` — 12 announced `Synced` panes, all changed before every
  pass, permits that admit 8 per pass, the channel drained between passes: after 3 passes every pane has been sent at least
  one update, and the first pane served in pass 2 is the first one deferred in pass 1; a pass over an empty `SentState`
  returns without panicking.
- U10 `the_pass_holds_the_sequencing_lock_between_clone_and_queue` — the `Seam::Frames` hook asserts `sent.try_lock()` fails
  on the rows path; control: after the pass `try_lock` succeeds; a `snapshot` started on another thread from the hook has
  not finished after 150 ms and then queues its `screen` after the pass's `rows`.
- U12 `final_rows_precede_exit_and_deferred_rows_delay_it` (Neon B3, Astra S1) — announced `Synced` pane; `feed` `LAST`; set
  `status` and `reader_done`. Case 1 (byte pressure): the test holds a permit of `UPDATE_BYTES - 1` so `reserve` refuses the
  update while fewer than 8 entries are held and the channel has free capacity: the hook on `Seam::Frames` ran (the look
  was not skipped), the update was `Deferred`, no `pane_exited` was queued, the pane stays; after the permit is dropped the
  next pass queues `rows` (containing `LAST`) then `pane_exited` once. Case 2 (entry saturation): all eight entry permits
  are held: the look is skipped (the hook did not run), no exit, same recovery.
- U13 `oversized_final_diff_reports_exit_without_rows` — as U6, then `status` and `reader_done` set: the same pass sets
  `NeedResync`, takes 2b-1's no-baseline path, finds the screen also over budget, and queues only `pane_exited`, once.
- U20 `new_pane_on_a_subscribed_attachment_starts_from_a_blank_baseline` — `finish_create_subscribed` queues `pane_created`
  first; the entry is `Synced` with blank hashes; `feed` `hi`, pass: a `rows` frame containing `hi`; with `status` already
  set at creation the entry is still announced.
- U21 `a_full_channel_defers_and_a_later_pass_sends_the_cumulative_diff` — `offer_update` on a full channel returns
  `Deferred` and the baseline is unchanged; after a drain the same offer is `Sent` and the baseline is the new one. A
  channel of 1 holding a filler: a pass with a changed pane leaves `Synced`, baseline unchanged, nothing sent, no
  `resync`; two more `feed`s; after a drain one pass sends a single `rows` frame containing both changes; the permit count
  is 0 after the deferral (nothing is stored for later).
- U31 `a_deferred_update_ends_the_update_phase_and_exits_without_permits_still_go` (Astra B3) — panes A (id lowest, a
  change whose encoding exceeds the permits left), B (a small change) and C (a baseline that has caught up, `status` and
  `reader_done` set); the test holds permits so that A is refused: the pass queues no `rows` for B (B was not started),
  queues `pane_exited` for C, and `st.start` is A; after the permits are released the next pass serves A first, then B.
- U32 `idle_panes_and_cursor_only_changes_are_sent_exactly_when_they_changed` (Astra S4) — an unchanged pane (the
  `generation` moved but no cell, cursor or mode changed) queues nothing and records the new `generation`; a cursor-only
  move queues one `rows` frame with `"rows": []`; changing one row of three sends only that row (not zero, not three).

Every existing test and 2b-1's tests (apart from the table above) stay green unchanged.

## Mutants (each a compiling single-site change, applied once with a count check, run alone against its named test; none has been run for this child)

| Id | Change | Named test | Status |
|---|---|---|---|
| M-f | `offer_update`: assign the baseline even when `Deferred` | U21 | run once in an earlier scratch, red |
| M-g | updater: `Deferred` sets `NeedResync` | U21 | specified |
| M-h | `row_hash` called with a fixed-key `BuildHasherDefault` | U5 | specified |
| M-i | compare the final size instead of `size_epoch` | U7 | specified |
| M-j | check the 4 MiB budget only after encoding everything | U6 | specified |
| M-k | an over-budget diff skips the `NeedResync` and offers the first 4 MiB of frames as `rows` (the reservation then fails on `UPDATE_BYTES`, so the observable difference is `Deferred` and no `resync`; the assertion that fails is "phase is `NeedResync`") | U6 | specified |
| M-l | the pass drops the `SentState` guard before `before_queue(Frames)` on the rows path (drop and re-lock after the hook) | U10 | specified |
| M-m | produce updates in `ResyncSent` | U8 | specified |
| M-n | always start the pass at index 0 | U9 | specified |
| M-u | the exit step ignores `generation == pane.generation` | U12 | specified |
| M-x | the diff treats every row as changed (all rows sent on each change) | I3 | specified |
| M-z | skip frames with no changed rows (cursor or modes only) | I5 | specified |
| M-aj | rotation without the `n == 0` guard | U9 | specified |
| M-an | the update phase does not end at the first `Deferred` (Astra B3 undone) | U31 | specified |
| M-ao | the diff omits the last changed row | U32 | specified |
| M-ap | a cursor-only move is not sent | U32 | specified |
| M-aq | an unchanged pane whose `generation` moved sends a `rows` frame with no rows | U32 | specified |
| M-ar | a `Deferred` update is kept in a pending list and sent later | U21 | specified |

18 mutants (2b-1's M-af is retired with the interim rule). M-x is caught by I3 as stated: "every row is sent" shows as a
push with `y = 0`; "a changed row is missed" is M-ao on U32.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-4; unit tests U5-U10, U12, U13, U20, U21, U31, U32 and helpers; the interim branch of 2b-1 is replaced; the named edits to 2b-1's tests U14 (case 3), U24, U27 and every `SentState::default()` |
| `tests/pane.rs` | integration tests I1, I3-I6, I8, I9, I15 and `snapshot_through_pushes`; the I1a control assertion of 2b-1 |
| `tests/fixtures/row5.pl` | new |
| `tests/fixtures/modes.pl` | new |
| `tests/fixtures/counter.pl` | new |
| `tests/fixtures/final.sh` | new |
| `tests/fixtures/visible.pl` | new |
| `docs/ui-protocol.md` | item 5 |
| `README.md` | item 5, one line |
| `CHANGELOG.md` | item 5, one entry |

No `Cargo.toml`, `daemon.rs`, `listen.rs` or `wire.rs` change. `producer.sh`, `fill.sh`, `exit-now.sh`, `exit3.sh`, `cat.sh` and
every existing test unchanged except the edits named in the table above.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny check`, on
  the operator's Mac by the worker; CI covers Ubuntu and macOS. One cargo run at a time, started with `nice -n 15` and
  `-j 2`.
- `#![forbid(unsafe_code)]`; no new crate; std `RandomState`; no identifier named `gen`.
- No print macros under `src/server/`; no input, output or cell text in any log or error.
- Lock order `SentState` -> `output` -> pane map -> one pane's state -> parser; the updater pass holds `sent` across its
  `try_send`s only; reader, input and lifecycle threads and the writer never take `SentState`.
- An update is one `OutFrame`; no code path queues part of an update. LF line endings.
- Fixtures: echo off before the READY marker; env names for fixtures never start with `T_REX_`.
- Build a `PaneSent` through `PaneSent::new` or `PaneSent::blank` only.

## What NOT to do

- Do not push full screens during normal operation; recovery is `resync` plus `snapshot`. The one push of a full screen is
  2b-1's final screen at exit (a pane without a baseline) and it stays. Do not send `resync` for a full channel or a failed
  reservation (only the three listed causes).
- No partial multi-frame updates; no per-frame `try_send` loop; nothing stored for a deferred update.
- No test knob and no new env var; no `sleep` used to win a race in a test (hooks, barriers and call order; a short wait is
  allowed only to show that something has not happened yet, with a positive control).
- No UI client, `clean_cell`, query replies, OSC handling, settings or version bump.
- No fixed-key hasher (`DefaultHasher::new()`).
- Do not decide OQ2.
- Do not edit `producer.sh`, `fill.sh`, `exit-now.sh` or `exit3.sh`.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in the
  t-rex working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `rows` and the last-screen rows text; replaces 2b-1's interim line).
  Readers: `src/wire.rs` (unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs` (unchanged), `tests/pane.rs`
  `read_reply` (unchanged; pushes are opt-in) and `Client::snapshot` (asserts every non-exit frame is a `screen`: the new
  `snapshot_through_pushes` is used by subscribed tests that can see pushes), A2's client (future).
- `PaneSent`: new fields; writers `record_snapshot`, `finish_create_subscribed`, the updater; reader the updater. `SentState`:
  new `hasher`, `start`; constructor `new()` replaces `default()` (readers: 2b-1's tests, `start_subscription`).
- `snapshot_stream` / `Mark`: returns the extra fields; callers `send_snapshot_marked` and `final_screen`.
- `OutFrame` producers: unchanged except the updater's `rows` entries (through `admit_update`).
- `updater_pass` (2b-1): its `Synced` arm and baseline test change; its signature does not.
- Env vars: none added. `MARKER_FILE` is read only by the `visible.pl` fixture.

## Acceptance

```yaml
must:
  - id: M1
    text: "A subscribed client receives, unasked, each pane's changed rows with size, cursor and modes, at most one update per pane per 16 ms and nothing for an idle pane."
  - id: M2
    text: "An update is admitted to the client's queue whole or not at all; one that cannot be queued is skipped without a resync and the next update, computed against the same baseline, covers it; a resync is sent only for a newly announced pane, a size change, or an update over 4 MiB, and ordinary updates for that pane wait for the client's snapshot."
  - id: M3
    text: "A pane's final rows precede its pane_exited, which is sent exactly once, even when the final rows were deferred; a single final update over 4 MiB is not sent (decision F) and does not hold the exit back; shutdown has the case the operator has not decided (OQ2)."
  - id: M4
    text: "While a subscriber stops reading, its pane keeps being drained (I8, one pane of the visible.pl fixture), the update queue holds at most 8 entries and 4 MiB with no permit leaked, a deferred update is not stored, and when one pane's update is deferred no later pane takes the capacity it waits for (U31); in I8's workload the server's memory stays within 200 MB above its starting size."
must_not:
  - id: N1
    text: "A skipped update is turned into a resync or loses the baseline, or a deferred update is stored for later."   # mutants M-f, M-g, M-ar (U21)
  - id: N2
    text: "A push shows older screen content after newer content was sent, hides a changed row, omits a cursor-only change, or an attachment's hash keys are predictable."   # mutants M-l (U10); M-h (U5); M-x (I3); M-ao, M-ap (U32)
  - id: N3
    text: "Updates are sent for an idle pane or while a pane's resync is outstanding, or omit a mode change; the updater starves a deferred or high-numbered pane or panics on an empty state."   # mutants M-aq (U32); M-m (U8); M-z (I5); M-n, M-aj (U9); M-an (U31)
  - id: N4
    text: "A resize (including 80, 100, 80) or an over-budget diff is pushed as rows instead of a resync, an over-budget diff is fully encoded before being rejected, or a frame exceeds MAX_FRAME."   # mutants M-i (U7); M-j, M-k (U6)
  - id: N5
    text: "pane_exited precedes the final rows it owes because those rows were deferred."   # mutant M-u (U12)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    command: "by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests and 2b-1's tests unchanged and green except the edits listed in the table; on 2b-1's tree the unit tests here do not compile (new fields) and the integration tests I1, I3, I4, I5, I8, I9 and I6 (its rows control) fail because no rows are produced, while I15 can pass (a resync followed by a snapshot is an accepted answer) and is a compatibility control; the eighteen mutants in the table applied (count==1), each red on its named test"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the row-update code eighteen different ways. Each sabotage must be caught by its own test. In plain terms: a client that follows a pane now sees each change as it happens, only the lines that changed and no more than about 60 times a second; a client that falls behind just skips a few updates and catches up on the next one, and one stuck update does not let later panes starve it; and a pane's last output arrives before the news that it closed, except when that last update would be over 4 MiB (and until you answer the shutdown question, when the server is stopping and a client is slow)."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    command: "by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the live updates are steady before the UI is built on them."
interface:
  - docs/ui-protocol.md v1 message rows; size on rows (plus 2b-1's set)
  - env MARKER_FILE (read only by the visible.pl test fixture)
```

Pre-fix, stated precisely: on 2b-1's tree a changed pane produces a `resync`, never `rows`, so I1, I3, I4, I5, I8 and I9 fail
behaviourally and so does I6 (its control expects `rows` after the recovery snapshot); I15 can pass and is a compatibility
control; unit tests U5-U32 here do not compile (new fields), so their red evidence is the mutants.

## Definition of Done

- Items 1-5 present; fixtures and tests as listed; every existing test and 2b-1's tests green, twice, with only the edits in
  the table changed; `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git status --short` lists exactly the files in the Files table, **including the five new untracked fixtures** (a plain
  `git diff --stat` does not show them; the worker lists untracked files too).
- Every mutant in the table applied alone and red on its named test (the worker reports what it ran; Claude re-runs).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

In the Where column, "2b" means the rev 3.3 child that this spec and 2b-1 were cut from. The Child column says which half
carries the finding.

### Fable and Astra, reviews of rev 4 (2b-2 part) — applied in rev 5, specified only

| Id | Finding (short) | Child | Disposition |
|---|---|---|---|
| Fable B1 / Astra B1 | the list of 2b-1 tests that change is incomplete | 2b-2 | applied: the table "Changes to 2b-1's tests" (U14 case 3, U24, U27 step, I1a control, `SentState::new`) |
| Astra B2 | "no full screens" contradicts the final screen | 2b-2 | applied: What NOT to do |
| Astra B3 | byte-pressure starvation under rotation | 2b-2 | applied: item 3 step 3, U31, M-an |
| Astra B4 | 200 MB is not a universal limit | 2b-2 | applied: scoped to I8's workload, measured as an increase; M4 reworded |
| Astra S1 | U12 did not exercise a refused reservation | 2b-2 | applied: two cases (byte pressure with the look running, entry saturation with the look skipped) |
| Astra S2 / Fable S2 | I8 consumed its own completion evidence | 2b-2 | applied: one loop, two independent facts, missing marker is 0 |
| Astra S3 / Fable S3 | I15 single-shot | 2b-2 | applied: loop with `snapshot_through_pushes` |
| Astra S4 | mutants did not establish the stated protections | 2b-2 | applied: U32 with M-ao, M-ap, M-aq; M-ar; M-k's mechanism stated |
| Astra S5 / Fable S5 | pre-fix statement wrong for I6 and I15 | 2b-2 | applied |
| Astra N1 | "scrolls resend every row" | 2b-2 | applied: rows that did not change are not resent |
| Astra N2 | `git diff --stat` omits untracked fixtures | 2b-2 | applied: Definition of Done |
| Fable S1 | "Do not push full screens" | 2b-2 | applied |
| Fable S4 | I9 could pass on its READY marker | 2b-2 | applied: `ENDING_READY` and `LASTWORDS` |
| Fable S6 | M4 claimed more than tested | 2b-2 | applied: M4 and the intent say what I8, U21 and U31 show |
| Fable nits | U12 wording; M-h single site; cited ids; `None` cell; size clamp | 2b-2 | applied |

### Astra, review of rev 5 (2b-2 part: 4 blocking, 5 should, 3 nit) — OPEN, not applied

Recorded on 2026-12-12 from Astra's review of rev 5 (NOT READY). Nothing below is applied: this child is revised and
prototyped on the landed part 1.

| Id | Finding (short) | Child | Disposition |
|---|---|---|---|
| Astra B1 | a caught-up pane's exit can starve under rotation: a low-id pane that keeps changing wins every one-slot pass, the high-id pane's failed exit admission resets rotation, and the live pane keeps the daemon up | 2b-2 | OPEN |
| Astra B2 | a deferred pane's priority is saved as an index and moves to another pane when the map changes (U9, U31 do not remove a lower-id pane during the deferring pass) | 2b-2 | OPEN |
| Astra B3 | I15 cannot reach its completion marker: `full-screen.pl` prints `WIDE_READY`, blocks on stdin, and the landed `tests/pane.rs:505-514` sends `refill\r`; I15 never does | 2b-2 | OPEN |
| Astra B4 | snapshot hashing has no path to the attachment's `RandomState`: `snapshot_stream`, `send_snapshot_marked`, `final_screen` and `PaneSent::blank` take no hasher, so a cursor-only change can resend every row | 2b-2 | OPEN |
| Astra S1 | the deferred-phase stop rule leaves a later small `resync` free to consume capacity while a large update waits | 2b-2 | OPEN |
| Astra S2 | the list of 2b-1 edits is incomplete: `Mark` gains fields (U27 constructs it), the attachment key passes through inherited helpers, and `offer_update`'s `Baseline` argument has no field in the flat `PaneSent` | 2b-2 | OPEN |
| Astra S3 | mutants M-h, M-k, M-ar and the N4 frame limit do not establish their protections (U5 calls keyed hashing directly; M-k's prefix is not over a 4 MiB reservation; M-ar has no single compiling site; no mutant produces an oversized wire frame) | 2b-2 | OPEN |
| Astra S4 | I8 can pass without backpressure if `DONE` is reached before the first sample and the changes coalesce into updates that fit the socket buffers | 2b-2 | OPEN |
| Astra S5 | `resync` recovery conflicts with decision F: the client discards its screen on `resync`, then an oversized final screen cannot be sent, so "keep the last screen" has nothing to keep (fix: invalidate the baseline, keep the displayed screen until a complete replacement arrives) | 2b-1 + 2b-2 | OPEN (decision F wording and protocol doc, both children) |
| Astra N1 | I9's `ENDING_READY` and `LASTWORDS` share characters; the full strings are distinct, which is enough | 2b-2 | OPEN (no change needed) |
| Astra N2 | the opening integration rule requires a READY snapshot per test but I9 exercises a new pane with none | 2b-2 | OPEN (state the exception) |
| Astra N3 | the intent promises each screen change as it happens; coalescing can suppress intermediate changes (say "the latest visible state at each update") | 2b-2 | OPEN |

### Neon, review of rev 3.3 — this child's share

| Id | Finding (short) | Child | Disposition |
|---|---|---|---|
| Neon B1 | `updater_pass` took a guard from its caller | both | the pass locks inside (2b-1); U10 and M-l use that shape |
| Neon B3 | U12 never exhausted permits | 2b-2 | applied; refined by Astra S1 |
| Neon S2 | `visible.pl` marker written non-atomically; I8 needs `DONE` | 2b-2 | applied: temp + rename; I8 accepts `DONE` or growth to at least 512 KiB |
| Neon S3 | the cut | both | this child's tests all need `rows` frames or hashes |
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

