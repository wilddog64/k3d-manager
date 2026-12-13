# Hermes says "resolved" and withdraws a repair while the fault is still there

**Status:** OPEN — fix spec rev 3 DRAFT, 2026-12-12 (Claude); rev 2 failed blind review (Astra: A and B not ready; Fable: ready with 2 blocking fixes), so the design was simplified instead of patched; proven offline on a prototype (three children, 54 test cases, 38 mutants); evidence intents not yet approved
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.0 (operator, 2026-12-12)
**Branch:** `k3d-manager-v1.50.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`, three ordered dispatches (A, B, C)
**Risk:** medium (changes what Hermes posts and which buttons stay valid; executes nothing new: every manual repair still needs a human press and the same `approve()` checks, now against the offer that was shown; the opt-in automatic Kine guard, r5, keeps its own once-per-incident rule)
**Waiting on:** dispatch — since 2026-12-12 (after incident capture child A2 lands, then A, B, C in order)
**Prior art:** `docs/bugs/2026-11-18-hermes-approve-repropose-voids-digest-and-expiry-checks.md` (fixed by child A), `docs/bugs/2026-11-18-hermes-resolve-during-approval-resample-skips-withdraw.md` (same area; child A makes the re-sample read-only)

## What happened

Reported by the operator 2026-12-12 ("there are two requests that I missed"), read from the hub's Hermes log and state, read-only.

Two node-exporter pods kept a stale node address after the hub nodes came back. The `hostnet_drift` sensor was `degraded` with the same 2 pods in every reading from 2026-12-10 20:09Z to 2026-12-12 about 12:02Z (40 hours). Slack said:

| UTC | Slack | `hostnet_drift` | `ci` |
|---|---|---|---|
| 12-10 20:09 | nothing | degraded, 2 pods | healthy |
| 12-11 19:28 | incident, repair r8 offered | degraded, 2 pods | went red |
| 12-11 20:41 | "resolved ... without a repair. Withdrawn: r8 ... Nothing to approve" | **still degraded, 2 pods** | went green |
| 12-12 04:46 | "resolved ... Withdrawn: r8" | **still degraded, 2 pods** | went green |

So Hermes withdrew a repair whose condition still held and said there was nothing to approve. A repair that qualifies on its own (r8 here) was also only ever offered inside a two-sensor incident.

## Why rev 2 failed, and what rev 3 does instead

The reviews found one root cause behind many defects: **stored offers were silently refreshed, stored message texts were replayed later, and approval re-samples changed incident state.** Rev 3 removes the cause:

1. An offer is a fixed snapshot (child A). Any change ends it and starts a new offer with a new nonce.
2. Nothing stored is replayed. Each poll composes what to say from current state and records delivery (child B). No outbox, no `first_offer`.
3. A press only samples and validates (child A).
4. Attempts end on positive evidence of recovery (child C).

## Findings of both reviews, and where each is closed

| Finding (review) | Closed by | Test |
|---|---|---|
| A1: a normal poll refreshed the digest while keeping the nonce, so an old button ran on changed readings (Astra) | A: digest change ends the offer | A tests 1, 3 |
| A2: a cleared or replaced offer revived with its old nonce (Astra) | A: no nonce across a cleared reading or an earlier action id | A test 2 |
| B1: a replayed resolved card contradicted the current state (Astra) | B: nothing stored; resolved text composed from current state | B tests 3, 10 |
| B2: attempts never ended inside an incident (Astra) | C | C tests 1, 2 |
| B3: automatic r5 dead button, silent run, legacy attempt treated as human (Astra) | A (run before offers, offer removed), C (seed from audit) | A test 12, C test 8 |
| B4: lost lapse note after resolve (Astra) | B: unconfirmed offers kept and noted once | B test 6 |
| B5: a re-sample swallowed an incident opening (Astra, Fable) | A: read-only re-sample | A tests 9, 10 |
| B6: contradicting card contract (Astra) | B: one rule, stated in B's Purpose, tested | B tests 1, 2, 12 |
| Fable blocking 1 and 2 (re-sampled state changed incident state; replayed text) | A and B as above | the same |
| rev 2 code size and the unreachable 12 hour refusal in `approve()` | cut; the 12 hours end the offer in `propose` | A test 5 |

## Field stability of the digest

| Repair | Sensor fields in its digest | Can they differ between two polls of the same fault? | Kept (identity) | Volatile, excluded | Test |
|---|---|---|---|---|---|
| r1 | eso, data_layer: status only | no data fields | status | none | not offered alone |
| r2 | reachability `verdict`, `failed_hosts`; node_pressure `problems`; data_layer status | `failed_hosts` order and set are stable for one fault; node_pressure `unreadable` flips on a transient context failure; incident capture A2 adds per-host `hosts` (codes, latency) | `verdict`, `failed_hosts` (picks the r2 target), `problems` | node_pressure `unreadable`, reachability `hosts` | cases `node_pressure unreadable`, `reachability hosts` (volatile), `failed host identity` (identity) |
| r3 | reachability | as r2 | `verdict`, `failed_hosts` | `hosts` | same cases |
| r4 | ci `repo`, `run_id`, `run_url`, `conclusion` | a new run is a new fault; for the same run they do not change | all | none | the run 7 then 8 then 7 sequence |
| r5, r6 | kine | `state_db_bytes`, `slow_sql_count`, `last_compaction_ts` change on every poll; `compaction_failed`, `stale_acg_registration` are the fault; `compaction_recent` can flip, but an existing test (`test_r5_approval_survives_kine_counters_moving_between_cycles`) pins it in the digest | `compaction_failed`, `stale_acg_registration`, `compaction_recent` | the three counters (already excluded before this change) | cases `kine counters` (volatile), `compaction flag` (identity) |
| r7 | eso (status), vault_seal `pods` | `name`, `sealed`, `initialized` are the fault; `active` (leader) flips on election | `name`, `sealed`, `initialized` | `active` | case `vault leader flag` |
| r8 | hostnet_drift `drifted` items | `namespace`, `pod`, `pod_ip`, `node_ip`, `owner_kind` are the fault and the repair target; order can vary, so lists are sorted | all | none (order only) | cases `hostnet pod identity`, and the pods-changed sequence |
| r9 | values_branch `expected`, `stale` (app, revision) | `checked`, `tracking_head`, `stale_apps` are counts or derived values that move when an app is added or a head moves; `stale` order can vary | `expected`, `stale` | `checked`, `tracking_head`, `stale_apps` | cases `values_branch counts`, `values_branch order`, `stale app identity` |
| r10 | superseded_jobs `context`, `jobs` (namespace, name, cronjob) | `failed_at` is a timestamp; `unreadable` flips on a transient failure | `context`, `jobs` identity | `failed_at`, `unreadable` | cases `superseded job failed_at`, `superseded job identity` |

