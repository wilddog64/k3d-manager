# Astra review: t-rex A1b-2b-1 rev 8

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-13. **Verdict:** NOT READY (2b-1b READY WITH FIXES). As received.

# Rev 8 review — NOT READY

The single-reporter design is worth keeping. It removes the previous claim handover, but **six distinct defects were reproduced** in isolated offline probes.

| Child | Verdict |
|---|---|
| 2b-1a — Reporter and shutdown | **NOT READY** |
| 2b-1b — Subscribe and resync | **READY WITH FIXES**, conditional on 1a |
| 2b-1c — Final screen | **NOT READY** |

## BLOCKING

**B1 — Shutdown can send `bye` with a live pane. Reproduced.**

`r8-a` `src/server/session.rs:690–697,734–742`

The reporter snapshots an empty pane map. Pause it before it reads `creating`. A creation completes, publishes its pane and decrements `creating` to zero. Shutdown starts. The reporter resumes with its stale empty map and sends `bye`.

```text
left:  ["pane_created", "bye"]
right: ["pane_created"]
```

The probe confirmed `live_count() == 1`.

**Smallest fix:** Only authorize `bye` from a pass that observed shutdown before checking creation and collecting panes. Read the creation count before collecting the map. Add a barrier-controlled regression test.

**B2 — A current picture can lose the program’s last output. Reproduced.**

`r8-c` `src/server/session.rs:820–823,853–861,886–890`

A subscribed client has a current snapshot. The lifecycle thread records exit before the reader consumes the remaining PTY bytes. The reporter sees a current picture, skips the reader wait, queues the exit and `bye`. The reader then processes the last bytes.

```text
left:  ["pane_exited", "bye"]
right: ["screen", "pane_exited", "bye"]
```

**Smallest fix:** Wait for `reader_done` for every subscribed exit, then determine whether the picture is current.

**B3 — Expiry during screen construction still admits frames. Reproduced.**

`r8-c` `src/server/session.rs:816–820,864–886`

Pause the reporter inside `final_screen`, allow the actual 100 ms shutdown deadline to expire, verify `expired == true`, then resume.

```text
left:  ["screen", "pane_exited"]
right: []
```

**Smallest fix:** Give frame admission access to the absolute deadline. Serialize expiry and nonblocking admission through a short dedicated lock. Check every offer, including `bye`. Keep expensive encoding outside that lock.

**B4 — The deadline excludes potentially blocking shutdown work. Reasoning only.**

`r8-a` `src/server/session.rs:366–379`, `src/server/daemon.rs:131–134`, `src/server/listen.rs:150–152,207`, `src/wire.rs:74–77`

A client starts a handshake and supplies the frame incrementally. Shutdown joins the accept thread before starting the drain deadline. The per-read timeout can renew as bytes arrive. The spawn barrier also waits without a deadline.

**Smallest fix:** Establish the absolute deadline when shutdown begins. Make handshake cancellation, accept completion and spawn-barrier completion observe it.

**B5 — A short drain can leave a child process alive. Reasoning only.**

`r8-a` `src/server/session.rs:389–392,576–585,596–603,627–633`

Set the drain to 100 ms and leave the default kill delay at 2 seconds. Start `ignore-hup.sh`, wait for `READY`, then terminate the server. Shutdown can return before the lifecycle thread sends SIGKILL.

**Smallest fix:** Bound the hangup grace period by the remaining shutdown budget and reserve time for forced termination and reaping. Test that the recorded child PID disappears.

## SHOULD

**S1 — A full channel rebuilds the final screen. Reproduced.**

`r8-c` `src/server/session.rs:765–769,863–875`

Fill a capacity-one queue before the first screen offer. Drain it and run another pass. An instrumented build counter returned:

```text
left:  2
right: 1
```

The existing test at `:2630–2645` leaves space for the screen and exercises refusal of the exit instead.

**Fix:** Retain the rejected `OutFrame` until successfully queued. Add a test with the queue already full before screen construction.

**S2 — A pipelined snapshot loses its baseline. Reproduced on B and C.**

`r8-b` `src/server/session.rs:824–830,1197`; `r8-c` `:919–925,1288`

Send `subscribe`, then `snapshot` before the reporter’s first pass. `record_snapshot` updates only an existing entry.

```text
r8-b: ["subscribed", "screen", "resync"]
r8-c: ["subscribed", "screen", "screen", "pane_exited"]
```

The second case exits immediately after the snapshot.

**Fix:** Insert or update the baseline for a successful snapshot on a subscribed attachment. Explicitly define whether that snapshot satisfies the initial resync requirement.

**S3 — An unchanged resize produces another resync. Reproduced on B and C.**

`r8-b` `src/server/session.rs:539–549,1159`; `r8-c` `:576–586`

