# Verdict — NOT READY

Revision 2 has **6 BLOCKING, 8 SHOULD and 2 NIT findings**. The opt-in subscription and snapshot-based recovery designs are sound, but the exit-ordering guarantees and several required mutant tests remain unproven.

I reviewed the specified t-rex branch `v0.0.2` at `96417514`, the parent plan, and A1b-1 §§2–4 independently.

## BLOCKING

### B1. Shutdown can bypass final updates

**Item 2, item 8. `src/server/session.rs:482–493,226–295`, `src/server/daemon.rs:115–133`.**

A possible interleaving is:

1. The lifecycle thread records the last child's `status` and releases `pane.state`.
2. Before `queue_exit` sets `exit_pending`, the daemon observes `live_count() == 0`.
3. Shutdown checks for pending exits, finds none and follows the direct exit path.
4. The writer receives `pane_exited` and `bye` before the updater processes the final output.

The one-second wait does not close this window. Status and exit ownership must become visible atomically, or shutdown must also recognize announced, reaped panes awaiting classification.

### B2. Publication can lose the last pane's exit

**Items 2, 3 and 8. `src/server/session.rs:329–335,373–378,690–703`.**

A fast child exits before publication. `Engine::spawn` inserts the finished pane and sets `ever_created`. The connection thread is delayed before queueing `pane_created`.

The daemon sees zero live panes. Shutdown skips the unpublished pane, queues `bye` and closes the writer. The connection thread can no longer deliver creation or exit.

`published` prevents premature delivery but provides no barrier against premature shutdown. This affects both subscribed and unsubscribed attachments.

### B3. Reserving update permits does not ensure atomic delivery

**Item 5 step 7, item 6, What NOT to do. `src/server/session.rs:26,563,907–912`.**

Suppose 15 ordinary reply frames occupy the 16-slot channel. A two-frame update successfully reserves two update permits because no other updates are queued.

The first `try_send` succeeds. The second returns `Full`. The client receives a partial update, directly violating the prohibition on partial multi-frame updates.

The update counters account for update traffic independently of actual channel capacity. A batch must occupy a single channel entry or use a queue supporting atomic batch admission.

### B4. Test 8 cannot receive its marker path

**Tests, `visible.pl` and test 8. `src/server/pty.rs:69–71,86–91`.**

The fixture requires `T_REX_TEST_MARKER`. `safe_environment` removes every `T_REX_*` variable before restoring `T_REX_PANE`.

Even a correct implementation cannot create the specified marker using that environment variable. Test 8 will time out independently of the update implementation.

Use an allowed fixture variable such as `MARKER_FILE`, preserving the existing environment sanitization.

### B5. Test 13 does not exercise the specified fast exit

**Test 13, M-m. `tests/fixtures/exit3.sh:2–4`.**

The existing fixture is:

```sh
printf 'WAIT_A %s\n' "$$"
while [ ! -e "$GO_FILE" ]; do sleep 0.01; done
exit 3
```

Without `GO_FILE`, it never exits. With a marker created after `pane_created`, it cannot exercise the publication race. A pre-existing marker permits an immediate exit but still leaves detection dependent on scheduling.

Test 13 needs an explicit fixture arrangement and a deterministic way to exercise exit before publication. Otherwise M-m can survive.

### B6. The final-screen contract contradicts recovery

**Item 5 step 9, item 9, Acceptance M3 and E1.**

A subscribed pane has a valid baseline, repaints a 1000×1000 styled screen and immediately exits.

The diff exceeds 4 MiB. Step 6 marks `awaiting_resync`. Step 9 permits `pane_exited` without final rows. A snapshot request subsequently receives `pane exited` or `unknown pane`.

Item 9 explicitly permits that outcome. M3 and E1 promise final output before exit for this same case.

The operator-approved guarantee needs a consistent exception or a defined mechanism for retaining and retrieving the final screen. This is a contract decision that the implementing worker cannot safely infer.

## SHOULD

