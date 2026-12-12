# t-rex v0.0.2 child A1b-2 — live screen updates

**Status:** DRAFT — rev 1, 2026-12-12 (Claude); blind reviews pending (Fable, Astra, Neon when its quota resets); intents pending
**Intent approval words:** pending
**Intent approved:** pending
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — pushed `rows` updates, 16 ms
coalescing, per-client row hashes, per-client updater, bounded update queue, slow-client recovery)
**Split from:** [`t-rex-v0.0.2-child-a1b-pty-server.md`](t-rex-v0.0.2-child-a1b-pty-server.md) rev 1 (its "Updates" and
"Slow and absent clients" sections are the source; two deliberate changes below)
**Depends on:** A1b-1, LIVE-VERIFIED (t-rex `04dc0a21`, fixes `d3e3ea50`, `96417514`; branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` at `96417514`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"

## Goal

Today a client sees a pane only by asking (`snapshot`). After this child, a client that sends `subscribe` gets each
pane's screen changes pushed as they happen: only the rows that changed, at most one update per pane every 16 ms, with
the cursor and terminal modes. A client that falls behind is never allowed to slow a pane or grow the server: its
updates are dropped and it is told to `resync`, which it does with an ordinary `snapshot`. A client that never sends
`subscribe` sees exactly A1b-1's behaviour.

Out of scope: the UI client (`t-rex attach`, A2), `clean_cell` and every containment rule (B1), scroll-region
optimisation (a scroll resends every visible row, accepted), secret-state detection (C).

## Two deliberate changes from the A1b rev 1 sketch

1. **Pushes are opt-in (`subscribe`).** A1b-1's protocol and its 29 tests assume request/reply plus two pushes
   (`pane_exited`, `bye`); `tests/pane.rs` `read_reply` (:170-179) treats any other frame as the reply. Opt-in keeps
   every A1b-1 test and behaviour unchanged, and A2 subscribes.
2. **Recovery is `resync`, not a pushed full screen.** A full screen of a 1000×1000 pane can be about 130 MB of JSON
   (A1b-1 §3: about 130 KB per worst-case row), far over any bounded update budget, so a pushed full screen could never
   fit and the pane would stay stale forever. Instead the server pushes a tiny `resync` and the client answers with
   `snapshot`, whose reply is paced by the client's own reading (A1b-1's blocking path). Any diff too large for the
   budget also becomes a `resync`.

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file.
4. Password prompts are human-only: no input byte, output byte or cell text is logged.

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex at `96417514`:
- `src/server/session.rs` whole file (1068 lines). In particular: `Pane` and `PaneState` :41-54, `OutFrame` :55-59,
  `OutputAttachment` :61-65, `Engine` :128-137, `detach_output` :205-225, `reader_loop` :389-424, `lifecycle_loop`
  :433-503 (reaps, then `queue_exit` once), `queue_exit` :520-552, `handle` :554-662 (writer thread :576-603, attach
  loop :599-631, request loop, teardown order :654-661), `process_request` :663-821 (`new_pane` :690-703, `resize`
  :746-782, `snapshot` :801-818), `send_snapshot` :822-944 (row clone under the parser lock, streaming split at
  `MAX_FRAME - 65536`), constants :24-26 (`FRAME_QUEUE = 16`).
- `src/wire.rs` `MAX_FRAME` :8 (1,048,576).
- `tests/pane.rs` helpers :141-245 (`Client`, `read_reply`, `snapshot`, `all_text`, `wait_text`), `rss_kb` :261,
  `snapshot_frames_never_exceed_max_frame` :495, `stalled_client_does_not_stall_reaping` :387; fixtures
  `tests/fixtures/` (`cat.sh`, `producer.sh`, `fill.sh`, `full-screen.pl`, `stall.sh`).
- `docs/ui-protocol.md` (42 lines), `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` §2-§4 (locking rules, writer
  channel producers, ending an attachment).

## Change

### 1. Pane generation (`src/server/session.rs`)

- `Pane` gains `gen: AtomicU64`. The reader increments it after each `process()` **while holding the parser lock**;
  `resize` increments it after `set_size`, also under the parser lock. Every clone of screen state reads `gen` under
  the same lock, so a clone and its generation always match.
- `PaneState` gains `reader_done: bool`, set by `reader_loop` as its last act.

### 2. Subscribe (`process_request`)

- New request `{"t":"subscribe"}` → reply `{"t":"subscribed"}`. The first `subscribe` on an attachment starts its
  updater (item 4) and announces every pane that exists and is alive at that moment as **awaiting resync**. A second
  `subscribe` replies `subscribed` and changes nothing.
- After `subscribe`, a `new_pane` that succeeds queues `pane_created` first and only then announces the new pane
  (awaiting resync), both while holding the attachment's `SentState` lock (item 3), so `pane_created` is always written
  before any push about that pane.
- An attachment that never subscribes has no updater and no `SentState`; nothing in A1b-1's paths changes for it.

### 3. Per-attachment sent state

`SentState` (one per subscribed attachment, behind one `Mutex`) holds, per announced pane: `gen` last sent, row hashes
(`Vec<u64>`, one per visible row), size `(rows, cols)`, cursor, `cursor_visible`, modes, and `awaiting_resync: bool`.
It also holds the attachment's hasher builder, `std::hash::RandomState::new()`, created once per attachment (random
keys: a pane cannot craft output whose row hashes collide with an earlier row's to hide a change).

The `SentState` mutex is the sequencing lock. Every path that sends screen data to a subscribed client (the updater and
`snapshot`) takes it **before** cloning the screen and holds it until its frames are queued, so a frame computed from
older screen state can never be queued after one computed from newer state. Lock order: `SentState`, then the pane map,
then one pane's state or parser. No pane or map lock is held across a channel send. The reader, input and lifecycle
threads never take `SentState`.

### 4. The updater (one thread per subscribed attachment)

Every 16 ms (`UPDATE_TICK`), until the attachment ends:
1. Lock `SentState`; list announced panes.
2. Per pane that is `awaiting_resync`: `try_send` `{"t":"resync","pane":N}` once (a field records it was sent, so it is
   not repeated every tick); on a full queue retry next tick.
3. Per other pane, under the parser lock read `gen`; if equal to the sent `gen`, skip (an idle pane sends nothing).
   Else clone the visible rows, cursor, `cursor_visible`, modes and size, and release the lock.
4. Size differs from the sent size → mark `awaiting_resync` (item 4.2 next tick), skip.
5. Encode each row exactly as the snapshot encoder does (`RowData`, same serde form), hash the encoded bytes with the
   attachment's hasher, and keep rows whose hash differs from the sent hash.
6. No rows differ and cursor, `cursor_visible` and modes are unchanged → record the new `gen`, skip.
7. Build `rows` frames: `{"t":"rows","pane","rows":[{y,cells}],"cursor","cursor_visible","modes"}`, split like the
   snapshot (whole rows, a new frame before passing `MAX_FRAME - 65536`). Every frame repeats cursor and modes; an
   update with changed cursor or modes and no changed rows is one frame with `"rows": []`.
8. **Budget:** if the frames' total encoded size is over `UPDATE_BYTES` (4 MiB), mark `awaiting_resync` and send
   nothing. Otherwise `try_send` each frame, counting it in the attachment's in-queue update counters (frames and
   bytes). A frame is refused (not sent) if it would take the in-queue update frames past `UPDATE_FRAMES` (8, half of
   `FRAME_QUEUE`, so replies always have room) or the in-queue update bytes past `UPDATE_BYTES`, or if `try_send`
   fails. On the first refusal, mark `awaiting_resync` and stop for that pane. Hashes are updated only for rows in
   frames actually queued; `gen` only when every frame was queued.
9. Release `SentState`.

`OutFrame` gains `update_bytes: usize` (0 for every non-update frame). The writer thread subtracts it from the
counters after `write_frame` (or when the frame is dropped at teardown). Producers other than the updater are unchanged.

### 5. Snapshot in a subscribed attachment

`snapshot` takes `SentState` before cloning (item 3). After all its `screen` frames are queued (A1b-1's blocking
sends), it records that pane's `gen`, row hashes (from the same encoded rows), size, cursor, `cursor_visible`, modes,
and clears `awaiting_resync` and the "resync sent" field. Unsubscribed attachments: unchanged.

### 6. Exits in a subscribed attachment

- `queue_exit` (lifecycle thread): when the current attachment is subscribed and the pane is announced, it does not
  send; it sets `PaneState.exit_pending = true` and returns. Otherwise unchanged.
- The updater, per announced pane with `exit_pending` and `reader_done`: first runs steps 3-8 (the final rows), and only
  when that pane's sent `gen` equals its `gen` (or the pane is `awaiting_resync`) `try_send`s `pane_exited` using
  A1b-1's in-flight protocol (`in_flight = true`, `exited: Some(pane)` on the frame, cleared on failure). A failed send
  is retried next tick. After it is queued, the pane is removed from `SentState`.
- `snapshot` of an exited pane still replies `error` `pane exited` (A1b-1); a client that was awaiting resync when the
  pane exited does not get its last screen (documented).
- On attach (A1b-1 :599-631) unreported finished panes are still pushed before the first request, as today.

### 7. Teardown

`handle` stops the updater (an `AtomicBool` it checks each tick) and joins it **before** dropping `tx` and joining the
writer (the updater holds a `tx` clone, so the writer would otherwise never see the channel close). Then A1b-1's order
is unchanged (`detach_output`, release slot, closer, drop `tx`, join writer). `detach_output` also clears
`exit_pending` on every pane, so a later attachment gets the exit through A1b-1's attach-time path.

### 8. Protocol doc (`docs/ui-protocol.md`), README, CHANGELOG

Add `subscribe`/`subscribed`, `rows`, `resync` to the table; a short section "Live updates" stating: opt-in;
`rows` frames apply in order and carry absolute row numbers; `resync` means "drop what you have for this pane and send
`snapshot`"; at most one update per pane per 16 ms; scrolls resend every row; a pane that exits while awaiting resync
reports `pane_exited` without a final screen. Protocol version stays 1 (unreleased). README: one line; CHANGELOG: one
entry.

## Tests (`tests/pane.rs` unless noted; Linux and macOS CI)

Test client additions (in `tests/pane.rs`): `subscribe()`, and `read_push()` / `read_reply_skipping_pushes()` that
queue `rows` and `resync` frames separately from replies; existing helpers stay unchanged for the A1b-1 tests.
New fixtures (copied at mode 0700 like the others): `row5.pl` (draws `A` on row 0, sleeps 300 ms, moves to row 6
col 1 with `ESC[6;1H` and prints `B`, then sleeps), `burst.pl` (prints 2000 numbered lines as fast as it can, then
`MARK`, then sleeps), `modes.pl` (sleeps 300 ms, prints `ESC[?2004h`, sleeps), `counter.pl` (rewrites row 0 with an
increasing integer every 2 ms for 3 s), `final.sh` (prints `FINAL`, exits 0).

1. `subscribe_resyncs_existing_panes` — two live panes; `subscribe` → `subscribed`, then exactly one `resync` per pane
   and no `rows` in 500 ms; after snapshotting each, input to one pane yields `rows` for it (positive control).
2. `rows_pushed_after_input` — `cat.sh` pane; subscribe, resync, snapshot; input `hello\r` → a pushed `rows` frame
   whose cells contain `hello`, with no further `snapshot` sent.
3. `rows_carry_only_changed_rows` — `row5.pl`: the push after `B` appears has `y = 5` and no `y = 0`.
4. `updates_coalesced` — `burst.pl`: count pushed `rows` frames for the pane from subscribe until `MARK` is seen in a
   pushed row; assert count ≤ elapsed_ms / 16 + 5, and `MARK` is seen within 10 s (positive control).
5. `mode_change_pushed_without_row_change` — `modes.pl`: a push with `"rows": []` and `modes.bracketed_paste == true`.
6. `resize_triggers_resync` — after resync and snapshot, `resize` → a `resync` for that pane and no `rows` for it
   until the client snapshots again.
7. `idle_pane_pushes_nothing` — after resync and snapshot of a `cat.sh` pane, no frame in 500 ms; then input → `rows`
   (control).
8. `slow_subscriber_never_blocks_panes_and_resyncs` — subscribe and snapshot a `producer.sh` pane (16 MiB, then `DONE`,
   then it keeps running); stop reading for 2 s; the producer's end marker file appears within 20 s; server RSS stays
   under 200 MB; resume reading: a `resync` for the pane arrives, and the following `snapshot` contains `DONE`.
   (`T_REX_SERVE_WRITE_TIMEOUT_MS=5000` so the writer outlives the 2 s stall.)
9. `final_rows_before_pane_exited` — subscribe, `final.sh` pane, resync and snapshot as soon as `pane_created`
   arrives (or accept `pane exited` from the snapshot): if the snapshot succeeded, a frame showing `FINAL` arrives
   before `pane_exited`; `pane_exited` arrives exactly once.
10. `snapshot_and_pushes_never_regress` — `counter.pl`; subscribed; the client sends `snapshot` every 100 ms while
    reading everything; the row-0 integer, read in frame order across `screen` and `rows` frames, never decreases.
11. `unsubscribed_client_gets_no_pushes` — no `subscribe`; input to a `cat.sh` pane; no `rows` or `resync` in 500 ms;
    `snapshot` shows the input (control).
12. `subscribe_twice_changes_nothing` — second `subscribe` → `subscribed`, no new `resync`.
13. `pane_created_before_first_push` — subscribed; `new_pane` → the first frame about the new pane after the request is
    `pane_created`, then its `resync`.
14. `detach_stops_updates_and_reattach_starts_clean` — detach (the server's thread count, Linux `/proc/<pid>/task`, or
    `ps -M` on macOS, returns to its pre-subscribe value within 1 s); reattach without subscribe → no pushes; subscribe
    → one `resync` per live pane.
15. `oversized_diff_resyncs` — 1000×1000 pane with `fill.sh` (wide characters with colours) after resync and snapshot;
    a full repaint produces a `resync`, not `rows`; every frame received ≤ `MAX_FRAME`.

Unit tests in `src/server/session.rs` `#[cfg(test)]`:

16. `update_budget_refuses_ninth_frame_and_4mib` — counters refuse the 9th in-queue update frame and the byte that
    passes 4 MiB, and mark `awaiting_resync`; positive control: after the writer's subtraction one more fits.
17. `row_hasher_keyed_per_attachment` — two `SentState`s hash the same encoded row differently (checked over 8 rows,
    any difference passes); the same `SentState` hashes it the same twice.
18. `queue_exit_defers_when_subscribed` — with a subscribed attachment and an announced pane, `queue_exit` queues
    nothing and sets `exit_pending`; with an unsubscribed attachment it queues `pane_exited` (control).

Every A1b-1 test stays green unchanged.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-7, unit tests 16-18 |
| `tests/pane.rs` | client helpers, tests 1-15 |
| `tests/fixtures/row5.pl`, `burst.pl`, `modes.pl`, `counter.pl`, `final.sh` | new |
| `docs/ui-protocol.md`, `README.md`, `CHANGELOG.md` | item 8 |

No other file. No `Cargo.toml` change.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, run twice: the
  concurrency tests must pass both times), `cargo deny check`, on macOS (m4) by the worker; CI covers Ubuntu and macOS.
- `#![forbid(unsafe_code)]` stays; no new crate; std only for hashing (`RandomState`).
- No print macros under `src/server/` (static scan); no input, output or cell text in any log or error.
- Lock order and the "no lock across a send" rule (item 3) hold everywhere; reader, input and lifecycle threads never
  wait on a client.
- LF line endings.

## What NOT to do

- Do not change A1b-1 behaviour for unsubscribed attachments, the request/reply messages, error strings, the
  handshake, runtime-dir or peer checks, or any A1b-1 test.
- Do not push full screens; recovery is `resync` only.
- Do not add the UI client, `clean_cell`, query replies, OSC handling, settings or a version bump.
- Do not use a fixed-key hasher (`DefaultHasher::new()`) for row hashes.
- Do not update k3d-manager `memory-bank/`; do not commit; leave changes in the t-rex working tree; no PR.

## Contract readers

- `docs/ui-protocol.md` (writer: this child; adds `subscribe`, `subscribed`, `rows`, `resync`). Readers: `src/wire.rs`
  (framing only, unchanged), `src/client/connect.rs` (unchanged), `tests/wire.rs` (unchanged), `tests/pane.rs` (this
  child), and A2's client (future: it must subscribe, honour `resync`, discard an incomplete `screen` set when a new
  part 0 arrives).
- `OutFrame` (private to `session.rs`): producers `queue_json`, `send_snapshot`, `queue_exit`, the attach loop in
  `handle`, the updater (new); consumer: the writer thread.
- `PaneState` fields `in_flight`, `status` (A1b-1 semantics unchanged); new `exit_pending`, `reader_done`.
- No env var, exit code or CLI change.

## Acceptance

```yaml
must:
  - id: M1
    text: A subscribed client receives, unasked, each pane's changed rows with cursor and modes, at most one update per pane per 16 ms, and nothing for an idle pane; a client that never subscribes sees A1b-1's protocol unchanged.
  - id: M2
    text: A client that falls behind, a resize, or an update larger than the budget gets a resync for that pane, and the snapshot that follows shows the current screen; later updates are relative to that snapshot.
  - id: M3
    text: pane_created precedes any push about that pane, and a pane's final rows precede its pane_exited, which is sent once.
must_not:
  - id: N1
    text: A slow or stalled subscriber blocks a pane, the reaper or replies, or grows queued update data past 8 frames or 4 MiB, or server memory past 200 MB.   # mutants: M-a no budget check (16, 8); M-b update hashes and gen when try_send fails, no resync (8)
  - id: N2
    text: A pushed update shows older screen content after newer content was sent, or hides a changed row.   # mutants: M-l release SentState between clone and queue (10, in at least 3 of 5 runs, recorded); M-h fixed-key DefaultHasher (17); M-d send every row on each change (3)
  - id: N3
    text: Updates are sent faster than once per 16 ms per pane, for an idle pane, or omit a cursor or mode change.   # mutants: M-c send on every gen change with no tick (4); M-e skip frames with no changed rows (5)
  - id: N4
    text: A resize or an oversized diff is pushed as rows instead of a resync, or a frame exceeds MAX_FRAME.   # mutants: M-f no resync on size change (6); M-n send an oversized diff as rows (15)
  - id: N5
    text: An unsubscribed client receives pushes, or pane_exited overtakes the pane's final rows, or detach leaves the updater running.   # mutants: M-k start the updater on attach (11); M-i queue_exit sends directly when subscribed (18); M-j teardown does not stop the updater (14)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: by Claude on m4 - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; every A1b-1 test unchanged and green; new tests red on 96417514; mutants M-a..M-n applied (count==1) and each red on its named test (M-l on at least 3 of 5 runs)
    intent: "On my Mac, Claude runs all of t-rex's tests: an attached client now sees each pane's screen change as it happens, only the lines that changed and no more than about 60 times a second; a client that falls behind is told to refresh instead of slowing any pane or using more memory; and each sabotaged copy of the update code is caught by its test."
  - id: E2
    kind: offline
    proves: [M1, M2, M3]
    command: by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs (the concurrency tests must not flake)
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the live updates are steady before the UI is built on them."
interface:
  - docs/ui-protocol.md v1 messages subscribe, subscribed, rows, resync (plus A1b-1's set, unchanged)
```

Pre-fix note: new behaviour, so tests 1-18 are red on `96417514` (no `subscribe`: tests 1-10 and 12-15 get
`unknown message`; 11 passes on pre-fix and is the opt-in invariant, guarded by M-k; 16-18 do not compile). Each
mutant is caught by its named test and not by an earlier failure.
