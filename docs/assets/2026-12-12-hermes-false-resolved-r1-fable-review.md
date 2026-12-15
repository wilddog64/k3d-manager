# Blind review — Hermes false-resolved fix spec rev 1

**Verdict: READY WITH FIXES.** The spec's blocks apply cleanly and do what the design decisions say. No BLOCKING findings; 8 SHOULD, of which S1 is the one I would not dispatch without.

Reviewed at `d942aa5f`. The repo HEAD moved to `b23246f6` during the review; none of the reviewed files changed. I made no repo edits, commits or network calls, read no Keychain item and did not touch the hub, clusters or Slack.

Prototype: local clones under `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes-review/` (`post`, `pre`, `mut`). One environment note: a clone lacks `refs/remotes/origin/deploy/hub`, so the existing `test_r9_requires_stale_values_branch_and_pins_deploy_hub` failed until I created that ref in the scratch clones.

## What I ran

| Run | Result |
|---|---|
| All 15 replace blocks | each old block matched exactly once |
| Hermes suite, post-fix | `504 passed`, `Hermes hermetic guard hits: 0` |
| New file alone, post-fix | `12 passed` |
| Hermes suite, pre-fix plus only a `_post_event` helper | `12 failed, 492 passed` |
| `ruff check` (0.15.8) on touched Python | `All checks passed!` |
| Mutants M1-M16, full suite each, copy restored | red sets match the spec table |

Mutant notes:
- **M1:** my version also disabled the unconfirmed branch, so test 5 went red as well as 1, 2, 3, 4, 6, 9.
- **M16:** run against the full suite it also turns five existing `test_repairs.py` r7 tests red; the spec ran it on the new file only.
- **M6:** shows `1 error` beside the two failures. I did not trace it; my guess is the real cycle running in `test_drain_stale_nonce_drops_and_deletes`, which does not stub `_run_cycle`.

Why each new test is red on pre-fix code:
- **Tests 1, 2, 3, 7, 8, 9:** `TypeError: 'NoneType' object is not subscriptable` on the first standalone poll.
- **Test 10:** `KeyError: 'nonce'`.
- **Test 6:** `AttributeError ... STANDALONE`.
- **Tests 4, 5, 11, 12:** red on their real assertions.

## Findings

### SHOULD

**S1. A repair outside the standalone list can lose its Slack button mid-incident with no new card.** This is a regression from today.
- Cause: `approve()` pops the entry on every refusal (`repairs.py:392`). The next `propose()` mints a new nonce with `announced` false, and only `STANDALONE` keys get a card.
- Reproduction (incident on argocd + ci, r4 on the card, one `unknown` ci reading at the press):
  ```
  post: press during a one-reading ci blip: refused: precondition no longer holds
        events after blip: [None, None] pending: ['r4-9acfddad'] posts: 1
        same button pressed again: dropped: stale or unknown approval
  pre:  same button pressed again: executed
  ```
- The drop posts nothing to Slack, while the relay has already answered "approved — applying on the next Hermes poll" (`index.js:303`).
- Same end state by three other routes:
  - The incident card post fails.
  - A mid-incident fault gap longer than 30 minutes, then the fault returns (by code reading, not run).
  - Upgrade during an active incident. Output: `r4 announced: False old incident-nonce r4 button: dropped`. This makes Known limits bullet 5 true only for r2 and r8.
- Fix: in edit 3 of Change 4, make `fresh` include unannounced proposals when `state.get("incident_active")`, not only `STANDALONE` keys. Reword N7 to "with no incident open" and drop Known limits bullet 3.
- If the operator prefers not to widen what is posted mid-incident: record it as a known limit, and have the drain post one line when it drops a press on a pending action ("button no longer valid, see `bin/k3dm-hermes list`").

**S2. The repair card says "no incident open" during an incident.**
- Reproduction (incident card post fails, next poll):
  ```
  incident_active: True poll2: repair | Hermes repair available, no incident open: r8-38f36ab3 ...
  ```
- Also reached when a standalone repair's precondition turns true mid-incident without a new sensor joining.
- Fix: in `_repair_event`, emit that phrase only when `state["incident_active"]` is false (pass `state` in).

