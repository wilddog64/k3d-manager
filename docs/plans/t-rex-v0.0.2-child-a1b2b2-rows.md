# t-rex v0.0.2 child A1b-2b-2: row updates (rev 7.1)

**Status:** LANDED — t-rex@6983acc on `v0.0.2`, 2026-12-20 (Luna, 4 correction rounds; Claude: full suite, 45 deliberate breaks, every rule's break noticed by a test); RO-E1 and RO-E2 done: three green GitHub runs in a row, Ubuntu and macOS, on t-rex@6b3a878 (run 50642651000, attempts 1 to 3), after the test fix `docs/bugs/2026-12-20-trex-busy-pane-test-runs-out-of-time-on-a-slow-mac.md`. Rev 7.1; Neon's reviews: `docs/reviews/2026-12-20-trex-a1b2b2-rev6-neon.md`, `docs/reviews/2026-12-20-trex-a1b2b2-rev7-neon.md`. Rev 5 is in git at `52f5c86c`.
**Intent approval words:** "approved" (operator, 2026-12-20, to "Do you approve RO-E1 and RO-E2, so Luna can build the live row updates for t-rex?", both intents shown in full before it)
**Intent approved:** operator, 2026-12-20
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A1b-2)
**Depends on:** 2b-1a, 2b-1b, 2b-1c: all LANDED and green three times on GitHub (run 50629073133)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Operator decisions kept:** F ("go with your recommendation": a last screen over 4 MiB is not sent) and OQ1 ("Yes": a pane without a baseline gets its final screen, then `pane_exited`)
**Risk:** medium: it changes the pass that also reports exits and `bye`

## Goal

Today a subscribed client that is in step with a pane gets `resync` for every change and has to ask for the whole screen.
After this child it gets `rows`: only the rows that changed, with size, cursor and modes. `resync` stays for three cases:
a pane the client has no picture of, a changed size, and one update over 4 MiB. A client that reads slowly skips updates
and gets the latest state with the next one. A client that never sends `subscribe` sees no difference.

Not here: the user interface (A2), cell cleaning (B1), scroll detection, hiding secrets (C).

## Facts (t-rex `698093f`, `src/server/session.rs`, read 2026-12-20)

- One reporter thread per attachment runs `report_pass` (`:871`) under `rep.state`. `snapshot`, `list` and pane creation take
  the same lock, so the order of frames is already safe. There is no updater thread, `Permits` or `SentState`.
- `report_pass` goes through the panes by rising id and goes on after a full queue.
- `PaneSent` (`:140`) is `{phase, mark}` and `Copy`. `Synced` with another `mark` becomes `NeedResync`: the rule this child replaces.
- `OutFrame` has `more`, and `writer_loop` (`:1130`) writes `data` and `more` together. It wakes the reporter
  (`Wake::WriterPop`) while the written frame is still in memory.
- The queue holds 16 entries (`FRAME_QUEUE`). The reader wakes the reporter after each chunk of at most 16 KiB (`:693`); nothing limits
  how often a pass runs.
- `snapshot_stream` (`:1477`) reads `pane.size` before it takes the parser lock. That is safe there, because it holds `pane.state`.
- A pane created on a subscribed attachment starts as `Synced` with mark (0, 0) (`finish_create_with`, `:1104`).
- The old open question OQ2 is answered by landed code: on shutdown the server waits up to 30 s; if that is not enough the
  connection closes without `bye` (`docs/ui-protocol.md`, last paragraph). Nothing to decide here.

## Change

All in `src/server/session.rs`, except 7.

1. **One look at a pane.** `capture(pane: &Pane) -> Captured` takes the parser lock once and copies mark, `screen.size()`, the visible
   cells, cursor, `cursor_visible` and modes. `snapshot_stream` uses it, so a snapshot and an update cannot differ in how they read.
