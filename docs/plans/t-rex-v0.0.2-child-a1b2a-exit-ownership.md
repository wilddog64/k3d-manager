# t-rex v0.0.2 child A1b-2a — exit ownership and publication (fixes races that exist today)

**Status:** DRAFT — rev 1, 2026-12-12 (Claude); split out of A1b-2 rev 2 after the blind reviews of rev 2 (Fable NOT READY 4 blocking / 7 should; Astra `gpt-6.3-astra` NOT READY 6 blocking / 8 should); prototyped and mutant-tested in a scratch copy (results below); not yet reviewed as its own spec; intents pending operator approval
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2 — live updates; this child is its first half)
**Split from:** [`t-rex-v0.0.2-child-a1b2-live-updates.md`](t-rex-v0.0.2-child-a1b2-live-updates.md) (status SPLIT; kept as history). Its other half is [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md), which depends on this child's landed contract.
**Depends on:** A1b-1, LIVE-VERIFIED (t-rex `04dc0a21`, fixes `d3e3ea50`, `96417514`; branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` at `96417514`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents" (the A1b-2 request); the split into 2a and 2b is Claude's, for the operator to confirm with the intents

## Goal

Three races exist in A1b-1 today, independent of any live-update feature. Reviewers found them in the A1b-2 rev 2 spec;
each is reachable with plain `new_pane`, `list`, detach and reattach:

1. **A stale owner hides an exit.** `PaneState.in_flight` is a `bool`. A producer that cloned attachment X's output can
   set it after X detached and cleared it; attachment Y then skips the exit (and `list` hides the pane) although nothing
   will ever write it (Fable B1, Astra S1).
2. **An exit can be written before its `pane_created`**, and a fast-exiting last pane can lose both: the daemon sees no
   live panes, `orderly_shutdown` runs before the connection thread has queued `pane_created`, and `bye` closes the
   writer (Astra B2; Fable S2: a pane whose `pane_created` send failed is never reported
   to a later attachment).
3. **A failed or late send can clear the wrong owner's mark** (a failed `try_send` for X clearing Y's `in_flight`).

After this child, a pane's `pane_exited` is delivered to an attachment exactly once and only after that attachment's
`pane_created` for it (when it created it), a stale owner can neither hide an exit nor be cleared by the wrong
attachment, and the server does not exit while a pane creation is in progress. **No protocol change, no new message, no
new field, no new env var, no updater, no `subscribe`.** `docs/ui-protocol.md` gains one ordering sentence.

Out of scope: everything in A1b-2b (subscribe, `rows`, `resync`, the updater, sent state, permits).

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file.
4. Password prompts are human-only: no input byte, output byte or cell text is logged.

## Coordinator decisions checked against the code (Claude, 2026-12-12)

| Decision | Verdict | What changed |
|---|---|---|
| A. `in_flight: Option<u64>`, readers compare to the CURRENT attachment id | Sound, with one addition | Comparing ids in readers is not enough against late **acquisition**: a producer that cloned X's output can overwrite Y's `Some(Y)` with `Some(X)` (`list` then shows a pane Y has queued). Every claim is therefore made while holding the `output` lock and checks that its attachment is still the current one (`claim_exit`); lock order `output` -> `pane.state` already exists in `detach_output` (`session.rs:205-225`), so no new order. After that, a claim cannot happen after `detach_output`'s sweep. |
| B. Publication barrier | Sound, with two changes | (1) The creation count is incremented **before** the `SpawnRequest` is sent (`session.rs:319-327`), not at map insert: the `orderly_shutdown` spawner barrier (`:229-238`) returns after in-progress spawns reply, so a count taken at insert would miss a spawn whose reply is delivered but not yet inserted. (2) `daemon.rs` is **not** changed: it calls `orderly_shutdown` immediately after its no-live-panes decision (`daemon.rs:118-131`), and `orderly_shutdown` waits for the count, so a second wait in the daemon adds nothing but a file. Bound: 7 s (`CREATE_WAIT`), above the largest write timeout (5 s, `listen.rs:218`), so a creation blocked on a stalled client ends first by eviction. The count ends after publication **and** the first exit report, strictly later than "after the `pane_created` send". |
| C. One critical section, derived predicate | Sound; split across the two children | The predicate `PaneState::to_report(attachment_id)` = status set, published, `in_flight != Some(attachment_id)` is added here and used by every reader. No `exit_pending` flag: the lifecycle thread already sets `status` under `pane.state`, which is what makes the exit visible. The shutdown wait on "still to report by the updater" and the "never twice when the bounded wait expires" rule need an updater and live in 2b. |

## Before You Start

Read `memory-bank/activeContext.md` in k3d-manager, then in t-rex at `96417514`:
- `src/server/session.rs` whole file (1068 lines). In particular: `PaneState`/`Pane` :41-54, `OutFrame` :55-59,
  `OutputAttachment` :61-65, `Engine` :128-137, `live_count` :174, `detach_output` :205-225, `orderly_shutdown` :226-295,
  `spawn` :298-336, `spawn_loop` :345-388, `lifecycle_loop` :433-503 (sets `status` at :487, calls `queue_exit` at
  :491), `queue_exit` :520-552, `handle` :554-662 (writer :576-598 removes a pane from the map after its exit frame is
  written; attach-time scan :599-630; teardown :654-661), `process_request` :663-821 (`list` :668-688, `new_pane`
  :690-703), constants :24-26, test module :1024-1068.
- `src/server/daemon.rs` :115-133 (the loop that calls `orderly_shutdown`); `src/server/listen.rs` :218 (write timeout).
- `tests/pane.rs` helpers :141-245 (`read_reply` :170-179 buffers any `pane_exited` it meets while waiting for a
  reply), `snapshot_tolerates_pushed_pane_exited` :769, `sigterm_reports_late_killed_pane_before_bye` :806; fixtures
  `exit3.sh` (waits for `$GO_FILE`, then `exit 3`), `cat.sh`.
- `docs/ui-protocol.md` :24 and :32.
- k3d-manager `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` §2 (Finished panes), §4.

## The contract this child lands (2b builds on exactly this; do not rename)

Types and signatures, all in `src/server/session.rs`, private to the module unless marked:

```rust
struct PaneState {
    status: Option<Value>,
    in_flight: Option<u64>,
    published: bool,
    reaped_at: Option<Instant>,
    input_stalled: bool,
}
impl PaneState {
    fn to_report(&self, attachment_id: u64) -> bool {
        self.status.is_some() && self.published && self.in_flight != Some(attachment_id)
    }
}
const CREATE_WAIT: Duration = Duration::from_secs(7);
// Engine gains: creating: AtomicUsize
impl Engine {
    fn claim_exit(&self, pane: &Pane, attachment: Option<u64>) -> Option<(OutputAttachment, Value)>;
    fn release_exit(&self, pane: &Pane, attachment_id: u64);
    fn wait_creation(&self, limit: Duration) -> bool;
    fn spawn(self: &Arc<Self>, rows: u16, cols: u16, env: Vec<(String, String)>, cwd: Option<String>)
        -> Result<CreateGuard, &'static str>;
}
struct CreateGuard { engine: Arc<Engine>, pane: Option<Arc<Pane>> }   // pane(), publish(), Drop
fn finish_create(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, guard: &CreateGuard) -> Result<(), Value>;
fn report_existing_pane(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, pane: &Arc<Pane>) -> bool;
fn report_existing(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>);
fn queue_exit(engine: &Engine, pane: Arc<Pane>);          // status argument removed
fn list_items(engine: &Engine, attachment_id: u64) -> Vec<Value>;   // extracted from process_request
fn process_request(engine: &Arc<Engine>, attachment_id: u64, kind: Option<&str>, v: &Value, tx: &SyncSender<OutFrame>) -> Result<(), Value>;
```

Meaning, which 2b relies on:
- `in_flight == Some(id)`: a `pane_exited` for this pane was queued to attachment `id` and has not been written or
  failed. Any other value, including `Some(older id)`, means "not in flight for the current attachment".
- `published`: false from spawn until the creating connection thread has tried to queue `pane_created` (success or
  failure) or the guard is dropped. `to_report` is false for an unpublished pane, so no path reports it.
- `claim_exit(pane, Some(id))` succeeds only if `id` is the current output attachment; `claim_exit(pane, None)` claims
  for whichever attachment is current. On success `in_flight = Some(current id)` is set in the same `pane.state`
  acquisition that read `to_report`, and the attachment and the status are returned. `release_exit` clears only
  `Some(attachment_id)`.
- `CreateGuard` exists from before the `SpawnRequest` is sent until the connection thread has queued `pane_created`,
  published, and attempted the first exit report.

## Change

### 1. `PaneState` (`src/server/session.rs`)

`in_flight: bool` becomes `Option<u64>`; new `published: bool` (false in `spawn_loop`'s initialiser, :362-371); add
`to_report` (above). Nothing else reads `in_flight` directly after this change (items 2-5 replace every site).

### 2. Claiming an exit (`Engine`)

Old: three copies of "lock state; if in_flight skip; else set in_flight" (`orderly_shutdown` :256-268, `queue_exit`
:526-536, `handle` :605-617). New, one function; the `output` lock is held for the whole claim and never across a send:

```rust
fn claim_exit(&self, pane: &Pane, attachment: Option<u64>) -> Option<(OutputAttachment, Value)> {
    let output = self.output.lock().unwrap_or_else(|e| e.into_inner());
    let current = output.as_ref()?;
    if attachment.is_some_and(|id| id != current.id) {
        return None;
    }
    let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
    if !state.to_report(current.id) {
        return None;
    }
    state.in_flight = Some(current.id);
    state.status.clone().map(|status| (current.clone(), status))
}
fn release_exit(&self, pane: &Pane, attachment_id: u64) {
    let mut state = pane.state.lock().unwrap_or_else(|e| e.into_inner());
    if state.in_flight == Some(attachment_id) {
        state.in_flight = None;
    }
}
```

`detach_output(id)` keeps its structure; its sweep becomes `if state.in_flight == Some(attachment_id) { state.in_flight
= None; }`. Lock order stays `output` -> pane map -> one pane's state. Why late acquisition cannot happen: a claim holds
`output` while it checks the attachment is current, and `detach_output` takes `output` to un-current it and then sweeps;
so every claim either precedes the sweep (which clears it) or sees a different or absent attachment and returns `None`.

### 3. Creation barrier and publication

`Engine` gains `creating: AtomicUsize` (0). `spawn` becomes `self: &Arc<Self>`, returns `Result<CreateGuard, _>`, and
right after its `stopping` check does `self.creating.fetch_add(1, AcqRel)` and builds the guard (so every early `return
Err` drops it and the count falls). On success it sets `guard.pane = Some(pane)` after the map insert and
`ever_created.store(true)`.

```rust
impl CreateGuard {
    fn pane(&self) -> &Arc<Pane> { self.pane.as_ref().expect("guard holds a pane") }
    fn publish(&self) {
        if let Some(pane) = &self.pane {
            pane.state.lock().unwrap_or_else(|e| e.into_inner()).published = true;
        }
    }
}
impl Drop for CreateGuard {
    fn drop(&mut self) {
        self.publish();
        self.engine.creating.fetch_sub(1, Ordering::AcqRel);
    }
}
fn finish_create(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, guard: &CreateGuard)
    -> Result<(), Value>
{
    let sent = queue_json(tx, json!({"t":"pane_created","pane":guard.pane().id}));
    guard.publish();
    report_existing_pane(engine, attachment_id, tx, guard.pane());
    sent
}
```

`process_request` `new_pane` arm: `Ok(guard) => finish_create(engine, attachment_id, tx, &guard)` (the guard drops at
the end of the arm, after the report). The pane is published **even when the `pane_created` send failed** (the result
is returned after `publish`), so a later attachment's scan reports it (Fable S2). The attach-time scan therefore needs
no special case for unpublished panes: every pane an earlier attachment created is published before that attachment
releases its slot.

`report_existing_pane` (blocking `send`, for connection threads) and `report_existing` (the scan; also used by `handle`
in place of the inline loop at :599-630):

```rust
fn report_existing_pane(engine: &Engine, attachment_id: u64, tx: &SyncSender<OutFrame>, pane: &Arc<Pane>) -> bool {
    let Some((_, status)) = engine.claim_exit(pane, Some(attachment_id)) else { return true; };
    if tx.send(OutFrame {
        data: encode(&json!({"t":"pane_exited","pane":pane.id,"status":status})),
        exited: Some(pane.clone()),
        close_after: false,
    }).is_err() {
        engine.release_exit(pane, attachment_id);
        return false;
    }
    true
}
```

`report_existing` collects the panes under the map lock, releases it, and calls `report_existing_pane` for each,
stopping at the first `false` (as the inline loop did with `break`).

### 4. `queue_exit` (lifecycle thread) and `orderly_shutdown`

`lifecycle_loop` still sets `status` and `reaped_at` in one `pane.state` acquisition (:485-488), then calls
`queue_exit(&e, pane.clone())` (no status argument; the claim reads it):

```rust
fn queue_exit(engine: &Engine, pane: Arc<Pane>) {
    let Some((output, status)) = engine.claim_exit(&pane, None) else { return; };
    if output.tx.try_send(OutFrame {
        data: encode(&json!({"t":"pane_exited","pane":pane.id,"status":status})),
        exited: Some(pane.clone()),
        close_after: false,
    }).is_err() {
        engine.release_exit(&pane, output.id);
    }
}
```

An unpublished pane is skipped (its exit is reported by `finish_create` or the next scan). A full channel releases the
claim (the exit stays to-report and goes out on the next attach, as in A1b-1).

`orderly_shutdown`: after the spawner barrier and `LifeMessage::Shutdown` (:229-239) and **before** the
`live_count()` wait, add `self.wait_creation(CREATE_WAIT);`. In the reporting loop, replace the inline claim with
`self.claim_exit(&pane, Some(output.id))` and on a failed `try_send` call `self.release_exit(&pane, output.id)`.

```rust
fn wait_creation(&self, limit: Duration) -> bool {
    let deadline = Instant::now() + limit;
    while self.creating.load(Ordering::Acquire) > 0 {
        if Instant::now() >= deadline { return false; }
        thread::sleep(Duration::from_millis(5));
    }
    true
}
```

### 5. `process_request` and `list`

`handle` passes `attachment_id` to `process_request` (new second parameter). The `list` arm becomes
`queue_json(tx, json!({"t":"panes","panes":list_items(engine, attachment_id)}))` with `list_items` the old body, hiding
a pane only when `in_flight == Some(attachment_id)`.

### 6. Protocol doc, CHANGELOG

`docs/ui-protocol.md` (after the `pane_exited` row, :32): one sentence — "On the attachment that created a pane,
`pane_exited` for it always follows its `pane_created`; a pane's `pane_exited` is delivered to an attachment once."
`CHANGELOG.md` one line under Unreleased. No other doc change; protocol version stays 1.

## Proven in a scratch copy (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline)

The change above (about 60 lines net of tests) was built on a scratch copy of `96417514`, with every test below.
Results, not forecasts:

| Check | Result |
|---|---|
| `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` | clean |
| `cargo test` all suites on the fix | green (`tests/pane.rs` 33 passed, three consecutive runs: 20.4 s, 21.5 s, 21.7 s; lib 26 passed) |
| Unit tests U1-U9 on `96417514` | do not compile (29 errors: `claim_exit`, `release_exit`, `wait_creation`, `finish_create`, `list_items`, `report_existing`, `CreateGuard` do not exist). This is the honest pre-fix column: a compile failure, not a behavioural red. The behavioural red evidence is the mutants below, each of which re-creates one pre-fix behaviour. |
| Integration tests I1, I2 on `96417514` | green. The races are not reachable from a socket client on a normal run (Fable probe: `pane_exited` first in 0 of 100 runs), so these two guard the normal path and the barrier's visible outcome, not the races. |
| Mutants M-a..M-j on the fix | all ten red on the named test, none compile-failed (table below) |

Estimated size for the worker: one file of production changes (`session.rs`, about 60 lines net), 9 unit tests, 2
integration tests, 1 fixture. One Luna run.

## Tests

Fixture added (mode 0700 copy, like the others): `exit-now.sh` — `#!/bin/sh` then `exit 3`, nothing else. (Not `exit3.sh`,
which waits for `$GO_FILE` and so cannot exit before publication; Astra B5.) No new fixture prints a READY marker, so no
echo control is needed here.