**S3. An unconfirmed repair ends in two misleading ways.**
- Fault returns within 30 minutes: the entry is silently renewed with `announced` true, so nothing is posted. Output: `events [None, None, None, None] new posts: 0`. The last thing the operator read was "Cannot confirm cleared … Not renewed and not offered again … expires at 01:15Z", yet the old buttons work again.
- Sensor still has no data after 30 minutes: the closing note reads `Its condition no longer holds on the latest readings (or the offer lapsed); nothing was run.` That is close to calling no-data cleared, which N2 forbids.
- Fix:
  - At resolve, set `announced = False` on unconfirmed entries so a returning standalone fault gets a card.
  - In `_repair_event`, give `result["expired"]` its own sentence: "offer lapsed; <sensor> has had no data, not confirmed cleared".
  - Reword the unconfirmed line to "not renewed while its sensor has no data".

**S4. Lapse and expiry behaviour is untested, although N4 claims it.** Three of my mutants survive the new file plus `test_approvals`, `test_repairs` and `test_hermes` (200 passed each):
- Drop `or _expired(earlier)` in `propose()`. A lapsed offer then keeps its nonce, so after a gap of more than 30 minutes the old button executes.
- Check `_expired` before `holds` in `reconcile`.
- Leave `result["expired"]` out of `closed`.

The shipped behaviour is right:
```
after 45 min gap: Hermes repair available ... nonce rotated: True
old button: dropped: stale or unknown approval
```
- Fix: add a test 13 that advances `repairs._utc_now` by 45 minutes and asserts a new card, a new nonce and the old button dropped. Add an expired-unconfirmed closing assertion. Add `expires_at` unchanged to test 5, since "renewed" in N2 is not asserted anywhere.

**S5. A pending entry whose command changed is kept indefinitely, and can produce a broken resolved text.**
- Cause: `reconcile` judges by key, not action id, and checks `holds` before `_expired`.
- Reproduction (r4, run id 7 then 8, current one approved and failed, argocd clears):
  ```
  pending after run id change: ['r4-9acfddad', 'r4-ecece61b']
  resolved text: Hermes incident resolved at 00:45Z after repair r4. Withdrawn: . Still degraded: ci (nothing is offered for it). Nothing to approve; old buttons are refused.
  2h later pending: {'r4-9acfddad': '2026-12-13T01:15:46Z'}   (expired, still kept)
  ```
- Not reachable for r2 or r8, whose action ids are constant. It is reachable for r4 and r10, so "a yes only adds a key" is not accurate for those two: each new run id or job set is also a new card.
- Fix:
  - In `propose()`, after building a proposal, pop other pending entries with the same `key` and a different `action_id`.
  - In `_run_cycle`, gate the text rewrite on `result["withdrawn"] or proposals or result["unconfirmed"]`, using `proposals` rather than `result["kept"]`.

**S6. N5 is red on pre-fix code for the wrong reason.**
- Tests 7 and 8 die on the first line (no standalone card), not on a re-offer. The spec admits this only for tests 6 and 12.
- Opening test 7 at the incident instead is red on pre-fix for the real reason and green post-fix:
  ```
  pre:  AssertionError: re-offered after resolve: r8-38f36ab3
  post: 1 passed
  ```
- Fix: start test 7 from the incident card, or add that variant (kept at `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes-review/test_n5.py`).

**S7. "Fault cleared" means "precondition false with all sensors reporting", not "sensor healthy".**
- Reproduction (r4 failed, ci stays degraded but conclusion becomes `failure`, then `timed_out` again):
  ```
  ci still degraded (conclusion=failure): attempted = []
  ci timed_out again, never healthy: pending = ['r4-9acfddad']
  ```
- The same applies to r7 when Vault seals, and r2 when node pressure degrades. Every re-offer still needs a press, so this is a wording problem.
- Fix: say this in decision 4, policy question 6 and M5 ("while its condition holds or cannot be read").

**S8. Each flap of a standalone repair posts two messages.**
- Output: `4 flaps -> 8 posts`. Recovery needs one clean reading (`sensors.py:395-398`). Known limits mentions the re-offer but not the closing note.
- This matters more once a text message hangs off `_mark_announced`.
- Fix: state it in Known limits; see policy question 6.

### NIT

