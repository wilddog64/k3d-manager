# t-rex v0.0.2 child A1b-2b-1b — the final screen (rev 7)

**Status:** DRAFT — rev 7, 2026-12-12 (Claude). Second of three children cut from the A1b-2b rev 3.3 spec; **depends on 2b-1a LANDED** ([`t-rex-v0.0.2-child-a1b2b1a-subscribe-shutdown.md`](t-rex-v0.0.2-child-a1b2b1a-subscribe-shutdown.md)). **The split of rev 6 (2b-1) into 2b-1a and this child is Claude's decision, accepted by the coordinator, not yet put to the operator.** This child adds the final screen: a pane that exits while the subscribed client has no current picture of it is reported with its complete last screen, then `pane_exited` (the operator's decisions OQ1 "Yes" and F "go with your recommendation", 2026-12-12). It also carries what the final screen needs to be correct: the reader's rule for when its last read is done (`reader_done`), a resize that cannot change a screen after the pane exited (`resize_checked`), and the decision of a `snapshot` for an exited pane under the sequencing lock. **Size: 75 lines added, 24 removed (net 51) of production code over 2b-1a** (so 648 added and 67 removed against `05324821` for 2b-1a and this child together). OQ2 stays open and is 2b-1a's; this child adds no bound. **Proven this revision:** the second commit of the scratch clone at `/private/tmp/claude-501/s/637390814052/scratchpad/trex-p1/`, run as its own stage; see "Proven". Intents pending.
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Split from:** [`t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md) (rev 6, now the SPLIT note). Previous: 2b-1a. Next: [`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md) (parked; depends on this child).
**Depends on:** 2b-1a LANDED on `v0.0.2` (it has not landed yet; the clone's first commit is its prototype)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"

## Goal

After this child, when a pane ends and the subscribed client has no current picture of it (no snapshot taken since its last
change, or one that is out of date), the client receives the pane's **complete last screen** as one update and then
`pane_exited`, so a short-lived program's output is not lost (OQ1). A client that already has a current picture gets only
`pane_exited`. The screen is built only after the pane's reader has read everything the program wrote (`reader_done`). The
one exception is rule F: a last screen that does not fit in one update (over 4 MiB, a screen of about 1000 by 1000 cells)
is not sent, and only `pane_exited` is.

Out of scope: everything 2b-1a does, `rows` frames and row hashing (the rows child), the UI client (A2).

## Operator decisions this child implements (2026-12-12)

- **OQ1: "Yes".** A pane with no baseline (not synced, or synced before its last change) gets its complete final screen, then
  `pane_exited`. Under 2b-1a such a pane gets `pane_exited` only.
- **F: "go with your recommendation".** A final screen over 4 MiB (one update) is not sent; the exit is still reported. The
  last screen is lost only for a single screen over 4 MiB. The final screen is never retried, so it cannot hold the exit back.
- **Protocol text for `resync` (coordinator ruling 7, rev 7):** the client marks its displayed screen stale and **keeps
  showing it** until the full replacement `screen` arrives; the protocol text must never tell the client to throw its
  screen away on `resync`. (Astra's S5 about the rows child stays open on the rows child.)

## Before You Start

Read the 2b-1a spec first; it is the base. This child is a small change on top of 2b-1a's code. Rules, helpers and lock order
are 2b-1a's. Prototype: `git diff a4c66b1 ed973b3` in the kept clone `trex-p1` (the second commit over the first).

## Change

The code below is the prototype that ran (`cargo clippy -D warnings` clean), the second commit of the kept clone.

### 1. The reader is done, and it stops on a quiet poll (`src/server/session.rs`)

- `PaneState` gains `reader_done: bool` (false); `ReaderDone(Arc<Pane>)`, created at the top of `reader_loop` so it runs on
  every exit path, sets it in `Drop`.
- **The reader's cut-off after reaping (Astra rev 5 S2).** 2a's `reader_loop` stopped 200 ms after `reaped_at` even when the
  poll that round had returned data, so a reader delayed behind a large clone could consume one 16 KiB chunk and leave more
  buffered, and `reader_done` would then certify an incomplete screen. Here: after reaping the reader stops on a **quiet
  poll** (the 50 ms poll returned no `POLLIN`) once 200 ms have passed (`READER_QUIET`), and always once 2 s have passed
  (`READER_CAP`, so a grandchild that keeps writing cannot hold it).

```rust
const READER_QUIET: Duration = Duration::from_millis(200);
const READER_CAP: Duration = Duration::from_secs(2);
// in reader_loop, replacing the 200 ms test (plus `let ready = flags.contains(PollFlags::POLLIN);`):
if state.reaped_at.is_some_and(|at| {
    at.elapsed() >= READER_CAP || (!ready && at.elapsed() >= READER_QUIET)
}) {
    break;
}
```

  No existing test pins the old 200 ms rule (searched: `grep -n "reaped_at" src/server/*.rs tests/*.rs`).
- `resize_checked` is the `resize` arm's body after its argument checks. It re-tests `status` under the same `state` guard
  that makes the resize atomic with the exit (Astra S1: without it the early check can pass, the lifecycle thread sets
  `status`, the reader finishes, and the updater reads a "final" `generation` that the resize then changes). The arm's early
  check stays. 2b-1a's `resize` arm called `resize_pane` after the PTY resize; this child moves that code into the function:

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

### 2. The final screen and the exit step (`updater_pass`)

`final_screen` builds the last screen as one update through `snapshot_stream`, which now takes an `allow_exited` flag (the
exit step is allowed to read a pane that has exited; a client's `snapshot` is not) and stops at the first frame that takes the
total over `UPDATE_BYTES`:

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
```

`SnapErr` gains `Over`. `snapshot_stream` takes `allow_exited: bool`; `send_snapshot_marked` passes `false`. The exit step in
`updater_pass` (the whole function as prototyped; 2b-1a's has `exit_ready = owed` and no baseline block):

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

How the exit step reads, per pane, in order (the rest is 2b-1a's):
- **Exit step** (`owed && reader_done`; 2b-1a's was `owed`). Baseline = `Synced` at the pane's current `generation` and
  `size_epoch`. No baseline: build the final screen; over budget -> no screen, rule F, ready at once, so an over-budget screen
  never holds the exit back; otherwise `admit_update` the screen as one entry: `Deferred` leaves the pane for a later tick
  (nothing changed, no permit held), `Sent` records the screen as the client's baseline. Ready -> as in 2b-1a (claim,
  `pane_exited`, release on failure before dropping the claim).
- The `NeedResync` step is skipped for a pane whose exit is owed and whose reader is done (it would send a `resync` the
  client can never answer).
- An ended pane that was announced at subscription (2b-1a item 3) goes through this same step, so a full channel is retried.
- `updater_owes` does not depend on `reader_done` (S1: shutdown must wait for a pane whose reader is still draining).

### 3. A snapshot is decided under the sequencing lock (`process_request`)

For a subscribed attachment the `snapshot` arm no longer has its early `status` check: it locks `sent` first and the
exited-or-not decision is made under `sent` and the pane's `state` guard (Neon B2, Fable B1, Astra B4). Without that, the
early check could pass, the exit step could then send the final screen and drop the pane, and the client's `snapshot` would be
answered after it with a second full `screen` for a pane the client has been told ended. An unsubscribed attachment keeps the
early check. The arm as prototyped (the whole function, the changed parts are the `snapshot` and `resize` arms):

```rust
fn process_request(
    engine: &Arc<Engine>,
    attachment_id: u64,
    kind: Option<&str>,
    v: &Value,
    tx: &SyncSender<OutFrame>,
    sub: &mut Option<Subscription>,
) -> Result<(), Value> {
    match kind {
        Some("subscribe") => {
            let s = sub.get_or_insert_with(|| start_subscription(engine, attachment_id, tx));
            let mut st = s.sent.lock().unwrap_or_else(|e| e.into_inner());
            subscribe_attachment(engine, attachment_id, tx, &mut st, &|| {})
        }
        Some("detach") => Ok(()),
        Some("list") => send_list(engine, attachment_id, tx),
        Some("new_pane") => {
            let (Some(raw_rows), Some(raw_cols)) = (number(v, "rows"), number(v, "cols")) else {
                return Err(error("malformed message", Some("new_pane"), None));
            };
            let rows = raw_rows.clamp(1, 1000) as u16;
            let cols = raw_cols.clamp(1, 1000) as u16;
            let env = env_pairs(v.get("env"));
            let cwd = v.get("cwd").and_then(Value::as_str).map(str::to_owned);
            match engine.spawn(rows, cols, env, cwd) {
                Ok(guard) => match sub.as_ref() {
                    Some(s) => {
                        let mut st = s.sent.lock().unwrap_or_else(|e| e.into_inner());
                        finish_create_subscribed(engine, attachment_id, tx, &guard, &mut st)
                    }
                    None => finish_create(engine, attachment_id, tx, &guard),
                },
                Err(msg) => Err(error(msg, Some("new_pane"), None)),
            }
        }
        Some("input") => {
            let id = number(v, "pane");
            let Some(id) = id else {
                return Err(error("malformed message", Some("input"), None));
            };
            let Some(p) = engine.get(id) else {
                return Err(error("unknown pane", Some("input"), Some(id)));
            };
            if p.state
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .status
                .is_some()
            {
                return Err(error("pane exited", Some("input"), Some(id)));
            }
            let Some(a) = v.get("data").and_then(Value::as_array) else {
                return Err(error("malformed message", Some("input"), Some(id)));
            };
            if a.len() > CHUNK_LIMIT {
                return Err(error("input too large", Some("input"), Some(id)));
            }
            let mut bytes = Vec::with_capacity(a.len());
            for n in a {
                let Some(x) = n.as_u64().filter(|x| *x <= 255) else {
                    return Err(error("malformed message", Some("input"), Some(id)));
                };
                bytes.push(x as u8);
            }
            let send_result = p.input.try_send(bytes);
            let mut state = p.state.lock().unwrap_or_else(|e| e.into_inner());
            match send_result {
                Ok(()) => state.input_stalled = false,
                Err(TrySendError::Full(_)) => {
                    if !state.input_stalled {
                        state.input_stalled = true;
                        fixed_stderr("t-rex serve: pane input dropped (pane not reading)");
                    }
                }
                Err(TrySendError::Disconnected(_)) => {}
            }
            Ok(())
        }
        Some("resize") => {
            let Some(id) = number(v, "pane") else {
                return Err(error("malformed message", Some("resize"), None));
            };
            let Some(p) = engine.get(id) else {
                return Err(error("unknown pane", Some("resize"), Some(id)));
            };
            if p.state
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .status
                .is_some()
            {
                return Err(error("pane exited", Some("resize"), Some(id)));
            }
            let (Some(raw_rows), Some(raw_cols)) = (number(v, "rows"), number(v, "cols")) else {
                return Err(error("malformed message", Some("resize"), Some(id)));
            };
            let rows = raw_rows.clamp(1, 1000) as u16;
            let cols = raw_cols.clamp(1, 1000) as u16;
            resize_checked(&p, rows, cols)?;
            Ok(())
        }
        Some("close_pane") => {
            let Some(id) = number(v, "pane") else {
                return Err(error("malformed message", Some("close_pane"), None));
            };
            let Some(p) = engine.get(id) else {
                return Err(error("unknown pane", Some("close_pane"), Some(id)));
            };
            if p.state
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .status
                .is_some()
            {
                return Err(error("pane exited", Some("close_pane"), Some(id)));
            }
            let _ = engine.life_tx.try_send(LifeMessage::Close(id));
            Ok(())
        }
        Some("snapshot") => {
            let Some(id) = number(v, "pane") else {
                return Err(error("malformed message", Some("snapshot"), None));
            };
            let Some(p) = engine.get(id) else {
                return Err(error("unknown pane", Some("snapshot"), Some(id)));
            };
            match sub.as_ref() {
                Some(s) => {
                    let mut st = s.sent.lock().unwrap_or_else(|e| e.into_inner());
                    let mark = send_snapshot_marked(&p, tx)?;
                    if let Some(ps) = st.panes.get_mut(&id) {
                        record_snapshot(ps, mark);
                    }
                    Ok(())
                }
                None => send_snapshot(&p, tx),
            }
        }
        Some(_) => Err(error("unknown message", None, None)),
        None => Err(error("malformed message", None, None)),
    }
}
```

### 4. A pane in `ResyncSent` at exit

(a) The snapshot is handled first: it takes `sent`, queues its `screen`, sets `Synced`; the exit step then finds a baseline
and sends `pane_exited` only. (b) The exit step runs first: it queues the final screen as one entry and `pane_exited`, and
drops the pane; the client's `snapshot` is then answered `error` `pane exited` (or `unknown pane`), decided under `sent`. They
cannot interleave: both hold `sent`, the final screen is one channel entry, the writer writes an entry's frames contiguously.

### 5. Protocol doc, CHANGELOG

`docs/ui-protocol.md` (2b-1a's section is extended): **last screen.** When a pane ends and your picture of it is not current,
the server sends its complete last screen (one `screen` set, then `pane_exited`); a client that is current gets
`pane_exited` only. A last screen over 4 MiB is not sent. **`resync` and the picture you show:** `resync` means your picture
is stale; **mark it stale and keep showing it until the full replacement arrives; do not clear it on `resync`**. A `screen`
that arrives for a pane after its `pane_exited` is the last screen of that pane's final update only if it was queued before
`pane_exited` (ignore a `screen` that arrives after `pane_exited`). Update the sentence of 2b-1a's text that says nothing
promises a last screen. CHANGELOG one entry. README: not in this child (2b-2 writes the README line; exception recorded in the
parent).

## Size

Production code over 2b-1a (second commit, `src/server/session.rs` above the test module): **75 lines added, 24 removed (net
51)**; 2b-1a is 577 added, 47 removed (net 530). Together 648 added, 67 removed (net 581) against `05324821`. `updater_pass`
grows from 92 to 113 lines, `final_screen` is 14, `resize_checked` is 15. This child is well under 420.

## Proven in a scratch clone (Claude, 2026-12-12; operator's Mac, Darwin 25.5.0 arm64, rustc 1.100.1, cargo offline, `nice -n 15`, `-j 2`, one cargo command at a time; cargo started with the three credential variables unset)

| Check (whole feature = second commit `ed973b3` of the clone) | Result |
|---|---|
| `cargo fmt --check` | clean |
| `cargo clippy --offline -j 2 --all-targets -- -D warnings` | clean |
| `cargo test --offline -j 2`, all suites | lib 76 passed (70 of 2b-1a + 6 new); `tests/pane.rs` 41 passed (unchanged from 2b-1a, 20.9 s); init 6, once 7, runtime 6, socket 9, source 4, static_scan 6, wire 9; 0 failed |
| `python3 mutants/run_mutants.py --stage b` | 41 mutants (the 33 of 2b-1a and these 8), all red on their named tests, exit 0; M-ap, which survived in rev 6, is red |
| Hang hunt | lib suite 50 runs, 0 failures, 0 hangs; the 7 integration tests 20 runs each, 0 failures, 0 hangs (details in 2b-1a "Proven") |
| Flaky reader test | the rev 6 U36 failed once in 30 runs (a 40 ms writer against a 50 ms silent poll); the rewrite holds `pane.parser.lock()` while writing; passes in all 50 lib runs |


**Not proven here:** CI on Ubuntu, `cargo deny check`, the rows child, and any behaviour of a real client.

## Tests

No new integration test and no new fixture: every `tests/pane.rs` test is 2b-1a's, unchanged. (2b-1a's I16 and I17 still
pass: the pane in them has no baseline when it exits and its final screen is part of what the client receives.) Unit helpers
added: `screen_text(frames)` (the text of the `screen` frames), `big_pane` (a 1000 by 1000 pane).

### Unit (`src/server/session.rs`, module `tests`; 6 new, 4 renamed, 6 changed)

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

- U26 `snapshot_is_decided_under_the_sequencing_lock` (Neon B2; Fable B1, Astra B4) — the test holds `sent`; two
  `process_request` `snapshot` calls start on other threads, one for a pane that is **already exited** and one for a live
  pane; after 300 ms neither has returned (so no early check answers the exited pane); after the release the exited pane's
  call returns `Err` `pane exited` and its entry is unchanged, the live pane's call returns `Ok`, its entry is `Synced`,
  and the channel holds one `screen`.

- U26b `a_live_pane_that_exits_while_the_snapshot_waits_gets_the_error` — as above for a live pane that is marked exited
  while the call waits: `Err` `pane exited`, entry unchanged, nothing queued.

- U30 `resize_rechecks_the_exit_under_the_state_guard` (Astra S1) — `resize_checked` on a pane whose `status` is set
  returns `Err` `pane exited` and leaves `generation` and `size_epoch` at 0; on a live pane it returns `Ok`, both become 1
  and `size` is the new size.

- U36 `reader_keeps_reading_ready_data_after_reaping_until_a_quiet_poll` (S2) — the pane's own reader (no second reader);
  `reaped_at` set 100 ms in the past; six markers (`CHUNK1`..`CHUNK6`) written to the PTY 40 ms apart, so data is still
  ready after 200 ms; the reader ends on its own within 2 s, and the parser screen holds all six markers. (The old rule
  stops at 200 ms and loses the last ones.) M-av.

- U37 `reader_stops_at_the_hard_cap_even_while_data_keeps_coming` — `reaped_at` set `READER_CAP` in the past, a thread
  writes a line every 20 ms for as long as the test runs; `reader_done` is true within 1 s while the writing continues.
  M-aw (positive control: U36 shows the reader does continue below the cap).


**2b-1a tests that change (expected frames gain the final `screen`, or the reader-done condition is added).** Landed in 2b-1a with
`exit_ready` = `mark_exited`; here `exit_ready` also sets `reader_done`:

| 2b-1a test | Change here |
|---|---|
| U14 `exit_without_a_baseline_sends_only_the_exit` | replaced by U14 above |
| U14b `a_full_channel_holds_the_exit_back` | replaced by U14b above |
| U15 `shutdown_waits_for_the_updater_then_reports_once` | frames `screen`, `pane_exited`, `bye` (the pane has no baseline) |
| U16 `shutdown_claim_during_the_pass_never_duplicates_the_exit` | frames `screen`, `pane_exited`, `bye` |
| U23 `the_pass_holds_the_sequencing_lock_it_takes_itself` | final frames `resync`, `screen`, `pane_exited` (the dying pane carries its final screen) |
| U24 `a_pane_created_on_a_subscribed_attachment_is_announced_whole` | the exited pane now sends its screen first |
| U29 `a_pane_that_exits_during_subscribe_is_owed_to_the_updater` | frames after one pass: `subscribed`, `screen`, `pane_exited`; the hook's "nothing queued" assertion stays |
| U31 `shutdown_waits_for_a_slow_writer_to_finish_exit_and_bye` | renamed `..._finish_screen_exit_and_bye`; the writer receives `screen`, `pane_exited`, `bye` |
| U33 `announcement_takes_an_ended_undelivered_pane_and_the_updater_retries_the_full_channel` | the first pass after the drain sends the `screen`, the next pass sends `pane_exited` |
| U35 `updater_owes_counts_every_owed_exit` | renamed `..._whether_or_not_the_reader_is_done`; adds the `reader_done` independence case (M-au) |

Sleep-dependence check (coordinator ruling 1): U36 holds `pane.parser.lock()` in a block while it writes six markers 40 ms
apart (the reader blocks in `feed`, so its ready-data state is certain, not timed), then drops the lock; it passes 20 of 20
and fails 20 of 20 under the old rule (`at.elapsed() >= READER_QUIET`). U37 writes every 10 ms against a 50 ms poll (a
margin of five); its only timing claim is that the reader stops within 1 s of a cap that has already expired.

## Mutants (8, each a compiling single-site change, applied once with a count check, run alone against its named test)

All 8 are in the table of the kept runner (`python3 mutants/run_mutants.py --stage b` runs 41: 8 here and 33 of 2b-1a, which
are red in this stage too); each is red on its named test.

| Id | Change | Named test | Result |
|---|---|---|---|
| M-aa | exit step sends `pane_exited` without the final screen when there is no baseline | U14 | red |
| M-ab | an over-budget final screen is treated as `Deferred` (`continue`) | U14c | red |
| M-ac | the final-screen path drops the `SentState` guard before `before_queue` | U23 | red |
| M-ad | the `snapshot` arm checks `status` before taking `sent` again (B2 undone) | U26 | red |
| M-ak | `resize_checked` does not recheck `status` | U30 | red |
| M-au | `owed_to_updater` also requires `reader_done` (S1 undone) | U35 | red |
| M-av | the reader stops 200 ms after reaping even with data ready (S2 undone) | U36 | red (rev 7: the rewritten U36) |
| M-aw | no hard cap on the reader | U37 | red |

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | items 1-4; the unit tests above and helpers `screen_text`, `big_pane`; the ten 2b-1a tests in the table |
| `docs/ui-protocol.md` | item 5 |
| `CHANGELOG.md` | item 5, one entry |

No change to `tests/pane.rs`, `Cargo.toml`, `daemon.rs`, `listen.rs`, `wire.rs`, `README.md` or any fixture.

## Rules

- The rules of 2b-1a apply unchanged: `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all
  suites, twice), `cargo deny check`; one cargo run at a time, started with `nice -n 15` and `-j 2`, with
  credential variables inherited from the login shell unset (`env -u ..`); never print or dump the
  environment.
- `#![forbid(unsafe_code)]`; no new crate; no print macros under `src/server/`; no input, output or cell text in any log or
  error.
- No lock held across a send except as in 2b-1a; the final screen is built and queued under `SentState` and nothing else.
- LF line endings.

## What NOT to do

- Do not send a final screen from any code path other than the updater's exit step; do not retry an over-budget final screen.
- Do not build a final screen before `reader_done`; do not let `updater_owes` depend on `reader_done`.
- Do not tell the client (in the protocol text or anywhere) to discard its displayed screen on `resync`.
- No new test knob or environment variable; no `sleep` used to win a race (U36 holds the parser lock instead).
- No `rows` frames, no row hashing, no UI client, no version bump.
- Do not change 2b-1a's tests except the ten in the table; do not edit `producer.sh`, `fill.sh`, `exit-now.sh`, `exit1s.sh`,
  `exit3.sh`; do not update k3d-manager `memory-bank/`; do not commit, push or open a PR; no `--no-verify`.

## Contract readers

- `PaneState.reader_done`: writer `ReaderDone::drop` (the reader thread); readers the updater's exit step and `NeedResync`
  step, `owed_to_updater` (does **not** read it), the unit tests' `exit_ready`. `grep -n "reader_done" src/server/session.rs`.
- `reader_loop`'s cut-off rule: writer of the rule; readers: the reap-screen tests (`reap-screen.pl`, `tests/pane.rs`) and
  `grep -n "reaped_at"`; nothing pins the 200 ms value.
- `snapshot_stream(p, allow_exited, emit)`: callers `send_snapshot_marked` (false), `final_screen` (true).
- `resize` arm: readers of `generation`, `size_epoch` and `size` are the updater and the subscribed snapshot (2b-1a).
- `docs/ui-protocol.md` (2b-1a's section extended; readers `snapshot()` and A2's client; writer: this child).
- Env vars: none added. Protocol version stays 1 (unreleased).

## Acceptance

```yaml
must:
  - id: M1
    text: "When a pane ends while a subscribed client has no current picture of it, the client receives the pane's complete last screen as one update, then pane_exited; a client with a current picture receives pane_exited only; a last screen over 4 MiB is not sent and the exit is still reported at once."
  - id: M2
    text: "The last screen is built only after the pane's reader has read everything the program wrote: after reaping the reader keeps reading while data is ready (up to a 2 s cap) and stops on a quiet poll; a resize cannot change a screen after the pane exited; a snapshot request for an exited pane is answered with an error decided under the sequencing lock, never with a second full screen."
  - id: M3
    text: "The protocol text tells the client to mark its screen stale on resync and to keep showing it until the full replacement arrives; it never tells the client to discard the screen."
must_not:
  - id: N1
    text: "A final screen is sent before the reader is done, sent twice, sent for a pane whose client already has a current picture, retried when over budget, or allowed to hold the exit report back."   # mutants M-aa (U14); M-ab (U14c); M-au (U35)
  - id: N2
    text: "The final-screen path releases the sequencing lock before its frames are queued, or a snapshot of an exited pane is decided outside the lock."   # mutants M-ac (U23); M-ad (U26, U26b)
  - id: N3
    text: "A resize after the exit changes the screen the updater reads, or the reader stops while data is still ready, or the reader can be held forever by a grandchild that keeps writing."   # mutants M-ak (U30); M-av (U36); M-aw (U37)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: "by Claude on the operator's Mac - cargo fmt --check, clippy -D warnings, cargo test twice, cargo deny; every 2b-1a test green; the 8 mutants in the table applied with the kept runner (count==1), each red on its named test; on 2b-1a's tree U14, U14b, U14c, U26, U26b, U30, U36 and U37 do not compile or fail by assertion (final_screen, resize_checked and reader_done do not exist there)"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the final-screen code 8 different ways, each caught by its own test. In plain terms: when a program closes and your screen has not caught up with what it printed last, the server sends you its complete last screen and then says the pane ended, so you still see what a short-lived program printed last; if your screen is already current, you only get the pane-ended message; a screen too large to send is skipped without holding the message back; and the server reads everything the program wrote before it builds that last screen."
  - id: E2
    kind: offline
    proves: [M1, M2, M3]
    command: "by Claude - GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the last-screen behaviour is steady before the row updates are built on it."
interface:
  - docs/ui-protocol.md v1 last-screen text and the resync sentence
```

## Definition of Done

- Items 1-5 present; tests as listed; 2b-1a's suites unchanged and green, twice, except the ten tests in the table;
  `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo deny check` pass.
- `git status --short` and `git diff --stat` list exactly the files in the Files table.
- Every mutant in the table applied alone and red on its named test (Claude re-runs with the kept runner,
  `python3 mutants/run_mutants.py --stage b`, exit 0).
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

Carried from rev 6: Astra rev 5 S1 (`resize_checked`, U30, M-ak; `updater_owes` and `reader_done`, U35, M-au), S2 (reader
rule, U36, U37, M-av, M-aw), N1 (F wording), B2 of the sequencing lock (U26, U26b, M-ad); Neon B1/B2; Fable B1; Astra B4.
Rev 7: coordinator ruling 1 (flaky U36 rewritten: parser lock held, 20 of 20 green, 20 of 20 red under the old rule),
ruling 5 (split; Claude's decision), ruling 7 (protocol text keeps the displayed screen). Astra S5 stays open on the rows child.
