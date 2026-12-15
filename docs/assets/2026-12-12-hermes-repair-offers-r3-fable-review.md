# Fable review: Hermes repair offers, rev 3

**Reviewer:** Fable, blind, read-only. **Date:** 2026-12-12. **Verdict:** A and B READY WITH FIXES, C NOT READY. As received. Claude reproduced Astra A1, B1 and C2 through the real poll cycle, so Fable's statement that no old or expired button ran a repair does not hold.

# Blind review: Hermes repair offers rev 3 (children A, B, C)

## Verdicts

| Child | Verdict | Why |
|---|---|---|
| A | READY WITH FIXES | One regression in the automatic Kine guard order (reproduced). |
| B | READY WITH FIXES | Inherits A's guard order; a data gap on a non-fault sensor closes and re-cards an offer (reproduced). |
| C | NOT READY | A resolve after any automatic r5 attempt crashes every poll (reproduced). It is a one-line fix, but as written it stops Hermes. |

The core guarantee held in everything I tried: no old, expired, foreign or changed button ran a repair.

## What I ran

- **Build:** local clones of the repo at `e04a6aac` under `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes3/` (`base`, `A`, `B`, `C`). All 24 + 12 + 15 blocks applied with a count-equals-1 check, no mismatch.
- **Suites** (`scripts/tests/hermes` + `test_host_status.py` + `test_cloud_approval.py`, one at a time under `nice -n 15`): base 594 passed, A 621, B 643, C 659, each with 1 failure.
- **The one failure** is `test_r9_requires_stale_values_branch_and_pins_deploy_hub`. It is an artefact of my clone, which had no `origin/deploy/hub` ref; once I added the ref it passed in C. So the counts match the parent's 595 / 622 / 644 / 660.
- **Pre-fix red counts** match the parent: 27 of 27, 22 of 24, 11 of 16.
- **Lint and isolation:** `ruff check` is clean on C, and each new test file passes when run alone.
- **Probes:** my own sequences drive the real `_poll_cycle` through `offer_world.World`; they are in `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes3/probes/`.
- The repo itself is untouched (`git status` is empty).

## Child C

### BLOCKING C-1: resolve after an automatic r5 attempt crashes every poll (reproduced)

- **Where:** C spec line 43, which becomes `bin/k3dm-hermes:343`. The resolve block reuses the name `automatic` for the list from `_automatic_attempts(state)`. Line 350 then evaluates `automatic["outcome"]` on that list.
- **Sequence 1 (guard on):** kine qualifies for r5 and ci is red, so the incident opens and the guard runs. Both go healthy and the incident resolves.
- **Sequence 2 (guard off, state from before the upgrade):** `repair_audit` has a newest r5 entry with `automatic: true`. Any incident (argocd + ci) opens and resolves.
- **Output:**
  ```
  bin/k3dm-hermes:350: TypeError: list indices must be integers or slices, not str
  P1b three polls from the same saved state: ['list indices must be ...', (same), (same)]
  ```
- **Why it loops:** `main` does not save the mutated state on an exception. The next poll loads `incident_active: true` again, resolves again and crashes again. Hermes posts nothing while all sensors are healthy.
- **Test gap:** no C test resolves an incident with a non-empty `automatic_attempts`. Test 8 seeds the list but never resolves.
- **Smallest fix:** use another name (`ended = list(repairs._automatic_attempts(state))`) and add a test that runs sequence 2 to resolve.

### SHOULD C-2: the legacy seed turns a later human r5 attempt into a never-ending one (reproduced)

- **Where:** C spec line 107, `repairs.py:401`. The seed sets `automatic_attempts = ["r5"]` from the newest audit entry even when r5 is not in `repairs_attempted_this_incident`.
- **Sequence:** legacy state as above with an empty attempt list. Kine qualifies alone, a human approves r5, kine goes healthy for 3 polls, then the fault returns.
- **Output:** `attempted ['r5'] automatic ['r5']`, then `fault returned: offered False`. It stays that way until some unrelated incident resolves.
- **Fix:** seed only when `"r5" in state.get("repairs_attempted_this_incident", [])`.

### SHOULD C-3: `attempted_actions` picks up ids from attempts that already ended (reproduced, breaks must_not N1)

