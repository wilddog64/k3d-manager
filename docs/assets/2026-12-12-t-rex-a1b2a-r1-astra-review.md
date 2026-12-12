# Review verdict — NOT READY

**3 BLOCKING, 5 SHOULD, 2 NIT.** Reviewed the A1b-2a rev 1 specification against t-rex `v0.0.2` at `96417514`.

The ownership comparison and publication guard address genuine races. The proposed implementation still permits lost and duplicated exits.

## BLOCKING

### B1. Shutdown can enqueue `bye` before a claimed exit

**Location:** Change §§2, 4 · `session.rs:239–295,485–491`

Concrete interleaving:

1. The lifecycle thread records the last pane's status.
2. `queue_exit` successfully claims it, setting `Some(X)`, then gets descheduled before `try_send`.
3. Shutdown observes zero live panes and zero creations.
4. Its claim fails because `Some(X)` already exists.
5. Shutdown queues `bye`.
6. The lifecycle thread resumes and queues `pane_exited` behind `bye`.

The writer exits at `session.rs:592–595`, abandoning the exit frame. This requires neither backpressure nor a timeout.

The contract treats a claim as an already queued frame, although those events occur separately. Coordinate outstanding exit producers with shutdown before admitting `bye`. Add a deterministic test pausing between claim and enqueue.

**Violates M1, M3, N3.**

### B2. A stale pane reference can deliver an already-written exit again

**Location:** Change §§2–4 · `session.rs:485–491,576–598,654–658`

Concrete interleaving, with another pane remaining alive:

1. The lifecycle thread records pane P's exit and pauses before `queue_exit`.
2. `finish_create` publishes P and successfully queues its exit to X.
3. X's writer writes the exit and removes P from the map.
4. X detaches. Its sweep cannot clear P because P is absent from the map.
5. Y attaches.
6. The lifecycle thread resumes with its retained `Arc<Pane>` and calls `claim_exit(P, None)`.

P remains published with `Some(X)`. The predicate accepts Y, so Y receives an exit already successfully delivered to X.

The map's removal is currently the record of successful delivery. The proposed claim never verifies membership. Check map membership and pointer identity under the stated lock order, or introduce an equivalent terminal delivery state.

**Violates M1 and the A1b-1 Finished panes contract.**

### B3. Detach can release ownership while the old writer still delivers the exit

**Location:** Change §2 · `session.rs:576–598,654–658` · `listen.rs:184–191`

Concrete interleaving:

1. X's writer successfully writes P's exit and pauses before map removal.
2. X's handler receives `detach`, clears `Some(X)` and releases the attachment slot.
3. Y attaches, finds P still in the map and queues its exit.
4. X's writer resumes and removes P.
5. Y's writer writes its already queued exit.

Both attachments receive the same exit. Even B2's membership check alone would allow this sequence because P was still present when Y claimed it.

The specification forbids writer changes while requiring exactly-once delivery across detach. Resolve that conflict by coordinating successful write completion and ownership transfer before the next attachment scans.

**Violates M1.**

## SHOULD

### S1. Seven seconds is not an upper bound on creation completion

**Location:** Coordinator decision B, Change §§3–4 · `session.rs:26,286–295,984–990` · `wire.rs:57–69`

A client pipelines large snapshots followed by `new_pane`, filling the 16-frame queue. It reads intermittently so individual socket writes continue making progress within five seconds.

The blocking creation send can remain pending beyond seven seconds. `write_all` can perform multiple writes, and the socket timeout does not bound the entire queue or frame. Shutdown ignores `wait_creation`'s false result and can abandon the unpublished exit.

Specify the timeout outcome explicitly and test it. The unconditional N3 wording conflicts with the bounded behavior and A1b-1's existing permission to drop shutdown frames.

### S2. The daemon can terminate a successfully spawning replacement pane

**Location:** Coordinator decision B · `daemon.rs:119–131` · `session.rs:319–334,373–378`

The last existing pane exits while a replacement's spawn request is underway. The daemon sees zero live map entries before the replacement is inserted and commits to shutdown.

