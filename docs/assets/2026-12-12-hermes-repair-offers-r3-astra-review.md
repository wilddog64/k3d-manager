# Astra (gpt-6.3-astra) review: Hermes repair offers, rev 3

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-12. **Verdict:** NOT READY for A, B and C. As received. Claude reproduced Astra A1, B1 and C2 through the real poll cycle, so Fable's statement that no old or expired button ran a repair does not hold.

# Review verdict

| Child | Verdict | Principal finding |
|---|---|---|
| A — Offer snapshots | **NOT READY** | High-impact repairs can execute after the 12-hour deadline. |
| B — Messages and cards | **NOT READY** | An old button can survive a deployment change, and replacement cards can disappear permanently. |
| C — Attempts | **NOT READY** | Resolving an incident after automatic remediation crashes the poll and can cause repeated execution. |

All three supplied test suites passed. The additional offline poll sequences exposed failures outside their coverage.

I applied the exact 24, 12 and 15 blocks in order to scratch copies of `ba17b223`, whose reviewed production code matches `e04a6aac`. Line references below refer to the applied stage unless otherwise indicated.

## Blocking findings

### A1 — The 12-hour deadline is enforced too early

**Evidence:** `scripts/lib/hermes/repairs.py:372–378,400,439` (A).

Renew an r6 offer at age 11h59m. Queue its original button and advance the clock two minutes during the approval re-sample. The repair executes at 12h01m because `approve()` checks only the renewable 30-minute expiry.

```text
deadline: 12h01 [{'action_id': 'r6-634cb426', 'outcome': 'executed'}] 1
```

**Smallest fix:** Check `_too_old(proposal)` in `approve()` immediately before execution. Exercise the boundary through both Slack and CLI. The parent’s claim that this check is unreachable is incorrect.

### A2 — Approval re-sampling changes sensor state

**Evidence:** `bin/k3dm-hermes:287–331,400` (A), `scripts/lib/hermes/sensors.py:423–426,580,913–919`.

The early return occurs after sensors have mutated the shared debounce counters. One normal poll and one approval sample advance the reachability counter twice.

I also reproduced a consequential failure with C. An unrelated r6 approval samples healthy host-network drift, resetting its counter. The next normal poll sees actual drift but reports debounced `healthy`, releasing the existing r8 attempt. The following poll offers r8 again.

```text
sample_mutation: count after 1 poll + press 2
after r6 resample count 0
next poll raw drift 1 held ['r6']
next poll r8 cards 1
```

**Smallest fix:** Sample against an isolated copy of sensor state during approval. Preserve a distinction between genuinely healthy and debounced readings for recovery.

### B1 — Missing data preserves an invalidated deployment snapshot

**Evidence:** `scripts/lib/hermes/repairs.py:427–449` (B), `:488–512` (C).

1. Show r9 at deploy ref A.
2. The next poll observes deploy ref B while `values_branch` is unknown.
3. Restore ref A and the original sensor reading.
4. Press the original button.

```text
r9 deploy A/B with no data/A across regular polls [{'action_id': 'r9-d9add2e2', 'outcome': 'executed'}]
```

The unconfirmed-offer branch retains the old snapshot without checking its revision, deploy ref or maximum age.

**Smallest fix:** Apply all independently observable invalidation checks before retaining an unconfirmed offer. A changed revision must permanently retire its nonce.

### B2 — A failed replacement can leave a valid repair permanently silent

**Evidence:** `bin/k3dm-hermes:1135–1155` (B).

Show r4 during an incident. Resolve with CI still degraded. Change the run, fail both replacement posts, then return unknown CI data. The next poll sends the previous offer’s closing note and removes the record that made its replacement eligible. When CI returns, the replacement has no card and no incident to trigger one.

```text
r4 back, no incident: cards 0 carded False
```

**Smallest fix:** Retain replacement eligibility on the successor until delivery or termination, independently of closing-note delivery.

### B3 — The automatic guard can produce a dead manual offer

**Evidence:** `bin/k3dm-hermes:339–346` (B).

Enable the guard, qualify r5 and r8, then clear r8 while Kine remains degraded. Resolve clears the automatic attempt before `propose()`. A manual r5 card is sent, followed by another automatic run on the next poll.

```text
resolve_guard: r5 card True runs 2
```

**Smallest fix:** Keep automatic execution and manual eligibility mutually exclusive through the resolve transition. Add a test spanning the following poll.

### C1 — Automatic guard resolution crashes and can repeat execution

**Evidence:** `bin/k3dm-hermes:339–350` (C).

The variable `automatic` initially holds the execution result. Resolve replaces it with a list of attempt keys. A nonempty list then reaches `automatic["outcome"]`.

```text
resolve_guard: TypeError list indices must be integers or slices, not str disk active True
fresh_auto_at_resolve: runs after retry 2
```

When the guard first qualifies on the resolving poll, execution precedes the exception. Reloading persisted state and retrying executes it again.

**Smallest fix:** Use separate variables for the execution result and automatic keys. Preserve the new attempt across resolution and persist successful execution bookkeeping before subsequent processing can fail.

### C2 — Cleared attempts return from audit history

**Evidence:** `scripts/lib/hermes/repairs.py:405–409,422–432,570–573` (C).

Run CI repair 7, observe healthy CI, then run repair 8. Returning to run 7 incorrectly suppresses its offer and emits an ineffective-repair note about its previous occurrence.

```text
history: r4-9acfddad ['r4-9acfddad', 'r4-ecece61b'] r4 offered False
```