2. **Baseline.** `PaneSent` gains `base: Option<Base>` and is no longer `Copy`; `Base { size, hashes: Vec<u64>, cursor, cursor_visible,
   modes }`, `Modes` gains `PartialEq`. `ReportState` gains `hasher: std::hash::RandomState` (its `Default` has random keys, so a program
   in a pane cannot make a changed row look unchanged). `row_hash(hasher, cells)` feeds per cell: text, width as in `cell_data`,
   both colours with a kind byte, the five flags; `None` counts as `blank_cell()`. A row's hash never looks at its position.
   - A new `snapshot_stream_with(hasher, ..)` returns mark and `Base` of exactly the cells it sent; `send_snapshot_marked` uses it and the `snapshot`
     request stores both. `snapshot_stream` keeps its three arguments and its result and calls the new one, so landed tests still compile.
   - `finish_create_with` stores a blank baseline of the pane's size with mark (0, 0).
   - `NeedResync` and `ResyncSent` have `base: None`.
3. **`rows_step(pane, sent, hasher) -> Step`**, for a `Synced` pane:
   - mark equal: `Step::Same`. `size_epoch` differs, or no base: `Step::Resync`. Both without copying cells.
   - Else `capture`, and compare `size_epoch` again with the captured mark. Nothing changed in hashes, cursor, visibility, modes:
     `Step::Quiet(next)`, store the new mark, send nothing.
   - Else build frames `{"t":"rows","pane","size":[rows,cols],"rows":[{"y","cells"}],"cursor","cursor_visible","modes"}` with the changed rows by
     rising `y`, split like `snapshot_stream` at `MAX_FRAME - 65536`; only cursor or modes changed: one frame with `"rows":[]`. Stop as
     soon as all frames together pass `UPDATE_BYTES` (4 MiB): `Step::Resync`. Else `Step::Send(frame, next)`: one `OutFrame`, the rest in `more`.
   - The baseline becomes `next` only after `Offer::Sent`. A refused update is dropped, never stored.
4. **Byte limit.** `rows` entries of one attachment that are queued or being written hold at most 4 MiB together: `ReportState` has
   `held: Arc<AtomicUsize>`, and `OutFrame` gets `permit: Option<Arc<Permit>>`; dropping the last `Permit` gives its bytes back. An update that does not
   fit is refused like a full queue. One alone always fits. `writer_loop` must drop the permit BEFORE `engine.wake(Wake::WriterPop)`; else the
   reporter looks too early and waits for the next tick. A new test-only `Seam::Popped` sits directly before that wake.
5. **Order and fairness.** `ReportState` gains `next: u32`, a pane id. A pass visits ids `>= next` first, then the others. **The first
   refusal of any kind (queue full, or bytes) ends the pass:** set `next` to that pane's id, return `PassEnd::Continue`, send nothing for
   later panes and no `bye`. A pass without a refusal sets `next` to 0. So the refused pane is first in the next pass, and
   nothing smaller can pass it.
6. **Exit and pace.**
   - Exited pane, `reader_done`, `Synced`: run `rows_step` first. `Same` or `Quiet`: only `pane_exited`. `Send`: the rows, and when they are
     queued, `pane_exited` in the same pass. `Resync`: the landed path (final screen, or nothing if over 4 MiB, then the exit).
     Every other phase: the landed path unchanged. On `Resync` the pane becomes `NeedResync` (no base) at once, so a refused final
     screen or exit does not build the rows again in the next pass.
   - `report_pass` keeps its result `PassEnd` and calls a new `report_pass_work`, which also tells whether an update was built;
     `reporter_loop` uses that one. After such a pass it waits `pause(work)`: at least 16 ms, else three times the time the pass took, at most
     250 ms. It waits on `rep.cv` with that limit and ends early only for `rep.stop`, `engine.shutting` or `engine.expired`, not for `dirty`
     (which stays set for the next pass). If it ends early, the loop starts its next round at once and does not enter the idle wait; the `Engine` handle is dropped
     before the idle wait, as landed. While `engine.shutting` is set there is no pause. `rep.state` is not held while it
     waits. Passes that only report exits or `resync` do not wait.
7. **Documents.** `docs/ui-protocol.md`: a table line for `rows`, and in the text: frames apply in order; rows replace whole rows; each frame repeats size,
   cursor and modes; an update may skip states in between and shows the latest; the three cases of `resync`; the last output arrives as `rows` or as a
   `screen` before `pane_exited`, except over 4 MiB; a size clamped at creation is first seen in the first `rows`. Correct the sentences that
   the new rule makes false ("a current picture receives only `pane_exited`", "causes the next pass to send `resync`") and add `rows` to the
   sentence about what follows `pane_created` and `subscribed`. `README.md`: one line for subscribe, `resync` and `rows`
   together. `CHANGELOG.md`: one entry. Protocol version stays 1.