Unit tests (`src/server/session.rs`, in the existing `#[cfg(test)] mod tests`, which gains `use super::*;`). Common
helpers: `Rig` (an `Engine::new()` whose `Drop` calls `engine.stop()`), `new_guard` (calls `engine.spawn(24, 80,
[("SHELL","/bin/cat")], None)`: a real PTY running `/bin/cat`, alive until `stop`), `published_pane` (guard dropped),
`attach(engine, id, capacity)` (builds an `OutputAttachment` over a `sync_channel`, calls `attach_output`),
`mark_exited` (sets `status` directly), `in_flight(pane)`, `kinds(rx, wait)` (the `t` of every queued frame). No test
sleeps to win a race; each interleaving is an explicit call order.

U1. `stale_owner_cannot_hide_exit` — exited, published pane with `in_flight = Some(1)` (a stale owner); attach id 2;
    `list_items(2)` shows the pane; `report_existing(2)` queues exactly one `pane_exited`; `in_flight == Some(2)`;
    `list_items(2)` now hides it (positive control).
U2. `late_acquisition_refused_after_detach` — attach 1, `detach_output(1)`: `claim_exit(pane, Some(1))` is `None`;
    attach 2: `claim_exit(pane, Some(1))` is `None` and `in_flight` stays `None`; `claim_exit(pane, Some(2))` succeeds
    (control) and sets `Some(2)`; a further `claim_exit(pane, Some(1))` is `None` and leaves `Some(2)`.