The empty current attempt list causes `_ran_ids()` to reconstruct historical attempts.

**Smallest fix:** Perform legacy migration once, only for genuinely outstanding attempts. Treat an explicitly empty migrated list as authoritative.

The same defect affects old automatic records. A historical automatic r5 entry without an outstanding attempt causes a subsequent human attempt to survive genuine recovery.

```text
legacy_auto: healthy after human ['r5'] ['r5']
```

## Should fix

| Finding | Evidence and smallest fix |
|---|---|
| No-data recovery loses the original button | `repairs.py:155–159,386–394,449` (B). An r3 unknown reading followed by identical degraded data fails the two-cycle qualification and closes the offer. Preserve it during requalification until expiry. |
| A press consumes an unconfirmed offer | `repairs.py:467–472` (B). Press r8 while its data remains unknown. Approval refuses and removes the offer. Keep it unconfirmed until a definitive transition. |
| Incident text contradicts card delivery | `bin/k3dm-hermes:1101–1109` (B), `correlator.py:83`. An r4 first qualifying at resolve is advertised as having a card despite `carded=False`. A sealed Vault incident also says “nothing to approve” alongside an actionable r8 card. Compose both statements from actual eligibility and delivery. |
| Retried closing text can be false | `bin/k3dm-hermes:1066–1078,1149–1152` (B). Fail a cleared r8 note, then restore drift. Its replacement says the condition no longer holds “on the latest readings.” Use historical wording for the previous offer. |
| Existing same-command protection is weakened | Child C spec `:354–373,639`. Restoring the original test’s alternate action ID with the same command executes twice. Recompute and verify the canonical action ID before checking attempt membership. |
| Existing resolution guarantees disappear | Child B spec `:399–449`. The UTC timestamp and attempted-repair attribution tests are deleted. Preserve those guarantees in the new message tests or obtain an explicit decision to remove them. |

Additional probe output:

```text
gap: same nonce False
vault: True 1
no_data_r2: kept? False
old same-command alias assertion executed 2
noise: 12 polls 12 cards
hidden_attempt: failed guard, hour posts ['Automatic Kine guard: failed']
```

## Operator decisions and proposed cuts

The parent’s undecided-behaviour list is incomplete.

- Specify whether missing prerequisite data, including r2’s data layer and r7’s Vault reading, preserves an offer.
- Specify what happens when an operator presses an unconfirmed button.
- Establish whether persistent failure after an automatic attempt needs a follow-up notification.
- Explicitly address removal of UTC resolution time and attempted-repair attribution.
- Disclose the ten-entry closing-record limit and what delivery loss is acceptable.

The measured noise floor for a changing pod set is **12 cards per hour** at five-minute polling, or 288 per day if sustained.

I would cut the retrospective audit fallback after migration, the unconditional “each has its own card” claim, and the categorical claim that an approval-time age check is redundant.

## What passed

The supplied tests confirm ordinary unchanged-button execution, rejection of changed pod and CI identities, nonce separation, volatile-field stability, ordinary standalone delivery, text fallback deduplication, and recovery of human attempts after genuinely healthy readings. The ordinary r8-plus-CI incident now preserves the open repair across resolution.

## Gate output

Each stage ran serially with `nice -n 15`, using the combined suite and Ruff.

```text
nice -n 15 python3 -m pytest -q scripts/tests/hermes scripts/tests/bin/test_host_status.py scripts/tests/bin/test_cloud_approval.py
nice -n 15 ruff check bin/k3dm-hermes scripts/lib/hermes scripts/tests/hermes
```

**A**

```text
Hermes hermetic guard hits: 0

622 passed in 46.87s
All checks passed!
```

**B**

```text
Hermes hermetic guard hits: 0

644 passed in 60.84s (0:01:00)
All checks passed!
```

**C**

```text
Hermes hermetic guard hits: 0

660 passed in 66.46s (0:01:06)
All checks passed!
```

No skips were reported.

Initial scratch runs failed because the sandbox rejected priority adjustment and loopback binding, and the empty scratch Git repository lacked revision information.

```text
nice: cannot set niceness: Operation not permitted
13 failed, 600 passed, 9 errors in 50.49s
13 failed, 622 passed, 9 errors in 58.28s
13 failed, 638 passed, 9 errors in 69.40s (0:01:09)
```

The first corrected A run also exposed the missing local deployment ref.

```text
FAILED scripts/tests/hermes/test_repairs.py::test_r9_requires_stale_values_branch_and_pins_deploy_hub
1 failed, 621 passed in 61.12s (0:01:01)
```

The final runs used the checkout’s existing revision and deployment ref in scratch. No live verification was performed. The review brief explicitly prohibited `make` targets and worktree edits.

## Changed files

**Worktree: none.** `git status --short` returned no output. No changes to `memory-bank/` or the supplied Git metadata.

Scratch-only files changed or created under `$TMPDIR/hermes3.Orlg2g/` for the review:

```text
CHANGELOG.md
docs/guides/hermes.md
bin/k3dm-hermes
scripts/lib/hermes/approvals.py
scripts/lib/hermes/repairs.py
scripts/tests/hermes/offer_world.py
scripts/tests/hermes/test_approvals.py
scripts/tests/hermes/test_hermes.py
scripts/tests/hermes/test_repairs.py
scripts/tests/hermes/test_offer_snapshot.py
scripts/tests/hermes/test_offer_messages.py
scripts/tests/hermes/test_offer_attempts.py
```

Scratch review helpers were `apply.py`, `probe.py` and `extra.py`, together with stage snapshots, test logs and probe output.