## Landed tests that change (only these; only the named line)

| Test | Today | New |
|---|---|---|
| helper `synced` | stores the mark | stores the baseline, too |
| `a_snapshot_marks_the_pane_synced_and_a_change_asks_again` | `resync` after `feed(b"x")`, then an empty pass | `rows`, then an empty pass; the resize part stays `resync` |
| `a_pane_created_on_a_subscribed_attachment_starts_synced` | `resync` after `feed` | `rows` |
| `output_that_arrived_before_the_created_frame_is_not_taken_as_seen` | `resync` | `rows` that contain `early` |
| `a_snapshot_pipelined_after_subscribe_is_the_baseline` | `resync` after `feed` | `rows` |
| `subscribe_and_output_wake_the_reporter_without_the_tick` | last `resync` | `rows` |
| `an_exit_without_a_current_picture_sends_the_final_screen_first`, case `feed` | `screen` | `rows` that contain `stale`; the other three cases stay |
| `a_current_picture_still_waits_for_the_reader_before_the_exit` | `screen` after `new output` | `rows` that contain it |
| `a_multi_frame_entry_is_written_whole_and_in_order`, helper `exit_frame` | builds `OutFrame` | plus `permit: None`, nothing else |
| `tests/pane.rs` `subscribe_resyncs_existing_panes_once` | `resync` after `hello` | `rows` |
| `tests/pane.rs` `a_short_lived_program_leaves_its_last_screen_before_the_exit` | waits for `resync`; last frame before the exit is `screen` | waits for `rows` with `FINAL-OUTPUT`; the frame before the exit is `rows` with `LAST-LINE` |

Any other landed test that turns red is a finding: stop and report it, do not edit it.

## New tests

Unit tests in `session.rs` call `report_pass` directly with the landed helpers (`Rig`, `attach`, `subscribe`, `synced`, `kinds`, `drain_json`).

| # | Name | Asserts |
|---|---|---|
| 1 | `only_the_changed_row_is_sent` | three rows with text; one changes: one `rows` frame with exactly that `y`, the size, cursor and modes |
| 2 | `a_cursor_move_or_a_mode_change_is_sent_without_rows` | three cases, cursor place, cursor hidden (`\x1b[?25l`), bracketed paste: one frame each with `"rows":[]` and the new value |
| 3 | `output_that_changes_nothing_sends_nothing` | the same text written again at the same place: no frame; the stored mark is the new one |
| 4 | `a_blank_pane_and_a_fresh_screen_have_the_same_baseline` | created pane, `feed` of `hi`: one row sent, not all; a `None` cell and a blank cell hash the same, a space does not |
| 5 | `every_property_of_a_cell_counts` | for text, width, foreground, background and each of the five flags: changing only this one sends the row; width with `row_hash` directly: the second half of a wide character (empty text, width 0) against a blank cell (empty text, width 1) |
| 6 | `two_attachments_hash_differently` | eight rows, two `ReportState::default()`: not all hashes equal; one state twice: equal |
| 7 | `a_resize_there_and_back_asks_again` | 80, 100, 80 columns between two passes: `resync`; nothing while it is outstanding; after a snapshot and a change: `rows` |
| 8 | `an_update_over_the_limit_asks_again` | 1000 x 1000 cells, all recoloured: `resync`, `held` is 0, the frames built stop at the limit (a test counter of encoded rows below 1000) |
| 9 | `large_updates_are_split_and_complete` | a change of about 2.5 MiB: one entry, each frame at most `MAX_FRAME`, every changed `y` exactly once |
| 10 | `a_refused_update_is_covered_by_the_next` | queue of 1 that is full: nothing sent, baseline and `held` unchanged; another change; after a drain one frame with both changes |
| 11 | `the_byte_limit_counts_until_the_frame_is_written` | an update of about 2.5 MiB queued: the next of that size is refused though the queue has room; after the first is dropped it goes |
| 12 | `the_writer_frees_the_bytes_before_it_wakes_the_reporter` | at `Seam::Popped` in a real `writer_loop`, `held` is 0 after the update was written (read through a clone of the `Arc`); then with a real `reporter_loop`, tick `None`: a second such update arrives |
| 13 | `a_refusal_ends_the_pass_and_is_first_next_time` | panes 1, 2, 3 changed, one place per pass: 1, then 2, then 3, while 1 changes before every pass; 3 is an exit: still reported in the third pass; `bye` is never sent in a pass with a refusal. Again with a queue that has room and a refusal by bytes (2.5 MiB queued, 2.5 MiB next): a small exit of a later pane does not pass |
| 14 | `the_next_pane_is_remembered_by_id` | pane 2 refused, pane 1 removed: the next pass begins with 2; pane 2 removed, too: with 3 |
| 15 | `the_last_rows_come_before_the_exit` | `Synced`, output, then exit: `rows`, `pane_exited`, once; with the rows refused by bytes while the queue has room: neither, then both in this order; over 4 MiB: only `pane_exited`, and the rows are built once although the exit is refused first |
| 16 | `pause_has_a_floor_and_a_ceiling` | 0 ms gives 16, 10 ms gives 30, 1 s gives 250; with `shutting` set: none (the function takes it as an argument) |

