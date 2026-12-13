# Hermes says "resolved" and withdraws a repair while the fault is still there

**Status:** OPEN — fix spec rev 2 DRAFT, 2026-12-12 (Claude); two blind reviews folded in; split into two child specs (A and B) after the size rule; proven offline on a prototype (10 + 29 new test cases, 13 + 29 mutants); operator answers recorded; evidence intents not yet approved
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.0 (operator, 2026-12-12)
**Branch:** `k3d-manager-v1.50.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`, two ordered dispatches
**Risk:** medium (changes what Hermes posts and which buttons stay valid; executes nothing new: every manual repair still needs a human press and passes the same `approve()` checks, now against the proposal that was shown; the opt-in automatic Kine guard, r5, is the one repair that can run without a press and keeps its own rule)
**Waiting on:** dispatch — since 2026-12-12 (child A first; child B after A lands)
**Prior art:** `docs/bugs/2026-11-18-hermes-resolve-during-approval-resample-skips-withdraw.md`, `docs/bugs/2026-11-08-hermes-resolved-message-names-no-sensors.md` (grep on "withdraw") — same area, different cause from their titles, not read in full; `make find-similar-docs` not run

## What happened

Reported by the operator 2026-12-12 ("there are two requests that I missed"). Read from the hub's Hermes log and state, read-only.

Two node-exporter pods kept a stale node address after the hub nodes came back. The `hostnet_drift` sensor was `degraded` with
the same 2 pods in every reading from 2026-12-10 20:09Z to 2026-12-12 about 12:02Z, 40 hours. Slack said:

| UTC | Slack | `hostnet_drift` | `ci` |
|---|---|---|---|
| 12-10 20:09 | nothing | degraded, 2 pods | healthy |
| 12-11 19:28 | incident, repair r8 offered | degraded, 2 pods | went red |
| 12-11 20:41 | "resolved ... without a repair. Withdrawn: r8 ... Nothing to approve" | **still degraded, 2 pods** | went green |
| 12-12 04:19 | incident, r8 offered | degraded, 2 pods | went red |
| 12-12 04:46 | "resolved ... Withdrawn: r8" | **still degraded, 2 pods** | went green |
| 12-12 05:01 | incident, r8 offered | degraded, 2 pods | went red |
| 12-12 12:01 | r8 approved and executed (rc 0), pods recreated 12:02 | healthy from 12:12 | red |

## Cause (code read at `2e2fe79e`)

- An incident needs two different degraded sensors (`scripts/lib/hermes/correlator.py`, `active = len(contributors) >= 2`). The drift alone
  opened nothing, so the repair was first offered 23 hours late, when an unrelated CI failure supplied the second sensor.
- When CI turned green, one sensor was left, so the incident "resolved". `bin/k3dm-hermes:280-290` then clears every pending repair and replaces
  the correlator's text, which would have said `Still degraded: hostnet_drift`, with "Nothing to approve".
- The two-sensor rule itself is documented (`docs/guides/hermes.md`, Correlation and reporting). A false "resolved" is not.

## Fix options (for triage)

1. On resolve, withdraw only repairs whose own condition no longer holds; keep the others open, and name in the message what is still degraded.
2. Offer an allowlisted repair as soon as its own sensor has been degraded past its debounce, without waiting for a second, unrelated sensor. This changes the documented
   two-sensor rule for repairs only; ordinary single-sensor problems stay silent.

## Operator decision (2026-12-12)

Claude asked: "Do you want me to write the fix spec for this Hermes bug with both changes, include it in v1.50.0, get it reviewed by Fable
and Astra, and send you the intents?" Operator: "approved. for such approval happen can we delivere a text message to me?"

This approves writing the spec with both fix options. It does not approve the evidence intents or a dispatch. The text message is a new
request; its policy choices (route, night hours, reminders) are asked before that part is specified.

## Operator answers (2026-12-12), recorded

Claude sent a table of the ten repairs (what each does, what its fault looks like, what a card on its own would add) and three choices. The operator replied "yes" to the table and the three choices. What that settles:

- **Offered alone:** r2, r3, r5, r6, r7, r8, r9, r10. **Not alone:** r1, r4.
- **No data means "cannot confirm cleared":** the repair is kept, without buttons.
- **A new attempt is allowed once the fault has cleared and returned.**
- **The buttons of a still-open repair keep working.**
- `STANDALONE` ships with exactly those eight keys. Each has a test using its real precondition (parametrised); r1 and r4 have one negative control each.

Also told or ruled by the operator or the coordinating session after the blind reviews (these are rulings, not new questions):