Snapshot a 24×80 pane, resize it to 24×80 again, then run a pass. Both stages emit `resync` despite unchanged dimensions and content.

**Fix:** Ignore unchanged dimensions. Wake the reporter after a genuine resize so an idle pane does not depend on the fallback tick.

**S4 — The model hides B2 and does not detect it when made to match Rust. Reproduced.**

`model.py:64–74,109–114,297–301`

The model waits for reader completion even for a current picture in stale-picture scenarios. Rust does not. Replacing that model condition in memory with the Rust behavior produced:

```text
Original model                 729 states, 1556 transitions, no violation
Rust-equivalent reader rule    899 states, 2007 transitions, no violation
With additional invariant      827 states, 1863 transitions, tail after subscribed exit
```

The counterexample was subscribe, resync, snapshot, lifecycle exit, reporter exit, then pane output.

**Fix:** Check for reader output after a subscribed exit with a recorded baseline. Model creation between map collection and the `bye` decision, and expiry during screen construction.

**S5 — Shutdown regression tests can pass for the wrong reason. Reasoning only.**

`tests/pane.rs:1337–1347,1489–1501,1508–1509,1536–1547`; `src/server/listen.rs:217–222`

The slow-reader test requests a 60,000 ms write timeout. The implementation accepts at most 5,000 ms and silently falls back to 5,000 ms. Eviction can therefore rescue a broken implementation before the 12-second assertion. Fixed sleeps also do not establish that shutdown has begun or that the command thread is blocked.

**Fix:** Synchronize on observed readiness and queue saturation. Assert the effective timeout and use a test deadline that excludes eviction as a successful outcome.

## NIT

**N1 — The stage C hand-back conflicts with its definition of done. Reproduced by diff.**

Stage C changes stage B’s `an_exit_refused_by_a_full_channel_before_subscribe_is_still_reported_astra_b1` at `r8-b` `src/server/session.rs:2311–2325`. The updated expectation is appropriate because C adds the final screen. Record that exception explicitly.

The scratch branches also contain only Rust and integration-test changes. The specified protocol documentation, model installation and CI step remain unverified.

## What I would cut

Keep the three stages and single reporter. Cut the current-picture shortcut before reader completion, the unsupported 60-second timeout assumption, and the claim that the model establishes the Rust ordering. Keep the fallback tick and the over-budget memoization.

## Gate output

The dispatched brief requires a read-only offline review. The Rust library suites ran serially with offline Cargo in disposable copies. The unmodified suites passed.

```text
r8-a
test result: ok. 60 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 1.27s

r8-b
test result: ok. 69 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 1.32s

r8-c
test result: ok. 80 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 1.38s
```

Model quick run and self-check:

```text
TOTAL new: states 571112, transitions 1461788

r7 finds B1 exit never reported after subscribe     yes
r7 finds B2 bye with an unpublished exit            yes
r7 finds B3 frames admitted after the deadline      yes
r7 finds B4 shutdown bypasses the final screen      yes
new design (quick): states 571112 transitions 1461788 violations none
seeded fault oldfin         caught
seeded fault nowake_reader  caught
seeded fault nowake_writer  caught
seeded fault unpub          caught
seeded fault noexpiry       caught
seeded fault dup            caught
seeded fault noreader       caught
seeded fault alwaysf        caught
seeded fault nofinal        caught
seeded fault nowake_status  masked by a later wake (expected, delay only)
seeded fault nowake_publish masked by a later wake (expected, delay only)
```

Additional review probes:

```text
r8-a: 0 passed; 1 failed
r8-b: 0 passed; 2 failed
r8-c: 0 passed; 4 failed
r8-c expiry: 0 passed; 1 failed
```

Workspace gates ran in a disposable export to preserve the read-only review boundary.

```text
make test
1..2430
2307 passed, 103 failed, 20 skipped
[tripwire] blocked 519 call(s) to host tools; none reached a real binary:
make: *** [test] Error 1

make test-pytest
collected 4092 items
= 250 failed, 3807 passed, 5 skipped, 143 warnings, 30 errors in 1126.70s (0:18:46) =
[tripwire] blocked 8 call(s) to host tools; none reached a real binary:
make: *** [test-pytest] Error 1

_agent_audit
exit 0

shellcheck
Not applicable. No shell files changed.
```

Failed and skipped gate results (scratch file, not kept)

The workspace failures include sandbox permission errors, missing PyYAML and unavailable repository history in the export. These gates remain red. I did not run networked CI, the full model, or the complete integration and mutant suites.

## Changed files

**None in either repository or the kept clone.**

```text
Review worktree: clean
Private review clone: clean
Kept clone: ?? mutants/  (pre-existing, unchanged)
```

All review probes and gate artifacts were confined to `$TMPDIR`. No staging, commits or pushes were performed.
