# Fable review: Hermes repair offers, rev 6

**Reviewer:** Fable, blind, read-only. **Date:** 2026-12-12. **Verdict:** A READY, B and C READY WITH FIXES. As received.

# Blind review: Hermes repair offers rev 6 (children A, B, C)

## Verdicts

- **Child A: READY.** No finding against its code.
- **Child B: READY WITH FIXES.** Text and document fixes only; no wrong run found.
- **Child C: READY WITH FIXES.** Two one-line code fixes and three document fixes.

Nothing is BLOCKING. In about 4,700 random histories through the real `_poll_cycle`, no dead button ran, no repair ran twice for one fault, and no message was false, apart from the cases listed below.

Everything was built in `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes6/w` (clone at `e04a6aac`, push remote blanked, `deploy/hub` ref fetched). The real repo is untouched (status clean, HEAD `7cf5f589`). Line numbers below are from the built stage C tree unless a spec file is named.

## Build and suite

| Stage | Blocks applied | Suite (Hermes + `test_host_status.py` + `test_cloud_approval.py`) | ruff |
|---|---|---|---|
| base `e04a6aac` | | 595 passed | |
| A | 26, each old text found once | 627 passed | clean |
| B | 17 | 659 passed | clean |
| C | 26 | 691 passed | clean |

These match the parent's numbers. The three new test files also pass alone and in reverse order under `TZ=Asia/Taipei` (32, 34, 31; 97 together). I did not rerun the specs' 75 mutants.

## How I tried to break it

The fuzzer is `scripts/tests/hermes/test_zz_fuzz.py` in the scratch clone. Each history is 60 polls with state reloaded from disk every poll. It varies readings on 9 sensors (including no data, non-qualifying degraded and CI `pending`), presses on any card ever delivered, foreign nonces, a reading swap between the poll and the press sample, post failures, poll gaps of 5 to 45 minutes, revision and deploy-ref flips, the guard on or off, repair exit codes and CLI `approve`.

Rules checked on every poll:
- **Buttons:** a run must come from a delivered card whose reading, revision, deploy ref, command and age still hold, and never after the fault was seen cleared.
- **Double runs:** no second run of one command unless the fault was seen healthy in between; the guard at most once between resolves.
- **Messages:** "Cleared", "resolved", "Nothing to approve", "each has its own card", closing reasons and the "did not fix" note must each be true when posted.
- **Delivery:** every open confirmed offer is carded or texted (r1 and r4 outside an incident exempt); no duplicate card; nothing stuck after a clean poll; one closing note per shown offer that ended.

The oracle has teeth: seven deliberate breakages of the code each produced between 3 and 1,043 violations.

| Run | Histories | Result |
|---|---|---|
| Stage C, full | 400 + 300 + 300 + 3,000 | 0 hard violations; 3 soft (S6) |
| Stage C, no approval drain (text cards, CLI approve) | 300 | 0 |
| Stage C, long Kine fault, 150 polls at 20 to 29 minutes (12 hour rule) | 300 | 0 |
| Stage C continuing state written by base, A and B (new revision) | 150 each | 0; no crash, no old button ran, no outstanding attempt re-run |
| Stage C with a crash before the poll's final save | 300 | repeats only (S5) |
| A alone, B alone | 300 each | 0 dead or foreign button runs; the rest is the documented base behaviour |

## Findings

### SHOULD

**S1 (C). A rerun in `waiting`, `pending` or `requested` is reported as cleared. Reproduced.**
- Where: `scripts/lib/hermes/sensors.py:1185` (child C, `sensors.py` edit 2 of 3) counts only `in_progress` and `queued`.
- Sequence: real `ci` sensor on a canned payload; run 7 `timed_out` plus drift; r4 pressed and executed; the check then reads `status: waiting`, `conclusion: null`.
- Output: `attempted=[] ids=[]`; "Hermes correlated incident resolved (ci + hostnet_drift). Cleared: ci. Still degraded: hostnet_drift."; after the rerun fails again, "r4 offered again for the same run: True". `queued` and `in_progress` behave correctly.
- This is the rev 5 and 6 guarantee failing for three documented GitHub check statuses.
- Fix: `pending += check.get("conclusion") is None`, and add the three statuses to test 27.