- An offer's nonce stays valid only while the action id, `hermes_revision` and `deploy_hub_revision` are unchanged. For r5, r6, r9 and r10 it also ends when the offer is 12 hours old; a fresh card with a new nonce follows. The relay and its expiry are unchanged. (Child A, with the card in child B.)
- After a failed or ineffective repair the fault stays and nothing is offered; one message, once, says the repair ran, the fault is still there, and it will not be offered again until it clears. (Child B.)
- The relay is not changed; one message per repair when there is more than one. (Child B.)

## Map of the two children

The first rev was one spec of about 20 new tests plus the review fixes; with the fixes it would be 31 test functions across approvals, posting, resolve and notes, too much for one Luna run. Split in the order they must land:

| | Child A: `docs/plans/v1.50.0-hermes-repair-offers-child-a-approval-binding-and-lifetime.md` | Child B: `docs/plans/v1.50.0-hermes-repair-offers-child-b-resolve-and-offer-behaviour.md` |
|---|---|---|
| What | the approval is bound to the proposal that was shown (expiry, revision, digest checks work again); a nonce per proposal with a bounded lifetime; r2 needs a healthy data layer | resolve and offer behaviour: withdraw only what cleared, honest "cannot confirm", eight repairs offered alone, cards during incidents, closing notes, ineffective-repair note, retries |
| New tests | 10 | 21 functions (29 cases) |
| Existing tests changed | 3 in `test_approvals.py` (stub signature, nonce, a hermetic stale-nonce test) | 1 in `test_hermes.py` (`test_resolved_lists_withdrawn_and_clears`: stub returns `[]` instead of raising) |
| Landable alone and safe | yes: nothing about what Hermes posts changes; a renewed nonce shows only a note after a stale press | needs A (per-proposal nonce and `first_offered_at`) |
| Fixes also | `docs/bugs/2026-11-18-hermes-approve-repropose-voids-digest-and-expiry-checks.md` | the original bug |

Each child inlines everything its worker needs (design, exact blocks, test file, mutants, acceptance). This doc keeps the evidence, the answers and the map.

## Review findings and dispositions (blind reviews of rev 1: Fable READY WITH FIXES, Astra NOT READY)

The reviews are `docs/assets/2026-12-12-hermes-false-resolved-r1-fable-review.md` and `docs/assets/2026-12-12-hermes-false-resolved-r1-astra-review.md`.

| Finding | Disposition |
|---|---|
| Astra B1: the re-sample before `approve()` replaces the proposal, so expiry, revision and digest checks are void (also the 2026-11-18 bug) | accepted, confirmed on the base, reproduced red first; child A: `repairs.bind`, `_approve_bound`, `approve(bound=)`; tests 1 to 4 through the real drain and CLI (expired, changed records, changed revision each refused; control executes) |
| Astra B2 / Fable S5: cleared and superseded proposals keep buttons during an incident | accepted; child B: `reconcile` and `retire_superseded` on every normal poll, closing note via the outbox; re-samples withdraw nothing (tests 14, 18) |
| Astra B3: r2 with the data layer unknown | accepted; child A: r2 needs `healthy`; no existing test or doc allowed unknown, so nothing is reported as a conflict (test 8) |
| Astra B4: automatic r5 reset changes policy; wording that every repair needs a press | accepted; child B keeps r5's once-per-incident tracking in `automatic_attempts`; wording corrected here, in the Risk line, in the guide and in the `approvals.py` docstring (test 12) |
| Astra B5 / Fable S1, S2: failed notification lost; a non-standalone repair loses its button; "no incident open" wording during an incident | accepted; child B: card for any unannounced repair during an incident, worded from the incident, notes kept in a bounded outbox, a failed resolved card keeps its buttons (tests 13, 15, 16) |
| Astra B6: the stale-nonce test left M6 non-hermetic | accepted; child A changes it (real different nonce, `_run_cycle` raises); the third existing test changed in A |
| Astra SHOULD: relay replaces the whole message on a press | accepted; the relay is not changed; one message per repair, each marked announced by its own post (test 3, mutant B18) |
| Astra SHOULD: newly eligible repair at resolve | accepted; `propose` runs at resolve (test 17) |
| Astra SHOULD: contradictory missing-data text | accepted; the `No data:` clause is merged (test 7, mutant B21) |
| Astra SHOULD: upgrade behaviour overstated | accepted; stated honestly in child B decision 10 and tested (test 20): old buttons are dropped with a note |
| Astra SHOULD: pre-fix evidence overstated | accepted; each child says which tests are red for the right reason and which only because a name or state key is missing |
| Fable S3: lapsed no-data offer wording, returning fault after "cannot confirm" | accepted; own wording (test 8), unconfirmed entries are re-armed so a returning fault gets a card (test 7) |
| Fable S4: lapse and expiry untested | accepted; tests 8 (lapse) and child A tests 1, 4 (expiry) |
| Fable S6: N5 red for the wrong reason | accepted; test 10 starts at an incident |
| Fable S7: "cleared" overstated | accepted; "cleared" means the condition is false with every sensor reporting; the text says "no longer holds on the latest readings; nothing was run" |
| Fable S8: a flap gives two messages | accepted as a known limit |
| Fable nits: nonce `None` guard, git stub, E3 proves only what its intent says, stale wording | accepted; guard and mutant A10, `_git_revision` stubbed in both harnesses, E5 intent narrowed, guide and docstring wording |
| Fable cuts: `incident_nonce` fallback, unused `no_data` | `incident_nonce` and `event["nonce"]` removed with no fallback; `no_data` and `still_degraded` do not exist on the correlator's resolved event (rev 1 assumed them), so they are not used: `_resolved_text` reads the degraded sensors from the readings and merges the `No data:` clause by parsing the event text; `interactive_blocks` keeps its `nonce` argument for its two other callers |
| Coordinator: keep one named place for the later text message | `_mark_announced` returns each repair shown with `first_offer` (true the first time, false for a re-post after a new nonce), tested (test 21) |
| Coordinator: offer lifetime and rotation | child A (nonce rules, 12 hours) and child B (card re-post) |

