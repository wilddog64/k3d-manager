# Astra (gpt-6.3-astra) review: Hermes repair offers, rev 6

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-12. **Verdict:** A READY WITH FIXES, B and C NOT READY. As received.

# Hermes repair offers rev 6 — review

**Overall verdict: NOT READY.** The proposed fixes close many earlier findings, but independent poll-cycle tests reproduced stale approvals, duplicate execution after a failed state save, and false CI recovery.

| Child | Verdict | Reason |
|---|---|---|
| A — Offer snapshot | READY WITH FIXES | Expiry can pass during approval validation. A still requires B before deployment. |
| B — Messages and delivery | NOT READY | A previously invalidated repair can regain its original working button. |
| C — Attempts | NOT READY | Crash recovery, CI recovery and earlier-stage state migration remain incorrect. |

I applied all 69 specified edits in scratch copies at `7cf5f589`, in A → B → C order. The worktree remains unchanged.

## Findings

Line numbers refer to the generated scratch trees.

### BLOCKING — B. An old button survives a confirmed change

**Evidence:** `scripts/lib/hermes/repairs.py:386–392,446–457` in B, `:387–396,521–529` in C.

Two independent sequences executed the original approval.

1. Offer r2. Reachability becomes healthy while node pressure is unknown. The original reachability fault returns and the operator presses the old button.
2. Offer r7. Vault becomes unknown, then explicitly sealed, then unsealed. The operator presses the old button.

```text
B r2 reachability cleared while pressure unknown, old press executed
B unknown then sealed then unsealed, old press executed
C r2 reachability cleared while pressure unknown, old press executed
C unknown then sealed then unsealed, old press executed
```

The unknown-data rule masks positive evidence that the fault cleared. The following `waiting` condition also preserves previously unconfirmed offers across known changed readings.

**Smallest fix:** End the old offer when available readings establish recovery or an incompatible identity. Restrict the requalification exception to the specific unchanged readings awaiting debounce.

The permanent r7 test at `test_offer_messages.py:284–296` sets Vault to sealed and immediately overwrites that reading without polling. Add the intervening poll.

### BLOCKING — C. A failed state save permits duplicate execution

**Evidence:** `scripts/lib/hermes/repairs.py:594–602,618–627`, `bin/k3dm-hermes:111–114,356–357,398–402,1369–1376`.

I executed an approved r8 through `_poll_cycle`, injected a save failure after the runner returned, reloaded persisted state and delivered the same queued approval again.

```text
C save fault runs 2 pending again False
```

The approval remains valid on disk because persistence follows execution. Relay deletion also follows persistence. The automatic guard has the same execution-before-save interval. The CLI adds a second sensor sample before saving.

The existing crash test injects its exception after the guard's successful save, leaving this interval untested.

**Smallest fix:** Persist an in-progress attempt atomically before invoking the runner. Treat an interrupted attempt as requiring reconciliation. Record the final result afterward. Apply this to Slack, CLI and the automatic guard.

### BLOCKING — C. CI attempts end without evidence of recovery

**Evidence:** `scripts/lib/hermes/sensors.py:1163–1186,1201–1210`, `scripts/lib/hermes/repairs.py:387–396`, `scripts/lib/hermes/correlator.py:45–60`.

I ran the actual CI sensor against synthetic GitHub responses through the real poll cycle.

| Reading after an approved rerun | Attempt retained | Resolution wording |
|---|---|---|
| `queued` | Yes | Still running |
| `waiting` | No | Cleared |
| `requested` | No | Cleared |
| `pending` | No | Cleared |
| Empty check list | No | Cleared |
| Newer successful push | No | Cleared |
| First debounced failure | Yes | Cleared |

The newer push is particularly important. The sensor switches to `runs[0]`, so a successful run 8 can release the attempt for run 7 without observing its result.

**Smallest fix:** Require positive terminal recovery evidence for the attempted run. Preserve its repository and run identity, treat incomplete or absent results as unresolved, and use the same recovery decision for attempt retention and resolution wording.

### SHOULD — A. The 12-hour limit can pass during validation

**Evidence:** `scripts/lib/hermes/repairs.py:439–467` in A, `:563–594` in C.

I began r6 validation one second before expiry and introduced a two-second delay during revision lookup.

```text
A 12h crossover executed 2026-12-12T12:05:01+00:00 2026-12-12T00:05:00Z
B 12h crossover executed 2026-12-12T12:05:01+00:00 2026-12-12T00:05:00Z
C 12h crossover executed 2026-12-12T12:05:01+00:00 2026-12-12T00:05:00Z
```

**Smallest fix:** Recheck both expiry conditions immediately before execution, after revision, precondition, command and digest validation.

### SHOULD — B. A refused press leaves an unusable card

**Evidence:** `workers/slack-relay/index.js:302–308`, B `bin/k3dm-hermes:1114–1115,1144–1147`, `test_offer_messages.py:306–321`.

The relay replaces the Slack message when the approval is recorded. Hermes subsequently refuses an unconfirmed offer but retains its `carded` marker. When sensor data returns, no replacement appears.

```text
B after refused press, restored cards 0 carded True
C after refused press, restored cards 0 carded True
```

The permanent test submits the same nonce a second time through the harness. The actual Slack button has already disappeared.