- **Where:** C spec line 289, `repairs.py:573`. `approve()` calls `_ran_ids()` when the key's list is empty, so the audit fallback returns every historic human id for that key.
- **Sequence:** run r2 for host A, reachability goes healthy (attempt ends, list empty). Seven days later run r2 for host B, then host A fails with no healthy poll in between.
- **Output:**
  ```
  attempted_actions after running only host B this time: ['r2-69664dcf', 'r2-b565b17c']
  host A now failing, offered: False
  'Hermes repair r2-69664dcf ran at least 15 minutes ago and the fault still holds. ...'
  ```
  The note is false: that run was a week ago and the fault had cleared.
- **Reach today:** low. Production has one r2 host, and CI run ids do not come back.
- **Fix:** compute `earlier = _ran_ids(state, key) if key in attempted else []` before appending the audit entry.

### SHOULD C-4: an r4 attempt ends as soon as the rerun starts (reasoning only)

- `sensors.py:1175-1205`: an in-progress check younger than 1 hour is not bad, so `ci` reports healthy while the rerun is running.
- The attempt therefore ends on the next poll. The same run can be offered again after each failed rerun, and the "did not fix it" note can never fire for r4.
- C's known limit ("a rerun of the same CI run after a failed rerun is held back until the fault clears") describes the opposite. Either correct the text or treat an in-progress rerun as not yet healthy.

### NITs

- C's Contract readers omit the new state key `attempted_actions`.
- C's Files table says resolve resets `unfixed_told`; the code does not, and the Purpose says it should not.

### Fixes checked

With C-1, C-2, C-3 and the A-1 reorder applied in the scratch copy, my probes for all four pass. The three new test files plus `test_repairs.py`, `test_hermes.py` and `test_approvals.py` pass (272 passed, including the probes; the only failure is the B-2 wording probe, which I did not fix). I did not rerun the full suite on the fixed tree. Fixed files are in `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes3/fixed/`.

## Child A

### SHOULD A-1: the automatic guard runs twice around a resolve (reproduced, regression against base)

- **Where:** A spec line 148, `bin/k3dm-hermes:339` in A. The guard now runs before the resolve branch clears `repairs_attempted_this_incident`, so the r5 mark it just set is wiped.
- **Sequence:** guard on. An argocd + ci incident clears; on the poll that resolves it, kine first qualifies for r5.
- **Output:**
  ```
  base: after resolve poll: runs 1 attempted ['r5']; three polls later: runs 1
  A:    after resolve poll: runs 1 attempted [];     three polls later: runs 2
  ```
- **In B** the same poll also posts an r5 card with a live button right after the guard ran, then "Automatic Kine guard: executed" twice. That is review finding B3 coming back.
- **Fix:** keep the guard before `propose` but after the resolve clear. Checked on A: 228 passed in the affected files, and the probe gives 1 run. C needs the same order.
- It needs the exact poll coincidence and the command is idempotent, so I rate it SHOULD; but parent item 11 ("at most once per incident") is false without it.

### SHOULD A-2: A alone must not be deployed to the hub (reproduced)

- **Sequence:** incident card shown, one 45-minute poll gap, press the button.
- **Output:** `that button is no longer valid because the offer was renewed; it is still pending. Use bin/k3dm-hermes list.` No new card in six further polls.
- Base kept that button working. A's Purpose admits there is no replacement card until B, but nothing says "do not `hub-deploy` between A and B". Add that line to the parent.

### NIT

- 17 of A's 27 pre-fix failures are `KeyError: 'nonce'`. They are red because the field does not exist, not because of behaviour. The mutants carry the proof, so this is acceptable.

## Child B

### SHOULD B-1: no data on a sensor the repair reads but that is not its fault sensor closes the offer and re-cards it (reproduced)

- **Where:** B spec line 268, `repairs.py:392`. `fault_state` looks for unknown only in `FAULT_SENSORS`. Affected: `vault_seal` for r7, and `node_pressure` and `data_layer` for r2.
- **Sequence:** r7 carded, then the `vault_seal` read fails every other poll.
- **Output:** 6 polls gave 6 messages, alternating:
  ```
  'Hermes repair offer closed: r7-8d401b43 (...): the readings changed and it no longer qualifies; nothing was run.'
  'Hermes repair offered, no incident open: r7-8d401b43 (...)'  (new button)
  ```
  A one-poll webhook blip (`data_layer` unknown) does the same to r2.
