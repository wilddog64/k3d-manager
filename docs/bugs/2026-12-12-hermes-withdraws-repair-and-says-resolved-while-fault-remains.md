# Hermes says "resolved" and withdraws a repair while the fault is still there

**Status:** OPEN — fix spec rev 4 DRAFT, 2026-12-12 (Claude); rev 3 failed blind review (Astra: A, B and C not ready; Fable: A and B ready with fixes, C not ready), rev 4 turns every reproduced failure into a permanent test and fixes it; proven offline on a prototype (three children, 96 new test cases, 75 mutants); evidence intents not yet approved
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

## Why rev 2 and rev 3 failed, and what rev 4 does

The reviews found one root cause behind many defects: **stored offers were silently refreshed, stored message texts were replayed later, and approval re-samples changed incident state.** Rev 3 removes the cause:

1. An offer is a fixed snapshot (child A). Any change ends it and starts a new offer with a new nonce.
2. Nothing stored is replayed. Each poll composes what to say from current state and records delivery (child B). No outbox, no `first_offer`.
3. A press only samples and validates (child A).
4. Attempts end on positive evidence of recovery (child C).

Rev 3 kept that design, and its review found the defects below: a 12 hour limit that was enforced too early to hold, an approval re-sample that still changed sensor state, an unconfirmed offer that skipped the checks that need no reading, a replacement that could lose its card, a crash on every resolve after an automatic repair, and an attempt list rebuilt from history. **Child A must not be deployed to the hub without child B** (a renewed offer gets a new button and no replacement card until B), and B should land together with or soon before C.

## Findings of the rev 3 reviews (Astra, Fable) and the test that now covers each

| Finding | Closed by | Test (all through the real `_poll_cycle`) |
|---|---|---|
| Astra A1: r6 executes just after 12 h (the check was in `propose` only); Fable: the CLI skips the limit | A: `approve()` checks `_too_old` | A tests 17, 18 |
| Astra A2: an approval re-sample changes sensor counters and released an r8 attempt | A: `_sample` on a copy | A tests 19, 20; C test 22 |
| Astra B1: an old r9 button runs after ref A, B with no data, A | B: unconfirmed offers keep only if revision, deploy ref, age and nonce hold | B test 17, 23 |
| Astra B2: a replacement loses its card when the old note is delivered | B: `replacement` mark | B test 18 |
| Astra B3, Fable A-1: the guard runs twice around a resolve, a dead manual r5 card | A and B: guard after the resolve clear | A test 21, B test 24 |
| Fable B-1: no data on a read (not fault) sensor closes and re-cards | B: no data over `reads` | B test 19 |
| Astra: a press consumes an unconfirmed offer | B: refused, kept | B test 20 |
| Astra: no-data recovery loses the original r3 button | B: kept through requalification | B test 21 |
| Fable B-2, Astra: the text claims a card that does not exist | B: claim only when delivered | B test 22 |
| Astra: a retried closing text can be false | B: past tense | B test 23 |
| Astra: the UTC time and attempted-repair attribution were deleted with their tests | B and C: kept, tested | B test 22, C test 24 |
| Astra C1, Fable C-1: resolve after an automatic attempt crashes every poll and can run the repair again | C: separate names, attempt saved first | C tests 17, 18, 19, 23 |
| Astra C2, Fable C-3: a cleared attempt returns from the audit history | C: migrate once, no audit fallback | C tests 20, 26 |
| Fable C-2: the legacy seed makes a human r5 attempt permanent | C: seed only if r5 is attempted | C tests 21, 26 |
| Astra: a debounced healthy releases an attempt | C: debounce-aware recovery | C test 22 |
| Astra: the same command under another id executes twice | C: recomputed id | `test_repairs.py` test 25 |
| Fable C-4: an r4 rerun in progress ends the attempt (and the incident text says "Cleared: ci") | C: the `ci` sensor reports `pending` in its healthy record; r4 is not recovered while it is above zero; the resolved text says "Still running: ci" instead of "Cleared: ci" | C tests 27 to 31 |
| Fable B-3, B-4 (Deny leaves no button; r3 `failed_hosts` may re-card) | listed as undecided behaviours, not changed | none |
| Astra: Vault text says "nothing to approve" next to an actionable card | listed; the correlator text is not touched | none |

