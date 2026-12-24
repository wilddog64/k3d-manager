# Hermes says "resolved" and withdraws a repair while the fault is still there

**Status:** LANDED — children A `41b2b6dc`, B `764e58f6`, C `4625d681`, 2026-12-13, released in v1.50.0; not live-checked (this line was still OPEN until 2026-12-23). Before that: fix spec rev 8, approved, 2026-12-13 (Claude); rev 7 failed blind review (Astra: A ready with fixes, B and C not ready; every reproduced sequence is now a permanent test and fixed except the four listed under Known limits); rev 6 failed blind review again (Astra: B and C not ready; Fable: B and C ready with fixes); the rev 3 review: rev 3 failed blind review (Astra: A, B and C not ready; Fable: A and B ready with fixes, C not ready), rev 4 turned every reproduced failure into a permanent test; proven offline on a prototype (three children, 166 net new cases); evidence intents not yet approved
**Priority:** P2 (proposed; Neon classifies)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Hermes falsely marks ongoing faults resolved and withdraws valid repairs; manual checks remain a workaround."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`, three ordered dispatches (A, B, C)
**Risk:** medium (changes what Hermes posts and which buttons stay valid; executes nothing new: every manual repair still needs a human press and the same `approve()` checks, now against the offer that was shown; the opt-in automatic Kine guard, r5, keeps its own once-per-incident rule)
**Waiting on:** live check — since 2026-12-13
**Intent approval words:** "yes to all" (2026-12-13, to: "**Hermes:** do you approve these checks and all 12 rules, so Luna can build it?", after a plain summary of the checks and the four rules that deserve a thought; the full list is in the parent)
**Intent approved:** operator, 2026-12-13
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

## Findings of the rev 7 review (Astra) and the test that now covers each

| Finding | Closed by | Test |
|---|---|---|
| 1 BLOCKING: a known change leaves the first button usable (r7: another key missing in between; r6: slow SQL one, none, one) | A: the snapshot carries `slow_sql`, `db_large`, `cosign_missing`, `few_unsynced`; all ten preconditions checked | A test 22; B tests 13 |
| 2 BLOCKING: a failed save right after a replacement card revives the older card | not fixed: known limit (the older card runs only if the readings match it again) | none |
| 3 BLOCKING: an interrupted guard runs again when the incident resolves | C: interrupted attempts are remembered separately and released only by a clean healthy reading | C tests 13, 14, 15 |
| 4 BLOCKING: a command line approval and a poll overlap and run the repair twice | C: one lock, taken before the state is loaded | C test 19 |
| 5 BLOCKING: a new repair erases the interrupted record | C: reported first, never overwritten, a press meanwhile refused | C test 16 |
| SHOULD: CI listed as cleared in its first failing polls | C: the correlator counts a debouncing sensor as still running | C test 18 |
| SHOULD: r10's attempt can end when a namespace was unreadable | not fixed: known limit | none |
| SHOULD: false attribution after an interrupted repair; older attempt's time for the 15 minute note | C: result unknown; no note for an interrupted attempt | C test 17 |
| SHOULD: a stopped notice can repeat if the save after it fails | not fixed: known limit (the repair is never rerun) | C test 20 |
| SHOULD: the relay can discard a newer press for the same action id | existing Worker behaviour, outside this change: to be filed as its own bug | none |
| SHOULD: the command line overstates recovery | B: `post_repair_fault`; cleared only for a positive reading | B test 14 |
| SHOULD: the missing-nonce test bypasses the real fetch | A: the test reads through `fetch_approvals`; M11 narrowed | A test 7 |
| Crash matrix: 13 of 24 save-point cases never hit their failure, and the test could not tell | C: every case asserts its failure fired; non-existent save points removed; process death separated from a failed save; a failure right after a delivered notice added | C test 6, 20 |

## Findings of the rev 2 reviews, and where each is closed

(Unchanged from rev 4; tests in the child docs that still exist keep their numbers where the test was kept.)

## Field stability of the digest

