# Hermes says "resolved" and withdraws a repair while the fault is still there

**Status:** OPEN — fix spec rev 7 DRAFT, 2026-12-13 (Claude); rev 6 failed blind review again (Astra: B and C not ready; Fable: B and C ready with fixes), rev 7 turns every reproduced finding into a permanent test and fixes it; the rev 3 review: rev 3 failed blind review (Astra: A, B and C not ready; Fable: A and B ready with fixes, C not ready), rev 4 turned every reproduced failure into a permanent test; proven offline on a prototype (three children, 144 net new cases, 83 mutants); evidence intents not yet approved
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

## Findings of the rev 6 reviews (Astra, Fable) and the test that now covers each

| Finding | Closed by | Test |
|---|---|---|
| Astra BLOCKING B: an old button survives (r2: reachability healthy while node pressure unknown, fault returns; r7: Vault unknown, sealed, unsealed); Fable N1 | B: one button rule over stored per-sensor readings | B tests 1, 2, 3, 4, 5 |
| Astra BLOCKING C, Fable S2: a failed save or a crash duplicates execution (Slack, command line, guard) | C: record before run, no run if the save fails, atomic save, once-only stopped note | C tests 1 to 6, 10, 11 |
| Astra BLOCKING C, Fable S1: `waiting`, `requested`, `pending` and an empty check list read as cleared | C: every check without a conclusion is pending; empty list unknown | C tests 7, 8 |
| Astra SHOULD A: the 12 hour limit can pass during validation | A: expiry and 12 hours checked last | A test (twelve hours last) |
| Astra SHOULD B, Fable S6: a refused press uses up the Slack button | B: new nonce, new card once confirmed | B test 6 |
| Astra SHOULD C: migration revives completed attempts | C: no audit lookup; a key attempted in old state holds back every offer of it until clean | C test (3 cases) |
| Astra SHOULD C: attribution unreliable | B: from the audit since the incident opened; omitted when unknown | B test 9 |
| Fable S3: r5 locked out outside an incident | C: clean reading ends an automatic attempt when no incident is open | C test 9 |
| Fable S5: a crash before the final save repeats messages | B: save after the notices | B test 10 |
| Fable S4: Acceptance not updated | rewritten for B and C | Acceptance blocks |
| Fable N2 (empty sensor list), N4 (a debouncing sensor called cleared) | B: "readings still settling"; N4 not reachable (see child C) | B test 8 |
| Fable N3: `ci` reads the newest run only | known limit | none |
| Fable N6: stale headers | updated | none |
| Fable N7: A "safe in the repo" depends on where Hermes runs | stated: do not hub-deploy A without B, or B without C | none |
| Astra, Fable: the closing notes bookkeeping | coordinator cut it (ruling): closing notes, replacement mark, ten entry limit | none |

## Findings of the rev 2 reviews, and where each is closed

(Unchanged from rev 4; tests in the child docs that still exist keep their numbers where the test was kept.)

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

Prototype: `/private/tmp/claude-501/s/637390814052/scratchpad/v5/` (`base` = `e04a6aac`, tags `rA7`, `rB7`, `rC7`). All in git-initialised clones, run one at a time with `nice`, `PYTHONDONTWRITEBYTECODE=1` and the three credential variables unset:

| Stage | Hermes suite plus `test_host_status.py` and `test_cloud_approval.py` (one pytest process) | Net new cases | New cases red pre-fix (previous revision tag plus the new test files) | Mutants |
|---|---|---|---|---|
| base e04a6aac | 595 passed | | | |
| A | 628 passed | 33 | 3 red | 2 new; 15 older still red |
| B | 663 passed | 35 | 12 red (9 B, 3 A) | 11 new; 22 older still red |
| C | 739 passed | 76 | 31 red; 6 of the 27 crash matrix cases red, the rest are controls | 17 new; 16 older still red |

Mutants: 30 new rev 7 mutants (29 red, B2 equivalent) and 53 of the 75 rev 6 mutants still apply and are red; 22 no longer apply (their code was removed with the closing notes, the migration seed and the special cases: B2, B4, B5, B6, B9, B10, B11, B12, C1, C3, C4, C7, D8 to D16, D22).