The spawner barrier completes, then `LifeMessage::Shutdown` signals the replacement child **before** `wait_creation`. The new pane can consequently be announced and immediately killed despite having successfully spawned.

Waiting for publication does not repair the daemon's lifetime decision. Specify whether an accepted creation keeps the server alive and test the selected behavior.

### S3. U9 depends on scheduling and does not prove the full shutdown invariant

**Location:** Tests U9, Mutants M-i · `session.rs:227–241,453–480`

`stopping == true` establishes only that shutdown entered the function. On a loaded runner, the shutdown thread can be delayed after setting that flag, or child reaping can exceed 1.5 seconds.

M-i can therefore survive the negative observation window if the test releases the guard before shutdown reaches the missing wait. U9 also misses B1's claim-to-enqueue interval.

Use explicit synchronization at the relevant shutdown phase and add a controlled pending-claim case.

### S4. I2 can accept the wrong connection or conceal duplicate exits

**Location:** Tests I2 · `tests/pane.rs:170–188,232–234,316–331` · `listen.rs:151–159`

The referenced retry loop accepts a successful handshake. The server checks attachment availability **after** that handshake, so the first application frame can still be `another client is attached`.

Additionally, `Client::list()` uses `read_reply`, which silently buffers duplicate exits. A sequence of `pane_exited`, `pane_exited`, `panes` can pass the proposed assertions.

Retry explicit attachment refusal and use raw reads for both the exit and subsequent list response.

### S5. The mutant suite does not exercise several required guarantees

**Location:** Tests U1–U9, Mutants M-a–M-j, Acceptance N1–N3

The named mutants generally match their narrow assertions, subject to M-i's timing issue. These additional regressions can escape the specified tests:

- Move the counter increment from before the spawn request to after map insertion. U8 and U9 obtain an already-created guard.
- Remove `Drop` publication. U6 explicitly invokes `finish_create`, which publishes independently.
- Remove the output lock's protection between attachment validation and claiming. U2 performs sequential calls.
- Allow shutdown to enqueue `bye` while an exit producer holds an outstanding claim. No test controls that interval.

Add corresponding mutants and deterministic tests, including a failed spawn that proves the counter returns to zero.

## NIT

- **Change §6 — `docs/ui-protocol.md:32–34`.** Inserting prose immediately after `pane_exited` interrupts the Markdown table before `error` and `bye`. Place the sentence after the complete table.
- **Definition of Done.** `git diff --stat` omits the new untracked `tests/fixtures/exit-now.sh`. The worker cannot stage it under the dispatch rules. Include `git status --short` in the five-file verification.

## Checks that passed review

- The proposed `output` → pane state acquisition follows the existing lock order. I found no new mutex cycle in the supplied claim implementation.
- Owner-specific `release_exit` correctly preserves a newer attachment's claim.
- Explicit publication on failed `pane_created` enqueue is sound for the ordinary disconnected-receiver path.
- Guard destruction covers ordinary early `Result` returns after counter acquisition.
- The listed production signature readers match the checked revision.
- `tests/pane.rs` contains **31 existing tests**, unchanged.

## Gate output

The dispatched review brief is read-only and specifies offline evidence E1. Its referenced implementation spec's Cargo and mutation gates apply to the future implementation worker. I did not run those gates, unrelated repository test suites, or networked commands.

Actual offline verification output:

```text
$ git --no-optional-locks status --short --branch
## task/v1.50.0/review-trex-a1b2a-astra

$ git --no-optional-locks -C /Users/cliang/src/gitrepo/personal/t-rex status --short --branch
## v0.0.2...origin/v0.0.2

$ git -C /Users/cliang/src/gitrepo/personal/t-rex rev-parse HEAD
96417514f6758f92b8e17c6e12757243625dceec

$ rg -c '^#\[test\]' tests/pane.rs
31

$ git diff --exit-code 96417514 -- tests/pane.rs
pane diff exit 0
```

**Review acceptance:** M1 satisfied. N1 satisfied. Both repositories remain clean.

**Changed files:** None.