U3. `failed_send_clears_only_its_own_claim` — `in_flight = Some(2)`; `release_exit(pane, 1)` leaves `Some(2)`;
    `release_exit(pane, 2)` clears it.
U4. `list_hides_only_the_current_attachments_claim` — `in_flight = Some(1)`: `list_items(2)` has the pane,
    `list_items(1)` does not.
U5. `exit_waits_for_publication_and_follows_created` — a guard (pane unpublished) and attachment 1 (capacity 8);
    `mark_exited`; `queue_exit` queues nothing and leaves `in_flight == None`; `finish_create` returns `Ok`; a second
    `queue_exit` adds nothing; the frames are exactly `pane_created`, `pane_exited`.
U6. `pane_published_even_when_created_send_fails` — attachment 1 with its receiver dropped; `mark_exited`;
    `finish_create` returns `Err`; **before the guard drops**, the pane is `published` and `in_flight == None`;
    `detach_output(1)`, attach 2, `report_existing(2)` queues one `pane_exited`.
U7. `full_channel_releases_the_claim` — attachment 1 of capacity 1 holding one filler frame; `queue_exit` leaves
    `in_flight == None`; after draining, a second `queue_exit` delivers one `pane_exited` and `in_flight == Some(1)`.
U8. `creation_wait_is_counted_and_bounded` — no guard: `wait_creation(0)` is true; with a guard, `creating == 1`,
    `wait_creation(60 ms)` is false after at least 60 ms; after the drop, `creating == 0` and `wait_creation(0)` is true.
