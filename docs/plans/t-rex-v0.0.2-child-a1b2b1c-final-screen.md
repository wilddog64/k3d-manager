# t-rex v0.0.2 child A1b-2b-1c: the final screen (rev 11)

**Status:** LANDED — t-rex@54d7015e (land 2026-12-19; tests verified by Claude: full suite twice, repeats 50 and 15, all breaks red except the accepted c19c, a24, a28; CI run 50593339282 green, green, then red in another test, see `docs/bugs/2026-12-19-trex-test-scripts-are-busy-when-started-on-linux.md`; E2 met 2026-12-20 on 698093f with that test fixed: run 50629073133 green three times in a row); rev 11, 2026-12-19 (Claude); Neon's reviews of rev 9 and rev 10 (`docs/reviews/2026-12-19-trex-a1b2b1-rev9-neon.md`, `…-rev10-neon.md`) are folded in. Verdict: READY. Third of three children after the coordinator's ruling of 2026-12-12. **Depends on 2b-1a and 2b-1b** ([`t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md`](t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md), [`t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md)) landed. **The cut into three children (2b-1a reporter and shutdown, 2b-1b `subscribe` and `resync`, 2b-1c the final screen) is Claude's decision, made on the coordinator's ruling of 2026-12-12 (one reporter per attachment); it has not been put to the operator.** Each child lands alone and leaves the server correct.
**Intent approval words:** "Approved" (operator, 2026-12-19, to "Do you approve these two checks for the third step of t-rex v0.0.2, so Luna can build it after the second step is merged?"; E1 and E2)
**Intent approved:** operator, 2026-12-19
**Blockers:** 2b-1a and 2b-1b landed.
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Depends on:** A1b-2a LANDED (t-rex `05324821`, branch `v0.0.2`), on top of A1b-1 LIVE-VERIFIED (`04dc0a21`, fixes `d3e3ea50`, `96417514`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex`
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Next:** 2b-2 (rows). **README exception (see 2b-1a):** no README line here; the rows child writes one for the whole feature.
**Operator decisions this child implements (2026-12-12):** F ("go with your recommendation": a last screen over 4 MiB is not sent and the exit is reported at once, never retried) and OQ1 ("Yes": a subscribed pane with no baseline gets a complete final screen, then `pane_exited`).
**Rev 8 was proven in a scratch clone that is lost;** see "Reference code". Cargo rules as in 2b-1a.

## Changes since rev 8 (rev 9 and 10; these win over any older text below)

**Reference code:** `~/src/gitrepo/personal/scratch/trex-r8/trex` (private, not in `/private/tmp`), rebuilt 2026-12-18: `r8-a` `d61596f` = rev 8 as specified plus a probe test per finding, `r9-fix`
`be78cb8` = the fixes, all three children in one tree. Claude ran both: every probe is red on `d61596f` and green on `be78cb8`. The worker may read it; the spec decides. Every send of the reporter uses `offer` from 2b-1a.

1. **B2, the program's last output could be lost.** On a subscribed attachment the reporter waits for `reader_done` for **every** pane that ended, and only then asks whether the client's picture is
   current. Rev 8 asked first and skipped the wait for a picture that looked current while bytes were still unread. This changes design step 2 and the shortcut in the Goal.
2. **B3, expiry while the screen is being built.** The finished screen goes through `offer`, which refuses it after the deadline; so does the exit behind it.
3. **S1, built twice.** A screen refused by a full channel is kept (`pending`, one per pane) and offered again on the next pass. It is never built a second time. It is dropped when it is queued
   and when the attachment ends.
4. **N1.** This child changes one test of 2b-1b on purpose: `an_exit_refused_by_a_full_channel_before_subscribe_is_still_reported_astra_b1` now expects the final screen before the exit. It is the only one.
5. The model no longer exists (2b-1a, change 6); the model run in "Definition of Done" does not apply.

**New tests:** `a_current_picture_still_waits_for_the_reader_before_the_exit`, `expiry_while_the_final_screen_is_built_admits_nothing` (control `without_expiry_the_final_screen_and_exit_are_sent`),
`a_full_channel_does_not_rebuild_the_final_screen` (the queue is full **before** the first build; builds counted: 1, and the screen does arrive on the next pass, before the exit). The expiry test calls `expire()`, not the flag.
**New mutants:** R-c15 the reader wait skipped for a current picture; R-c16 the screen sent without `offer`; R-c17 the refused screen dropped.

## Goal

When a pane ends and a subscribed client does not hold a current picture of it (no baseline, or the screen or size changed
since its last `snapshot`), the reporter sends the pane's complete last screen as **one entry**, then `pane_exited`. A client
with a current picture gets `pane_exited` only, also after the reader has finished. A last screen over `UPDATE_BYTES` (4 MiB) is skipped: only the exit is sent,
at once, and the decision is remembered so it is never rebuilt (Astra S1). A short-lived program's output is therefore never
lost to a subscribed client.

## Design

1. `PaneState.reader_done` is set by a drop guard `ReaderDone` at the end of `reader_loop`, which then wakes the reporter (`Wake::ReaderDone`). The reader keeps reading after the pane is reaped while data is ready (cap `READER_CAP` 2 s) and stops on a quiet poll after `READER_QUIET` (200 ms). The stop rule is a pure function `reader_may_stop(since_reap, ready)` so it is tested with explicit times and no sleeps decide a result (Astra S2).
2. The exit step of the reporter: for a pane with status that is published, not delivered, not queued, on a subscribed attachment, the reporter waits until `reader_done` (a pass where it is not set is "not yet": `bye` is withheld); then, without a current picture (`current` = the record is `Synced` and its generation and size epoch equal `look`), it builds `final_screen(pane)` once, queues it as one `OutFrame` (`data` plus `more` frames, written by `write_entry` whole), then queues `pane_exited`. A full channel for either means try again next pass; the screen is remembered in `screened` after it is queued so it is never sent twice.
3. `final_screen` stops at `UPDATE_BYTES` and returns `Over`; the reporter remembers it in `over` and sends the exit only (rule F). `over` is consulted before any rebuild.
4. `snapshot_stream(p, allow_exited, emit)` lets the final screen read an exited pane's parser; a client's `snapshot` request for an exited pane is still answered `pane exited`.
5. `resize_checked` rechecks `status` under the pane state guard, then resizes the PTY, then `resize_pane`: a resize cannot change the screen after the exit.
6. Shutdown cannot bypass any of this: the reporter is the only sender, so a late `subscribe` during shutdown is followed by the final screen, the exit and `bye` in that order (Astra B4, test below).

## Order of work (added 2026-12-19, after 2b-1b took five rounds)

The base is t-rex `1b197e10`; the line numbers under "Contract readers" are older: search by name. Finish each step before the next, and do not stop before step 4 is done.

1. All production code of the design, and `docs/ui-protocol.md`. `cargo test --lib` is green except for the one test named in N1 above, which you change.
2. All unit tests by name, each with the exact frames it expects. A test that uses the real `reporter_loop` without the tick first waits until the reporter is idle (`wait_for_idle`); otherwise the first pass hides a missing wake.
3. The integration test. Your sandbox has no sockets: compile it (`cargo test --test pane --no-run`), Claude runs it.
4. Every mutant alone on a copy, with the real result in the table. Say plainly which one you did not run.

Remove no existing test, check or line of the protocol text.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | `reader_done`, `ReaderDone`, `Wake::ReaderDone`, `reader_may_stop`, `READER_QUIET`, `READER_CAP`, `UPDATE_BYTES`, `OutFrame.more`, `write_entry`, `resize_checked`, `snapshot_stream(allow_exited)`, `SnapErr::Over`, `final_screen`, `ReportState.screened/over/pending`, the reporter's exit step; tests |
| `tests/pane.rs` | one integration test (below) |
| `docs/ui-protocol.md` | the last-screen paragraph, the 4 MiB rule, and that a client ignores a `screen` for an exited pane |

## Contract readers

At `05324821` (file:line), what changes:

- `reader_loop` `src/server/session.rs:592-622` and the fixed 200 ms rule at `:621-622`: replaced by `reader_may_stop`; the guard and wake are added.
- `resize` arm `:1012-1036` (status check at `:1025`): calls `resize_checked`.
- `snapshot` arm `:1067-1082` and `send_snapshot` `:1088-1209`: `snapshot_stream` gains `allow_exited`; the arm and the screen frames are unchanged.
- `OutFrame` `:67` and `writer_loop` `:797`: gain `more` and `write_entry`; every other constructor sets `more: vec![]`.
- `PaneState` `:46-51`: gains `reader_done`.
- Wire: `docs/ui-protocol.md:28-44`.
- Writers of `reader_done`: only `ReaderDone::drop` (tests set it by hand); readers: the reporter and `bye`'s outstanding check.

## Tests added (by name)

Unit: `an_exit_without_a_current_picture_sends_the_final_screen_first` (four cases: no record, resync sent only, synced then output, synced then resize),
`an_exit_with_a_current_picture_sends_only_the_exit` (with `reader_done` set), `a_full_channel_holds_the_exit_back_and_the_screen_is_sent_once`,
`the_final_screen_is_not_built_until_the_reader_has_finished`, `the_reader_finishing_wakes_the_reporter_without_the_tick`,
`the_final_screen_waits_for_the_reader_and_the_wake_comes_from_the_reader`,
`a_final_screen_over_the_budget_is_skipped_once_and_never_rebuilt` (the over-budget decision is memoized: a full channel then a later pass, with the pane meanwhile shrunk so that a rebuild would succeed, sends the exit only and no screen; this extends the old U14c as Astra S1 asked),
`a_late_subscribe_cannot_bypass_the_final_screen_during_shutdown_astra_b4` (**red on rev 7 `ed973b3`**: `["pane_exited","bye"]` without the screen),
`a_multi_frame_entry_is_written_whole_and_in_order`,
`the_reader_stops_on_a_quiet_poll_after_the_quiet_time_and_always_at_the_cap` (S2: a pure function with explicit times),
`resize_rechecks_the_exit_under_the_state_guard`.

Integration: `a_short_lived_program_leaves_its_last_screen_before_the_exit` (a program prints, waits for a file, exits 3; the test writes the file after the first `resync`; the last frames before `pane_exited` are a `screen` containing the program's text).

## Mutants (17 with the three above)

R-c1 final screen never built; R-c2 built even with a current picture; R-c3 reader done not waited for; R-c4 an over-budget screen not remembered;
R-c5 a queued screen not remembered; R-c6 no `Wake::ReaderDone`; R-c7 the reader stops without the cap rule; R-c8 resize does not recheck the exit;
R-c9 `more` frames not written; R-c10 the final screen refuses an exited pane; R-c11 the current-picture test ignores generation and size;
R-c12 the final screen skipped during shutdown (Astra B4); R-c13 a changed screen not noticed; R-c14 a sent resync not recorded. Every one red on its named test;
the first run had three survivors (R-c3, R-c6, R-c11) which exposed that the existing test did not isolate reader-done and stale picture; the tests `the_final_screen_is_not_built_until_the_reader_has_finished`, `the_reader_finishing_wakes_the_reporter_without_the_tick` and the four-case first test were added.

## Rules

1. Only the files in the table. LF. No inline comments unless asked. Cargo as in 2b-1a.
2. The final screen is queued by the reporter only, under the sequencing lock, with `offer`.
3. The final screen is built once per pane per attachment (queued or over-budget); never rebuilt after a full channel.
4. A guarded `reader_done` wake is one call to the wake function; the test for it runs with the tick off.
5. `snapshot` of an exited pane still answers `pane exited`.

## What NOT to do

- Do not send a final screen to a client whose picture is current, or to an unsubscribed client.
- Do not build the final screen before `reader_done`.
- Do not retry an over-budget screen, and do not hold the exit back for it.
- Do not use a sleep to decide a test result for the reader rule.

## Size

Production lines over 2b-1b: **+186 / -76, net 110**. Cumulative against `05324821`: **+510 / -257, net 253** (rev 7: +648 / -67, net 581).

## Proven

See the report for the real output. In the scratch clone: fmt, clippy `-D warnings`, and the full suite green at `r8-c`; the 50-run unit repeat and 20-run integration repeat reported there. **Not proven:** the final screen against a real hub or a real UI client; the 4 MiB limit against a real very large pane (a 1000 by 1000 pane is the unit-test stand-in); that the model is the code (the model has I5, I8 and I11 but checks the rule, not the bytes).

## Acceptance

```yaml
must:
  - id: M1
    text: "When a pane ends while a subscribed client has no current picture of it, the client receives the pane's complete last screen as one entry and then pane_exited; a client with a current picture receives pane_exited only; a last screen over 4 MiB is not sent and the exit is reported at once and never retried."
  - id: M2
    text: "The last screen is built only after the pane's reader has finished (it reads while data is ready, up to a 2 s cap, and stops on a quiet poll); a resize cannot change a screen after the pane exited; shutdown with a late subscribe still sends the screen, the exit and bye in that order."
  - id: M3
    text: "The protocol text says the client ignores a screen for a pane that has exited, and marks the screen stale on resync and keeps showing it until the replacement arrives."
must_not:
  - id: N1
    text: "A final screen is sent before the reader is done, sent twice, sent to a client whose picture is current or to an unsubscribed client, rebuilt after a full channel, or allowed to hold the exit report back."
  - id: N2
    text: "Shutdown or a direct send reaches a subscribed client's exit without the final screen."
  - id: N3
    text: "A resize after the exit changes the screen, or the reader stops while data is still ready, or the reader can be held forever by a program that keeps writing."
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: "by Claude on the operator's Mac: cargo fmt --check, clippy -D warnings, cargo test twice, the 17 mutants each red on its named test; the rev-7-API form of the Astra B4 test run on ed973b3 and red there"
    intent: "On my Mac, Claude runs all of t-rex's tests and sabotages the last-screen code 17 different ways, each caught by its own test. In plain terms: when a program closes and your screen has not caught up with what it printed last, the server sends you its complete last screen and then says the pane ended, so a short-lived program's output is never lost; if your screen is already current you only get the pane-ended message; a screen too large to send is skipped without holding the message back; and the server reads everything the program wrote before it builds that screen."
  - id: E2
    kind: offline
    proves: [M1, M2, M3]
    command: "by Claude: GitHub CI on the pushed v0.0.2 branch, Ubuntu and macOS jobs, green on three consecutive runs"
    intent: "The same tests pass three times in a row on Linux and macOS in GitHub CI, so the last-screen behaviour is steady before the row updates are built on it."
interface:
  - docs/ui-protocol.md v1 last-screen text and the resync sentence
```

## Definition of Done

- Files table exactly; tests as listed; 2b-1a and 2b-1b tests unchanged and green (twice), except the one named in change 4; fmt and clippy pass.
- Every mutant applied alone and red on its named test. Uncommitted in the t-rex working tree; nothing pushed.

## Review findings folded in

Astra rev 7: B4 (permanent test), S1 (over-budget memo, extended test), S2 (pure function with explicit times), S4 in the integration tests of 2b-1a. Fable and Neon rev 6 items carried unchanged (F, OQ1). Astra S5 (client text for rows) stays open on the rows child.
