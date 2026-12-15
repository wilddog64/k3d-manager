# Astra review: Hermes repair offers, rev 7

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-13. **Verdict:** A READY WITH FIXES, B and C NOT READY. As received.

# Hermes repair offers rev 7 review

**Overall verdict — NOT READY.** All three proposed implementations pass their published suites. Independent sequences through the real poll cycle still reproduced stale approvals, duplicate execution, and incorrect recovery messages.

| Child | Verdict | Main reason |
|---|---|---|
| A — Offer snapshot | READY WITH FIXES | The snapshot excludes information that determines whether a repair qualifies. |
| B — Messages and buttons | NOT READY | An old button can become valid again after a failed save. |
| C — Attempts | NOT READY | An interrupted guard can rerun automatically, and overlapping approvals can execute twice. |

I followed the brief's read-only review contract. All implementation and testing occurred in scratch copies under `$TMPDIR`. File references below refer to the assembled rev 7 implementation.

## BLOCKING — Fix before building

### 1. A/B — A known change can leave the original button usable

`scripts/lib/hermes/repairs.py:72–106,206–216,223–234,406–418,523–527`

Two independently reproduced sequences:

- **r7:** Cosign key missing → different key missing → Cosign key missing again. The original button executes. The digest excludes ESO evidence, although the precondition depends on it.
- **r6:** Database remains large, compaction remains non-recent, slow SQL count goes 1 → 0 → 1. The original restart button executes. The count is excluded even when crossing zero changes eligibility.

**Smallest fix:** Include the stable facts that determine eligibility in each snapshot. For r6, include whether slow SQL is present. For r7, include the relevant missing-key identity. Keep ordinary counter fluctuations excluded.

### 2. B/C — A failed save revives an old button

`bin/k3dm-hermes:344–369,1185–1187`

The real poll produced this sequence:

1. Offer r8 for pod A and save it.
2. Discover pod B and successfully deliver its replacement card.
3. Fail the immediately following save.
4. Restart with pod A visible again.
5. Press the original A button.

The original button **executed**. I also reproduced the same revival when the automatic guard crashed during the B poll, before proposal reconciliation.

**Smallest fix:** Reconcile and persist invalidated offers before publishing replacements or starting the guard. Persist delivery separately. The guard's durable start record must include reconciled offer state.

### 3. C — An interrupted automatic guard runs again without recovery

`bin/k3dm-hermes:347–367`; `scripts/lib/hermes/repairs.py:541–559,622–640`

Open a Kine-plus-CI incident, interrupt the guard after its runner starts, then let CI recover while Kine remains degraded. The incident resolves and the guard executes again.

Observed **two executions and one stopped notice**, despite the notice promising no automatic retry.

**Smallest fix:** Preserve interrupted attempts independently of ordinary automatic-attempt resets. Require explicit recovery of the interrupted attempt before permitting automatic execution again.

### 4. C — Overlapping CLI and Slack approvals execute twice

`bin/k3dm-hermes:1283–1284,1351–1364`; `scripts/lib/hermes/repairs.py:541–559`

I interleaved a CLI approval with a complete Slack poll while the CLI held its previously loaded state. Both approved the same r8 offer.

Observed **two runner calls and one surviving audit entry**. Atomic file replacement does not serialize competing writers.

**Smallest fix:** Serialize the state-changing CLI and poll paths using a shared lock acquired before loading state. Revalidate against the locked state before execution.

### 5. C — A new repair can erase the previous crash record

`scripts/lib/hermes/repairs.py:544,614,639`; `bin/k3dm-hermes:357–366,1158–1161`

Interrupt r8, then make r5 qualify automatically on the next poll. The guard overwrites `running` and subsequently clears it.

Observed **zero stopped notices** for the interrupted r8.

**Smallest fix:** Recover outstanding execution records before starting another repair, or persist interrupted records separately by attempt.

## SHOULD — Correct the guarantees and tests

| Finding | Evidence and reproduction | Smallest fix |
|---|---|---|
| CI can still be reported cleared during debounce | `sensors.py:1176–1211`, `correlator.py:45–59`. CI recovers for two polls, then reports a timeout plus a waiting check on the resolving poll. The message says `Cleared: ci` with debounce counter 1. | Preserve pending information on mixed check results and exclude debouncing readings from the cleared list. |
| r10 loses its attempt on partial visibility | `sensors.py:1024–1033`, `repairs.py:386–395`. An attempted monitoring Job becomes unreadable while other namespaces return empty results. The same repair is offered when monitoring returns. | Require a clean reading covering the attempted namespace before releasing it. |
| Crash attribution can be false | `bin/k3dm-hermes:348–352`, `repairs.py:465–473`. An interrupted repair receives a stopped notice followed by `without a repair`. A previous successful attempt can also supply a premature 15-minute warning for a later interrupted attempt. | Store attempt-specific start time and outcome. Report uncertain execution explicitly. |
| Stopped notices can repeat | `bin/k3dm-hermes:1158–1161,1185–1186`. Deliver the stopped notice, fail the save, reload, and poll again. Two notices arrive. | Use a delivery mechanism supporting deduplication, or explicitly qualify the once-only guarantee for delivery/save failures. |
| The relay can discard a fresh approval | `workers/slack-relay/index.js:239–241,302–305`, `bin/k3dm-hermes:398–405`. A new press arrives between fetching and deleting a stale approval for the same action ID. The newer approval disappears and no replacement card follows. | Address relay approvals by action ID and nonce, including deletion. |
| CLI overstates recovery | `bin/k3dm-hermes:1357–1363`. An unknown post-repair reading produces `post_repair_precondition_cleared: true`. | Use the positive recovery predicate and distinguish unknown from cleared. |
| Missing-nonce test bypasses production filtering | `approvals.py:40–44`, `test_offer_snapshot.py:115–127`. The real fetch discarded the malformed approval before the drain could answer it. | Test through the real fetch parser and narrow A's M11 to valid relay records, preserving malformed-input rejection. |