U9. `shutdown_waits_for_creation_then_reports_exit_once` — a guard (pane unpublished, the child alive), attachment 1
    (capacity 16); `orderly_shutdown` runs on another thread; the test waits until `stopping` is true, then asserts no
    frame arrives for 1.5 s (the shutdown SIGHUPs the child, so without the wait a `bye` would come within about 0.3
    s); then `finish_create` and drop the guard; the thread joins; the frames are exactly `pane_created`,
    `pane_exited`, `bye` (the pane's exit sent once, by whichever of `finish_create` or the shutdown claimed first).

Integration (`tests/pane.rs`; new helpers none, `Client::send`/`read` exist):
I1. `fast_exit_reports_created_then_exited_then_bye` — `exit-now.sh` as the only pane; raw reads after `new_pane`
    (not `read_reply`, which would hide the order): `pane_created`, `pane_exited` (same pane, `code` 3), `bye`; the
    server exits 0 within 8 s. The last pane's fast exit through the daemon path (Astra B2, normal-path outcome).
I2. `exit_while_detached_reported_once_on_reattach` — a `cat.sh` pane stays alive; an `exit3.sh` pane waits for
    `GO_FILE`; the client detaches, the file is created, the child is gone (poll `kill(pid, 0)`); reattach with a
    retry loop (as `pane_survives_detach_and_reattach` :190-210); the **first** frame is `pane_exited` for the finished
    pane (code 3); `list` then shows only the live pane.

Every existing test in `tests/pane.rs` (31) and the other suites stays green unchanged.

## Mutants (each a compiling single-site change, applied once, run against its named test on the fix)

| Id | Change in `session.rs` | Named test | Result |
|---|---|---|---|
| M-a | `to_report`: `self.in_flight != Some(attachment_id)` -> `self.in_flight.is_none()` (a stale owner hides) | U1 | red |
| M-b | `claim_exit`: the attachment-mismatch `return None` can never fire (`id != current.id && false`) | U2 | red |
| M-c | `release_exit`: clears `in_flight` unconditionally | U3 | red |
| M-d | `list_items`: hide when `in_flight.is_some()` | U4 | red |
| M-e | `to_report`: drop `&& self.published` | U5 | red |
| M-f | `finish_create`: `publish()` only if the `pane_created` send succeeded | U6 | red |
| M-g | `queue_exit`: drop the `release_exit` on a failed `try_send` | U7 | red |
| M-h | `wait_creation`: `while false` | U8 | red |
| M-i | `orderly_shutdown`: drop the `wait_creation(CREATE_WAIT)` call | U9 | red |
| M-j | `claim_exit`: do not set `in_flight` | U7 | red |

Results above were produced on the scratch copy (see "Proven"); the worker re-runs them on its tree and Claude re-runs
them at verify. Each is applied with a count check (`count == 1`), run alone against its named test, and reverted.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-5; unit tests U1-U9 and the helpers |
| `tests/pane.rs` | I1, I2 |
| `tests/fixtures/exit-now.sh` | new |
| `docs/ui-protocol.md` | item 6, one sentence |
| `CHANGELOG.md` | item 6, one line |

No `Cargo.toml`, `daemon.rs`, `listen.rs`, `wire.rs` or README change. `exit3.sh`, `exit1s.sh`, `producer.sh` and every
existing test unchanged.

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all suites, twice), `cargo deny
  check`, on the operator's Mac by the worker; CI covers Ubuntu and macOS.