**Fuzzer** (Fable's random history fuzzer, extended to rev 7: it checks the button rule, that no press runs twice, a new nonce after a refused press, message truth, ruling 9, delivery bookkeeping, and the crash profile): 2,000 histories on C: zero violations. Hits found on the way and how each ended: a refused press that cleared the card marks made an offer vanish without a trace, which was a real defect in my first rev 7 code, fixed (`approve` changes only the nonce); five GUARD_RAN_TWICE_WITHOUT_RESOLVE hits were checked one by one: the oracle did not know ruling 9, and in each case the fault was clean healthy with no incident open between the two runs (the oracle now requires exactly that; continued state from older stages needs the migrated attempt to end on a clean reading); the closing-note rules (565 mismatches) were removed from the oracle with the notes. Stage runs, 300 histories each: A shows only rules owned by later stages (offers not shown and duplicate cards belong to B, repeated runs and "cleared while a rerun runs" to C); B shows only the rules owned by C; both are why A must not be deployed without B, or B without C. Continuing state from base, A and B, 150 histories each on C: zero violations. The oracle wrongly flags nothing now; the one oracle correction for imported state (a pre-upgrade automatic attempt is a human attempt with no action ids) is written in the fuzzer. Deliberate breakages caught by the fuzzer (300 histories each): button rule always matches (8 violations), no stale-nonce drop (1,200), attempt never holds back (2,340), refused press keeps nonce (325 in 600 histories, after I added that rule). Not caught by the fuzzer, only by tests: no save before run (the crash matrix test), ci pending (the fuzzer mocks the sensors), the guard locked forever (unit test).

A third profile that kills the process at every save point of a poll (`FUZZ_PROFILE=savecrash`) is NOT triaged to zero: its oracle does not yet model a poll that died after a repair ran (it collapses two outcomes of one action id, and does not record runs of a crashed poll), so its hits (for example 48 `UNFIXED_NOTE_*` and 7 `GUARD_RAN_TWICE` in 600 histories) are oracle gaps I checked in two seeds (0 and 20) and did not check further. The crash property is instead proved exhaustively by `test_crash_matrix` (27 cases: every save point 1 to 8 and the death between start and result, for Slack, the command line and the guard). The plain crash profile (death before the final save) is clean: 500 histories, zero hits.

The permanent fixed-seed version is `test_offer_fuzz.py` (100 histories, about 5 seconds). Real code size (production files only, net added lines over the base, `git diff --numstat` of `bin` and `scripts/lib`): rev 7 is +370 added and 86 removed, net 284 (A 58, A+B 154, A+B+C 284); rev 6 was 283.

## Fresh-copy check

The blocks of each child were re-applied in order on a fresh git-initialised copy of `e04a6aac`, with the three credential variables unset: child A 28 edits and files, 628 passed, ruff clean, tree byte-identical to tag `rA7`; child B 16 more, 663 passed, ruff clean, identical to `rB7`; child C 30 more, 739 passed, ruff clean, identical to `rC7`.

## Existing tests changed

Child A: three drain tests, `test_recommended_line_on_text_card`, `test_drain_unknown_action_drops_and_deletes` (stubs the summary post), the foreign-nonce test of its own file. Child B: removes `test_resolved_lists_withdrawn_and_clears` and `test_resolved_poll_ends_an_offer_whose_fault_cleared_and_records_it_once`; two resolved-text tests compare with `startswith`; A's r2 test expects `refused`. Child C: renames `test_approve_refuses_second_action_for_already_attempted_key` and adds one test to `test_repairs.py`.

## Operator answers (recorded 2026-12-12)

- r2, r3, r5, r6, r7, r8, r9, r10 are offered on their own; r1 and r4 are not.
- No data means "cannot confirm cleared": the offer stays without buttons.
- A new attempt is allowed once the fault has cleared and returned.
- Buttons of a still-open repair keep working.
- High-impact repairs (r5, r6, r9, r10) stop accepting a button 12 hours after the first offer.

## Behaviours the operator has not explicitly decided

Plain words; each ships as the recommendation and is one rule.

1. A repair attempt covers one target (one CI run, one host); running a second target does not release the first. r8 fixes every drifted pod with one command, so a different pod is not offered either until the sensor is healthy again.
2. Any change in what was shown (pods, CI run, host, label) ends the old button; the new offer gets a new card. A set that changes on every check gives a card on every check, up to 12 an hour.
3. A gap of more than 30 minutes between checks, or a new Hermes build, or (for r9) a moved deploy branch, ends the old button. At 12 hours the old button of the four high-impact repairs (r5, r6, r9, r10) stops and a new card with a new 12 hours follows while the fault stands.
4. Two repairs that qualify together get two cards; a Slack press replaces the whole message.
5. Nothing is said when an old card ends. The old card stops working; a press on it is answered with why and with the current offer (or that none is open). A fault that cleared outside an incident leaves the old card on screen; a press is refused, which is enough even for the high-impact repairs.
6. Missing data: an offer whose sensor has no data stays without buttons and is never called cleared. It does not renew its time, so it still ends at 30 minutes (12 hours for the high-impact ones). A press on it is refused, uses up the Slack button, and the offer gets a new button and card once the data is back. If another reading proves the fault ended, the old approval is dead for good, even while a sensor is still missing.
7. "Recovered" means every sensor of the repair's fault reported a clean healthy reading; unknown, still-debouncing or different readings never count, and a CI rerun still running counts as not recovered.
8. A human attempt survives the resolve of an unrelated incident; the automatic Kine guard's attempt ends when the incident resolves, or on a clean healthy reading when no incident is open. The command line is refused for a held-back repair the same way.
9. The "did not fix it" note comes once, 15 minutes after an attempt, as text, only while the fault still holds, and again next check if the post failed. Without it a repair that did nothing would leave a broken system and nobody told.
10. The automatic Kine guard runs at most once per incident. Whether it may run again right after an incident resolves while the fault stands (it does today) is not decided; with a clean healthy reading outside an incident it may run again (rev 7).
11. A press only reads: it never opens or resolves an incident, runs the guard or posts anything but its own result.
12. If the interactive card cannot be posted, or no approval drain is set up, the offer is posted once as plain text with the command line approve step; no card follows for that offer.
13. The command line approves the current offer for an id, not the card it was printed on; an old command line can approve a newer snapshot with the same id (the id only encodes the command).
14. Slack Deny leaves the offer with no button until something changes; so does any refused press other than the no-data one.
15. Every Hermes deploy ends every open button and posts new cards.
16. If a repair is interrupted by a crash, it waits for a person: Hermes says once that it stopped while running it and never reruns it by itself. Rule to confirm.
17. r1 and r4 offers exist silently outside an incident and can be approved from the command line; they get no card outside an incident, and a change after an incident resolved is silent.
18. No follow-up is sent when the automatic repair fails or does not help beyond the one "Automatic Kine guard: failed" note.
19. Two kinds of state from before the upgrade: an offer without stored readings is not kept; an attempted repair with no recorded ids holds back every offer of that key until clean.

## Policy questions

Two choices in rev 7 were made by the coordinator and are recorded, not asked: closing notes are cut (an old card just stops working and a press is answered with the current offer), and a repair interrupted by a crash waits for a person. The operator should still confirm both; they are items 5 and 16 in the plain list above. Two behaviours differ from rev 2 and are shown in the intents rather than asked: an incident message lists already-shown offers as text without repeating their buttons, and two repairs that qualify together get two cards (a Slack button press replaces the whole message).

## Rulings I think are wrong or incomplete (with evidence)

- `compaction_recent` is in the digest (ruling 3 wants volatile fields excluded) only because `test_r5_approval_survives_kine_counters_moving_between_cycles` pins it as part of the fault identity. Excluding it needs that test changed by the operator's decision; I left it and listed it as a known limit.
- The flag `withdraw_on_resolve` of `_run_cycle` is reused to mean "normal poll" so that incident capture A2's `capture=False` callers and its test 5 stay valid. The name is now misleading; a rename is a later, separate change.
- The guard `not proposal.get("nonce")` in the drain is unreachable through the real poll (A7 is equivalent); I kept it as a defence against a `KeyError`.

## Known limits

- `compaction_recent` can re-card r5 or r6 after a flip.
- A flap gives two messages; a fallback plain-text post carries no button.
- A fault that clears and returns between two polls is not seen as recovery.
- A pod set that changes on every poll gives a card on every poll.
- The `ci` sensor looks at the newest run only: a newer push that replaces the failed run being repaired reads as healthy while the repaired run is still running (Fable N3; the coordinator rejects Astra's request to change this).
- An r1 or r4 offer that changes after an incident resolved stays silent.
- A resolved message retried later uses the short form.
- A sealed-Vault incident text still says "nothing to approve unless Vault is still sealed" next to an r8 card; the text comes from the correlator.
- r3's failing host set is part of its card identity, so a changing set re-cards r3.
- Do not hub-deploy A without B, or B without C: A alone leaves offers without their cards, B alone repeats repairs.

## What was run

All commands were run on the Mac in the scratchpad prototype; none touched the hub, Slack or the network. Every command was started with the three credential variables unset. The stage suites, the pre-fix runs and all 75 mutants were run one at a time under `nice -n 15` with `PYTHONDONTWRITEBYTECODE=1`; each mutant was run against six Hermes test files (the three offer files, `test_approvals`, `test_repairs`, `test_hermes`), the stage suites against `scripts/tests/hermes`, `test_host_status.py` and `test_cloud_approval.py` in one process.