- This contradicts the operator's answer "no data means cannot confirm cleared; the offer stays without buttons".
- **Fix:** test unknown over `REPAIRS[key]["reads"]` and keep "cleared" on the fault sensors. Checked: 0 messages in the same sequence. One A test then needs its expectation widened: `test_r2_needs_a_healthy_data_layer_to_be_offered_and_to_run` gets "refused: precondition no longer holds" instead of "dropped". Nothing runs either way.
- If you keep the current behaviour, add it to the undecided list.

### NIT B-2: the resolved message claims a card that does not exist (reproduced)

- **Where:** B spec line 138, `bin/k3dm-hermes:1109`.
- **Sequence:** an argocd + ci(failure) incident; on the resolving poll ci becomes `timed_out`.
- **Output:** `...resolved (argocd + ci). ... Open repair offers (each has its own card; or bin/k3dm-hermes approve <id>): r4-9acfddad`, with 0 cards ever posted and `carded` empty.
- B's test for "not first at resolve" only covers after the resolve, not the resolve poll itself.
- **Fix:** say "has its own card" only for offers whose nonce is in `carded` or `texted`.

### NIT B-3: Deny leaves an open offer with no button anywhere (reasoning only)

- `workers/slack-relay/index.js:307` replaces the card with "denied — dismissed; Hermes may propose it again".
- Hermes still has `carded == nonce`, so it never re-cards until the reading, revision or age changes.
- Change the relay text or list it as undecided.

### NIT B-4: r3 may re-card on every poll (reasoning only)

- `failed_hosts` is in r3's digest, but r3's command does not depend on it. Under an edge-down verdict the failing set can vary from poll to poll.
- The field-stability table says the set is stable; that is asserted, not shown.

## Parent: undecided-behaviours list

**Incorrect as written**
- Item 11 (guard at most once per incident): false until A-1 and C-1 are fixed.
- Item 16: the resolved message also lists r1/r4 offers that have no card (B-2).
- Item 8: a debounced reading reports `healthy` (`sensors.py:423-426`). It is safe only because the counter resets on a real good reading; the text should say so.

**Missing**
- The CLI approve line is not bound to the snapshot (reproduced): the line printed on the pods-A card gave `executed` against pods B.
- The CLI skips the 12-hour limit for up to 30 minutes (reproduced): an r9 offer aged 12:00:00 gave `executed`.
- A data gap on a non-fault read sensor closes and re-cards (B-1).
- An r4 attempt ends when the rerun starts (C-4).
- Deny leaves no button (B-3).
- A Hermes revision change, meaning every `hub-deploy`, re-cards every open offer.
- A alone loses incident buttons after a gap (A-2).

## Checked and found sound

- **Stale buttons:** a stale nonce never ran after a pod change, a 45-minute gap, a 12-hour replacement, or on pre-upgrade state with `incident_nonce`. Each got the correct note.
- **40-hour case on C:** one card when r8 is alone, the incident and resolved messages list r8 with no "Nothing to approve", 20 quiet polls follow, and the first button still executes.
- **Failed posts:** retried from current state with no duplicate card, including two total failures, an escalation during the outage, and an unsent resolved message overtaken by a new incident.
- **Closing notes:** once only, and none for an offer never shown.
- **Unconfirmed offers:** carry no button; a press is refused by the precondition; the lapse note comes once.
- **No-drain mode:** texted once.
- **Re-sample:** opens and resolves nothing.
- **Other readers:** nothing else reads `pending_repairs`, `incident_nonce` or `event["proposals"]`.
- **Changed existing tests:** they lose only the per-key one-attempt rule and the removed resolved wording, both stated in the specs.

## Would cut

- The audit-list fallback inside `approve()` (keep it only for the legacy read in `_attempted`); this removes C-3.
- The legacy seed unless r5 is currently attempted; this removes C-2.
- "each has its own card" in the incident text.
- The unreachable `not proposal.get("nonce")` guard is harmless; keeping it is fine.
- Noise has no floor: a flapping sensor gave 12 messages in 12 polls. It is a listed known limit; a per-key minimum interval would be a later change, not this one.