- `#![forbid(unsafe_code)]`; no new crate; no print macros under `src/server/`; no input, output or cell text in any
  log or error. LF line endings.
- Lock order `output` -> pane map -> one pane's state -> that pane's parser. No lock is held across a send or a wait.
  `claim_exit` is the only place `in_flight` is set.
- Unit tests build panes through `Engine` with a real PTY running `/bin/cat`; they never set `in_flight` or `status`
  except through the helper (`mark_exited`) or to model a stale owner (U1, U3, U4).

## What NOT to do

- No protocol change: no new message, field, env var or knob; `docs/ui-protocol.md` gets the one sentence only.
- No updater, `subscribe`, `rows`, `resync`, permits or `OutFrame` field change; those are A1b-2b.
- Do not change `daemon.rs`; do not change the 2 s kill escalation, the writer or the write timeout.
- Do not add an `exit_pending` flag or a second place that sets `in_flight`.
- Do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; do not use `--no-verify`; leave changes in
  the t-rex working tree.

## Contract readers

Contract changed: `PaneState.in_flight` (type), `PaneState.published` (new), `queue_exit` and `process_request`
signatures, `Engine::spawn` return type. Greps run on `96417514`:

- `in_flight` — writers/readers, all in `src/server/session.rs`: :43 (field; type changes), :221-222 (`detach_output`
  sweep; changes to `== Some(id)`), :259-262 and :283 (`orderly_shutdown`; replaced by `claim_exit`/`release_exit`),
  :368 (`spawn_loop` initialiser; `None` plus `published: false`), :529-532 and :549 (`queue_exit`; replaced), :609-612
  and :627 (attach-time scan in `handle`; replaced by `report_existing`), :676 (`list`; compares the current id).
  `grep -n in_flight src tests` finds nothing outside this file.
