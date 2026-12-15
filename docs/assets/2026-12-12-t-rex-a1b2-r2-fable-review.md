# Blind review — t-rex v0.0.2 child A1b-2 spec, rev 2 (Fable)

**Verdict: NOT READY as written.** Four blocking findings, all local spec edits (no redesign): one exit-loss hole the Astra S6 fold leaves open, two mutants their named tests cannot catch, and one test that evicts its own client on a slow runner. The core design (sequencing lock, lock order, opt-in subscribe, resync recovery, permits) held up under tracing.

Spec: `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-a1b2-live-updates.md`. Code: `/Users/cliang/src/gitrepo/personal/t-rex/src/server/session.rs` at `96417514`. Both repos are unchanged (`git status` empty, t-rex head still `9641751`); the scratch copy is deleted. I read no other review output.

## How each finding was checked

- **Ran (scratch copy of `96417514`, debug build, m4):** four probes.
  - Fast-exit order: 100 `new_pane` calls with `SHELL=/usr/bin/true`.
  - tty echo: a `row5.pl`-like fixture, then a snapshot.
  - Parse time: 16 MiB of numbered lines through a 24×80 `vt100` parser.
  - Channel drop: `sync_channel` receiver dropped with frames queued.
  - Also timed a 1000×1000 clone and hash, and measured a blank 1000-column row's JSON size.
- **Reading only:** every interleaving trace in `session.rs`, including B1, S1-S5 and S7.

## BLOCKING

**B1 — Item 2: a stale `in_flight = Some(X)` can still hide an exit forever (Astra S6 fold incomplete; breaks N5 "exit lost across detach").** Reading only.
- Interleaving:
  1. Lifecycle reaps pane P and `queue_exit` clones `engine.output` = attachment X (`session.rs:521-525`), then is descheduled.
  2. X's `handle` teardown runs `detach_output(X)` (`:654`): output becomes `None`, the sweep finds nothing on P.
  3. `queue_exit` resumes, sets `in_flight = Some(X)` and `try_send` succeeds, because its own `tx` clone keeps the channel open.
  4. The writer takes the frame, the write fails on the shut-down socket, and the writer's own `detach_output(X)` returns early at `:207-212` because output is no longer X.