- **Lost closing note:** if its post fails, the entries are already popped and it is never retried (`next polls: [None, None] pending: {}`). The same happens if the opt-in Kine guard creates an event in that cycle. Accept and list as a limit.
- **Lost "after repair" line:** the resolved card drops "after repair <ids>" whenever anything is kept or unconfirmed. Append a line when `attempted` is non-empty.
- **Nonce comparison:** `item["nonce"] != proposal.get("nonce")` is `None != None` for a legacy entry if an item ever arrives without a nonce. Only `fetch_approvals`' shape filter (`approvals.py:43`) prevents it. Add `not proposal.get("nonce") or`.
- **Stale-nonce test:** `test_drain_stale_nonce_drops_and_deletes` now passes because the proposal has no nonce. Give its proposal `"nonce": "ffffffffffffffff"` so it tests a real mismatch.
- **Git dependency:** the new tests' `executed` assertions rely on a real `git rev-parse HEAD`. Stub `repairs._git_revision` in `World`.
- **E3:** lists M3 but its intent describes no button press. Drop M3 from E3.
- **Stale wording:** `docs/guides/hermes.md:84` ("one-attempt-per-incident"), `:150`, the `approvals.py` docstring, and the refusal string "already attempted this incident".

### What I would cut

- `no_data` on the resolved event: nothing reads it.
- The drain-executes-then-re-inject middle of test 10: poll straight after the consumed resolve instead.
- The unused return value of `_mark_announced`, until the text message exists.

## Policy questions

| # | Stated facts | My opinion |
|---|---|---|
| 1 (r1 alone) | Correct: `repairs.py:108`, `pager.py:66-73` pages "webhook DOWN … Try: make restart-webhook" at 2 polls. | No, agree. |
| 2 (r4 alone) | Correct: `ci` is degraded on the second red reading (`sensors.py:1113`, count > 1). | No, agree. S5 adds a reason: a new card per run id. |
| 3 (r3, r7 alone) | Code facts correct: r3 fires on about the fourth bad reading; r7 conditions are as stated. The uplink claim is not checkable from code. | r3 yes. r7 not yet: it writes Vault and Keychain-backed material, and the post-unseal lag would give a card plus a closing note per unseal. Revisit after r2 and r8 have run live. |
| 4 (r5, r6, r9, r10 alone) | Mostly correct; the 2026-09-11 claim rests only on the comment at `repairs.py:286`. Omitted: a nonce now lives as long as the proposal, so a days-old card can approve against newer evidence, and for r9 a newer deploy/hub commit, because `propose()` re-pins every poll. | r10 only after S5. r5, r6, r9 only with a maximum offer age that forces a new card, or stay incident-only for now. |
| 5 (no-data at resolve) | Correct. | Keep, with the S3 fixes. |
| 6 (when an attempt ends) | "Needs the sensor's own debounce to degrade again" holds only when the sensor went healthy; see S7. | Shipped rule is acceptable once worded honestly. Two clear readings would also reduce S8, at the cost of one more state field. |
| 7 (buttons after nonce change) | Correct. After an escalation the first card's button is `dropped` on pre-fix and `executed` post-fix. | Accept both for reversible repairs. For the irreversible ones, see question 4. |

Intents: E1 and E2 are honest. E1's "before the fix the repair is withdrawn" is shown by test 4, not by the replay in test 3. E3 overclaims M3.

## Checked and found fine

- **Buttons that should be dead:** a withdrawn repair's button, a re-created repair's old nonce, another proposal's nonce, the incident nonce and a legacy entry with no nonce are all dropped.
- **`approve()` checks:** untouched, and every drained press still passes through them.
- **Relay:** needs no change. It checks shape only (`index.js:4-5`, `:258-262`) and its 3600 s KV expiry exceeds the 30-minute proposal lifetime.
- **Cards:** one card per standalone repair, a failed post is retried, and no second card when an incident opens. Resolved text with kept, withdrawn and unconfirmed repairs together reads correctly.
- **r7:** never offered with Vault sealed, unknown or pod-less.
- **Re-sample:** withdraws nothing (M13).
- **The two changed existing tests:** lose no guarantee.
- **Hermetic guard:** covers the new module (matched by file path).
- **Citations:** every file:line I spot-checked in the design decisions and Contract readers is correct. Poll interval is 300 s (`com.k3d-manager.hermes.plist.tmpl:32-33`).

Adversarial scripts are `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes-review/test_adv.py` and `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes-review/mutants.py`, with output in `/private/tmp/claude-501/s/637390814052/scratchpad/fable-hermes-review/mutants.out`.