## Findings of the rev 2 reviews, and where each is closed

| Finding (review) | Closed by | Test |
|---|---|---|
| A1: a normal poll refreshed the digest while keeping the nonce, so an old button ran on changed readings (Astra) | A: digest change ends the offer | A tests 1, 3 |
| A2: a cleared or replaced offer revived with its old nonce (Astra) | A: no nonce across a cleared reading or an earlier action id | A test 2 |
| B1: a replayed resolved card contradicted the current state (Astra) | B: nothing stored; resolved text composed from current state | B tests 3, 10 |
| B2: attempts never ended inside an incident (Astra) | C | C tests 1, 2 |
| Coordinator probes on rev 3: P1 text card repeated every poll with no drain; P2, P5 resolve forgot human attempts; a target inside the command (run, host) | B (`texted` in the no-drain path), C (resolve keeps human attempts; an attempt covers its action id) | B test 16, C tests 12 to 14 |
| B3: automatic r5 dead button, silent run, legacy attempt treated as human (Astra) | A (run before offers, offer removed), C (seed from audit) | A test 12, C test 8 |
| B4: lost lapse note after resolve (Astra) | B: unconfirmed offers kept and noted once | B test 6 |
| B5: a re-sample swallowed an incident opening (Astra, Fable) | A: read-only re-sample | A tests 9, 10 |
| B6: contradicting card contract (Astra) | B: one rule, stated in B's Purpose, tested | B tests 1, 2, 12 |
| Fable blocking 1 and 2 (re-sampled state changed incident state; replayed text) | A and B as above | the same |
| rev 2 code size | cut | |
| rev 3 claim that the 12 hour refusal in `approve()` is unreachable | wrong: `approve()` checks it again in rev 4 | A tests 17, 18 |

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

Prototype: `/private/tmp/claude-501/s/637390814052/scratchpad/v5/` (`base` = `e04a6aac`, tags `rA6`, `rB6`, `rC6`). Results, all in git-initialised clones, run one at a time with `nice`:

| Stage | Hermes suite plus `test_host_status.py` and `test_cloud_approval.py` (one pytest process) | New cases | New cases red pre-fix | Mutants |
|---|---|---|---|---|
| base e04a6aac | 595 passed | | | |
| A | 627 passed | 32 | 27 rev 3 cases red on the base; of the 5 rev 4 cases, 4 red on the rev 3 A tree, 1 positive control | 18 (A7 equivalent, see child A) |
| B | 659 passed | 32 net | 22 of 24 rev 3 cases red (2 negative controls); 10 of 10 rev 4 tests red on the rev 3 B tree | 26 |
| C | 691 passed | 32 | 11 of 16 rev 3 cases red (5 negative controls); 10 of 10 rev 4 tests red on the rev 3 C tree; the 2 rev 5 r4 tests red on rev 4 C; 3 of the 4 rev 6 correlator tests red on rev 5 C (the fourth is a control) | 31 |

The pre-fix check for each stage uses the tree of the previous stage plus the new test file only. Blocks re-applied on a fresh copy of the base: see "Fresh-copy check" below. Real code size (production files only, net added lines over the base, by `git diff --numstat` of `bin` and `scripts/lib`): rev 6 is +357 added and 74 removed, **283 net** (bin +101, repairs.py +175, sensors.py +4, correlator.py +3; rev 4 was 273), against 231 net in rev 3 and about 400 in rev 2. The coordinator accepted the size over the 260 line limit (2026-12-12): covered behaviour is not trimmed. Tests grew by one shared harness (`offer_world.py`) that drives the real `_poll_cycle`; its absence in rev 2 hid the defects.