- `queue_exit(` — definition :520, one caller :491 (`lifecycle_loop`); signature loses `status`.
- `engine.spawn(` / `.spawn(` returning a pane — one caller, :698 (`process_request` `new_pane`); `daemon.rs:110` and
  `pty.rs:92` are `thread::scope::spawn` and `Command::spawn`, unrelated.
- `process_request(` — definition :663, one caller :644 (`handle`); gains `attachment_id`.
- `orderly_shutdown` — public, one caller `src/server/daemon.rs:131`; signature unchanged.
- `live_count` — `daemon.rs:120`, `session.rs:240`; unchanged. `was_created` — `daemon.rs:119`; unchanged.
- `status` readers (`input`, `resize`, `close_pane`, `snapshot`, `send_snapshot`, `live_count`): :183, :714, :756,
  :793, :811, :824; unchanged (they test `status.is_some()`, not `in_flight`).
- Writer thread (:576-598): removes a pane from the map after writing a frame whose `exited` is set; unchanged.
- `docs/ui-protocol.md` :24, :32 (writer: this child, one sentence). Readers of the protocol: `src/wire.rs` (unchanged),
  `src/client/connect.rs` (unchanged), `tests/wire.rs` (unchanged), `tests/pane.rs` `read_reply` :170-179 (unchanged;
  it still buffers a `pane_exited`), A2's client (future).
