# t-rex v0.0.2 child A1b-2 — live screen updates

**Status:** SPLIT — 2026-12-12 into [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md) (A1b-2a: exit ownership and publication, races that exist today, no protocol change) and [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (A1b-2b: live updates, rev 3, built on 2a); this rev 2 text is kept as history only and is not dispatched
**Split note (2026-12-12):** both blind reviews of rev 2 returned NOT READY; the findings are folded into the two child specs, each with a table covering every finding id; do not dispatch from this file.
**Intent approval words:** "approved and aslo wait for Neon review of rev 2" (E1, E2), 2026-12-12
**Intent approved:** operator, 2026-12-12
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — pushed `rows` updates, 16 ms
coalescing, per-client row hashes, per-client updater, bounded update queue, slow-client recovery)
**Split from:** [`t-rex-v0.0.2-child-a1b-pty-server.md`](t-rex-v0.0.2-child-a1b-pty-server.md) rev 1 ("Updates" and
"Slow and absent clients"; two deliberate changes below)
**Depends on:** A1b-1, LIVE-VERIFIED (t-rex `04dc0a21`, fixes `d3e3ea50`, `96417514`; branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` at `96417514`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"

## Goal

Today a client sees a pane only by asking (`snapshot`). After this child, a client that sends `subscribe` gets each
pane's screen changes pushed as they happen: only the rows that changed, at most one update per pane every 16 ms, with
size, cursor and terminal modes. A client that falls behind never slows a pane or grows the server without bound: its
updates are dropped and it is told to `resync`, which it does with an ordinary `snapshot`. A pane's last output and its
exit reach a subscriber in order. A client that never sends `subscribe` keeps A1b-1's protocol (plus two A1b-1 race
fixes in item 6 that apply to every client).

Out of scope: the UI client (`t-rex attach`, A2), `clean_cell` and containment (B1), scroll-region optimisation (a
scroll resends every visible row), secret-state detection (C).

## Two deliberate changes from the A1b rev 1 sketch (both reviewers agreed they are sound)

1. **Pushes are opt-in (`subscribe`).** `tests/pane.rs` `read_reply` (:170-179) treats any frame other than
   `pane_exited` as the reply, so unsolicited pushes would break A1b-1's 31 tests. A2 subscribes.
2. **Recovery is `resync`, not a pushed full screen.** A 1000×1000 styled screen is about 97-130 MB of JSON (Fable
   prototype: 97 MB), far over any bounded update budget. The server pushes a tiny `resync`; the client answers with
   `snapshot`, which A1b-1 already paces by the client's reading.

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file.
4. Password prompts are human-only: no input byte, output byte or cell text is logged.

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex at `96417514`:
- `src/server/session.rs` whole file (1068 lines). In particular: `PaneState`/`Pane` :41-54, `OutFrame` :55-59,
  `OutputAttachment` :61-65, `Engine` :128-137, `detach_output` :205-225, `orderly_shutdown` :226-295 (an `OutFrame`
  producer: direct `pane_exited` and `bye`), `spawn` :298-336, `spawn_loop` :345-388 (`LifeMessage::Add` at :373 before
  the reply at :378), `reader_loop` :389-424, `lifecycle_loop` :433-503 (sets `status` at :487, calls `queue_exit`
  once, removes the child), `queue_exit` :520-552, `handle` :554-662 (writer :576-598, attach-time exits :599-630,
  teardown :654-661), `process_request` :663-821 (`new_pane` :690-703, `resize` :746-782 — note it writes `p.size`
  after releasing the parser lock — `snapshot` :801-818), `send_snapshot` :822-944, constants :24-26.
- `src/server/daemon.rs` :115-133 (the loop that calls `orderly_shutdown` as soon as `live_count() == 0`).
- `src/wire.rs` `MAX_FRAME` :8. `Cargo.toml` (`edition = "2024"`: `gen` is a reserved keyword — Astra NIT).
- `tests/pane.rs` helpers :141-245, `rss_kb` :261, `output_drained_while_detached` :336 (uses `producer.sh`; leave it
  alone), `snapshot_frames_never_exceed_max_frame` :495; fixtures `cat.sh` (prints `READY <pid>` then `exec cat`),
  `producer.sh` (2 MiB of NUL, `PRODUCER_DONE`, exits — **not** usable here), `full-screen.pl` (input-triggered styled
  repaint), `fill.sh`.
- `docs/ui-protocol.md`; k3d-manager `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` §2-§4.

## Change

### 1. Pane generation and size epoch (`src/server/session.rs`)

- `Pane` gains `generation: AtomicU64` and `size_epoch: AtomicU64`. The reader increments `generation` after each
  `process()` **while holding the parser lock**. `resize` increments both after `set_size`, under the parser lock.
- Every clone of screen state reads `generation`, `size_epoch` and the size from `screen.size()` under that same parser
  lock (never `p.size`, which `resize` writes later — Fable S1 / Astra S3). A size-epoch change between two looks is a
  resize even if the final size is unchanged (80→100→80).
- `PaneState` gains `reader_done: bool`, set by a drop guard in `reader_loop`, so it is set on every exit path including
  a panic in `process()` (Fable NIT).

### 2. Exit ownership: attachment ids and publication (also fixes two A1b-1 races)

`PaneState` changes (all read and written only under `pane.state`):
- `in_flight: bool` becomes `in_flight: Option<u64>` — the attachment id that owns the queued `pane_exited`.
  `detach_output(id)` clears only flags equal to `Some(id)`; a failed `try_send` clears the flag only if it still
  equals its own id. (Astra S6: today a stale producer can set the flag after detach cleared it, and the next
  attachment skips the exit.)
- New `published: bool`, false at spawn. `queue_exit` and `orderly_shutdown` skip unpublished panes (they record
  `status` only). The connection thread publishes a new pane right after queueing its `pane_created` (item 3). (Astra
  B1: today a fast-exiting child's `pane_exited` can be written before its `pane_created`.)
- New `announced_to: Option<u64>` — the subscribed attachment that announced the pane — and `exit_pending: bool`.

`queue_exit` (lifecycle thread), under `pane.state` in one acquisition after `status` is set: if not `published`, do
nothing; if `announced_to == Some(current attachment id)`, set `exit_pending = true` and return (the updater reports
it); otherwise A1b-1's path with the attachment id in `in_flight`. The lifecycle thread never takes `SentState`
(Fable B1 / Astra B3).

### 3. Subscribe and publication (`process_request`, `handle`)

- `{"t":"subscribe"}`: the connection thread locks `SentState` (creating it and starting the updater on the first
  `subscribe`), queues `{"t":"subscribed"}` (blocking send), then announces every published pane whose `status` is
  `None` and `announced_to` is `None`, under each `pane.state`: `announced_to = Some(id)`, entry in `SentState` marked
  awaiting resync. Then it releases `SentState`. A second `subscribe` queues `subscribed` and announces nothing new
  (every pane is already announced). The reply is queued before any announcement, so `subscribed` always precedes the
  first `resync` (Fable S8).
- `new_pane` success: the connection thread locks `SentState` if the attachment is subscribed, queues `pane_created`
  (blocking send), then under `pane.state`: `published = true`; if subscribed, `announced_to = Some(id)` and
  `exit_pending = status.is_some()`, and the `SentState` entry gets a **blank baseline** (hashes of blank rows at the
  created size, `generation` 0, cursor `[0,0]`, default modes) instead of awaiting resync, so the pane's first output —
  even from a command that exits at once — is pushed as `rows` (Fable NIT). If not subscribed and `status` is already
  set, it queues `pane_exited` itself with A1b-1's in-flight protocol (blocking send). Release `SentState`.
- An attachment that never subscribes has no updater and no `SentState`.

### 4. Sent state and the sequencing lock

`SentState` (per subscribed attachment, one `Mutex`): per announced pane — `generation` and `size_epoch` last sent,
row hashes (`Vec<u64>`), size, cursor, `cursor_visible`, modes, `awaiting_resync`, `resync_sent`; plus the hasher
builder `std::hash::RandomState::new()` created once per attachment (random keys: a pane cannot craft a row that
collides with the previous row's hash and hide a change).

The `SentState` mutex is the sequencing lock: the updater and the subscribed `snapshot` path take it before cloning the
screen and hold it until their frames are queued, so a frame computed from older state can never be queued after one
computed from newer state. Lock order: `SentState` → `output` → pane map → one pane's state → that pane's parser.
Reader, input and lifecycle threads and the writer never take `SentState`. No pane or map lock is held across a send.

### 5. The updater (one thread per subscribed attachment)

Every `UPDATE_TICK` (16 ms), until stopped:
1. Lock `SentState`; list announced panes.
2. Pane `awaiting_resync` and not `resync_sent`: `try_send` `{"t":"resync","pane":N}` with an update permit (item 6);
   set `resync_sent` on success; retry next tick on failure.
3. Other panes, unless skipped by the cost limiter (step 8): under the parser lock read `generation`, `size_epoch`,
   `screen.size()`; if `generation` equals the sent one, skip (an idle pane sends nothing). If `size_epoch` differs,
   mark `awaiting_resync` and skip. Else clone the visible rows (fixed-size `vt100::Cell` clones, as `send_snapshot`
   does), cursor, `cursor_visible`, modes; release the lock.
4. Hash each cloned row by feeding each cell's contents, width and attributes to the attachment's hasher (no JSON
   encoding of unchanged rows — Fable S2). Keep rows whose hash differs.
5. No changed rows and cursor, `cursor_visible`, modes unchanged → record `generation`, done.
6. Encode changed rows (`RowData`, the snapshot's serde form) into frames
   `{"t":"rows","pane","size":[rows,cols],"rows":[{y,cells}],"cursor","cursor_visible","modes"}`, split like the
   snapshot (`MAX_FRAME - 65536`). **Stop as soon as the encoded total passes `UPDATE_BYTES` (4 MiB):** drop what was
   built, mark `awaiting_resync`, send nothing (Astra B6: memory never exceeds the clone plus 4 MiB). An update with
   changed cursor or modes and no changed rows is one frame with `"rows": []`.
7. Reserve permits for **all** frames of the update first (item 6); if any reservation fails, release them, mark
   `awaiting_resync`, send nothing (no partial updates — Fable NIT). Else `try_send` each; a `try_send` failure releases
   that frame's permit, marks `awaiting_resync`, stops. Hashes update only for rows in queued frames; `generation` only
   when every frame was queued.
8. **Cost limiter:** time steps 3-7 per pane; that pane is not looked at again until `max(16 ms, 4 × last cost)` has
   passed (bounds the updater to about a quarter of a core per attachment on a huge, always-changing pane). The stop
   flag is checked between panes and every 64 rows in steps 4 and 6 (Astra S4), so teardown never waits on a big screen.
9. Exits: for an announced pane with `exit_pending` and `reader_done`, run steps 3-7 first (final rows); then, if its
   sent `generation` equals its `generation` or it is `awaiting_resync`, `try_send` `pane_exited` with
   `in_flight = Some(id)` and `exited: Some(pane)` (no permit; A1b-1 accounting); on failure clear `in_flight` and retry
   next tick; on success remove the pane from `SentState`.
10. Release `SentState`.

### 6. Update permits

`UpdatePermit` holds `Arc` counters (frames, bytes) independent of `SentState` and decrements them in `Drop`.
`OutFrame` gains `permit: Option<UpdatePermit>`. Reservation is an atomic check-and-add against `UPDATE_FRAMES` (8,
half of `FRAME_QUEUE`) and `UPDATE_BYTES` (4 MiB); release is exactly once, by `Drop`, on every path: written, a
failed `try_send` (the frame comes back and is dropped), writer error, receiver teardown (Astra S1). Replies keep A1b-1
semantics: they still block on the client's pace; updates can hold at most 8 of the 16 slots (Astra S2: no stronger
reply guarantee is claimed).

### 7. Snapshot in a subscribed attachment

`snapshot` takes `SentState` first (item 4). After all its `screen` frames are queued (A1b-1's blocking sends), it
records the pane's `generation`, `size_epoch`, row hashes (item 5 step 4, from the same clone), size, cursor,
`cursor_visible`, modes, and clears `awaiting_resync`/`resync_sent`. Every `screen` frame gains `size`. Unsubscribed:
unchanged except `size`.

### 8. Orderly shutdown and teardown

- `orderly_shutdown`, when the current attachment is subscribed: first waits up to 1 s (checking every 20 ms) until no
  pane has `exit_pending` (the updater reports them; readers end within 200 ms of reaping), then runs A1b-1's path,
  which now skips panes whose `in_flight` is set and unpublished panes. Then `bye` as today. (Fable S3 / Astra B2: the
  daemon calls this as soon as the last pane is reaped.)
- `handle` sets the updater's stop flag and joins it **before** dropping `tx` and joining the writer (the updater holds
  a `tx` clone). Then A1b-1's order. `detach_output(id)` also clears `announced_to == Some(id)` and `exit_pending` on
  every pane, so a later attachment gets the exit through the attach-time path.

### 9. Protocol doc, README, CHANGELOG

`docs/ui-protocol.md`: `subscribe`/`subscribed`, `rows`, `resync`, the `size` field on `screen`; a "Live updates"
section: opt-in; `rows` frames apply in order, rows are absolute, every frame repeats size, cursor and modes; `resync`
means "discard this pane's screen and send `snapshot`"; a `snapshot` answer to a resync can be `error` `pane exited` or
`unknown pane` if the pane ended meanwhile (keep the last screen, wait for or accept `pane_exited`); a pane that ends
while awaiting resync reports `pane_exited` without its final screen; at most one update per pane per 16 ms; scrolls
resend every row; discard an incomplete `screen` set when a new part 0 for the same pane arrives. README one line;
CHANGELOG one entry. Protocol version stays 1 (unreleased).

### 10. Test-only knob

`T_REX_SERVE_TEST_UPDATE_DELAY_MS` (integer 0..=200, default 0, read once at start, like the other `T_REX_SERVE_*`
knobs): the updater sleeps this long between step 3 (clone) and step 7 (queue), still holding `SentState`. It widens
the window test 10 needs to catch M-l deterministically. Documented as test-only in `docs/ui-protocol.md`.

## Tests

Fixtures added (mode 0700 copies, like the others); each waits for a stdin line before its measured change, so no test
depends on a sleep racing the client (Fable S6, Astra S7): `row5.pl` (draws `A` on row 0, prints `R5_READY`, waits for
a line, then `ESC[6;1H` + `B`), `modes.pl` (prints `MODES_READY`, waits for a line, then `ESC[?2004h`), `counter.pl`
(prints `CTR_READY`, waits for a line, then rewrites row 0 with a zero-padded 8-digit counter every 2 ms for 3 s, then
`CTR_DONE`, then sleeps), `final.sh` (prints `FINAL_READY`, `read` a line, prints `FINAL`, exits 0), `visible.pl`
(prints `VIS_READY`, waits for a line, then writes 16 MiB of numbered, changing visible lines, then `DONE`, creates the
marker file named in its env `T_REX_TEST_MARKER`, then sleeps). Test client helpers: `subscribe()`, `read_any()` (raw
next frame), `read_push()`, `read_reply_skipping_pushes()`; A1b-1 helpers unchanged.

Integration (`tests/pane.rs`):
1. `subscribe_resyncs_existing_panes` — two live panes; `subscribe` → raw order: `subscribed` first, then exactly one
   `resync` per pane; no `rows` in 500 ms; after a snapshot of each, input → `rows` (control).
2. `rows_pushed_after_input` — `cat.sh`; subscribe, resync, wait for `READY` via snapshot; input `hello\r` → a pushed
   `rows` frame contains `hello`, no further `snapshot` sent.
3. `rows_carry_only_changed_rows` — `row5.pl`; after `R5_READY` is in a snapshot, send a line → the push has `y = 5`
   and no `y = 0`.
4. `updates_coalesced` — `counter.pl`; after `CTR_READY`, trigger; count pushed `rows` frames for the pane until
   `CTR_DONE` is seen in a push; assert count ≤ elapsed_ms / 16 + 10 and ≥ 20 (control: it did update).
5. `mode_change_pushed_without_row_change` — `modes.pl`; after `MODES_READY`, trigger → a push with `"rows": []` and
   `modes.bracketed_paste == true`.
6. `resize_triggers_resync` — after resync and snapshot, `resize` (same size twice counts too: 80→100→80 between
   reads) → `resync`, and no `rows` for that pane until the client snapshots again.
7. `idle_pane_pushes_nothing` — `cat.sh`; after `READY` appears in a snapshot, no frame in 500 ms; then input → `rows`.
8. `slow_subscriber_never_blocks_panes_and_resyncs` — `visible.pl`; subscribe, resync, snapshot, trigger; stop reading
   for 2 s; the marker file appears within 30 s (the pane was never blocked); server RSS < 200 MB; resume reading: a
   `resync` arrives, and the following snapshot contains `DONE`. (`T_REX_SERVE_WRITE_TIMEOUT_MS=5000`.)
9. `final_rows_before_pane_exited` — subscribed; `final.sh` pane; first raw frame about it is `pane_created`; wait for
   `FINAL_READY` in a push (blank baseline, no snapshot needed); send a line → a push containing `FINAL` arrives before
   `pane_exited`, which arrives exactly once.
10. `snapshot_and_pushes_never_regress` — `counter.pl` in a 200×200 pane, server started with
    `T_REX_SERVE_TEST_UPDATE_DELAY_MS=50`; subscribed; the client sends back-to-back `snapshot`s for the whole run while
    reading everything; the 8-digit row-0 counter, in raw frame order across `screen` and `rows`, never decreases.
11. `unsubscribed_client_gets_no_pushes` — no `subscribe`; input to `cat.sh`; no `rows` or `resync` in 500 ms;
    `snapshot` shows the input (control).
12. `subscribe_twice_changes_nothing` — subscribe, drain the initial `resync`s, subscribe again → `subscribed` and no
    `resync` in 500 ms.
13. `fast_exit_reports_created_then_exited` — subscribed and, separately, unsubscribed: a pane whose shell exits at
    once (`exit3.sh`) → raw order `pane_created` then `pane_exited`, each once.
14. `detach_stops_updates_and_reattach_starts_clean` — attach A (unsubscribed) and record the server's thread count
    (Linux `/proc/<pid>/task`, macOS `ps -M -p <pid>`), detach; attach B, subscribe, detach; within 1 s the count equals
    A's attached count minus A's handle and writer threads, i.e. the same as after A's detach; reattach without subscribe
    → no pushes; subscribe → one `resync` per live pane.
15. `large_repaint_resyncs_and_frames_fit` — 1000×1000 `full-screen.pl` pane; subscribe, resync, snapshot; send the
    repaint line → a `resync` arrives within 30 s (debug build); every frame received ≤ `MAX_FRAME`.

Unit (`src/server/session.rs` `#[cfg(test)]`; panes built through `Engine` with a real PTY running `/bin/cat` where a
`Pane` is needed):
16. `update_permits_bounded_and_released_once` — reservation refuses the 9th frame and the byte past 4 MiB; a refused
    batch reserves nothing; permits are released by write, by a failed `try_send`, and by dropping the receiver with
    frames queued (counters return to 0 in each case).
17. `row_hasher_keyed_per_attachment` — two `SentState`s hash the same row differently (over 8 rows, any difference
    passes); one `SentState` hashes it the same twice.
18. `queue_exit_defers_only_for_its_own_attachment` — announced to the current subscribed attachment → nothing queued,
    `exit_pending` set; announced to an old id → A1b-1 path; unpublished → nothing queued, status recorded; unsubscribed
    → `pane_exited` queued (control).
19. `oversized_diff_becomes_resync` — an in-process 1000×1000 screen fully repainted with truecolour styles: the diff
    function returns resync, and the bytes it encoded never exceed `UPDATE_BYTES` + one row.
20. `stale_in_flight_cannot_hide_exit` — attachment 1 queues an exit, detaches (clearing its own flag); a late failed
    send for attachment 1 does not clear attachment 2's `in_flight`; attachment 2's attach-time scan reports the exit.

Every existing test in `tests/pane.rs` (31) and the other suites stays green unchanged.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-8, 10; unit tests 16-20 |
| `src/server/daemon.rs` | read `T_REX_SERVE_TEST_UPDATE_DELAY_MS` only if the knob is read there with the others; otherwise unchanged |
| `tests/pane.rs` | client helpers, tests 1-15 |
| `tests/fixtures/row5.pl`, `modes.pl`, `counter.pl`, `final.sh`, `visible.pl` | new |
| `docs/ui-protocol.md`, `README.md`, `CHANGELOG.md` | item 9 |

No `Cargo.toml` change. `producer.sh`, `fill.sh` and every existing test unchanged.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny
  check`, on macOS (m4) by the worker; CI covers Ubuntu and macOS.
- `#![forbid(unsafe_code)]`; no new crate; std `RandomState`; no identifier named `gen`.
- No print macros under `src/server/`; no input, output or cell text in any log or error.
- Lock order and "no lock across a send" (item 4); reader, input, lifecycle and writer threads never wait on a client
  or on `SentState`. LF line endings.

## What NOT to do

- Do not change A1b-1 behaviour for unsubscribed attachments beyond item 2's two race fixes and the `size` field.
- Do not push full screens; recovery is `resync` only. No partial multi-frame updates.
- No UI client, `clean_cell`, query replies, OSC handling, settings or version bump.
- No fixed-key hasher (`DefaultHasher::new()`).
- Do not edit `producer.sh` or `fill.sh` (other tests use them).
- Do not update k3d-manager `memory-bank/`; do not commit; leave changes in the t-rex working tree; no PR.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `subscribe`, `subscribed`, `rows`, `resync`, `size` on `screen`, the
  test knob). Readers: `src/wire.rs` (framing, unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs`
  (unchanged), `tests/pane.rs` (this child; `snapshot()` ignores unknown fields such as `size`), A2's client (future:
  subscribe, honour `resync`, the two snapshot errors, discard incomplete `screen` sets).
- `OutFrame` producers: `queue_json`, `send_snapshot`, `queue_exit`, the attach-time loop in `handle`,
  `Engine::orderly_shutdown`, the subscribe/new-pane publication path, the updater (new). Consumer: the writer.
- `PaneState`: `in_flight` changes type (`Option<u64>`); readers `list` (:668-688, hides in-flight panes), attach-time
  loop, `queue_exit`, `orderly_shutdown`, `detach_output`, the writer. New: `published`, `announced_to`,
  `exit_pending`, `reader_done`.
- Env `T_REX_SERVE_TEST_UPDATE_DELAY_MS`: new, read once by the server; nothing else reads it.

## Acceptance

```yaml
must:
  - id: M1
    text: A subscribed client receives, unasked, each pane's changed rows with size, cursor and modes, at most one update per pane per 16 ms and nothing for an idle pane; a client that never subscribes sees A1b-1's protocol (plus the size field and the two exit-race fixes).
  - id: M2
    text: A client that falls behind, a resize, or an update over the 4 MiB budget gets a resync for that pane, and the snapshot that follows shows the current screen; later updates are relative to that snapshot.
  - id: M3
    text: pane_created precedes any other frame about that pane for every client; for a subscribed pane whose output arrived after its baseline, its final rows precede its pane_exited; pane_exited is sent exactly once per pane.
must_not:
  - id: N1
    text: A slow or stalled subscriber blocks a pane, the reaper or the writer, holds more than 8 update frames or 4 MiB of update data in its queue, leaks permit counts, or grows server memory past 200 MB in test 8.   # mutants: M-a no reservation check (16, 8); M-b keep hashes and generation when a send fails (8); M-c release a permit twice on failed try_send (16)
  - id: N2
    text: A push shows older screen content after newer content was sent, or hides a changed row.   # mutants: M-d release SentState between clone and queue (10); M-e fixed-key DefaultHasher (17); M-f send every row on each change (3)
  - id: N3
    text: Updates are sent more often than once per 16 ms per pane, for an idle pane, or omit a cursor or mode change.   # mutants: M-g no tick, send on every generation change (4); M-h skip frames with no changed rows (5)
  - id: N4
    text: A resize or an over-budget diff is pushed as rows instead of a resync, an over-budget diff is fully encoded before being rejected, or a frame exceeds MAX_FRAME.   # mutants: M-i compare final size instead of size_epoch (6); M-j check the budget only after encoding everything (19); M-k send an over-budget diff as rows (19, 15)
  - id: N5
    text: An unsubscribed client receives pushes, pane_exited precedes pane_created or a subscribed pane's final rows, an exit is lost or duplicated across detach, or detach leaves the updater running.   # mutants: M-l announce panes on attach without subscribe (11); M-m queue_exit ignores published (13); M-n queue_exit sends directly for an announced pane (18, 9); M-o orderly_shutdown skips the exit_pending wait (9); M-p in_flight as bool again (20); M-q teardown does not stop the updater (14)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: by Claude on m4 - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green; pre-fix as noted below; mutants M-a..M-q applied (count==1), each red on its named test
    intent: "On my Mac, Claude runs all of t-rex's tests: an attached client now sees each pane's screen change as it happens, only the lines that changed and no more than about 60 times a second; a client that falls behind is told to refresh instead of slowing any pane or using more memory; a pane's last output always arrives before the news that it closed; and each sabotaged copy of the update code is caught by its test."
  - id: E2
    kind: offline
    proves: [M1, M2, M3]
    command: by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the live updates are steady before the UI is built on them."
interface:
  - docs/ui-protocol.md v1 messages subscribe, subscribed, rows, resync; size on screen and rows (plus A1b-1's set)
  - env T_REX_SERVE_TEST_UPDATE_DELAY_MS (test-only, 0..=200)
```

Pre-fix (Astra S8): on `96417514`, integration tests 1-10, 12, 14 and 15 fail behaviourally (`subscribe` →
`unknown message`); 13 fails behaviourally in its unsubscribed half only when the race fires, so its red evidence is
mutant M-m; 11 passes (the opt-in invariant, guarded by M-l); unit tests 16-20 do not compile on pre-fix (new types),
so their evidence is the mutants. Each mutant is caught by its named test and not by an earlier failure.

## Review findings folded in (rev 1 → rev 2)

Fable (blind, rev 1): B1 → item 2 (`announced_to` on `PaneState`, lifecycle never takes `SentState`); B2 → `visible.pl`,
test 8; B3 → unit test 19, test 15 relaxed; S1 → size from `screen.size()` under the parser lock, `size_epoch`; S2 →
cell hashing without JSON, early stop, cost limiter; S3 → item 8; S4 → test knob, test 10; S5 → `counter.pl` for
test 4; S6 → stdin-triggered fixtures; S7 → test 14 baseline; S8 → `subscribed` queued before announcing; NITs:
`reader_done` drop guard, publication check, blank baseline for new panes, `size` on frames, unit tests use a real PTY,
whole-update reservation.
Astra (blind, rev 1): B1 → `published`; B2 → item 8; B3 → item 2; B4 → `visible.pl`; B5 → test 19; B6 → early stop at
the budget; B7 → mutant inventory rebuilt (M-a..M-q, each with a deterministic test; M-l via the delay knob); S1 →
permits with `Drop`; S2 → no stronger reply guarantee claimed; S3 → `size_epoch`; S4 → cost limiter and stop checks;
S5 → protocol doc covers both snapshot errors, M3 wording; S6 → `in_flight: Option<u64>`, test 20; S7 → readiness
markers, raw-order assertions; S8 → pre-fix note split. NITs: `generation` not `gen`; 31 tests; `orderly_shutdown`
in Contract readers.