## Fresh-copy check

The blocks of each child, taken from its doc and applied in order to a fresh git-initialised archive of the base commit `e04a6aac` (every old text occurred exactly once, `scripts/tests/hermes/offer_world.py` is created by A), gave: A, 26 edits and files: 627 passed, ruff clean; B, 17: 659 passed, ruff clean; C, 26: 691 passed, ruff clean. Each result tree is byte-identical to the prototype tag of that stage (`diff -rq` found no difference). Each stage ran `scripts/tests/hermes`, `test_host_status.py` and `test_cloud_approval.py` in one pytest process.

## Existing tests changed

Rev 4 adds: child B edits two resolved-text tests in `test_hermes.py` (`startswith`) and one assertion of A's r2 test (`dropped` becomes `refused`); child C adds a test to `test_repairs.py` and changes none further.

Four in child A (three drain tests, `test_recommended_line_on_text_card`), one in child C (`test_approve_refuses_second_action_for_already_attempted_key`, renamed `..._second_run_of_the_same_action_already_attempted`, see child C), then child B replaces `test_resolved_lists_withdrawn_and_clears` and removes two resolved-text tests together with the text they covered, and changes the stub in two `test_approvals.py` poll tests. `test_resolved_keeps_pending_on_approval_resample` is unchanged: its guarantee holds because the re-sample returns before any offer code runs.

## Operator answers (recorded 2026-12-12)

- r2, r3, r5, r6, r7, r8, r9, r10 are offered on their own; r1 and r4 are not.
- No data means "cannot confirm cleared": the offer stays without buttons.
- A new attempt is allowed once the fault has cleared and returned.
- Buttons of a still-open repair keep working.
- High-impact repairs (r5, r6, r9, r10) stop accepting a button 12 hours after the first offer.

## Behaviours the operator has not explicitly decided

These ship as the recommendation; each is one rule and is shown with the intents.