**Smallest fix:** Track whether the button remains usable. After a refused press, arrange a replacement when the offer becomes confirmed again. Include relay replacement behavior in the test.

### SHOULD — C. Migration revives completed attempts

**Evidence:** `scripts/lib/hermes/repairs.py:416–423`.

I generated state separately with A and B. Run 7 was repaired, recovered and resolved. Run 8 was subsequently repaired. After upgrading to C, run 7 returned.

```text
A to C migrated ['r4-9acfddad', 'r4-ecece61b'] offered 7 False
B to C migrated ['r4-9acfddad', 'r4-ecece61b'] offered 7 False
```

Migration selects every historical audit entry matching the outstanding repair key. Earlier releases tracked attempts by key, so historical entries can belong to already-completed incidents.

**Smallest fix:** Seed each outstanding legacy key from its latest applicable audit entry. Add a migration test containing two completed incident periods for the same key.

### SHOULD — C. Resolution attribution is unreliable

**Evidence:** `bin/k3dm-hermes:340–345`, `scripts/lib/hermes/repairs.py:600,625`.

An r8 repair performed outside an incident was attributed to a subsequent unrelated CI and ESO incident.

```text
Hermes correlated incident resolved (ci + eso). Cleared: ci, eso.
Still degraded: none. No data: none. It resolved at 00:50Z after repair r8.
```

Conversely, state written by A and B produced this contradictory result after upgrading.

```text
It resolved at 00:25Z without a repair.
Hermes repair r8-38f36ab3 ran at least 15 minutes ago and the fault still holds.
```

**Smallest fix:** Scope attribution to the incident and initialize it from outstanding legacy attempts where supported. Omit definitive attribution when earlier state cannot establish it.

## Operator decisions and scope

The parent's undecided-behavior list needs corrections before approval.

- **Items 7 and 23:** Explain that missing data does not renew expiry. High-impact offers also have a 12-hour maximum lifetime.
- **Item 17:** The CLI accepts an action ID. An earlier command line can approve a newer snapshot with the same ID. The parent currently promises refusal in a case the implementation permits.
- **Item 18:** Include refused approvals alongside Deny. Both can remove the only usable Slack button.
- **Item 26:** Explicitly ask whether the automatic guard may repeat immediately after resolution while the original fault remains.

Three additional decisions need plain-language answers.

1. If Hermes stops after starting a repair, should it wait for an operator to check the result before trying again?
2. If a newer build succeeds while the repaired build is still running, should Hermes continue tracking the original build?
3. When some readings are missing but another reading proves the original fault ended, should the old approval become permanently invalid?

**What I would cut:** Merge duplicate items 7/23 and 2/22. Defer the proposed notification rate limit. Remove the unconditional crash-safety claim until persistence supports it.

## What checked out

- All 26 A, 17 B and 26 C edit blocks applied exactly once.
- Changed pod identities rejected the original approval in all three stages.
- B and C delivered replacement cards for that change.
- Foreign nonces, ordinary expiry, unchanged renewal and read-only approval sampling passed their specified tests.
- The automatic Kine guard's existing resolve and post-save crash tests passed.
- Queued and ordinary in-progress CI checks retained attempts under the supplied tests.
- A's documented missing replacement card was independently reproduced. A should remain undeployed until B is available.

## Gate output

The review brief prohibits `make` targets and requires sequential, low-priority execution. I used `nice -n 15`, scratch HOME directories and offline test fixtures.

The existing suites contain temporary-repository fixtures that invoke prohibited Git commands. I blocked those operations. The initial archive copies also lacked a resolvable HEAD, so I repeated the affected suites in local scratch clones with the actual HEAD and deploy reference.

**Initial full suites**, including Hermes, host status and cloud approval:

```text
A
Hermes hermetic guard hits: 0
30 failed, 597 passed in 39.81s

B
Hermes hermetic guard hits: 0
30 failed, 629 passed in 47.86s

C
Hermes hermetic guard hits: 0
31 failed, 660 passed in 49.22s
```

**Affected suites rerun with Git revision information restored:**

```text
A
Hermes hermetic guard hits: 0
17 failed, 117 passed in 8.39s

B
Hermes hermetic guard hits: 0
17 failed, 151 passed in 12.42s

C
Hermes hermetic guard hits: 0
17 failed, 183 passed in 14.11s
```

All 17 remaining failures in each stage were confirmed blocked `git add` calls returning exit status 126.

| Suite | Failures per stage |
|---|---:|
| `test_dispatch_recover.py` | 9 |
| `test_docs_drift.py` | 1 |
| `test_e2e_bugs.py` | 6 |
| `test_repairs.py` | 1 |
| **Total** | **17** |

**Dedicated offer suites:**

```text
A
................................                                         [100%]
Hermes hermetic guard hits: 0
32 passed in 1.84s

B
..................................................................       [100%]
Hermes hermetic guard hits: 0
66 passed in 3.52s

C
........................................................................ [ 74%]
.........................                                                [100%]
Hermes hermetic guard hits: 0
97 passed in 4.19s
```

No pytest skips were reported. The full gates remain non-green because of the prohibited Git fixture operations.

Complete raw gate output, failure names and independent probe results (scratch file, not kept)

## Changed files

**Working tree: none.** `git status --short` returned no output.

All generated implementations, probes and test logs were confined to scratch storage. No commits, pushes, staging, memory-bank changes or `make` targets were performed.