## Evidence

Prototype (not in the repo): `/private/tmp/claude-501/s/637390814052/scratchpad/hermes-v2/`, a git copy of `efdb36ed` with tags `base`, `childA`, `childB`. The blocks in the two children are generated from the tag diffs.

- Existing suite on the base: 492 passed. After child A: 502 passed (10 new). After child B: 531 passed (29 new cases). `ruff check bin/k3dm-hermes scripts/lib/hermes scripts/tests/hermes` clean at each tag; `scripts/tests/bin/test_cloud_approval.py` (a caller of `interactive_blocks`) 36 passed.
- Blocks tested on a fresh copy of the base, applied exactly as the docs print them (child A on the base, child B on top of A): A edits 20 538 passed in 28.03s | ruff: All checks passed!; A tree differs from tag: no; B edits 14 567 passed in 28.99s | ruff: All checks passed!; B tree differs from tag: no
- Pre-fix runs and mutants: in each child. Every mutant was applied with a count-equals-1 check and the whole `scripts/tests/hermes` suite was run; the tables list the red tests as observed.
- Not run: `make test-pytest`, `make lint-python` as a whole, any live check.

## Existing tests changed (4 in total)

Child A: `test_approvals.py::test_drain_stale_nonce_drops_and_deletes`, `::test_drain_happy_path_approves_deletes_and_posts`, `::test_drain_posts_refusal_reason`. Child B: `test_hermes.py::test_resolved_lists_withdrawn_and_clears`. `test_resolved_keeps_pending_on_approval_resample` (the deliberate behaviour) is unchanged and pinned.

## Policy questions

Asked of the operator before the spec was finished (`docs/process/rules.md`, Policy questions); the answers above settle the seven rev 1 questions:

1. r1 alone: no. 2. r4 alone: no. 3. r3 and r7 alone: yes. 4. r5, r6, r9, r10 alone: yes. 5. no data at resolve: keep without buttons. 6. a new attempt once the fault has cleared and returned: yes. 7. buttons of a still-open repair keep working: yes. (The operator's recorded reply was "yes" to Claude's table and three choices; the table's recommendations were the answers above.)

New, from rev 2, shipped with the recommendation and listed in child B (a different answer changes one constant or message): closing notes during an incident; the 15 minutes before "did not fix it" is said; two repairs get two messages.

The text message to the operator when an approval is needed (the operator's "can we deliver a text message") is still not specified: its route, night hours and reminders are policy questions to ask before that part is written. `_mark_announced` is its place.

## Acceptance

Each child carries its own `## Acceptance` with plain-language intents; neither is approved yet (no "Intent approved" line is written). The bug is `LANDED` when both children have landed, and `LIVE-VERIFIED` after child B's live evidence (E5) is seen on the hub.

## Known limits

- Not proven: behaviour on the real hub, the look of the cards in Slack (blocks come from the unchanged `interactive_blocks`), the relay (unchanged, not run).
- Child A alone does not re-post a card when a nonce is renewed; only a note after a stale press. Child B adds the card.
- A fault that flaps is offered again each time: two messages per flap.
- The resolved note is still not posted when the resolve is consumed by an approval re-sample (child B sweeps the stale entries on the next poll; the missed note is P3, unchanged root cause).
- A fallback plain-text post of a card counts as shown but has no buttons (as today).