- Env vars and files: none read or written by this change.

## Acceptance

```yaml
must:
  - id: M1
    text: A pane's pane_exited is delivered to an attachment exactly once, and a stale owner from an earlier attachment can neither hide an exit from a later attachment, show a queued pane in that attachment's list, nor be cleared by the wrong attachment.
  - id: M2
    text: On the attachment that created a pane, pane_created precedes pane_exited; a pane becomes reportable to later attachments even when its pane_created could not be sent.
  - id: M3
    text: The server does not send bye or exit while a pane creation is in progress (bounded at 7 s), so the exit of a last pane that exits at once is still delivered, after pane_created and before bye.
must_not:
  - id: N1
    text: A claim for an attachment that is no longer current changes a pane's in_flight mark, a failed send clears a newer owner's mark, a stale mark hides an exit or a pane from a newer attachment, or a claimed exit is left claimed after its send failed.   # mutants: M-a (U1), M-b (U2), M-c (U3), M-d (U4), M-g (U7), M-j (U7)
  - id: N2
    text: pane_exited is queued for an unpublished pane, or a pane stays unreported for later attachments because its pane_created send failed.   # mutants: M-e (U5), M-f (U6)
  - id: N3
    text: orderly_shutdown proceeds, or the creation counter reads zero, while a creation is in progress; or the exit of a pane created during shutdown is sent twice or after bye.   # mutants: M-h (U8), M-i (U9)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; existing tests unchanged and green; unit tests U1-U9 do not compile on 96417514 (compile failure recorded as the pre-fix column); mutants M-a..M-j applied (count==1), each red on its named test
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the new exit-handling code ten different ways. Each sabotage must be caught by its own test, which proves the tests can really see the bugs: a closed pane's exit message no longer gets lost or doubled across detach and reattach, and it never arrives before the message that the pane was created."
  - id: E2
    kind: offline
    proves: [M1, M2, M3]
    command: by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the exit handling is steady before live screen updates are built on top of it."
interface:
  - src/server/session.rs claim_exit, release_exit, wait_creation, finish_create, report_existing, list_items, queue_exit (module-private; unit-test seams)
  - docs/ui-protocol.md v1 messages unchanged (pane_created before pane_exited sentence added)
```