Integration in `tests/pane.rs`:

| # | Name | Asserts |
|---|---|---|
| 17 | `rows_follow_typing_and_an_idle_pane_is_silent` | two `cat.sh` panes in step, input to one: `rows` with the text for it; then `list`: the next frame is `panes`, nothing for the other |
| 18 | `a_busy_pane_is_paced_and_ends_in_the_latest_state` | a program that counts to 1500 in one place with 2 ms between: between 5 and (elapsed ms / 16 + 10) frames, the last shows 1500 |
| 19 | `a_client_that_stops_reading_does_not_stop_the_pane` | a program that writes 512 KiB of changing lines and then a file `done` (written beside it, then renamed) and stays alive until the client has finished; the write limit stays at its largest value, 5 s (`listen.rs` refuses a larger one); the client reads nothing until `done` is there (limit 4 s): so the pane finished without a reader; then the client reads on: the last line arrives as `rows`, no `resync`, the connection is open. The refusal itself is proven by 10, 11 and 13 |
| 20 | `rows_applied_to_the_first_screen_equal_a_fresh_snapshot` | a client model: take a snapshot, apply every `rows` frame of 200 pseudo-random writes (fixed seed, colours, wide characters, scrolls, erasing, cursor moves), then ask for a snapshot: cells, cursor and modes are equal |

The programs of 18 and 19 are written by the test with `write_program` from `tests/common/mod.rs`, with `stty -echo` before their ready line; variables
for them do not start with `T_REX_` (the server removes those). No new file in `tests/fixtures/`.

## Mutants (Claude, one at a time, each must turn its test red)

| Change | Test |
|---|---|
| all rows sent on each change; the last changed row left out | 1, 20 |
| cursor, visibility or modes left out of the comparison | 2 |
| unchanged output sends an empty frame | 3 |
| one property left out of `row_hash`, nine times | 5 |
| fixed keys in the hasher | 6 |
| size compared in place of `size_epoch`; rows sent while a `resync` is outstanding | 7 |
| limit checked only after encoding everything | 8 |
| no split into frames | 9 |
| baseline stored although refused; a refused update kept and sent later; refusal sends `resync` | 10 |
| bytes not counted; given back at queueing | 11 |
| permit dropped after the wake | 12 |
| the pass goes on after a refusal; always begins with the lowest id | 13 |
| place in the list remembered, not the id | 14 |
| exit not waiting for its refused rows; rows after the exit | 15 |
| no pause | 18 |
| the pause also taken while the server stops | 16 |

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | 1 to 6, tests 1 to 16, the named landed tests |
| `tests/pane.rs` | tests 17 to 20, two named landed tests |
| `docs/ui-protocol.md` | 7 |
| `README.md` | 7, one line |
| `CHANGELOG.md` | 7, one entry |

## Contract readers

