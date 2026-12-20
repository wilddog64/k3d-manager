# t-rex v0.0.2 child A1b-2b-1b: `subscribe` and `resync` (rev 11)

**Status:** LANDED — t-rex@1b197e10 (land 2026-12-19; tests verified by Claude: all 18 faults red three times, repeats 50 and 15; three green CI runs in a row, run 50585066757); rev 11, 2026-12-19 (Claude); Neon's reviews of rev 9 and rev 10 (`docs/reviews/2026-12-19-trex-a1b2b1-rev9-neon.md`, `…-rev10-neon.md`) are folded in. Verdict: READY. Second of three children after the coordinator's ruling of 2026-12-12 (one reporter per attachment). **Depends on 2b-1a** ([`t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md`](t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md)) landed. **The cut into three children (2b-1a reporter and shutdown, 2b-1b `subscribe` and `resync`, 2b-1c the final screen) is Claude's decision, made on the coordinator's ruling of 2026-12-12 (one reporter per attachment); it has not been put to the operator.** Each child lands alone and leaves the server correct.
**Intent approval words:** "Approved" (operator, 2026-12-19, to "Do you approve these two checks for the second step of t-rex v0.0.2, so Luna can build it after the first step is merged?"; E1 and E2)
**Intent approved:** operator, 2026-12-19
**Blockers:** 2b-1a landed.
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Depends on:** A1b-2a LANDED (t-rex `05324821`, branch `v0.0.2`), on top of A1b-1 LIVE-VERIFIED (`04dc0a21`, fixes `d3e3ea50`, `96417514`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Next:** 2b-1c (final screen), then 2b-2 (rows). **README exception (see 2b-1a):** no README line here; the rows child writes one for the whole feature.
**Rev 8 was proven in a scratch clone that is lost;** see "Reference code". Cargo rules as in 2b-1a.

## Changes since rev 8 (rev 9 and 10; these win over any older text below)

**Reference code:** `~/src/gitrepo/personal/scratch/trex-r8/trex` (private, not in `/private/tmp`), rebuilt 2026-12-18: `r8-a` `d61596f` = rev 8 as specified plus a probe test per finding, `r9-fix`
`be78cb8` = the fixes, all three children in one tree. Claude ran both: every probe is red on `d61596f` and green on `be78cb8`. The worker may read it; the spec decides. Every send of the reporter uses `offer` from 2b-1a.

1. **S2, a snapshot sent right after `subscribe`.** `record_snapshot` **inserts or** updates the baseline of a pane on a subscribed attachment; rev 8 only updated an existing one. A snapshot answered after
   `subscribed` and before the reporter's first pass satisfies the first `resync` of that pane: none is sent until the pane changes. On an unsubscribed attachment it still records nothing.
2. **S3, a resize to the same size.** This child introduces `resize_checked(pane, rows, cols) -> changed`, called by the `resize` arm (2b-1c only adds the exit check under `pane.state` to it). It returns early when rows and columns are unchanged: no PTY call, no new size epoch, no `resync`. A real resize wakes the reporter at once
   (`Wake::Output`) and does not wait for the fallback tick.
3. **S5.** `a_slow_reading_client_does_not_hold_shutdown_past_its_limit`: the write limit cannot be 60 s (the program accepts at most 5 s). With a 1000 ms bound the server must be gone within 4 s. SIGTERM is sent
   only when the queue is known to be full: the client asks for 60 snapshots, reads the first 28 bytes of the first answer, and then waits until its own further requests are no longer taken (a non-blocking
   write reports "would block"), which shows that the command thread is stuck in its send. The same limit for `unread_snapshots_do_not_block_shutdown_past_its_limit`.
4. The model no longer exists (2b-1a, change 6); the line about it under "Proven" and the model run in "Definition of Done" do not apply.

**New tests:** `a_snapshot_pipelined_after_subscribe_is_the_baseline`, `an_unchanged_resize_asks_for_nothing` (control `a_real_resize_asks_again`), `a_real_resize_wakes_the_reporter_without_the_tick` (the real `reporter_loop` with `tick: None`).
**New mutants:** R-b12 the baseline only updated; R-b13 no early return; R-b14 no wake after a real resize.

## Goal

A client can send `subscribe` and then is told, per pane, to `resync`: once for each live pane at subscribe, and again when
a pane's screen or size changes after the client's last `snapshot` of it (the interim rule, until the rows child makes
this finer). The client answers with an ordinary `snapshot`; the server remembers which screen that snapshot was and stops
asking until the pane changes again. The reporter of 2b-1a does all of it: `subscribe` only changes what the reporter sends.
A client that never sends `subscribe` gets no `resync` and no `subscribed`, and behaves exactly as after 2b-1a.

This child sends **no final screen**: a pane that ends reports `pane_exited` only, as after 2b-1a (2b-1c adds the final screen).

Out of scope: the final screen, rows, the UI client.

## Protocol (also written into `docs/ui-protocol.md`)

- Client to server: `{"t":"subscribe"}`. Reply `{"t":"subscribed"}` first, then (from the reporter) `{"t":"resync","pane":N}` for each live pane, once. A second `subscribe` on the same attachment is answered with `subscribed` again and changes nothing.
- Server to client: `{"t":"resync","pane":N}` means *the screen you have for pane N is not the server's*. **The client marks its screen for that pane stale and keeps showing it until the full replacement arrives**; it never clears it on `resync`. The replacement is the answer to an ordinary `snapshot` request, which the client sends.
- A client ignores a `screen` frame for a pane it has already seen exit (a late screen is not an error).
- A pane created by this client on a subscribed attachment starts with the blank screen as its baseline (generation 0, size epoch 0): if the pane printed anything before `pane_created` was queued, or prints later, the next pass sends `resync`; if it printed nothing, none is sent.
- Order guarantees: `created` before any `resync` or exit of that pane; `subscribed` before any `resync`.

## Design

1. `ReportState` gains `subscribed` and a per-pane record `PaneSent{phase, generation, size_epoch}` with `Phase::{NeedResync, ResyncSent, Synced}`. A pane pushed by the reporter or created here is recorded; the record is dropped when the exit is queued.
2. `Pane` gains `generation` (incremented by `feed` after the parser processes output) and `size_epoch` (incremented by `resize_pane`). `look(pane)` reads both under the parser lock.
3. The reporter's pass, for a live published pane on a subscribed attachment: no record means `NeedResync`; a `Synced` record whose generation or size epoch differs from `look` becomes `NeedResync`; a `NeedResync` record is offered one `resync` by `offer` and becomes `ResyncSent` only if the send succeeded (a full channel means try again next pass; nothing else is claimed).
4. The `snapshot` arm holds the sequencing lock while it queues the `screen` frames and then records `Synced` with the mark (generation and size epoch) that the screen was built from. The reporter and the snapshot are therefore ordered by one lock; a change after the mark makes the next pass ask again.
5. The `subscribe` arm sends `subscribed` while holding the sequencing lock, then sets `subscribed` and wakes the reporter (`Wake::Subscribe`).
6. **Shutdown must not wait for a command thread (D2).** From this child the `subscribe`, `snapshot` and `finish_create` paths hold the sequencing lock `rep.state` across a blocking `tx.send`, so nothing on the shutdown, `wake`, `detach_output`, lifecycle, writer or reader path may take it: `shutdown`, `stop` and `expired` are atomics (set up in 2b-1a; see its lock-order table). The first rev 8 kept `shutdown` inside `rep.state`: 60 unread 200 by 200 snapshots made shutdown block before its deadline applied (8.0 s with a 1 s bound, ended only by the stalled-client eviction), and a client that keeps reading slowly was never evicted at all (34 s).
7. `reader_loop` calls `engine.wake(Wake::Output)` after each `feed`; `reader_loop` now takes `(pane, Weak<Engine>)`.
8. `finish_create` records a pane created on a subscribed attachment as `Synced` with generation 0 and size epoch 0 (see the protocol text).

An exit refused by a full channel before `subscribe` is still reported afterwards (Astra B1, test below): the reporter never forgot it.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | `Phase`, `PaneSent`, `ReportState.subscribed/panes`, `Pane.generation/size_epoch`, `feed`, `resize_pane`, `resize_checked` (same-size check), `Mark`, `snapshot_stream`, `send_snapshot_marked`, `record_snapshot`, `look`; the `subscribe` arm; the reporter's resync step; `finish_create` records the baseline; `reader_loop` wake; tests |
| `tests/pane.rs` | `read_one`, `Client::read_any`, `Client::subscribe`, `thread_count` and four integration tests (below) |
| `docs/ui-protocol.md` | `subscribe`, `subscribed`, `resync` rows and the text above |

## Contract readers

At `05324821` (file:line), what changes:

- `snapshot` arm `src/server/session.rs:1067-1082` and `send_snapshot` `:1088-1209`: unchanged output frames; the arm now records the baseline; `send_snapshot` becomes `snapshot_stream` plus `send_snapshot_marked` (the `screen` frames are byte-identical).
- `resize` arm `:1012-1036`: calls `resize_checked`, which calls `resize_pane` (bumps `size_epoch`) after a PTY resize to another size; then one `Wake::Output`.
- `parser.process` in `reader_loop` `:592-622`: replaced by `feed` (bumps `generation`) plus the wake; no other output path exists (the only other `parser.process` calls are in tests, `:2073`, `:2084`).
- `handle` `:874` and `process_request` `:946`: new `subscribe` arm; `process_request` gains the reporter argument.
- Wire: `docs/ui-protocol.md:28-44`: rows added.
- Writers of `generation` and `size_epoch`: only `feed` and `resize_pane`. Writers of the per-pane record: the reporter, the `snapshot` arm, `finish_create`.

## Tests added (by name)

Unit: `an_unsubscribed_attachment_gets_no_resync`, `subscribe_replies_first_and_then_each_live_pane_is_told_once`,
`a_full_channel_defers_a_resync_without_losing_it`, `a_snapshot_marks_the_pane_synced_and_a_change_asks_again`,
`the_snapshot_and_the_reporter_are_ordered_by_one_lock`,
`an_exit_refused_by_a_full_channel_before_subscribe_is_still_reported_astra_b1` (**red on rev 7 `ed973b3`** in its rev-7-API form: nothing was ever reported),
`a_pane_created_on_a_subscribed_attachment_starts_synced`,
`output_that_arrived_before_the_created_frame_is_not_taken_as_seen`,
`subscribe_and_output_wake_the_reporter_without_the_tick`.

Integration: `read_one_keeps_framing_across_a_split_header_and_body` (I15; the first byte is written **before** the delayed part
starts, so the test does not depend on thread start order, Astra S3), `subscribe_resyncs_existing_panes_once` (I1a),
`unsubscribed_client_gets_no_pushes` (I11), `subscribed_fast_exit_reports_created_then_exited_then_bye` (I13),
`detach_stops_the_reporter_and_reattach_starts_clean` (I14); and for D2 `unread_snapshots_do_not_block_shutdown_past_its_limit` (60 unread snapshots, bound 1000 ms, the server must be gone within 4 s; **red on the first rev 8: 8.05 s**) and `a_slow_reading_client_does_not_hold_shutdown_past_its_limit` (the same with a client that reads 512 bytes every 40 ms the whole time, gone within 4 s, so that the 5 s eviction cannot rescue it; **red on the first rev 8: 34.4 s**).

The descriptions of I11, I13, I14 and I15 appear once, here, and are not repeated elsewhere (Astra nit). The earlier claim
that unsubscribed snapshots keep an early status check is removed: `snapshot_stream` keeps a guarded status check that
applies to every client; the unsubscribed path is otherwise unchanged.

## Mutants (14 with the three above)

R-b1 `subscribed` never set; R-b2 a full channel treated as a sent resync; R-b3 generation or size change not noticed; R-b4 a snapshot not recorded as synced;
R-b5 no wake after output; R-b6 no `Wake::Subscribe`; R-b7 a sent resync not recorded; R-b8 a created pane not recorded;
R-b9 the snapshot records outside the sequencing lock; R-b10 and R-b11 shutdown takes `rep.state` before it sets `shutdown` (run against the two D2 tests). Every one red on its named test.

## Rules

1. Only the files in the table. LF. No inline comments unless asked. Cargo as in 2b-1a (credential variables unset, `nice -n 15`, `-j 2`, one at a time).
2. The reporter still sends only through `offer`; the snapshot arm holds the sequencing lock while it queues and records; detach still does not take it.
3. Every new reason to wake is one call to the wake function (`Subscribe`, `Output`); a wake test runs with the tick off.
4. The screen frames of `snapshot` stay byte-identical to A1b-1.

## What NOT to do

- No final screen here; a pane that ends reports `pane_exited` only.
- No `resync` on an attachment that never subscribed.
- Do not clear the client's screen on `resync` (the protocol text says keep showing it).
- Do not record the baseline of a created pane from the current generation (the bug the repeat-run hunt found: `output_that_arrived_before_the_created_frame_is_not_taken_as_seen`).

## Size

Production lines over 2b-1a: **+171 / -38, net 133**. Cumulative against `05324821`: **+386 / -243, net 143** (rev 7: net 581 for the same features plus the final screen; 2b-1b and 2b-1c together are net 243 over 2b-1a).

## Proven

See the report for the real output. In the scratch clone: fmt, clippy `-D warnings` and the full suite green at `r8-b`; the 50-run unit repeat and the 20-run integration repeat reported there. A real defect was found by the repeat run (a created pane's baseline taken from the current generation, so output printed before `pane_created` was never asked for): fixed, with a unit test, and `a_short_lived_program_leaves_its_last_screen_before_the_exit` (2b-1c) no longer flakes. **Not proven:** that the model covers it: the model's picture check uses the server's own record of the baseline, so a wrong baseline at creation is outside it.

## Acceptance

```yaml
must:
  - id: M1
    text: "A client that sends subscribe gets subscribed first and then one resync per live pane; after it answers with a snapshot the server asks again only when the pane's screen or size has changed since that snapshot; a pane the client created starts with a blank baseline, so output printed before pane_created still produces a resync."
  - id: M2
    text: "A client that never subscribes gets no subscribed and no resync, and its frames are as after 2b-1a; an exit refused by a full channel before subscribe is still reported after it."
  - id: M3
    text: "The protocol text says the client marks the screen stale on resync and keeps showing it until the full replacement arrives."
must_not:
  - id: N1
    text: "A resync is sent twice for the same unchanged picture, sent to an unsubscribed attachment, or dropped because a channel was full."
  - id: N2
    text: "The snapshot records its baseline outside the sequencing lock, or the baseline of a created pane is taken from the current generation."
  - id: N3
    text: "The client is told to discard the displayed screen on resync."
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: "by Claude on the operator's Mac: cargo fmt --check, clippy -D warnings, cargo test twice, the 14 mutants each red on its named test; the rev-7-API form of the Astra B1 test run on ed973b3 and red there"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the subscribe code 14 different ways, each caught by its own test. In plain terms: a screen client can ask to be told when its picture of a pane is out of date, is told once per change, and keeps showing its old picture until the new one arrives; a client that does not ask hears nothing new."
  - id: E2
    kind: offline
    proves: [M1, M2]
    command: "by Claude: GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the subscribe step is steady before the last-screen step is added."
interface:
  - "docs/ui-protocol.md v1: subscribe, subscribed, resync"
```

## Definition of Done

- Files table exactly; tests as listed; 2b-1a's tests unchanged and green (twice); fmt and clippy pass.
- Every mutant applied alone and red on its named test. Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

Astra rev 7: B1 (permanent test), S3 (I15 order), nits (descriptions once; wrong early-status claim removed; clients ignore a screen for an exited pane). Astra S5 stays open on the rows child.