**S2 (C). One press starts the repair twice if the process dies while it runs. Reproduced; the base has the same order.**
- Where: `bin/k3dm-hermes:398-402` runs `approve()`, then saves, then calls `delete_approval`.
- Sequence: r8 card, press, the runner starts and the process dies; the next poll loads the old state, the press is still in the relay (it is kept for an hour) and the nonce still matches.
- Output: "repair started 2 times for one press", second poll posts "approved in Slack by <@UAPPROVER1>: executed".
- Child C's sentence "A repair that ran is never run a second time because of a crash" is false for this window, which matters most for r6 and r9.
- Fix: move `delete_approval(...)` above `repairs.approve(...)`. A lost press then needs a new human action. Otherwise narrow the sentence.
- The guard has the same window (runner, then save). Reasoning only.

**S3 (C). With the guard on and no incident open, r5 is locked out indefinitely. Reproduced; same on the base.**
- Where: `repairs.py:611` and `_attempted`; automatic attempts are cleared only at a resolve.
- Sequence: guard runs once on a Kine fault alone; Kine is healthy for 3 polls; the fault returns for 60 polls (5 hours).
- Output: `runs 1 posts [] pending [] attempted ['r5'] ['r5']`. No run, no manual offer, no message, until some unrelated incident opens and resolves.
- Undecided items 11 and 26 do not say this. Add it to the list, or end an automatic attempt on a healthy reading while no incident is active.

**S4 (B and C). Acceptance blocks were not updated for rev 4 to 6.**
- A's was (M7 to M9, N6 to N8). B still has M1 to M5 and N1 to N3; C has M1 to M4 and N1 to N2.
- Missing from B: unconfirmed-offer checks, the replacement mark, the card claim. Missing from C: attempt saved before the answer, r4 pending, the "Still running" wording, migration.
- A verifier working from Acceptance alone would not test them. Add one must and one must_not for each.

**S5 (B). A crash after the notices and before the final save repeats messages and can revive a button just called closed. Reproduced in the crash profile.**
- Where: `bin/k3dm-hermes:1200`; delivery marks live only in memory until line 1259.
- Output, seed 33: "Hermes repair offer closed: r8-38f36ab3 … the readings had changed", poll crashed, the reading returned, the first card's button gave `'r8-38f36ab3': 'failed'` (the repair was started).
- Tally over 300 histories: closing notes repeated or missing 345, "did not fix" note sent twice 218, the same note after the fault had cleared and returned 8.
- No unsafe run: the button ran only on the readings it showed.
- Fix: `_save_state(state_path, state)` right after `_post_notices(...)`.

**S6 (B). Three statements are wrong or leave the operator stuck.**
- **Guide.** `docs/guides/hermes.md:324-326` ("Withdrawn … lists each withdrawn proposal … buttons on the old cards are refused") describes the bug itself and stays; child B line 1006 only adds a paragraph. Line 87 ("Deny … Hermes may re-propose") and the "one-attempt-per-incident invariant" sentence also become false. Replace them in B and C.
- **Press on a no-data offer. Reproduced.** The press is refused and the offer kept, but the relay replaces the Slack message on any Approve (`workers/slack-relay/index.js:305`), so the only button is gone. When data returned, three polls posted nothing (`confirmed: True`, same nonce, `carded` set). Fix: add "use bin/k3dm-hermes approve <id> when data returns" to the refusal text, or clear `carded` on that refusal.
- **B without C. Reproduced on the stage B tree.** r8 ran outside an incident, the fault cleared for 3 polls and returned for 288 polls (24 hours): `posts [] pending [] attempted ['r8']`. Say "do not deploy B to the hub without C" as firmly as A's warning.

### NIT