1. An attempt covers one target (the action id: a CI run, an r2 host; r8's command fixes every drifted pod, so its id is the same for any pod set and a different pod is not offered either until the sensor is healthy again), not the whole kind of repair; and running two targets does not make the first one offerable again until the fault has cleared and returned.
2. Any change in an identity reading (pods, CI run, host, label) ends an offer and starts a new one with a new button and a new card; a pod set that changes on every poll gives a card on every poll.
3. A poll gap of more than 30 minutes ends an offer (new button when it returns).
4. Two repairs that qualify together get two cards, not one card with two buttons (a Slack button press replaces the whole message).
5. An incident message lists already-shown offers as text and does not repeat their buttons; the older card's buttons keep working.
6. Closing notes: one note per shown offer that ends, with its reason (cleared, changed, replaced, no data), also during an incident; a replacement card says it replaces the older offer instead.
7. An offer whose sensor has no data stays, without buttons, listed as "cannot confirm cleared", until it expires, and becomes valid again with the same button if the fault returns with the same reading.
8. "Recovered" means every sensor of the repair's fault list reported healthy on a poll; unknown, debounced or different readings never count; a fault that clears and returns between two polls is not seen.
9. A human attempt survives the resolve of an unrelated incident; only the automatic Kine guard attempt is removed at resolve. The CLI `approve` is refused for a held-back repair the same way.
10. The "did not fix it" note: 15 minutes after the attempt, once per action id, text only, only while the fault still holds, and it is sent again next poll if the post failed.
11. The automatic Kine guard runs at most once per incident; a run recorded before the upgrade counts.
12. A press re-samples read-only: it never opens or resolves an incident, runs the guard, captures evidence or posts anything but its own result.
13. When the interactive card post fails, or no approval drain is configured, the offer is posted once as plain text with the CLI approve line; there is no later card for the same button.
14. A stale button gets a note that names the newest card only if one was delivered for the current button, otherwise `bin/k3dm-hermes list`.
15. `compaction_recent` is part of an r5 and r6 offer's identity (an existing test pins it), so a flip re-offers.
16. The resolved message lists open offers (text, with ids) instead of saying "Nothing to approve"; it says "each has its own card" only when every offer was delivered as a card, and carries the resolve time and the repair that was run.
17. The CLI `approve` works on the current offer for that action id, not on the card it was printed on (a pods-A line pressed after the pods changed to B refuses, a line for the same offer runs).
18. Deny in Slack leaves an open offer with no button until the reading, the Hermes revision or the age changes (the relay says "Hermes may propose it again"; Hermes does not re-card an offer it already carded).
19. Every `hub-deploy` (a new Hermes revision) ends every open offer and posts a new card for each.
20. No follow-up is sent when an automatic repair (the Kine guard) fails or does not help; only the single "Automatic Kine guard: failed" notice.
21. `closed_offers` keeps at most ten entries: if more than ten offers end while their notes cannot be delivered, the oldest notes are lost.
22. Noise: a pod set or CI run that keeps changing gives a new offer and card on every poll, up to 12 cards an hour at 5 minute polling (288 a day). Proposed, not built: one minimum interval per repair (for example 30 minutes between cards for the same key) kept in one state field.
23. An offer with no data stays without buttons until it expires (30 minutes, 12 hours for the four high-impact repairs); a press on it is refused and does not consume it; a changed Hermes revision, deploy ref or expiry ends it.
24. A sealed-Vault incident text still says "nothing to approve unless Vault is still sealed after 15 minutes" next to an r8 card; the text comes from the correlator and is not touched.
26. With the automatic Kine guard on, a Kine fault that outlasts an incident gets one more automatic run right after the resolve (the resolve clears the guard's attempt, the guard runs again). That is today's behaviour too; it stays.
25. r3: `failed_hosts` is in r3's digest although r3's command does not depend on it, so a changing failing set re-cards r3 (not changed).

## Policy questions

None of the rev 4 rulings changes an operator answer. Two behaviours differ from rev 2 and are shown to the operator in the intents rather than asked: an incident message lists already-shown offers as text and does not repeat their buttons; and two repairs that qualify together get two cards (a Slack button press replaces the whole message, so one message per repair is needed). Shipped with these recommendations; each is one rule in `_post_notices`.

## Rulings I think are wrong or incomplete (with evidence)

- `compaction_recent` is in the digest (ruling 3 wants volatile fields excluded) only because `test_r5_approval_survives_kine_counters_moving_between_cycles` pins it as part of the fault identity. Excluding it needs that test changed by the operator's decision; I left it and listed it as a known limit.
- The flag `withdraw_on_resolve` of `_run_cycle` is reused to mean "normal poll" so that incident capture A2's `capture=False` callers and its test 5 stay valid. The name is now misleading; a rename is a later, separate change.
- The guard `not proposal.get("nonce")` in the drain is unreachable through the real poll (A7 is equivalent); I kept it as a defence against a `KeyError`.

## Known limits

- `compaction_recent` can re-card r5 or r6 after a flip (new nonce, replacement card).
- A flap gives two messages; a fallback plain-text post carries no button.
- A fault that clears and returns between two polls is not seen as recovery.
- A pod set (or other identity field) that changes on every poll gives a card on every poll.
- Until child C lands, a repair that ran and did not help is offered again when an incident resolves with its fault still holding (the base behaviour); the rule is in C because it needs C's recovery check.
- No live proof: all evidence is offline on made-up readings. A live check on the hub needs `make hub-deploy` by the operator.

## What was run

All commands were run on the Mac in the scratchpad prototype; none touched the hub, Slack or the network. Every command was started with the three credential variables unset. The stage suites, the pre-fix runs and all 75 mutants were run one at a time under `nice -n 15` with `PYTHONDONTWRITEBYTECODE=1`; each mutant was run against six Hermes test files (the three offer files, `test_approvals`, `test_repairs`, `test_hermes`), the stage suites against `scripts/tests/hermes`, `test_host_status.py` and `test_cloud_approval.py` in one process.
