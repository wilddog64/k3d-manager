# t-rex v0.0.2 child A1b-2b-1a: one reporter per attachment and a bounded shutdown (rev 11)

**Status:** LANDED — t-rex@763e2a45 (land 2026-12-19; tests verified by Claude at `d30ec4a2`: all breaks red except R-a24 in the real server and R-a28, both accepted 2026-12-19; three green CI runs in a row, run 50581074827); rev 11, 2026-12-19 (Claude); Neon's reviews of rev 9 and rev 10 (`docs/reviews/2026-12-19-trex-a1b2b1-rev9-neon.md`, `…-rev10-neon.md`) are folded in. Intents approved 2026-12-19; starts when a build slot is free. Rev 8 of 2026-12-12 was NOT READY. First of three children (2b-1a, 2b-1b `subscribe` and `resync`, 2b-1c the final screen) that replace rev 7's two children after Astra's rev 7 review (B1 to B4, S1 to S4). **This child has no `subscribe` and no new protocol message.** It replaces 2a's hand-over of pane exits (claims, `in_flight`, the lifecycle thread's direct send, `report_existing`, `admit_bye`, `CREATE_WAIT`) by one reporter thread per attachment, and it fixes a hole in landed code (below). **The cut into three children (2b-1a reporter and shutdown, 2b-1b `subscribe` and `resync`, 2b-1c the final screen) is Claude's decision, made on the coordinator's ruling of 2026-12-12 (one reporter per attachment); it has not been put to the operator.** Each child lands alone and leaves the server correct.
**Intent approval words:** "approved" (operator, 2026-12-19, to "Do you approve these two checks for the first step of t-rex v0.0.2, so Luna can build it when there's room?"; E1 and E2)
**Intent approved:** operator, 2026-12-19
**Blockers:** none.
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Depends on:** A1b-2a LANDED (t-rex `05324821`, branch `v0.0.2`), on top of A1b-1 LIVE-VERIFIED (`04dc0a21`, fixes `d3e3ea50`, `96417514`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Next:** 2b-1b ([`t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md)), then 2b-1c ([`t-rex-v0.0.2-child-a1b2b1c-final-screen.md`](t-rex-v0.0.2-child-a1b2b1c-final-screen.md)), then 2b-2 (rows).
**OQ2, answered 2026-12-13, 30 s** (how long shutdown may wait for a slow client that is still receiving; one constant, `SHUTDOWN_DRAIN`, proposed 30 s), below.
**README exception text for the parent (coordinator to record):** "README exception (coordinator, 2026-12-12): A1b-2b-1a, A1b-2b-1b and A1b-2b-1c add server behaviour and protocol features with no command-line surface and write no README line. The rows child (A1b-2b-2) writes one README line for the whole live-updates feature."
**Rev 8 was proven in a scratch clone that is lost;** see "Reference code". Cargo rules for every run: offline, `nice -n 15`, `-j 2`, one command at a time, started with `env -u HOMEBREW_GITHUB_API_TOKEN -u BW_SESSION -u CLAUDE_CODE_MESSAGING_TOKEN`.

## Changes since rev 8 (rev 9 and 10; these win over any older text below)

From Astra's review (`docs/reviews/2026-12-18-trex-a1b2b1-rev8-astra.md`).

**Reference code:** `~/src/gitrepo/personal/scratch/trex-r8/trex` (private, not in `/private/tmp`), rebuilt 2026-12-18: `r8-a` `d61596f` = rev 8 as specified plus a probe test per finding, `r9-fix`
`be78cb8` = the fixes, all three children in one tree. Claude ran both: every probe is red on `d61596f` and green on `be78cb8`. The worker may read it; the spec decides.

1. **B1, `bye` with a live pane.** `report_pass` reads `shutting` first, then `creating`, and only then collects the pane map. `bye` may be sent only by a pass that read `shutting == true` and
   `creating == 0` before it collected the map. Reading either of them after the scan is the bug.
2. **B3, frames after the deadline.** A leaf lock `admit` orders expiry and sending. `expire()` takes it to set `expired`; one function `offer(engine, tx, frame)` takes it, refuses when
   expired, and otherwise does the `try_send`. **Every** frame of the reporter, `bye` included, goes through `offer`. Nothing is encoded or built while `admit` is held. In the lock table it is a
   leaf, after `rep.state`, never held across a blocking send.
   **Command threads** (`list`, `create`, error replies; later `subscribe` and `snapshot`) send directly and block, so they cannot hold `admit`. For them the rule is: when **either** wait (the reporter's
   `finished` or the writer's `completed`) misses the deadline, shutdown calls `expire()` and then the attachment's `closer` (the hook that `handle` already gets from `listen.rs`; `OutputAttachment` keeps it), which shuts the socket down in both directions. `handle` and `writer_loop` end, and
   nothing they still queue reaches the client. (`r9-fix` has no `closer` there yet: do not copy `orderly_shutdown_until` and `OutputAttachment` from it.)
3. **B4, one deadline from the start (also wrong in the code that is landed today: about 13.4 s where 1 s was asked for).** `serve` in `src/server/daemon.rs` takes the start time before it stops the
   accept thread and passes it on: `orderly_shutdown_from(began)`. The wait for the spawn barrier ends at the same deadline. `server_handshake` in `src/wire.rs` gets 2 s for the **whole** handshake (today
   each arriving byte starts a new 2 s) and the `stop` flag: a new
   `server_handshake_with_stop(s, version, stop)` reads in steps of at most 100 ms and gives up when `stop` is set; `server_handshake(s, version)` stays as it is called today and passes a flag that is never set. The two other waits of the accept thread do the same:
   `ready_rx.recv()` (`src/server/listen.rs:207`) becomes a `recv_timeout` loop on `stop`, and the write limit for the handshake reply is 100 ms once `stop` is set. So the accept thread ends within about
   300 ms after `stop`, whatever the client does. (`r9-fix` does not do this yet.)
4. **B5, no program is left behind.** When the deadline has passed, `kill_remaining` sends SIGKILL to the process group of every pane that has no status yet. Its exit is not reported, as rule 6 already
   says for anything after the deadline. With the defaults (30 s, kill after 2 s) the normal kill always comes first, so a user sees no difference; it matters only for a bound below the kill time.
   Claude's choice over shortening the hang-up wait, which needs a second clock for a case that the defaults never reach. **A process group id may be reused as soon as the child is reaped**, so both sides
   hold `pane.state` for their whole step: the lifecycle thread across `try_wait()` **and** setting the status, `kill_remaining` across the check for "no status" **and** `killpg`. The lifecycle thread's own
   `killpg` calls are safe: the same thread does the reaping. (`r9-fix` does neither yet: do not copy these two functions from it.)
5. **S5, tests that could pass for the wrong reason.** `T_REX_SERVE_WRITE_TIMEOUT_MS` accepts at most 5000, so the old "raised to 60 s" was never true. The two shutdown tests with slow or stalled
   clients set a short bound and assert a limit **below** 5 s, so that the eviction of a stalled client cannot rescue a broken shutdown, and wait for an observed sign (queue full, shutdown begun), never for a fixed sleep.
6. **The model is dropped.** `model.py` and the mutant runner were lost with the old scratch folder, and Astra showed that the model did not see B2 even when it matched the code. `tests/model/model.py`,
   its CI step, the section "The model" and every line that asks for a model run no longer apply. The orderings it was meant to find are now tests that stop the code at the exact point (a
   `#[cfg(test)]` seam in `report_pass` and `final_screen`). The verifier writes the mutants again; the list below stays the list.

**New tests:** `bye_is_never_sent_while_a_pane_is_live` (seam right after the map is collected; two cases: shutdown begins there, and shutdown had begun with `creating == 1` and the creation ends there;
control `bye_is_sent_when_shutdown_was_seen_and_nothing_is_live`),
`expiry_between_the_check_and_the_send_admits_nothing` (`expire()` is called at that seam; two cases: an ended pane, and `shutting` with nothing live, so `bye`),
`a_reaped_pane_is_never_signalled` (a seam in the lifecycle thread between the reap and the status: `kill_remaining`, started there, must wait and then signal nothing; the kill is recorded through a test hook),
`a_command_after_the_deadline_gets_no_answer` (unit: the real `handle` over `UnixStream::pair()`, a client that does not read, `orderly_shutdown_with(100 ms)` in this process; afterwards the client sends `list` and reads to the
end: no `panes` frame, the connection ends. Not an integration test: there the end of the process closes the socket anyway),
`the_drain_counts_from_the_given_start` (unit: `orderly_shutdown_from` with a start 900 ms ago and a 1 s bound and a client that does not read: back within 300 ms),
`a_handshake_ends_when_stop_is_set` (unit, `UnixStream::pair()`: one byte sent, `stop` set, back within 500 ms), `a_trickling_handshake_does_not_hold_shutdown_past_the_drain` (integration, 300 ms bound; a client sends its
hello one byte every 100 ms from before SIGTERM until the connection ends; gone within 1.5 s; **red on the landed `05324821`**),
`a_short_drain_still_kills_a_pane_that_ignores_hangup` (integration, 100 ms bound; the recorded process id is gone; control: it was alive right before SIGTERM).

**New mutants:** R-a25 `shutting` and `creating` read after the map; R-a26 `offer` does not check `expired`; R-a27 `bye` sent without `offer`; R-a28 the deadline starts after the accept thread ended; R-a29 the handshake limit
per read; R-a30 no `kill_remaining`; R-a31 only `creating` read after the map; R-a32 no `closer` at the deadline;
R-a33 the reap outside `pane.state`; R-a34 the handshake ignores `stop`. R-a28 is red on the second unit test, R-a29 and R-a34 on the two handshake tests, R-a32 on the `list` test, the others on the test that names them.

**Files, added:** `src/server/daemon.rs` (start time), `src/server/listen.rs` (`stop` in the accept thread's waits), `src/wire.rs` (handshake limit). **Files, removed:** `tests/model/model.py`, `.github/workflows/ci.yml`.

**Contract readers, added:** `server_handshake` `src/wire.rs:74` is called at `src/server/listen.rs:151` (changes to `…_with_stop`), `:245` and `tests/wire.rs:72`, `:140` (unchanged); `orderly_shutdown` has one caller, `src/server/daemon.rs:134`. The wire format does not change.

## Goal

Every attachment gets one reporter thread from attach to detach. It is the only code that sends `pane_exited` and `bye`
on that attachment. The lifecycle thread only records a pane's status and wakes the reporter; it sends nothing. Shutdown
sends nothing either: it tells the reporter to finish by one deadline and then waits for the reporter and for the writer
until that same deadline. This removes every hand-over window of 2a and rev 7 (a pane exit that is claimed by one thread,
refused by a full channel, and left for nobody) instead of closing them one by one.

**The hole in landed code this child fixes (found by the model, not by a user).** In 2a (`05324821`), on a plain
attachment (no `subscribe` exists yet) an exit is sent by the lifecycle thread with a non-blocking send. If the 16-entry
channel is full at that moment the send fails, the claim is released, and nothing retries: the exit stays unreported until
the *next* attach (`src/server/session.rs` `queue_exit`, line 723 at `05324821`, called from the lifecycle thread at line 694).
A client that is slow enough to fill 16 entries and whose pane ends in that window never hears `pane_exited` on that
connection. After this child the reporter retries on its next pass. The test `a_full_channel_never_strands_an_exit_on_a_plain_attachment`
is **red on `05324821`** (a base-API version of it was run in a clone of `05324821`: the exit was never reported within
3 s) and green here.

Out of scope: `subscribe`, `resync`, the final screen, rows, any new protocol message. Wire behaviour for a client that
never subscribes is unchanged except that an exit is no longer stranded by a full channel, and shutdown is bounded
(OQ2).

## OQ2 (answered 2026-12-13)

**Operator, 2026-12-13: "yes to all"**, to: "when it shuts down, should it wait up to 30 seconds for an app that's slow but still reading?" So `SHUTDOWN_DRAIN` stays 30 s.

*How long may shutdown wait for a slow client that is still receiving? Proposed 30 s, then close without `bye` and whatever
was not yet written is lost.* Code facts: `try_begin_exit(true)` ends the server when the last live pane ends, so
"shutting down" is what happens when a user closes their last program; 2a waited 500 ms for the writer after admitting `bye`
(`orderly_shutdown_with`, `src/server/session.rs:447-484` at `05324821`); the socket write timeout is per write call
(`src/server/listen.rs:218`, `wire::write_frame` makes separate `write_all` calls), so a client that keeps accepting data is
never evicted and can need far longer than 500 ms for a large reply. This spec uses **one** constant,
`SHUTDOWN_DRAIN = 30 s`, for the whole shutdown: the wait for the reporter to queue every owed exit and `bye`, and the wait
for the writer to write them, both measured from one start. If it runs out, the server sends no `bye`, admits nothing
more, and exits; the client sees a lost connection. A healthy client finishes at once. The number is the operator's.
Tests set the bound with `T_REX_SERVE_DRAIN_MS` (100 to 600000, else the default); the default does not change.

## Design (the rules the code follows)

1. **One reporter per attachment.** `handle` starts it after `begin_attachment` and joins it at detach. It owns a mutex
   `ReportState` (the **sequencing lock**: `queued` set, `closing`, `shutdown`, `stop`) and a dirty flag with a condvar.
2. **Every wake is one call to one function**: `wake_reporter(rep, Wake)` (or `Engine::wake(why)`), with `Wake` one of
   `Status`, `Published`, `WriterPop`, `Output`, `ReaderDone`, `Subscribe`, `Shutdown`, `Expiry`, `Detach` (the last three
   plus `Output`, `ReaderDone` and `Subscribe` are used by the later children; this child uses `Status`, `Published`,
   `WriterPop`, `Shutdown`, `Expiry`, `Detach`). A missing wake is visible in review as a missing call.
3. **A slow fallback tick** (`REPORT_TICK`, 500 ms) makes a missed wake a delay, never a loss. **Tests of wakes run with
   the tick off** (`tick: None`), or the tick would hide a missing wake; one test (`a_slow_tick_recovers_a_missed_wake_but_a_missing_tick_would_not`) shows both halves.
4. **A pass** holds the sequencing lock, scans the engine's panes, and for each pane that has a status, is published,
   is not delivered and is not already queued on this attachment does one non-blocking `offer` of `pane_exited`. A full
   channel means "try again next pass": nothing is claimed or released, nothing else changes. The first pass after attach
   is the old attach-time scan, so a pane that ended before the attachment, or whose exit an earlier attachment queued but
   never wrote, is reported at the next attach (the `delivered` flag, set by the writer only after a complete write, is
   the only record that an exit reached a client).
5. **`created` before any exit of that pane**: a pane is `published` only when its creator has queued `pane_created`
   (or the create failed), and the reporter skips an unpublished pane. 2a's `CreateGuard` and `creating` counter are kept.
6. **Shutdown** (`orderly_shutdown_with(drain, seam)`): sets `shutdown`, wakes the reporter, waits for panes to end (kill
   wait, unchanged), then waits for the reporter until **one deadline** (start of shutdown plus `drain`). The reporter sends
   `bye` only when: no creation is unpublished (`creating == 0`), every pane in the map has a status and is published,
   every exit is queued or delivered, and the deadline has not passed. If the deadline passes first, shutdown sets `expired`
   and wakes the reporter, which closes the attachment **without `bye`** and admits nothing more. Shutdown then waits for
   the writer to finish, until the same deadline.
7. **List**: `send_list_with` computes the pane list and queues it while holding the sequencing lock, so a list never shows
   a pane whose exit was queued before it.
8. **Detach** sets the atomic `stop` and wakes the reporter without taking the sequencing lock; the reporter then sends nothing. `shutdown` and `expired` are atomics too, so **no thread on the path from `orderly_shutdown`, `wake` or `detach_output` takes `rep.state`** (D2, found by the coordinator's probe: in the first rev 8 `shutdown` lived in `rep.state`, and from 2b-1b on a command thread holds `rep.state` across a blocking send, so shutdown blocked before its deadline applied).
9. **`finished` means "the reporter will send nothing more"**, not "bye was queued" (D1, found by the coordinator's probe: a client that left during shutdown made the server wait out the whole drain, 15 s with a 15 s bound, 30 s with the real constant, against 2.1 s on `05324821`). The reporter completes `finished` whenever it ends, for any reason: `close_reporting` (bye queued, a disconnected channel on an exit or on `bye`, expiry) and a drop guard `Finished` at the top of `reporter_loop` (stop, no engine, a panic). The only reader is `orderly_shutdown_with`, which then waits for the writer (`completed`), which `handle` completes through its own `Finished` guard however the connection ends; nothing reads `finished` as "bye was queued" (grep: `orderly_shutdown_with` and the tests' `is_finished`).

## Lock order

A thread that must not wait for a command thread (shutdown, `wake`, `detach_output`, the lifecycle thread, the writer, the reader) takes no lock that is held across a blocking send. Checked by grep over every `.send(` and every `.lock()` in `session.rs`.

| Lock | Held across a blocking `send`? | Taken by | Order |
|---|---|---|---|
| `engine.output` | no (`send_list_with` holds it with `try_send` only and drops it before it waits) | `wake`, `detach_output`, `attach_output`, `begin_attachment`, `orderly_shutdown_with` (a clone, then released), `send_list_with` | first |
| `rep.state` (sequencing lock) | **2b-1a: no. From 2b-1b: yes, by the command thread only** (`subscribe`, `finish_create` and `snapshot` arms) | `report_pass`, `send_list_with`, and those three arms. **Not** by shutdown, `wake`, `detach_output`, the lifecycle thread, the writer or the reader (they use the atomics `shutdown`, `stop`, `expired` and the `dirty` flag) | after `output` |
| `engine.panes` | no | `report_pass`, `list_items`, spawn and lookup | after `rep.state` |
| `pane.state` | no (`snapshot_stream` drops it before it emits) | lifecycle thread, `report_pass`, `list_items`, `CreateGuard`, snapshot and resize | after `engine.panes` |
| `pane.parser` | no | `feed`, `look`, `snapshot_stream` | last |
| `admit` | no (`try_send` only) | `offer` (reporter), `expire` (shutdown) | leaf, after `rep.state` |
| `pane.size` | no | resize, `look` | leaf, after `pane.state` |
| `rep.dirty`, `rep.finished`, `att.completed` | no (leaf locks, held for one assignment) | `wake_reporter`, `close_reporting`, `Finished`, `wait_completion` | leaf |

Other blocking sends: `spawn_tx.send` (capacity 16) and `life_tx.send` (capacity 128) are called with no lock held (`Engine::spawn`, `orderly_shutdown_with`, the spawn thread); the `reply` channels are unbounded. No thread takes `rep.state` or `output` while holding `pane.state`; the lifecycle thread drops `pane.state` before it calls `wake`.

`in_flight`, `ClaimBy`, `queuing`, `queue_exit`, the claim wrappers, `report_existing(_pane)`, `wait_creation`,
`CREATE_WAIT` and `admit_bye` are **all removed**; none stays anywhere in this child (nor in 2b-1b or 2b-1c).

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | Reporter, `Wake`, `wake_reporter`, `report_pass`, `reporter_loop`, `wait_completion`, `shutdown_drain`, `SHUTDOWN_DRAIN`, `REPORT_TICK`, `PASS_GAP`; remove the 2a claim machinery; lifecycle thread, writer and `CreateGuard` call the wake function; `send_list_with` under the sequencing lock; tests (below) |
| `tests/pane.rs` | New integration tests (the ones under "Tests added" and the changes above, among them `stalled_shutdown_closes_without_bye_and_the_process_exits`, `slow_client_within_a_long_bound_gets_screen_exit_and_bye`) and their helpers; no existing integration test changes |
| `src/server/daemon.rs` | The start time of shutdown is taken before the accept thread is stopped (change 3) |
| `src/server/listen.rs` | The accept thread's waits end when `stop` is set (change 3) |
| `src/wire.rs` | One limit for the whole server handshake, ended early by `stop` (change 3) |
| `docs/ui-protocol.md` | One paragraph: an exit is retried until queued; the shutdown bound; `bye` only when every exit was queued (no new message) |

Nothing else changes. No dependency is added. No README line (see the README exception above).

## Contract readers

Grep at `05324821` (file:line), what changes:

- `orderly_shutdown`: `src/server/daemon.rs:134` (caller; becomes `orderly_shutdown_from(began)`); `src/server/session.rs:447-484` (body replaced).
- `queue_exit` (lifecycle thread's direct send): `src/server/session.rs:694` (caller) and `:723` (definition): removed; the lifecycle thread calls `wake(Wake::Status)`.
- `report_existing` and `report_existing_pane`: `src/server/session.rs:766`, `:746`, `:794` (create path), `:916` (handle): removed; the create path calls `finish_create`, `handle` starts the reporter.
- `in_flight` and `to_report`: `src/server/session.rs:48`, `:55-56`, `:321-322`, `:372-375`, `:385-388`, `:410-421`, `:569`, `:739`, `:824`: all removed; `send_list_with` hides a pane by `queued`, not `in_flight`.
- `admit_bye`, `wait_creation`, `CREATE_WAIT`: `src/server/session.rs:27`, `:294`, `:391`, `:461`, `:472`, `:484`: removed (`SHUTDOWN_DRAIN` replaces `CREATE_WAIT`).
- `attach_output`, `detach_output`, `begin_attachment`: `src/server/session.rs:305`, `:308`, `:326`, `:353`, `:817`, `:886`, `:940`: `OutputAttachment` gains `reporter`, loses nothing the callers read.
- `T_REX_SERVE_DRAIN_MS` (new): read only by `shutdown_drain`; no other reader. Other env readers for comparison: `src/server/listen.rs:218`, `src/server/daemon.rs:36`, `src/server/session.rs:708`.
- Wire: `docs/ui-protocol.md:32-44` (`pane_exited`, `bye`, the delivery paragraph): text updated, no frame changes.
- Writers of `delivered`: only the writer thread, after a complete write (`after_write`); unchanged.

## The 2a tests that change, and why

16 of 2a's 33 unit tests in `session.rs` are removed because the thing they test is gone, 7 change, and no integration test changes.

| 2a test | Result | Reason |
|---|---|---|
| `stale_owner_cannot_hide_exit` | replaced by `new_attachment_reports_an_exit_that_an_earlier_one_queued_but_never_wrote` | there is no owner or claim; the property (an exit an earlier attachment queued but never wrote is reported at the next attach) is kept |
| `late_acquisition_refused_after_detach` | replaced by `a_detached_attachments_reporter_sends_nothing` | the late claim no longer exists; a detached reporter must send nothing |
| `failed_send_clears_only_its_own_claim` | deleted | no claims |
| `claim_check_and_claim_are_one_step` | deleted | no claims |
| `full_channel_releases_the_claim` | replaced by `full_channel_retries_the_exit_on_the_next_pass_and_never_twice` and `a_full_channel_never_strands_an_exit_on_a_plain_attachment` | "release and forget" was the hole; the retry is the fix |
| `creation_wait_is_counted_and_bounded`, `creation_wait_and_bye_admission_share_one_deadline` | deleted; covered by `one_deadline_bounds_the_whole_shutdown_and_sends_no_bye_with_an_unpublished_exit` | `CREATE_WAIT` is gone; there is one deadline |
| `shutdown_waits_for_creation_then_reports_exit_once` | replaced by `shutdown_reports_every_exit_once_and_then_says_bye` | shutdown no longer sends; the reporter does |
| `shutdown_bound_expiry_drops_the_unpublished_exit_but_not_for_later_attachments` | replaced by `one_deadline_bounds_the_whole_shutdown_and_sends_no_bye_with_an_unpublished_exit` | strengthened (Astra B2): 2a's test expected `bye` with an unpublished exit; now no `bye` |
| `bye_waits_for_an_exit_being_queued`, `bye_is_admitted_after_the_bound_and_says_so`, `full_channel_never_loses_an_exit_to_bye` | replaced by `bye_waits_until_every_exit_is_queued`, `an_expired_deadline_admits_nothing_more` (Astra B3), `bye_is_withheld_while_a_published_pane_has_no_status` | `admit_bye` is gone; an expired deadline now admits nothing, not even a late exit |
| `delivered_exit_is_never_claimed_again` | replaced by `delivered_exit_is_never_reported_again` and `a_delivered_pane_still_in_the_map_is_not_reported_and_does_not_block_bye` | no claim; the second covers the window between `delivered` and map removal |
| `bye_without_an_attachment_returns_at_once` | replaced by `shutdown_without_an_attachment_returns_at_once` | rename; same property |
| `list_hides_only_the_current_attachments_claim` | replaced by `list_hides_only_the_current_attachments_queued_exit` | hides by `queued` |
| `list_reply_is_computed_and_queued_under_the_output_lock` | replaced by `list_reply_is_computed_and_queued_under_the_reporter_lock` | the sequencing lock is the reporter's |
| changed in place: `bye_follows_every_unreported_exit`, `exit_waits_for_publication_and_follows_created`, `pane_published_even_when_created_send_fails`, `writer_marks_delivered_only_after_a_complete_write`, `list_hides_a_delivered_pane_before_it_leaves_the_map`, `list_waits_for_room_and_stops_when_the_attachment_goes`, `handle_refuses_a_connection_while_the_previous_writer_is_unfinished` | same property, new helpers | the rig attaches a reporter (`attach` returns the sender, the receiver and the reporter) and drives `report_pass` directly instead of claiming |

## Tests added (by name)

Unit (`src/server/session.rs`): `status_wake_alone_moves_an_idle_reporter`,
`the_lifecycle_thread_wakes_the_reporter_when_a_pane_ends`, `publishing_wakes_the_reporter_for_both_publication_paths`,
`shutdown_alone_wakes_an_idle_reporter_without_the_tick`, `a_slow_tick_recovers_a_missed_wake_but_a_missing_tick_would_not`,
`a_reporter_that_ends_for_any_reason_completes_finished`, `a_client_that_leaves_after_the_last_exit_but_before_bye_completes_finished` (the client leaves after the last program ended and its exit was delivered, before `bye`), `a_client_that_leaves_with_an_exit_owed_completes_finished`, `an_expired_reporter_completes_finished` (all D1),
`the_exit_is_queued_at_once_when_the_attachment_starts`, `full_channel_retries_the_exit_on_the_next_pass_and_never_twice`,
`a_full_channel_never_strands_an_exit_on_a_plain_attachment` (the hole; real threads; **red on `05324821`**),
`new_attachment_reports_an_exit_that_an_earlier_one_queued_but_never_wrote`, `a_detached_attachments_reporter_sends_nothing`,
`bye_waits_until_every_exit_is_queued`, `bye_is_withheld_while_a_creation_is_in_progress_before_its_pane_exists`,
`bye_is_withheld_while_a_creation_is_unpublished`,
`bye_is_withheld_for_a_pane_in_the_map_that_is_not_published_even_with_no_creation_counted`,
`bye_is_withheld_while_a_published_pane_has_no_status` (the kill wait: shutdown may begin and its kill wait expire while a
published pane has no status),
`an_expired_deadline_admits_nothing_more` (Astra B3), `an_expired_deadline_sends_no_bye_even_when_nothing_is_outstanding`,
`one_deadline_bounds_the_whole_shutdown_and_sends_no_bye_with_an_unpublished_exit` (Astra B2),
`shutdown_reports_every_exit_once_and_then_says_bye`, `shutdown_waits_for_a_slow_writer_to_finish_exit_and_bye`,
`a_delivered_pane_still_in_the_map_is_not_reported_and_does_not_block_bye`.

Integration (`tests/pane.rs`): `a_client_that_leaves_during_shutdown_ends_the_wait` (D1; a program that ignores hangup, SIGTERM, the client drops after 500 ms, bound 20000, the server must be gone within 12 s; **red on the first rev 8: 20.05 s**; 2.1 s on `05324821`), `stalled_shutdown_closes_without_bye_and_the_process_exits` (I16; `T_REX_SERVE_DRAIN_MS=300`;
the test first reads 28 bytes of the snapshot reply and asserts they start with `{"t":"screen"` so the snapshot is known
to have started before shutdown is triggered, Astra S4; end of connection is told apart from other errors, S4);
`slow_client_within_a_long_bound_gets_screen_exit_and_bye` (I17; bound 120000).

**Red on rev 7 (`ed973b3`, branch `rev7`) and on the base**, shown in the scratch clones (real output in the report):
Astra's B1, B3 and B4 interleavings were written as rev-7-API tests and run on `ed973b3`: all three fail (B1: `[]` no
exit ever reported; B3: "frames after the deadline"; B4: `["pane_exited","bye"]` with no `screen`). B2 is the existing
test strengthened. The new-design equivalents are `an_exit_refused_by_a_full_channel_before_subscribe_is_still_reported_astra_b1`
(2b-1b), `an_expired_deadline_admits_nothing_more`, `one_deadline_bounds_...` (here) and
`a_late_subscribe_cannot_bypass_the_final_screen_during_shutdown_astra_b4` (2b-1c).

## The invariants

Each one and the Rust test that checks it:

| Invariant | Rust test |
|---|---|
| I1 an exit is not sent twice on one attachment | `full_channel_retries_the_exit_on_the_next_pass_and_never_twice`, `delivered_exit_is_never_reported_again` |
| I2 nothing after `bye` | `shutdown_reports_every_exit_once_and_then_says_bye` (no frame after `bye`), `a_detached_attachments_reporter_sends_nothing` |
| I3 `bye` only when nothing is outstanding | `bye_waits_until_every_exit_is_queued`, `bye_is_withheld_while_a_creation_is_unpublished`, `..._in_progress_before_its_pane_exists`, `bye_is_withheld_while_a_published_pane_has_no_status`, `one_deadline_bounds_...` |
| I4 a draining client always gets its exits | `a_full_channel_never_strands_an_exit_on_a_plain_attachment`, `new_attachment_reports_an_exit_that_an_earlier_one_queued_but_never_wrote`, the wake tests, and (2b-1b) `an_exit_refused_by_a_full_channel_before_subscribe_is_still_reported_astra_b1` |
| I5 a subscribed client with a missing or stale picture gets the final screen before the exit | 2b-1c: `an_exit_without_a_current_picture_sends_the_final_screen_first`, `a_late_subscribe_cannot_bypass_the_final_screen_during_shutdown_astra_b4` |
| I6 nothing is admitted after the deadline | `an_expired_deadline_admits_nothing_more`, `an_expired_deadline_sends_no_bye_even_when_nothing_is_outstanding`, `stalled_shutdown_closes_without_bye_and_the_process_exits` |
| I7 `created` before the exit of that pane | `exit_waits_for_publication_and_follows_created`, (2b-1b) `subscribed_fast_exit_reports_created_then_exited_then_bye` |
| I8 a final screen only after the reader is done | 2b-1c: `the_final_screen_is_not_built_until_the_reader_has_finished`, `the_reader_finishing_wakes_the_reporter_without_the_tick` |
| I9 no deadlock | the repeat-run hang hunt; `shutdown_waits_for_a_slow_writer_to_finish_exit_and_bye` |
| I10 an exit only for a pane that has a status | `bye_is_withheld_while_a_published_pane_has_no_status` (no exit for a live pane) |
| I11 no final screen when the picture is current | 2b-1c: `an_exit_with_a_current_picture_sends_only_the_exit` |
| I12 a client that leaves during shutdown ends the wait on the reporter (`finished` completes) without the deadline | `a_reporter_that_ends_for_any_reason_completes_finished`, `a_client_that_leaves_with_an_exit_owed_completes_finished`, `a_client_that_leaves_after_the_last_exit_but_before_bye_completes_finished`, `an_expired_reporter_completes_finished`, `a_client_that_leaves_during_shutdown_ends_the_wait` |

## Rules

1. Edit only the files in the Files table. LF line endings. No inline comments in new Rust unless asked.
2. Every send from the reporter is `offer` (a `try_send` under `admit`); the reporter never blocks on a channel. The sequencing lock is held for the whole of a pass.
3. Every place that changes what the reporter might do (status set, pane published, a frame popped by the writer, shutdown, expiry, detach) makes exactly one call to the wake function. No other way of waking.
4. `delivered` is set only by the writer thread after a complete write.
5. Detach must not take the sequencing lock.
6. `T_REX_SERVE_DRAIN_MS` is read in one function, accepts an integer from 100 to 600000, and anything else means the default. Tests assert on that one value only and never print the environment.
7. Run cargo as `env -u HOMEBREW_GITHUB_API_TOKEN -u BW_SESSION -u CLAUDE_CODE_MESSAGING_TOKEN nice -n 15 cargo ... -j 2 --offline`, one command at a time.

## What NOT to do

- Do not keep `in_flight`, `ClaimBy`, `queuing` or a claim wrapper "just in case"; if one seems needed, stop and report why.
- Do not make the lifecycle thread, `handle` or shutdown send `pane_exited`, `bye` or any frame.
- Do not add a protocol message, a `subscribe` or a `resync` here.
- Do not test a wake with the tick on.
- Do not add a sleep that decides a test result.
- Do not read `finished` as "bye was queued", and do not take `rep.state` on the shutdown, `wake` or detach path.
- Do not weaken the sequencing lock to make a test pass; do not release it between computing the list and queuing it.

## Mutants (34 with the ten above; single-site changes, each applied alone with a count check and run against its named test)

R-a1 no `Wake::Status` from the lifecycle thread; R-a2 no `Wake::WriterPop` from the writer; R-a3 no `Wake::Published` from `CreateGuard`;
R-a4 no wake after the create path publishes; R-a5 no `Wake::Shutdown` from shutdown; R-a6 the queued check removed (exit sent twice);
R-a7 `creating` ignored by `bye`; R-a8 a pane without status ignored by `bye`; R-a9 an unpublished pane ignored by `bye`; R-a10 expiry not checked before an exit;
R-a11 expiry not checked before `bye`; R-a12 list ignores the queued exit; R-a13 shutdown does not wait for the writer; R-a14 the fallback tick does nothing;
R-a15 a stopped reporter keeps sending; R-a16 shutdown never sets `expired`; R-a17 `T_REX_SERVE_DRAIN_MS` ignored; R-a18 `delivered` ignored;
R-a19 the list computed outside the reporter lock; R-a20 no `Finished` guard in `reporter_loop`; R-a21 a disconnected channel at `bye` does not complete `finished`; R-a22 a disconnected channel at an exit does not complete it; R-a23 expiry does not complete it; R-a24 the guard removed, run against the integration test. Result in the report: every one red; five first survived and were fixed by adding the tests
`shutdown_alone_wakes_an_idle_reporter_without_the_tick`, `bye_is_withheld_for_a_pane_in_the_map_that_is_not_published_even_with_no_creation_counted`, `an_expired_deadline_sends_no_bye_even_when_nothing_is_outstanding` and `a_delivered_pane_still_in_the_map_is_not_reported_and_does_not_block_bye`.

## Size

Production lines against `05324821` (above the `#[cfg(test)]` module, counted with difflib): **+215 / -205, net +10** (rev 7's two children together were +648 / -67, net 581). 2b-1a is nearly size-neutral because it deletes the claim machinery it replaces.

## Proven

See the report to the coordinator for the real output. In the scratch clone at `r8-a`: `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` all green; the 50-run repeat of the unit suite and the 20-run repeat of the new integration tests under a hard time limit are reported there. **Not proven:** that the model and the code agree (the model is of the design), a live run against the real hub, behaviour under a client that stalls inside a single `write_all` for longer than the socket write timeout (covered by the existing write-timeout test only).

## Acceptance

```yaml
must:
  - id: M1
    text: "Every attachment has one reporter; a pane exit that a full channel refuses is retried and reported on that connection, on a plain attachment as well as any other, and an exit that an earlier attachment queued but never wrote is reported at the next attach."
  - id: M2
    text: "Shutdown sends nothing itself; the reporter sends owed exits and then bye only when no creation is unpublished, every pane has a status, and every exit is queued; if the single deadline passes first the connection closes without bye and nothing more is admitted."
  - id: M3
    text: "The shutdown bound is one constant (30 s default), settable in tests by T_REX_SERVE_DRAIN_MS (100 to 600000 only); a client that keeps reading within the bound receives the screen, the exit and bye; a stalled client, or one that is still saying hello, does not hold the process past the bound, and no pane's program outlives the server, and no process is signalled after it was reaped."
must_not:
  - id: N1
    text: "An exit is sent twice on one attachment, sent by any thread other than the attachment's reporter, or left unreported on a plain attachment because a channel was full."
  - id: N2
    text: "Bye is sent while a creation is unpublished, a pane has no status or an exit is not queued; or anything is sent after the deadline or after bye, also when the deadline passes between the check and the send."
  - id: N3
    text: "in_flight, ClaimBy, queuing, a claim wrapper, admit_bye or CREATE_WAIT remains; or a wake is made by anything other than the one wake function; or a wake test passes only because the tick fired."
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: "by Claude on the operator's Mac: cargo fmt --check, clippy -D warnings, cargo test twice; the 34 mutants, each red on its named test; the trickling-handshake test red in a clone of 05324821; a_full_channel_never_strands_an_exit_on_a_plain_attachment run in a clone of 05324821 (base-API version) and red there"
    intent: "On my Mac, Claude runs all of t-rex's tests, sabotages the new code 34 different ways (each caught by its own test), and shows that the bug being fixed really exists in the version that is landed today. In plain terms: when a program inside a pane ends, the server now reliably tells the connected client even if the client was slow and its queue was full at that moment, and when the server shuts down it waits at most one fixed time for the client and says goodbye only if everything was reported, and no program is left running behind."
  - id: E2
    kind: offline
    proves: [M1, M2, M3]
    command: "by Claude: GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the new reporting is steady before subscribe and the final screen are built on it."
interface:
  - docs/ui-protocol.md v1 (no new message; the exit-retry and shutdown-bound paragraph)
  - environment variable T_REX_SERVE_DRAIN_MS (tests only)
```

## Definition of Done

- Files table exactly; tests as listed; the 2a tests that change are the ones in the table and nothing else changed in `tests/`.
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` pass twice.
- Every mutant applied alone and red on its named test (Claude runs them).
- `rg 'in_flight|ClaimBy|queuing|admit_bye|CREATE_WAIT|claim_exit|queue_exit|report_existing' src` finds nothing.
- Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

Astra rev 7: B1 (exit unreported after a failed direct claim), B2 (`bye` with an unpublished exit), B3 (expired drain still admits), B4 (shutdown bypasses the final screen; fixed in 2b-1c), S2 to S4 (here: no S2 in this child; S3 and S4 in the two integration tests; I15 is in 2b-1b). Coordinator probes of 2026-12-12: D1 (a client that leaves during shutdown made the server wait the whole drain: `finished` now means the reporter sends nothing more) and D2 (shutdown blocked on `rep.state` held across a blocking send: `shutdown` and `stop` are atomics; lock-order table above; the D2 tests are in 2b-1b). Coordinator rulings of 2026-12-12 (one reporter per attachment; model; wake function; tick; model in repo). Astra S5 stays open on the rows child.