- **N1 (B). A nonce does survive a different reading while unconfirmed. Reproduced.** Sequence: pods A carded, no data, drift with no DaemonSet pod, pods A again; the first button gives `executed`. `repairs.py:527`. It is safe (the reading equals the card) but contradicts A's "never carried over a different digest". Reword, or limit that branch to r3 and r7.
- **N2 (B). Empty sensor list in the incident text. Reproduced:** "Cannot confirm cleared, no data from : r8-38f36ab3". `bin/k3dm-hermes:1129`.
- **N3 (C). `ci` reads only the newest run. Reproduced.** A green run 8 on another branch became newest while run 7's rerun was in progress: `attempted []` and "Cleared: ci". No double run follows. Add it to C's known limits.
- **N4 (C). "Cleared: <sensor>" can name a sensor whose fresh fault is still being debounced.** Reasoning only; the correlator edit covers `pending` only.
- **N5 (C). `_save_state` (`bin/k3dm-hermes:111`) is not atomic and C adds two mid-poll saves.** A kill mid-write yields an empty state, so attempts are lost and the guard can run again. Reasoning only; write to a temp file and rename.
- **N6. Headers.** The parent and all three children still say "rev 4 DRAFT" and "intents not yet approved". C's M4 has ",,". A's `test_hermes.py` edit 3 has `"…— "in event`.
- **N7 (A). "Safe in the repo" depends on where Hermes runs.** It holds only while no Hermes instance runs from the release-branch checkout. Reasoning only.

## Checked and found sound

- **Old, expired, foreign or changed offers:** none ran, including a reading swapped between the poll and the press sample, and cards from base, A and B after an upgrade.
- **12 hour rule:** holds in Slack and CLI across the long Kine histories.
- **Press re-sample:** read-only; it works on a deep copy.
- **Attempts:** end only on a clean healthy reading; unknown, pending and non-matching readings keep them; r4 and r2 are held per action id; migration from base, A and B state is correct.
- **Guard across a resolve:** never ran twice without a resolve between; no manual r5 card beside an automatic run.
- **Notes and cards:** exactly one closing note or "This replaces" per shown offer that ended; nothing stuck after a clean poll; failed posts retried from current state; text cards posted once.
- **Message truth:** "Nothing to approve", "each has its own card", "Still running" and the open-offer list were true every time they were posted.
- **Failed relay delete:** a press left in the relay after a successful run is dropped by the nonce check and does not run again.
- **Rev 3 findings:** the ones I exercised are closed (Astra A1, A2, B1 to B3, C1, C2; Fable C-1 to C-4), except the status gap in S1.

## The list of undecided behaviours

It is correct apart from one item, incomplete by five, and too technical in places.

- **Wrong: item 23.** "30 minutes, 12 hours for the four high-impact repairs" is false. Reproduced: an r6 offer without data closed after 35 minutes. An unconfirmed offer is never renewed, so 12 hours can only shorten it. "Does not consume it" also needs "but the Slack button is used up" (S6).
- **Missing:**
  - S3, the guard outside an incident.
  - At 12 hours the old button stops and a fresh card with a new 12 hours is posted in the same poll, so a standing r6 fault gets a card every 12 hours. The operator's answer was "stop accepting a button"; ask whether re-offering is what was meant.
  - Any refused press other than no-data consumes the offer and a new card follows.
  - r1 and r4 offers exist silently outside an incident and the CLI can approve them.
  - `ci` looks at the newest run only (N3).
- **Hard for a non-specialist:** items 1, 15, 21 and 25 use `compaction_recent`, `closed_offers`, `failed_hosts` and "digest". Items 2 and 22, and 7 and 23, say the same thing twice. Item 26 is printed before 25.

## What I would cut

- The "each has its own card" claim and its bookkeeping. Always saying "use its card or `bin/k3dm-hermes approve <id>`" removes test 22's claim half and mutants D11 and D14.
- `incident_repairs`, which exists only for the attribution in the resolved text.
- The "did not fix it" note, if C must shrink: about 25 lines, one state field, four tests. It is a feature, not part of the bug.
- Items 15, 21 and 25 from the undecided list (move to known limits), and merge 2 with 22 and 7 with 23.

Files are in `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes6`:
- `w/scripts/tests/hermes/test_zz_fuzz.py`
- `w/scripts/tests/hermes/test_zz_probes.py`
- `wt-st-b/scripts/tests/hermes/test_zz_p8.py`
- `tools/apply.py`
- `tools/zz_export.py`
- `export/`