| ID | Location | Finding and concrete scenario |
|---|---|---|
| S1 | Items 2, 8, test 20. `session.rs:205–225,520–552,599–629` | A lifecycle producer clones attachment A's output, A detaches, then the producer sets `Some(A)` before B's attach-time scan. B can skip the exit before A's failed send clears the flag. Checking ownership only when clearing does not prevent stale acquisition. Test 20 covers late clearing but omits late acquisition. |
| S2 | Item 5 steps 2–3, 9 | After successfully sending `resync`, a pane has both `awaiting_resync` and `resync_sent` set. Step 2 no longer applies. Step 3's “other panes” could process subsequent generations and push rows before the snapshot. Explicitly suppress ordinary updates throughout recovery while retaining exit processing. |
| S3 | Item 8, test 9, M-o | A healthy client requests a large snapshot immediately before the last pane exits. The snapshot holds `SentState` while encoding and sending. If this exceeds one second, shutdown can send the exit independently of the updater. Test 9's small screen does not establish the timeout's safety. |
| S4 | Item 5 step 8 | A single pane whose update costs 100 ms gets a 400 ms cooldown. Several continuously changing panes can consume one another's cooldowns, keeping the updater continuously busy. The per-pane limiter does not establish an attachment-wide quarter-core bound. |
| S5 | Tests 3 and 5, M-h | The PTY echoes trigger input. If the trigger is a nonempty line, its echo changes cells and can be coalesced with the mode change. Test 5 may never receive `rows: []`. Specify an empty trigger, controlled terminal echo and a stable cursor/baseline. |
| S6 | Tests 6 and 10, M-i and M-d | The updater can observe the intermediate size in 80→100→80, allowing M-i to pass. Likewise a 50 ms delay does not guarantee that a newer snapshot is cloned and queued during the mutation window. Add deterministic synchronization or direct unit tests for these interleavings. |
| S7 | Tests 8 and 15, M-a, M-b and M-k | A fast producer may finish before enough update frames accumulate. Conversely, waiting up to 30 seconds without reading conflicts with the five-second writer timeout. In test 15, a repaint may be observed as several individually affordable diffs. Require observable queue pressure and a controlled oversized diff before attributing failures to these mutants. |
| S8 | Items 3 and 8, test 14, M-q. `session.rs:654–661`, `listen.rs:193–207` | Counting threads immediately after handshake can race creation of the handler and writer. An immediate reattach can also race slot release. Establish the attached baseline with a completed request, establish a stable detached baseline, and bound the mutant's potentially stuck `join`. |

## NIT

- **N1 — Goal and item references.** The Goal identifies the two race fixes as item 6. They are in item 2. The review brief also references earlier numbering for the sequencing lock and teardown.
- **N2 — Item 10 and review history.** The delay knob is described as catching M-l. Acceptance assigns the sequencing-lock mutant to M-d. M-l concerns unsolicited announcements.

## Tests and mutant coverage

### Tests 1–20

| Tests | Assessment |
|---|---|
| 1–2 | Buildable. Use raw frames for initial ordering and establish readiness before measuring changes. |
| 3 | Buildable with controlled echo and an unchanged row-zero baseline. |
| 4 | Timing-sensitive. The lower bound depends on CI scheduling. Removing the tick alone may leave the cost limiter enforcing 16 ms. |
| 5 | Requires the echo and cursor controls in S5. |
| 6 | Ordinary resize is buildable. The intermediate-size mutant remains nondeterministic. |
| 7 | Buildable with a completed baseline snapshot and an explicit read timeout. |
| 8 | Blocked by B4. Queue pressure and timeout handling also need S7. |
| 9 | Buildable for ordinary exits. Does not deterministically establish the shutdown race. |
| 10 | Buildable as a stress test. The delay alone does not guarantee mutant detection. |
| 11 | Correctly expected to pass before the fix. |
| 12 | Buildable. Include a subsequent pane change as a positive control. |
| 13 | Blocked by B5. |
| 14 | Requires the synchronization and bounded teardown in S8. |
| 15 | Useful integration coverage. Establish `WIDE_READY` before triggering the measured repaint. |
| 16–19 | Buildable as unit tests. Test 16 must keep the writer-error and receiver-drop paths distinct. |
| 20 | Buildable for late clearing. Add the late acquisition interleaving in S1. |