## Definition of Done

- All of "Change" items 1-6 present; tests U1-U9, I1, I2 present and green; the 31 existing `tests/pane.rs` tests and
  every other suite unchanged and green, twice.
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git diff --stat` lists exactly the five files in the Files table (plus nothing under `Cargo.*`, `daemon.rs`,
  `listen.rs`).
- Mutants M-a..M-j each applied alone and red on the named test (the worker may report that it ran them; Claude re-runs
  them at verify).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in (A1b-2 rev 2 reviews; the same table is in A1b-2b)

Every finding id of both blind reviews of rev 2 appears once. "2a" = applied here, "2b" = applied in the sibling spec,
"rejected" = not applied, with the reason.

| Id | Finding (short) | Where | Disposition |
|---|---|---|---|
| Astra B1 | shutdown can bypass final updates (status visible before the exit is recorded) | 2a + 2b | 2a: derived predicate `to_report`, one critical section (decision C); 2b: the updater-side wait and the exit rule |
| Astra B2 | publication can lose the last pane's exit | 2a | applied: creation count before the spawn request, `wait_creation` in `orderly_shutdown`, publish even on failure; test U9, I1 |
| Astra B3 | permits do not make an update atomic | 2b | one update is one channel entry |
| Astra B4 | `T_REX_TEST_MARKER` stripped by `pty.rs` | 2b | marker env renamed `MARKER_FILE` |
| Astra B5 | `exit3.sh` cannot exercise a fast exit | 2a + 2b | 2a: new `exit-now.sh`, unit tests make the order explicit (I1, U5, U9); 2b: subscribed variant |
| Astra B6 | final-screen contract contradicts recovery | 2b | operator decision 2026-12-12 recorded; one open question listed |
| Astra S1 | stale producer can acquire after detach (late acquisition) | 2a | applied: claim under the `output` lock (U2) |
| Astra S2 | ordinary updates during resync | 2b | phases `NeedResync`/`ResyncSent` suppress updates |
| Astra S3 | one-second shutdown wait vs a slow snapshot | 2b | wait bound above the write timeout; argument in 2b |
| Astra S4 | per-pane cost limiter is not an attachment bound | 2b | attachment-wide duty cycle |
| Astra S5 | PTY echo defeats tests 3 and 5 | 2b | fixtures turn echo off before READY (proved, with an echo-on control) |
| Astra S6 | resize and sequencing interleavings are nondeterministic | 2b | unit tests with explicit calls and a hook |
| Astra S7 | tests 8 and 15 timing and masking | 2b | progress file, reads resume, controlled oversized diff in a unit test |
| Astra S8 | test 14 baselines and a stuck join | 2b | completed-request baselines, bounded poll |
| Astra N1 | Goal cites item 6 for the race fixes | 2a | the race fixes are this child's items 2-5; the Goal names them |
| Astra N2 | knob said to catch M-l | 2b | the knob is removed; seams replace it |
| Fable B1 | stale `in_flight = Some(X)` can hide an exit forever | 2a | applied: ids compared by every reader (`to_report`, `list_items`), plus claims under the `output` lock; U1, U2 include "set after detach, send succeeds, never written" |
| Fable B2 | M-m not caught by test 13 | 2a | the unpublished case is caught by unit U5 (M-e); I1 is a normal-path guard; rejected: a test-only delay before `pane_created` (a seam by call order is deterministic and needs no knob) |
| Fable B3 | M-o not caught by test 9 | 2b | unit test with the exit pending while shutdown runs; no knob |
| Fable B4 | test 8 evicts its own client | 2b | the client resumes reading at 2 s regardless of the marker |
| Fable S1 | duplicate `pane_exited` after the wait expires | 2b | the claim is one critical section; the updater forgets a claimed pane |
| Fable S2 | unpublished forever after a failed `pane_created` send | 2a | applied: publish regardless; U6; rejected alternative: mark all panes published at attach (a pane mid-creation must stay unreported) |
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