## Evidence

Prototype: `/private/tmp/claude-501/s/637390814052/scratchpad/v3/` (`base` = `b26a4694`, tags `childA`, `childB`, `childC`; `work` is the tree). Results, all in git-initialised clones, run one at a time with `nice`:

| Stage | Hermes suite plus `test_cloud_approval.py` | New cases | New cases red pre-fix | Mutants |
|---|---|---|---|---|
| base | 519 plus cloud approval | | | |
| A | 582 passed | 27 | 27 of 27 | 15 (A7 equivalent, see child A) |
| B | 602 passed | 22 | 20 of 22 (2 negative controls) | 14 |
| C | 613 passed | 11 | 6 of 11 (5 negative controls) | 10 |

The pre-fix check for each stage uses the tree of the previous stage plus the new test file only. Blocks re-applied on a fresh copy of the base: see "Fresh-copy check" below. Real code size (production files only, net added lines over the base): bin/k3dm-hermes about +80, repairs.py about +120, approvals.py 0, about 200 lines in all, against about 400 in rev 2 (240 plus 160). Tests grew by one shared harness (`offer_world.py`) that drives the real `_poll_cycle`; its absence in rev 2 hid the defects.

## Fresh-copy check

The three docs' blocks (22, 10 and 7 edits or new files) were applied in order to a fresh git-initialised archive of the base commit `b26a4694`; after each child: A 582 passed, B 602 passed, C 613 passed (Hermes suite plus `test_cloud_approval.py`), `ruff check bin/k3dm-hermes scripts/lib/hermes scripts/tests/hermes` clean, and the tree identical to the prototype tag (`diff -r` empty). Regenerate on the landed incident capture A2 commit before dispatch.

## Existing tests changed

Four in child A (three drain tests, `test_recommended_line_on_text_card`), then child B replaces `test_resolved_lists_withdrawn_and_clears` and removes two resolved-text tests together with the text they covered, and changes the stub in two `test_approvals.py` poll tests. `test_resolved_keeps_pending_on_approval_resample` is unchanged: its guarantee holds because the re-sample returns before any offer code runs.

## Operator answers (recorded 2026-12-12)

- r2, r3, r5, r6, r7, r8, r9, r10 are offered on their own; r1 and r4 are not.
- No data means "cannot confirm cleared": the offer stays without buttons.
- A new attempt is allowed once the fault has cleared and returned.
- Buttons of a still-open repair keep working.
- High-impact repairs (r5, r6, r9, r10) stop accepting a button 12 hours after the first offer.

## Policy questions

None of the rev 3 rulings changes an operator answer. Two behaviours differ from rev 2 and are shown to the operator in the intents rather than asked: an incident message lists already-shown offers as text and does not repeat their buttons; and two repairs that qualify together get two cards (a Slack button press replaces the whole message, so one message per repair is needed). Shipped with these recommendations; each is one rule in `_post_notices`.

## Rulings I think are wrong or incomplete (with evidence)

- `compaction_recent` is in the digest (ruling 3 wants volatile fields excluded) only because `test_r5_approval_survives_kine_counters_moving_between_cycles` pins it as part of the fault identity. Excluding it needs that test changed by the operator's decision; I left it and listed it as a known limit.
- The flag `withdraw_on_resolve` of `_run_cycle` is reused to mean "normal poll" so that incident capture A2's `capture=False` callers and its test 5 stay valid. The name is now misleading; a rename is a later, separate change.
- The guard `not proposal.get("nonce")` in the drain is unreachable through the real poll (A7 is equivalent); I kept it as a defence against a `KeyError`.

## Known limits

- `compaction_recent` can re-card r5 or r6 after a flip (new nonce, replacement card).
- A flap gives two messages; a fallback plain-text post carries no button.
- A fault that clears and returns between two polls is not seen as recovery.
- No live proof: all evidence is offline on made-up readings. A live check on the hub needs `make hub-deploy` by the operator.
- The incident capture A2 interplay is design-checked only: its landed code was not available, so the blocks must be regenerated on its commit.

## What was run

All commands were run on the Mac in the scratchpad prototype; none touched the hub, Slack or the network. Mutants A1 to B13 ran the whole Hermes suite (four at a time, before the instruction to run one at a time); B14, B15 and C1 to C9 ran the affected test file only, one at a time under `nice`. The final per-stage suites and pre-fix runs were one at a time under `nice`.