- `docs/ui-protocol.md`: writer this child; readers `src/wire.rs` (unchanged, does not look at `t`), `src/client/connect.rs` (unchanged), `tests/pane.rs`, later A2.
- `report_pass`, `PaneSent`, `OutFrame`, `snapshot_stream`: used only in `session.rs`. `final_screen` calls `snapshot_stream`, too. Every place that builds an `OutFrame`
  gets `permit: None` except `rows_step`.
- No new environment variable, setting or file.

## Rules

1. Cargo as in 2b-1a: `cargo fmt --check`, `cargo clippy --offline -j 2 --all-targets -- -D warnings`, `cargo test --offline -j 2`, one run at a time with `nice -n 15`.
2. `#![forbid(unsafe_code)]`, no new crate, no print macros under `src/server/`, no input, output or cell text in a log or an error.
3. Order of locks as landed: `rep.state`, then the pane map, then one pane's `state`, then its parser. Never hold a parser lock while hashing, encoding or queueing.
4. Build it in two rounds: first change 1 to 7 with the landed tests and tests 1 to 10, then tests 11 to 20. The first dispatch is round one; stop after it. Report every test of the round by name, and every one that is missing.

## What NOT to do

- No second thread, no stored update, no part of an update queued alone, no `send` that waits inside `report_pass`.
- No `sleep` in a test to win a race; no test knob in the program; no edit of a landed test that is not in the table.
- No commit, push, pull request or `--no-verify`; nothing in k3d-manager.

## Acceptance

```yaml
must:
  - id: M1
    text: A subscribed client in step with a pane gets its changed rows, cursor and modes without asking, and applying them gives the same picture as a fresh snapshot.
  - id: M2
    text: A client that falls behind skips updates and then gets the latest state; a resync comes only for a pane without a picture, a changed size, or an update over 4 MiB.
  - id: M3
    text: The last output of a pane arrives before its pane_exited, which is sent once, except when that output is over 4 MiB.
must_not:
  - id: N1
    text: A change is hidden, sent as rows after a resize, or taken as seen although it was refused.
    red_on_prefix: tests 1 to 7, 10 and 20; the landed code sends no rows; mutants in the table
  - id: N2
    text: Queued updates of one client pass 4 MiB, a frame passes the frame limit, or a slow client stops a pane.
    red_on_prefix: tests 8, 9, 11, 12 and 19; mutants in the table
  - id: N3
    text: One busy pane keeps another pane's update or exit back for good, or bye passes an owed exit.
    red_on_prefix: tests 13, 14 and 15; mutants in the table
evidence:
  - id: RO-E1
    proves: [M1, M2, M3, N1, N2, N3]
    kind: offline
    how: "Claude on m4: all tests twice, every mutant of the table alone"
    intent: "When something changes in a pane, only the changed lines are sent, and the picture always matches the real screen. A slow viewer skips ahead to the latest state, and a pane's last output arrives before the news that it closed. Every rule is broken on purpose once, and a test notices."
  - id: RO-E2
    proves: [M1, M2, M3]
    kind: offline
    how: "GitHub, Ubuntu and macOS, three green runs in a row on the landed commit"
    intent: "The same tests pass three times in a row on Linux and macOS, so the live updates are steady before the screen program is built on them."
interface:
  - docs/ui-protocol.md v1, message rows
```

## What became of the open review findings of rev 5

| Finding (Astra, 2026-12-12) | Now |
|---|---|
| B1 an exit starves behind a busy pane | change 5, test 13 |
| B2 the next pane is remembered by place | by id, test 14 |
| B3 I15 waits for a text that never comes | test dropped; 8 and 9 cover the size |
| B4 the snapshot cannot reach the hasher | change 2: the hasher is passed in |
| S1 a small `resync` passes a waiting update | change 5: a refusal ends the pass |
| S2 list of changed tests incomplete | new table from the landed code |
| S3 mutants that prove nothing | new table |
| S4 the slow client test can pass without a slow client | 19 proves only that the pane finishes without a reader; 10, 11 and 13 prove the refusal |
| S5 "keep the last screen" against `resync` | landed text: a stale picture stays visible until the new one is there |
| N3 "each change as it happens" | "the latest state" |
