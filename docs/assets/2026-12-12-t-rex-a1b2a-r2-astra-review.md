# Verdict — NOT READY

Reviewed rev 2 against t-rex `v0.0.2` at `96417514`. I found **4 BLOCKING, 4 SHOULD and 2 NIT** issues.

The counted `Claim`, publication guard and terminal delivery flag address several earlier races. The remaining issues affect observable behaviour and the acceptance guarantees.

## BLOCKING

**B1. A successfully delivered pane can reappear in `list`.**

Spec §5, lines 250–254 and §6, lines 308–309. See also `src/server/session.rs:671–688`.

1. The writer successfully writes `pane_exited`.
2. `after_write` sets `delivered = true`, clears `in_flight`, then releases the state lock.
3. Before map removal, the handler acquires the map lock and runs `list_items`.
4. The pane is included because `in_flight != Some(attachment_id)`.
5. The client receives `pane_exited`, followed by a `panes` reply containing that same finished pane.

This violates A1b-1's Finished panes contract. Make `list_items` exclude delivered panes and test the interval before map removal.

**B2. SIGTERM bypasses the creation gate.**

Spec §6, lines 299–307. `src/server/daemon.rs:124–131`.

When `signaled` is true, short-circuit evaluation skips both `try_begin_exit` calls. The daemon leaves its loop and joins the accept thread before `orderly_shutdown` sets `stopping`.

An existing client can submit `new_pane` during that interval. Its spawn passes the gate even though the daemon has decided to exit. The newly created child can then be killed by shutdown.

Set `stopping` under the gate on the signal path before joining the accept thread. Add a deterministic test covering that interval. M4 currently promises this protection.

**B3. The six-second fallback permits duplicate delivery and violates M1/N4.**

Spec §5, lines 272–292, §7, lines 314–316, Acceptance M1/N4.

1. X completes the socket write and is descheduled before `after_write`.
2. X's handler detaches, clears its mark and releases the slot.
3. Y waits six seconds, times out and attaches.
4. Y claims and queues the same exit.
5. X resumes and marks the original delivery successful. Y's queued frame is still written.

The spec explicitly permits this duplicate at line 292. The proposed protocol paragraph, M1, N4 and E1 still promise unconditional protection.

Resolve the timeout policy before dispatch. If the unconditional guarantee stands, a timeout cannot transfer unresolved delivery ownership to Y. U18 currently requires that transfer.

**B4. Shutdown can lose a claimed exit without either seven-second bound expiring.**

Spec §2, §4, lines 218–243. `src/server/session.rs:26,256–295`.

1. The 16-frame channel is full.
2. The lifecycle producer claims a published exit.
3. Shutdown's reporting loop skips that pane because it is already claimed.
4. The producer's `try_send` fails. It releases the claim and drops the counted guard.
5. The writer drains a slot.
6. `admit_bye` sees zero producers and successfully queues `bye`.

The exit was never queued. No timeout expired. The counter proves producers finished attempting their sends, but does not prove those sends succeeded.

Define the full-channel outcome explicitly and reconcile it with the guarantee at lines 48–49. Add a deterministic full-channel shutdown test covering this sequence.

## SHOULD

**S1. The new wait blocks the accept loop and contributes to shutdown latency.**

Spec §5 and Contract readers, line 513. `src/server/listen.rs:193–207`, `src/server/daemon.rs:129–131`.

`ready_rx.recv()` blocks the accept thread until the handler completes `begin_attachment` and the existing-pane scan. A reconnect waiting six seconds prevents another connection from receiving its handshake response within the existing two-second client timeout. SIGTERM during this wait also delays shutdown.

Document this consequence and test it, or revise the readiness arrangement.

**S2. The shutdown budget is incomplete.**

Spec §4 and §5. `src/server/session.rs:228–242,291–295,504–510`.

The sequential default wait budgets are:

| Phase | Budget |
|---|---:|
| Previous writer, if accept is waiting | 6 s |
| Creation | 7 s |
| Live panes | 5 s |
| Exit producers | 7 s |
| Writer completion | 0.5 s |
| **Combined** | **25.5 s** |

The configurable kill interval can increase this sum to 33.5 seconds. These are additive budgets, not a proven wall-clock maximum. The existing spawner barrier, accept-thread join and blocking attachment scan have no corresponding overall deadline. `write_all` can also make repeated partial progress.

State the cumulative behaviour and distinguish per-operation socket timeouts from total completion bounds.

**S3. U9 does not establish that counting starts before the spawn request.**

Spec §3, U9 and M-j.

Move `creating.fetch_add` immediately after the successful `SpawnRequest` send but before the response and map insertion. U9's probe still observes one. The daemon can decide to exit between the send and increment.

M-j detects its nominated late insertion, but this alternative violates the same intended property and survives U9. Add a probe at request submission and exercise `try_begin_exit` there.

**S4. I2 needs an observable detach barrier and consistent timeout handling.**

Spec I2, lines 416–421. `tests/pane.rs:141–169,258–260`, `src/server/session.rs:654–661`.

Sending `detach` and immediately creating `GO_FILE` permits the child to exit before the server processes detach. X can successfully receive the exit, leaving Y with nothing to read.

Require observed EOF on X before releasing the child. Also account for `Client::read` unwrapping a three-second timeout and the specified six-second previous-writer wait. A five-second reconnect loop does not cover that permitted delay.

## NIT

**N1. Test references are stale.** §3 line 205 references U8 instead of U9. §4 lines 236–243 should reference U12 and U14 for shutdown expiry outcomes. Line 333 identifies `begin_attachment` as U16 instead of U18.

**N2. Source references have drifted.** Before You Start line 87 places `pane_survives_detach_and_reattach` at lines 190–210. At the requested head it starts at `tests/pane.rs:306`.

## Coverage and scope

- The proposed claim lock and counted guard correctly serialize ordinary claim admission against `closing`.
- The creation guard covers ordinary early returns. The gated idle and last-pane decisions are sound provided `stopping` is set under the same gate.
- All 19 listed mutants have plausible detecting assertions in their named tests. I did not independently execute the proposed implementation or mutants.
- The production contract readers are substantially accounted for. The existing pane suite contains 31 tests.
- The proposed work appears feasible in one worker run after the blocking decisions are resolved.

## Gate output

The dispatched review brief contains `## Acceptance` and no `## Rules` section. Its E1 evidence requires a read-only offline review and unchanged repositories. The implementation's Cargo gates belong to the reviewed draft. I did not run them or the repository-wide implementation gates, consistent with the dispatch's read-only restriction.

Actual verification output:

```text
$ git status --short
(no output)

$ git -C /Users/cliang/src/gitrepo/personal/t-rex status --short
(no output)

$ git -C /Users/cliang/src/gitrepo/personal/t-rex status -sb
## v0.0.2...origin/v0.0.2

$ git -C /Users/cliang/src/gitrepo/personal/t-rex rev-parse --short=8 HEAD
96417514

$ grep -c '^#\[test\]' /Users/cliang/src/gitrepo/personal/t-rex/tests/pane.rs
31
```

No networked commands were run. No memory-bank files were accessed or modified.

**Changed files — none in either repository.**