### Mutants M-a through M-q

| Mutant | Named test | Assessment |
|---|---|---|
| M-a | 16, 8 | 16 is suitable. Test 8 cannot currently establish the intended failure. |
| M-b | 8 | Insufficient. A resync followed by a snapshot replaces the incorrect baseline, potentially masking the mutation. |
| M-c | 16 | Suitable with explicit counter checks immediately after failed sends. |
| M-d | 10 | Scheduling-dependent. |
| M-e | 17 | Suitable. |
| M-f | 3 | Suitable with a stable row-zero baseline. |
| M-g | 4 | May survive if the independent 16 ms cost limiter remains active. |
| M-h | 5 | Echo can mask the mutation. |
| M-i | 6 | Intermediate-size observation can mask the mutation. |
| M-j | 19 | Suitable with actual encoded-byte instrumentation. |
| M-k | 19, 15 | 19 is suitable. Test 15 can be masked by permit rejection or incremental repaint. |
| M-l | 11 | Suitable if a live pane is present when the mutation announces it. |
| M-m | 13 | Fixture and scheduling problem in B5. |
| M-n | 18, 9 | 18 is suitable. Test 9 alone is scheduling-dependent. |
| M-o | 9 | Can survive whenever the updater wins the shutdown race. |
| M-p | 20 | Requires a compiling behavioral mutant. A literal type reversal can fail compilation before the named assertion. |
| M-q | 14 | Can hang in teardown. Requires a bounded failure assertion. |

The pre-fix statement is broadly correct for subscription-dependent integration tests. `session.rs:818` returns `unknown message`. Test 11 should pass, and the new unit-test types do not exist yet. Test 13 requires the fixture correction before its behavioral evidence is meaningful.

## Architecture and scope

- **Opt-in subscription:** Sound. The existing `read_reply` at `tests/pane.rs:170–179` accepts every non-exit frame as a reply.
- **Resync recovery:** Sound for live panes. The documented snapshot errors are appropriate for A2 once B6 is resolved.
- **Lock order:** The proposed sequencing mutex can serialize snapshots and pushes without a direct lock cycle, provided every producer releases pane and map locks before sending. The shutdown path remains outside that sequencing guarantee.
- **Permits:** RAII release is appropriate. The limits of eight frames and 4 MiB are compatible with `FRAME_QUEUE = 16` and `MAX_FRAME = 1,048,576`. B3 prevents the proposed admission algorithm from establishing atomic delivery.
- **Existing tests:** Confirmed 31 `#[test]` declarations in `tests/pane.rs`. The existing tests can remain unchanged. The new fixtures need corrections.
- **Worker scope:** The listed production files are plausible. I would hold dispatch until the blocking findings and deterministic mutant evidence are resolved.

## Gate output

The dispatched review brief requires read-only E1 evidence and prohibits edits or networked commands. It contains no separate Rules section.

Actual verification output:

```text
$ git status --porcelain=v1
k3d-manager status exit 0

$ git -C /Users/cliang/src/gitrepo/personal/t-rex status --porcelain=v1
t-rex status exit 0

$ git branch --show-current
v0.0.2

$ git rev-parse HEAD
96417514f6758f92b8e17c6e12757243625dceec

$ grep -c '^#\[test\]' tests/pane.rs
31
```

Both porcelain status commands produced empty output.

| Gate | Result |
|---|---|
| Review E1, findings with concrete scenarios | PASS |
| Review N1, no repository edits or networked commands | PASS |
| `make test` | SKIPPED — read-only review scope |
| `make test-pytest` | SKIPPED — read-only review scope |
| `_agent_audit` | SKIPPED — read-only review scope |
| ShellCheck | SKIPPED — no shell files changed |
| Cargo formatting, Clippy, tests twice, cargo-deny | SKIPPED — implementation-spec gates |
| Pre-fix and mutant executions | SKIPPED — static review only |
| GitHub CI | SKIPPED — network prohibited |

No runtime test results are claimed.

**Changed files: None.** Both repositories remain clean.