### Crash matrix coverage

`scripts/tests/hermes/test_offer_attempts.py:619–677`

The matrix schedules eight save failures for every path without asserting that the requested save occurred. I counted the actual saves in its ordinary scenarios.

| Path | Scheduled save points | Actual saves |
|---|---:|---:|
| Slack | 8 | 4 |
| CLI | 8 | 2 |
| Guard | 8 | 5 |

That leaves **13 of 24 save-point cases** without their requested failure. The test also catches `RuntimeError` without requiring the injected fault to have fired.

Require an injection-hit assertion, distinguish simulated process death from a recoverable save exception, and include failures immediately after successful notice delivery.

## Operator decisions

The parent's 19-item list needs revision before presenting it to a non-specialist.

- **Combine 3 and 15.** Both cover deployments invalidating buttons.
- **Combine 8 and 10.** Ask separately whether a completed guard may run again when an unrelated incident ends. An interrupted guard needs its own explicit rule.
- **Correct 6.** Missing data stops renewal. The existing 30-minute expiry still applies to high-impact offers, subject to their additional 12-hour ceiling.
- **Correct 14.** Ordinary refusals consume the pending proposal. A later qualifying poll can create a new card. Deny behaves differently.
- **Keep 5, 13 and 16 as explicit questions.** Silent expiration, approval of a newer snapshot from an old CLI command, and interrupted-repair handling have meaningful operator consequences.
- **Move 11 and 19 into implementation guarantees.** They describe approval isolation and upgrade handling.

I would retain the documented newest-CI-run limitation, changing pod sets generating replacement cards, and plain-text fallback as known limits. The interrupted-guard retry and stale-button revival cannot be treated as known limits under the stated acceptance contract.

## What passed

- All 28 A edits, 16 B edits and 30 C edits applied from the exact blocks.
- The published suites passed at every stage.
- Actual state written by the base, A and B migrated successfully in the independent r8-attempt/r6-open sequence.
- The ordinary expiry, revision, deploy-ref, immutable-command, isolated resampling and unchanged-button cases passed.
- The Hermes hermetic guards reported zero hits.

## Rules gate output

Each suite ran sequentially with `nice -n 15`, using the Hermes suite plus both specified companion test files.

```text
a 28
....................................................                     [100%]Hermes hermetic guard hits: 0

628 passed in 42.31s
```

```text
b 16
...............                                                          [100%]Hermes hermetic guard hits: 0

663 passed in 41.83s
```

```text
c 30
...................                                                      [100%]Hermes hermetic guard hits: 0

739 passed in 47.48s
```

No skips were reported.

Initial scratch runs lacked repository revision metadata and four architecture documents required by existing tests. Their actual summaries were:

```text
15 failed, 613 passed in 36.83s
15 failed, 648 passed in 36.70s
16 failed, 723 passed in 44.18s
```

I restored those scratch fixture inputs and reran all three suites successfully.

### Independent sequence output

```text
cosign: other key confirmed= False original button: executed
overlap: runs 2 audit entries 1
guard_resolve: runs 2 stopped notes 1
next_guard: runs 2 stopped notes 0
lost_save: stopped notes 2
kine_rule: slow SQL 1/0/1, original button: executed
old_card_after_crash: A/B+guard crash/A, original button: executed opening notes 0
partial: r10 offered again after monitoring unreadable: True
lost_card: fresh press between GET/DELETE, runs 0 replacement cards 0
cli_result: unknown post-run sample, post_repair_precondition_cleared True
real_fetch: missing nonce, replies 0
save_points: slack 4 cli 2 guard 5
debounce_data: two raw failures, runs 1 poll counter 1
deliver_then_fail: A/B delivered then save failed/A, cards 2 original button: executed
```

Migration output:

```text
base saved r8 attempted, r6 open
a saved r8 attempted, r6 open
b saved r8 attempted, r6 open
base -> C: held r8, renewed r6, released r8 after clean
a -> C: held r8, renewed r6, released r8 after clean
b -> C: held r8, renewed r6, released r8 after clean
```

The review brief expressly prohibited `make` targets. No live checks were performed.

## Changed files

**None in the worktree.** `git status --short` and `git diff --stat` both returned empty output. All prototype edits and additional probes remained in scratch storage. `memory-bank/` was untouched.