| Repair | Sensor fields in its digest | Can they differ between two polls of the same fault? | Kept (identity) | Volatile, excluded | Test |
|---|---|---|---|---|---|
| r1 | eso, data_layer: status only | no data fields | status | none | not offered alone |
| r2 | reachability `verdict`, `failed_hosts`; node_pressure `problems`; data_layer status | `failed_hosts` order and set are stable for one fault; node_pressure `unreadable` flips on a transient context failure; incident capture A2 adds per-host `hosts` (codes, latency) | `verdict`, `failed_hosts` (picks the r2 target), `problems` | node_pressure `unreadable`, reachability `hosts` | cases `node_pressure unreadable`, `reachability hosts` (volatile), `failed host identity` (identity) |
| r3 | reachability | as r2 | `verdict`, `failed_hosts` | `hosts` | same cases |
| r4 | ci `repo`, `run_id`, `run_url`, `conclusion` | a new run is a new fault; for the same run they do not change | all | none | the run 7 then 8 then 7 sequence |
| r5, r6 | kine | `state_db_bytes`, `slow_sql_count`, `last_compaction_ts` change on every poll; `compaction_failed`, `stale_acg_registration` are the fault; `compaction_recent` can flip, but an existing test (`test_r5_approval_survives_kine_counters_moving_between_cycles`) pins it in the digest | `compaction_failed`, `stale_acg_registration`, `compaction_recent`, and (rev 8) the yes/no facts `slow_sql` and `db_large` | the numbers of the three counters | cases `kine counters` (volatile), `compaction flag` (identity), A test 22 (facts) |
| r7 | eso (status and, rev 8, two facts from its evidence), vault_seal `pods` | `name`, `sealed`, `initialized` are the fault; `active` (leader) flips on election | `name`, `sealed`, `initialized`, `cosign_missing`, `few_unsynced` | `active`; the unsynced count and the other key names | case `vault leader flag`, A test 22, B test 13 |
| r8 | hostnet_drift `drifted` items | `namespace`, `pod`, `pod_ip`, `node_ip`, `owner_kind` are the fault and the repair target; order can vary, so lists are sorted | all | none (order only) | cases `hostnet pod identity`, and the pods-changed sequence |
| r9 | values_branch `expected`, `stale` (app, revision) | `checked`, `tracking_head`, `stale_apps` are counts or derived values that move when an app is added or a head moves; `stale` order can vary | `expected`, `stale` | `checked`, `tracking_head`, `stale_apps` | cases `values_branch counts`, `values_branch order`, `stale app identity` |
| r10 | superseded_jobs `context`, `jobs` (namespace, name, cronjob) | `failed_at` is a timestamp; `unreadable` flips on a transient failure | `context`, `jobs` identity | `failed_at`, `unreadable` | cases `superseded job failed_at`, `superseded job identity` |

Rev 8: every precondition of the ten repairs was checked once against the snapshot (table in child A, under its field stability section). Only r5 (database size), r6 (slow SQL count) and r7 (missing key, from free text) tested a fact the digest dropped; each is now a yes/no fact in the digest.

## Evidence

Prototype: Claude's scratch clone (`base` = `e04a6aac`, tags `rA8`, `rB8`, `rC8`; the rev 7 tags are in the older clone `v5`). All in git-initialised clones, run one at a time with `nice`, `PYTHONDONTWRITEBYTECODE=1` and the three credential variables unset:

| Stage | Hermes suite plus `test_host_status.py` and `test_cloud_approval.py` (one pytest process) | Net new cases | New cases red pre-fix (previous revision tag plus the new test files) | Mutants |
|---|---|---|---|---|
| base e04a6aac | 595 passed | | | |
| A | 629 passed | 34 | 1 red (the snapshot test) | 6 new; 17 older still red |
| B | 670 passed | 41 | 7 red (6 B cases and A's snapshot test) | 1 new; the rev 7 B mutants still red (B2 equivalent) |
| C | 761 passed | 91 | 23 red on `rC7` (16 C cases, the 6 B cases and A's snapshot test); the crash matrix cases are controls or rewrites | 16 new; the rev 7 C mutants still red |

Mutants: 23 new rev 8 mutants (6 in A, 1 in B, 16 in C), one at a time on the rev 8 tree: all red. The 30 rev 7 mutants were rerun on the rev 8 tree: 29 red, B2 equivalent (B8 was re-anchored to the new notice code). The older rev 6 mutants (53 of 75 still applied in rev 7) were not rerun in rev 8.

**Fuzzer** (Fable's random history fuzzer, extended to rev 7: it checks the button rule, that no press runs twice, a new nonce after a refused press, message truth, ruling 9, delivery bookkeeping, and the crash profile): 1,000 histories on C (default profile; rev 8 run: 9,553 repair runs, 328 automatic, 27,066 cards): zero violations; the rev 7 run was 2,000. Hits found on the way and how each ended: a refused press that cleared the card marks made an offer vanish without a trace, which was a real defect in my first rev 7 code, fixed (`approve` changes only the nonce); five GUARD_RAN_TWICE_WITHOUT_RESOLVE hits were checked one by one: the oracle did not know ruling 9, and in each case the fault was clean healthy with no incident open between the two runs (the oracle now requires exactly that; continued state from older stages needs the migrated attempt to end on a clean reading); the closing-note rules (565 mismatches) were removed from the oracle with the notes. Stage runs, 300 histories each: A shows only rules owned by later stages (offers not shown and duplicate cards belong to B, repeated runs and "cleared while a rerun runs" to C); B shows only the rules owned by C; both are why A must not be deployed without B, or B without C. Continuing state from base, A and B, 150 histories each on C: zero violations. The oracle wrongly flags nothing now; the one oracle correction for imported state (a pre-upgrade automatic attempt is a human attempt with no action ids) is written in the fuzzer. Deliberate breakages caught by the fuzzer (300 histories each): button rule always matches (8 violations), no stale-nonce drop (1,200), attempt never holds back (2,340), refused press keeps nonce (325 in 600 histories, after I added that rule). Not caught by the fuzzer, only by tests: no save before run (the crash matrix test), ci pending (the fuzzer mocks the sensors), the guard locked forever (unit test).

The crash profile (`FUZZ_PROFILE=savecrash`) had an untriaged oracle; rev 8 replaces it by `test_direct`, which records every repair start from inside the runner (what is on disk at that moment) and checks: saved first; never started over an unreported interrupted record; started again only after a clean healthy reading since the first start, with no exemption after an interrupted start. 1,000 histories: 8,929 starts, 1,886 of them a repeat start of the same repair, 6,382 simulated crashes, zero violations. It is red on `rC7` (10 and 7 hits in 60 histories for the two interrupted-attempt rules). `test_fuzz` skips that profile now. The crash property is also proved by the crash matrix (25 cases, each asserting that its failure fired) and the dedicated test of a death right after the stopped notice. State written by the base, A and B (r8 attempted, r6 open) was loaded by C: r8 held, r6 renewed, r8 released after a clean reading and offered again when the fault returned (3 shapes, each run once; the 150-history continued-state fuzz of rev 7 was not rerun).

The permanent fixed-seed versions are `test_offer_fuzz.py::test_fuzz` (100 histories, about 5 seconds) and `test_direct` (60 histories, about 4 seconds). Real code size (production files only, net added lines over the base, `git diff --numstat` of `bin` and `scripts/lib`): rev 8 is +440 added and 90 removed, net 350 (A 70, A+B 167, A+B+C 350); rev 7 was 284 (58, 154, 284).

## Fresh-copy check

The blocks of each child were re-applied in order on a fresh git-initialised copy of `e04a6aac`, with the three credential variables unset: child A 27 edits and 2 new files, 629 passed, ruff clean, tree byte-identical to tag `rA8`; child B 16 more edits and 1 new file, 670 passed, ruff clean, identical to `rB8`; child C 31 more edits and 2 new files, 761 passed (run on the final copy), ruff clean, identical to `rC8`. The check parses the doc's own blocks, so a block that no longer matches fails it.

## Existing tests changed

Child A: the foreign-nonce test of its own file now reads through the real fetch, three drain tests, `test_recommended_line_on_text_card`, `test_drain_unknown_action_drops_and_deletes` (stubs the summary post), the foreign-nonce test of its own file. Child B: removes `test_resolved_lists_withdrawn_and_clears` and `test_resolved_poll_ends_an_offer_whose_fault_cleared_and_records_it_once`; two resolved-text tests compare with `startswith`; A's r2 test expects `refused`. Child C: renames `test_approve_refuses_second_action_for_already_attempted_key` and adds one test to `test_repairs.py`; the rev 7 crash matrix is rewritten (its assertion is kept in a stronger form).

## Operator answers (recorded 2026-12-12)

- r2, r3, r5, r6, r7, r8, r9, r10 are offered on their own; r1 and r4 are not.
- No data means "cannot confirm cleared": the offer stays without buttons.
- A new attempt is allowed once the fault has cleared and returned.
- Buttons of a still-open repair keep working.
- High-impact repairs (r5, r6, r9, r10) stop accepting a button 12 hours after the first offer.

## Questions for the operator

Twelve rules. **Answered 2026-12-13, operator: "yes to all"** (all twelve as recommended). Plain words, one rule each.

1. After a repair has been run, should Hermes hold back that same repair for the same target (the same CI run, host or set of pods) until the fault has cleared and come back, even when an unrelated incident ends in between? Recommended: yes. The pod-restart repair fixes every drifted pod with one command, so a different pod waits too.
2. Should any change in what a card showed (other pods, another CI run or host, another missing key, slow database queries starting or stopping) end the old button and give a new card? Recommended: yes. A set that changes on every check gives a card on every check, up to 12 an hour.
3. Should an old button also end after a gap of more than 30 minutes between checks, after any new Hermes version, and after the deploy branch moves; and for the four high-impact repairs (pausing the GitOps controller, restarting the hub, re-applying the application sets, deleting old failed jobs) 12 hours after the first offer, with a new card and a fresh 12 hours while the fault stands? Recommended: yes.
4. When two repairs qualify together, should each get its own card, knowing that a button press in Slack replaces the whole message? Recommended: yes; the other repair stays valid and can be approved from the command line.
5. When an old card ends, should Hermes say nothing? The old card stops working, and pressing it explains why and names the current offer or says none is open; a fault that cleared on its own leaves the dead card on screen. Recommended: yes, stay silent, because a note per ended card would be noisy.
6. When an offer's readings go missing, should it stay without buttons, never be called cleared, and keep its time unrenewed, so it still ends after 30 minutes (and, for the four high-impact repairs, at the latest 12 hours after the first offer)? A press on it is refused and uses up the Slack button; a new button and card come when the data returns. Recommended: yes.
7. Should "recovered" mean that every reading of the repair's fault is clean and healthy, so that missing data, readings still settling, a different fault or a CI rerun still running never count? Recommended: yes.
8. May the optional automatic Kine guard that already ran run again when the incident it belonged to ends while the fault still stands, and after any clean healthy reading outside an incident? That is what happens today. Recommended: yes, at most once per incident.
9. When a repair was interrupted by a crash, should Hermes say once that it stopped while running it and a person should check, never rerun it by itself, and not offer it again until it has seen the fault clean and healthy, even when the incident ended in between? Recommended: yes.
10. Should the "did not fix it" note come once, 15 minutes after a repair was run, only while the fault still holds, as text? Recommended: yes; without it a repair that did nothing would leave a broken system and nobody told.
11. Should Slack Deny leave the offer without a button until something changes, while any other refusal uses up that pending offer so that a later check that still qualifies can offer a new card? Recommended: yes.
12. Should the command line approve the current offer for an id rather than the card it was printed on, so an old command line can approve a newer offer for the same command? Recommended: yes. The command line reads everything again before it runs; the alternative is to refuse an old command line whenever the offer changed.

## Implementation guarantees (no operator answer needed)

- A button press only reads: it never opens or resolves an incident, runs the guard or posts anything but its own result.
- State from before the upgrade: an offer without stored readings is not kept; an attempted repair with no recorded ids holds back every offer of that key until its fault is clean; an offer stored by rev 7 is replaced at the next poll; states written by the base, A and B load (tested).
- A repair is recorded and saved before it runs; if that save fails it does not run. One lock file covers the poll and the command line approval, so two of them can never run the same repair; a poll that finds it taken skips its round, and an approval waits at most 30 seconds, then refuses and runs nothing.
- An interrupted repair is reported before anything new may start and is never overwritten; its result is called unknown in the resolved message.
- The twelve hour limit and the expiry are checked last, right before the repair is recorded.
- A press only runs against the offer that was shown; every repair still needs a human press and the same checks as before (apart from the opt-in guard).

## Policy questions

Two choices in rev 7 were made by the coordinator and are recorded, not asked: closing notes are cut (an old card just stops working and a press is answered with the current offer), and a repair interrupted by a crash waits for a person. The operator should still confirm both; they are items 5 and 9 in the list above. Two behaviours differ from rev 2 and are shown in the intents rather than asked: an incident message lists already-shown offers as text without repeating their buttons, and two repairs that qualify together get two cards (a Slack button press replaces the whole message).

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
- A save that fails right after a replacement card was delivered can leave the older card usable after a restart; it runs only if the readings match that older offer again (Astra finding 2, not fixed).
- A stopped notice can repeat once if the save right after it fails; the repair is never rerun.
- The attempt of r10 (deleting superseded jobs) can end when one namespace was unreadable, so the same repair can be offered again when it returns (not fixed).
- The Slack relay deletes an approval by action id only, so a newer press for the same id that arrives between its list and its delete can be lost with the stale one. This is existing Worker behaviour, outside this change, and will be filed as its own bug.
- A poll that holds the lock for a long time makes a command line approval refuse after 30 seconds; it can be tried again.
- Do not hub-deploy A without B, or B without C: A alone leaves offers without their cards, B alone repeats repairs.

## What was run

All commands were run on the Mac in the scratchpad prototype; none touched the hub, Slack or the network. Every command was started with the three credential variables unset. The stage suites, the pre-fix runs and all mutants were run one at a time under `nice -n 15` with `PYTHONDONTWRITEBYTECODE=1`; each mutant was run against six Hermes test files (the three offer files, `test_approvals`, `test_repairs`, `test_hermes`), the stage suites against `scripts/tests/hermes`, `test_host_status.py` and `test_cloud_approval.py` in one process.