- Result: P has `status` set and `in_flight = Some(X)` that nothing clears. The spec's two rules (detach clears only `Some(id)`; a failed `try_send` clears only its own id) do not cover a successful send into a dying queue.
- Item 8 says `orderly_shutdown` "skips panes whose `in_flight` is set", and the attach-time scan and `list` are not told to compare ids. A worker who reads "set" as `is_some()` gives attachment Y no exit, hides P from `list`, and leaks P in the map.
- Test 20 covers only the opposite direction (a late failed send must not clear Y's flag).
- Fix, either one:
  - Every reader (attach-time scan, `list`, `queue_exit`, `orderly_shutdown`) treats `in_flight` as in flight only when it equals the current attachment id.
  - Or `handle` does a final unconditional sweep of `Some(X)` after the writer is joined.
- Add the "set after detach, send succeeds, never written" case to test 20.

**B2 — M-m is not caught by its named test 13.** Ran.
- M-m (`queue_exit` ignores `published`) only shows when `pane_exited` is queued before `pane_created`.
- The connection thread queues `pane_created` microseconds after `spawn` returns; the lifecycle thread reaps on a 50 ms `recv_timeout` (`:438`).
- Probe: `pane_exited` came first in 0 of 100 runs; the created-to-exited gap was 50-61 ms.
- The spec's own pre-fix note says this race is rare and then names M-m as the red evidence, but M-m needs the same race.
- Unit test 18's "unpublished → nothing queued" case does catch it deterministically. Fix: name M-m against 18, or add a test-only delay before `pane_created` is queued.

**B3 — M-o is not reliably caught by test 9.** Reading, supported by the 50-61 ms measurement.
- With the `exit_pending` wait removed, the direct `pane_exited` is queued about 50-150 ms after `final.sh` exits (lifecycle poll, then the 50 ms daemon poll at `daemon.rs:115-133`).
- The `FINAL` rows are pushed within one 16 ms tick of the output, so `FINAL` still precedes `pane_exited` in almost every run and the mutant is green.
- Test 9 would go red only through a duplicate `pane_exited`, which depends on an unspecified guard (S1).
- Fix: run test 9, or a sibling test, with `T_REX_SERVE_TEST_UPDATE_DELAY_MS=200`, so the updater holds the `FINAL` clone while the mutant's direct exit is queued first.

**B4 — Test 8 evicts its own client on a slow runner (threatens E2's three consecutive CI greens).** Ran for the timing.
- The spec's order is: stop reading 2 s, marker within 30 s, RSS check, then resume reading.
- 16 MiB of numbered lines takes 3.4 s to parse in a debug build on m4, before PTY overhead. On a runner 2-3 times slower the marker arrives after 7-10 s.
- If the test waits for the marker without reading, the writer's blocked write passes the 5000 ms write timeout (`listen.rs:218`, the maximum the knob allows) and the client is evicted, so "a `resync` arrives" fails.
- Fix: say explicitly that the client resumes reading at 2 s regardless of the marker, keeps reading while it waits for the marker, and only then snapshots for `DONE`. Alternatively shrink the payload.

## SHOULD

**S1 — Item 5 step 9 against item 8: duplicate `pane_exited` after the 1 s wait expires.** Reading.
- Interleaving: a subscribed client is stalled or mid-snapshot (the snapshot holds `SentState`, so the updater is blocked). The last pane exits and `exit_pending` is set. `orderly_shutdown` waits 1 s, then its A1b-1 path sends `pane_exited` with `in_flight = Some(id)`. The updater then runs step 9 with `exit_pending` still true and sends a second one.
- The spec never says the fallback clears `exit_pending` and `announced_to`, or that step 9 skips when `in_flight` is set. State one of them.
- Also state that step 9 checks `exit_pending` and sets `in_flight` in one `pane.state` acquisition, as item 2 does for `queue_exit`, and that a successful send clears `exit_pending`.

**S2 — Item 3: a pane whose `pane_created` send fails stays unpublished forever.** Reading.
- Interleaving: the client is stalled, the writer hits its write timeout and drops `rx`, and the connection thread's blocking `pane_created` send fails after `spawn` succeeded. The pane is alive, in the map, and `published = false`.
- A later attachment sees it in `list` but never gets its `pane_exited` push (`queue_exit` skips unpublished). `subscribe` never announces it, and `orderly_shutdown` skips it. On A1b-1 the later attachment does get the exit.
- Fix: publish even when the send fails, or mark every existing pane published at attach.
- Also say the attach-time scan must not skip unpublished panes.

**S3 — Item 3 `subscribe` condition "`announced_to` is `None`".** Reading; narrow window.
- If the writer's own `detach_output(X)` sweep runs between a `new_pane` send and its state write, the pane keeps `announced_to = Some(X)`. `handle`'s later `detach_output(X)` returns early and never clears it.
- A later subscriber Y then never announces that pane.
- Fix: announce when `announced_to != Some(current id)`.

**S4 — Tests 3 and 5: tty echo is not accounted for.** Ran.
- The PTY echoes the trigger line. With a fixture as described (`A` on row 0, `R5_READY`, wait for a line), the snapshot showed row 0 = `R5_READYgo`.
- Test 3's "no `y = 0`" fails on correct code if the cursor is still on row 0.
- Test 5's `"rows": []` push fails whenever the echo and `ESC[?2004h` land in the same 16 ms tick, which is the usual case.
- Fix: the fixtures turn echo off (`stty -echo`) before printing their READY marker, or the trigger is a bare `\r` and each fixture ends its READY line with a newline.

**S5 — M-p ("`in_flight` as bool again") is a type change across many sites, not a single-site mutant.** Reading.
- It breaks the "applied (count==1)" rule and probably will not compile against test 20.
- Use "a failed `try_send` clears `in_flight` unconditionally" instead.

**S6 — Mutant bookkeeping.** Reading.
- M-a is listed as "(16, 8)", but test 8 stays green under M-a: `FRAME_QUEUE` still bounds the queue and a resync still arrives. Only test 16 catches it.
- M-b is ambiguous. Define it as "a failed send does not mark `awaiting_resync`".
- Item 10 says the knob is for "M-l"; the mutant test 10 targets is M-d.

**S7 — Item 6: more than 8 panes changing in one tick.** Reading; uncertain how often it fires.
- With 8 update frames and one frame per pane per tick, the 9th and later panes fail reservation whenever the writer has not drained within the pass. They are always the highest-numbered panes, and each gets a `resync` (a full snapshot), far heavier than the rows it replaces.
- Nothing was queued, so sent state is still valid. Consider "skip this tick" on a failed reservation and resync only after repeated failures.
- At minimum document the behaviour for A2.

## NIT

- **Pre-fix note:** test 13's subscribed half fails deterministically on `96417514` (`subscribe` → `unknown message`), so 13 is red pre-fix if it is one function. The note says otherwise.
- **`counter.pl`:** require `$| = 1` and one `print` per counter value. A split write could show `00000199` between 99 and 100 and flake test 10 on correct code.
- **Item 4 hashing:** say the cell fields are fed with a separator (`str::hash` gives one), and that the blank baseline uses the same function on a default cell.
- **Item 10:** say whether the knob's sleep counts toward the cost limiter. If it does, test 10 gets about 12 updates, which is still enough.
- **Items 7 and 8:** a slow snapshot holds `SentState`, freezing every pane's updates and exits for its duration. Worth one line in the protocol doc.
- **Test helpers:** `Client::read` unwraps on a 3 s socket timeout (`tests/pane.rs:166-169`). Tests 1, 7, 11, 12 and 15 need a timeout-tolerant `read_any`; the spec could say so.
- **Test 14:** simpler to compare against the thread count after A's detach than to subtract handle and writer threads.

## Checked and found sound

- **Lock order and deadlock:** `SentState` → `output` → map → pane state → parser is consistent with A1b-1's `detach_output` (output → map → state), `queue_exit`, `resize` (state → parser) and `send_snapshot` (state → size → parser). A connection thread blocked in a send while holding `SentState` is released by the writer draining or timing out. The updater only uses `try_send`. The lifecycle thread never takes `SentState`.
- **`pane_created` before any push:** the pane is unpublished (so `queue_exit` and `orderly_shutdown` skip it) and has no `SentState` entry until after `pane_created` is queued. The publish-versus-reap race is closed in both orders, with no loss or duplicate, for subscribed and unsubscribed clients.
- **No regression after a snapshot:** holding `SentState` from clone to queue, and across a multi-part snapshot, orders frames correctly. Under M-d, test 10 with the 50 ms knob shows the regression deterministically.
- **Final rows before `pane_exited`:** `reader_done` is read before the generation comparison. The reader ends within about 250 ms of the reap (`:416-422`). A resize race degrades to "awaiting resync", which the spec documents.
- **Subscribe-versus-reap race:** sound in both orders.
- **Permits:** a dropped receiver drops its queued frames at once, so `Drop`-based release returns the counters to 0 and test 16's third case is implementable (ran). 4 MiB at `MAX_FRAME - 65536` is at most 5 frames, under the 8-frame cap.
- **Budget on 1000×1000:** a blank 1000-column row is 10,017 bytes of JSON, so any full repaint or clear is at least 10 MB and always becomes a resync. Test 15 is deterministic.
- **Cost limiter:** a 1000×1000 look costs about 0.2 s to clone and 0.2 s to hash in debug, so the limiter and the "every 64 rows" stop checks are adequate. The clone itself is an uninterruptible 0.2 s or so in debug, which is acceptable.
- **The two deliberate changes:** both sound. `read_reply` (`tests/pane.rs:170-179`) would indeed break on unsolicited frames. I found nothing A2 needs that the protocol lacks; S7 and the snapshot head-of-line note are the things to tell A2.
- **Unsubscribed clients:** beyond the admitted changes (`size`, the two race fixes), the only extra behaviour change I found is S2.
- **Scope:** `tests/pane.rs` has 31 tests. The Files table is complete: the knob can live in `session.rs` like `kill_after`. No `Cargo.toml` change is needed (`std::hash::RandomState`). It is one large worker run, heavy but feasible.
- **Tests otherwise:** 1, 2, 6, 7, 11, 12, 14-20 are implementable as written. M-g/4, M-i/6, M-j/19, M-k/19, M-l/11, M-n/18 and M-q/14 hold.
