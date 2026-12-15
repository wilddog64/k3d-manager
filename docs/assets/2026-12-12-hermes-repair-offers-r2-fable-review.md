# Fable review: Hermes repair offers, children A and B, rev 2

**Reviewer:** Fable (Claude subagent, read-only). **Date:** 2026-12-12. Saved as received. Claude reran its sequences: A-1 (old button runs after the pods changed) and the 12 child B sequences reproduce.

```text
REVIEW: Hermes repair offers, fix spec rev 2 (children A and B), blind, read-only
Reviewer: Fable. Base: git archive of b26a4694 into a scratch directory with a scratch HOME. Nothing in the repo was edited, staged or committed. I did not read memory-bank/ or any other reviewer's output for this revision (an untracked rev-2 review file from another reviewer exists in docs/assets; not opened).

VERDICTS
- Child A: READY WITH FIXES. The code blocks are sound and fail closed. One acceptance statement and its intent are false on the production path (A-1) and must be reworded or the rule changed before the intents are approved.
- Child B: READY WITH FIXES. One finding (B-1) contradicts a recorded operator answer and produces a false note. It needs a one-line change or an operator ruling before dispatch. The rest are SHOULD or NIT.

WHAT I RAN (real output)
1. Blocks applied exactly as printed by a count-equals-1 applier: child A on the base "edits 20 failed 0"; child B on top of A "edits 14 failed 0". No block failed to apply.
2. Hermes suite (python3 -m pytest -q scripts/tests/hermes), scratch copies made git repos so repairs._git_revision resolves:
   - base: 1 failed, 518 passed in 87.11s
   - A: 1 failed, 528 passed in 89.79s (10 new)
   - A+B: 1 failed, 557 passed in 91.80s (29 new cases)
   The single failure in all three is test_docs_drift::test_parsers_agree_on_real_covered_docs (FileNotFoundError on docs/architecture/webhook-server.md), an artifact of my partial archive (docs/architecture not copied), not of the specs. ruff check on bin/k3dm-hermes, scripts/lib/hermes, scripts/tests/hermes with the repo ruff.toml: "All checks passed!" at base, A and A+B.
3. Pre-fix: A's new file on the base with HERMES_TEST_PREFIX=1: "10 failed". B's new file on A: "29 failed". This matches both specs, including their admission that many are red only because a name or key is missing.
4. Spec mutants, each count 1, run against the new test files plus test_approvals, test_repairs, test_hermes (not the whole suite): A1 (5 red), A2, A3, A5, A7, A10 (1 red each), A9 (5 red), A13 (1 red), B1 (20 red), B2 (4), B8, B9, B15, B19 (1 each), B13 (2), B25 (2: recommended_line_on_text_card, resolved_keeps_pending_on_approval_resample). Red sets equal the spec tables for every mutant sampled.
5. Three mutants of my own, whole suite: see A-4 and B-5.
6. Fifteen sequences of my own through the real _poll_cycle (which runs the real _run_cycle, posting, outbox flush and _drain_approvals, with sensors, Slack posts, the relay fetch/delete, git revision, clock and the post-drain publishers stubbed). Hermetic guard hits: 0 in every run. Results are quoted in the findings.

REV 1 FINDINGS MARKED ACCEPTED: CLOSED OR NOT
- Astra B1 (re-sample voids expiry, revision, digest): closed for expiry and revision, and for the CLI. Only partly closed for the digest on the Slack path: see A-1.
- Astra B2 / Fable S5 (cleared and superseded keep buttons mid-incident): closed (ran mutants B13, B12 table entry not sampled; my RB7 shows retirement works but is silent, see B-3).
- Astra B3 (r2 with data layer unknown): closed.
- Astra B4 (automatic r5): closed for state written after the upgrade; not for state from before it (B-6).
- Astra B5 / Fable S1, S2 (lost notification, non-standalone button, wording): closed during an incident; a non-standalone repair kept after resolve still loses its button with no card (B-2).
- Astra B6 (hermetic stale-nonce test): closed.
- One message per repair, propose at resolve, merged No-data text, upgrade wording, pre-fix honesty, Fable S3, S4, S6, S7, S8, nits, cuts: closed as described. incident_nonce and event["nonce"] are gone with no fallback.
- Fable S3 "lapsed no-data wording": the wording exists, but the lapse after a resolve says nothing at all (B-4).

CHILD A FINDINGS

A-1 BLOCKING (text or rule; code can stay). "Readings changed since the offer is refused" is false for a Slack button on the production path.
Evidence: bin/k3dm-hermes:1022 runs the normal _run_cycle and bin/k3dm-hermes:1039 runs the drain afterwards, in the same poll. propose() in that first sampling rewrites the pending entry's records_digest while carrying the nonce (child A spec, repairs.py edit 5 and 6: the nonce is dropped only for expiry, 12 hours, revision or deploy ref). The bound copy is therefore taken from an entry rebuilt seconds earlier from the current readings. Run through _poll_cycle on A and on A+B: a card is shown for drift on pod a; readings change to pod b; the press arrives; output
"RA1 approvals: [{'action_id': 'r8-38f36ab3', 'outcome': 'executed'}] runs: [['bin/k3dm-hostnet-drift', '--fix']] digest changed: True" and, on A+B, "RB1 ... 'outcome': 'executed' ... card text had 'pod a': True".
So Acceptance M1 (child A spec line 1044), the E1 intent (line 1064: "the readings changed since the offer ... After the fix it is refused"), the guide sentence and the CHANGELOG line overstate. The spec's test 2 (line 621) passes only because it presses without the normal poll that always precedes the drain. Expiry and revision are genuinely enforced on this path, but by the nonce rotating, not by approve().
What is true: the digest check now covers the CLI (state on disk is up to one poll old) and the seconds between the poll's sampling and the re-sample.
Fix, pick one: (a) keep the ruling (nonce valid while action id and revisions are unchanged) and reword M1, the E1 intent, the guide and CHANGELOG to "the readings changed between the last poll and the approval; for a Slack button the offer follows the latest readings of the same repair and command"; or (b) also start a new nonce in propose() when the earlier entry's records_digest differs, which makes the claim true and, with child B, re-posts the card (this is a policy choice for the operator, and it would re-card r8 whenever the set of drifted pods changes). Either way add one test that presses through _poll_cycle.

A-2 SHOULD. Child A alone: any gap of more than 30 minutes between polls (laptop asleep) kills every button, with no new card.
Run through _poll_cycle, incident card shown, 40 minute gap, press: on the base the press executes (test passed asserting "executed"); on A the press is "dropped" and three further polls post no card ("RA2 later events: [None, None, None] cards: 0"). Same for state from before the upgrade inside an open incident: "RA3 ... 'dropped: stale or unknown approval' new cards: 0" plus the "no longer valid" note. This is fail-closed and is the intended expiry behaviour, but Known limits (line 1091) names only a revision change and the 12 hour limit, and the parent's "landable alone and safe: a renewed nonce shows only a note after a stale press" understates it: after a sleep, an open incident has no working button until an escalation. Fix: add the poll-gap and upgrade cases to Known limits and the parent map, and dispatch B directly after A lands rather than leaving A alone on the hub.

A-3 NIT. Mutant A13 is mislabelled. Its old text matches bin/k3dm-hermes:1199 after A, which is the CLI approve in main(), not the drain (the drain call at :344 is followed by delete_approval). The table row (line 843) says "the drain calls approve() on the re-sampled entry". My own mutant of the drain line goes red on tests 1, 2 and 3 ("4 failed, 528 passed", one being the archive artifact), so the drain is guarded; only the label is wrong. Fix the label to "CLI approve".

A-4 NIT. "refused: offer older than 12 hours" inside approve() is unreachable through the poll or the CLI: an entry is either renewed by a poll (and the nonce rotated at 12 hours) or expires at 30 minutes. Test 6 has to fabricate a bound copy to reach it. Harmless as defence in depth; say so, or cut it and mutant A7.

Checked and fine in A: every nonce path (foreign, missing on either side, stale, None) drops before sampling; bind is a deep copy; approve pops the re-sampled entry; r9 deploy-ref rotation; 12 hours counts from first_offered_at and r8 is not cut off; r2 needs healthy. The three changed existing tests keep their assertions. Spurious "sensor records changed" refusals now that the digest check is live for the first time: by reading sensors.py, the digested data of eso, data_layer, reachability, node_pressure, ci, hostnet_drift, vault_seal, values_branch, superseded_jobs is stable across two samplings seconds apart and kine's moving fields are excluded; not provable offline against real probes (unproven live).

CHILD B FINDINGS

B-1 BLOCKING (one line, or an operator ruling). Inside an open incident an attempted repair is never released when its fault clears and returns, and the note about it is false.
Evidence: child B spec line 1311 (repairs.py:444 after B) runs end_cleared_attempts only when no incident is active. Run through _poll_cycle: incident on ci + vectordb + hostnet_drift; r8 approved and executed; drift healthy for an hour while ci and vectordb keep the incident open; drift returns. Output:
"RB4 incident_active: True attempted: ['r8'] r8 offered: False events: [None, None, None, None] posts: ['Hermes repair r8-38f36ab3 ran at 00:10Z (exit 0) and its condition still holds. It will not be offered again until the condition clears.']"
The repair worked, the fault cleared and came back, yet it is not offered, and the only message (over an hour later, with no date) says it did not fix it. If the incident then resolves with the drift still present, the attempt is kept (fault holds), so r8 stays unoffered until the fault clears by itself, which in the original bug never happened in 40 hours. This contradicts the recorded answer "a new attempt is allowed once the fault has cleared and returned", Acceptance M5 (line 1646) and the note text (bin/k3dm-hermes:294 after B).
Fix tried: replace the two lines at spec line 1311 with an unconditional end_cleared_attempts(records, state). The automatic r5 exclusion is inside that function, so its rule is untouched. Result: new and existing files "239 passed", and RB4 becomes "attempted: [] r8 offered: True" with one card "Hermes incident open (ci + hostnet_drift + vectordb): repair available". This lets a human-approved repair be offered twice in one incident after its fault cleared, which changes "once per incident"; ask the operator in one line. If the answer is no, keep the guard and change the note and M5 to say "not offered again during this incident". Add the sequence as a test either way.

B-2 SHOULD. A non-standalone repair (r1, r4) kept after resolve silently loses its only card whenever its nonce is renewed, and the stale-press note points at a card that does not exist.
Run: r4 kept on the resolved card ("Still pending ..."), then the Hermes revision changes (every hub promote does this): "RB11 events after revision change: [None, None, None] r4 announced: False old press: dropped ... posts: ['... that button is no longer valid because the offer was renewed; it is still pending. Use the newest card, or bin/k3dm-hermes list.']". Same after a refused press that did not count as an attempt: "RB10 first press: 'skipped: hermes GitHub token unavailable' later events: [None, None, None] ... second press: dropped". Same after a sleep gap. So "the buttons of a still-open repair keep working" holds for r1 and r4 only until the first promote, sleep or refusal. Evidence: card rule at spec line 300 (bin/k3dm-hermes:439 after B) requires STANDALONE or an active incident.
Fix: also give a card to an unannounced proposal that replaces an entry the operator had been shown (for example carry a "shown_before" flag from the previous entry in propose(), and after a refused press keep it in state), or state it as a known limit and change the stale-press note to name bin/k3dm-hermes approve instead of "the newest card" when no card will follow.

B-3 SHOULD. A superseded repair that was shown is retired with no note.
Run: r4 for run 7 kept after resolve; run 8 times out. "RB7 after new run id: events: [None, None] pending: [('r4-ecece61b', False)] old press: [... 'dropped: stale or unknown approval'] posts: []". The old card still says "Approve with ... runs/7", its press is dropped without any message, and the replacement is never shown. retire_superseded (spec line 410) returns nothing and queues nothing. Fix: return the retired entries and queue one closing note for those with announced true ("replaced by <new id>; old buttons are refused").

B-4 SHOULD (honesty of a stated limit). "Cannot confirm" at resolve lapses silently, although Known limits (line 1711) says "a lapsed note follows".
Run: "RB8 resolve: ... Cannot confirm cleared, no data from hostnet_drift: r8-38f36ab3 ... it expires at 00:40Z." then "RB8 after 40 min no data: pending: [] posts: []". Cause: the resolve path sets announced False (spec line 1466) and the lapsed note is queued only for announced entries (line 152). The operator was given the expiry time, so this is defensible; make the limit and test 8's description say the note is sent only for a lapse outside a resolve, or key the lapsed note on announced_at instead of announced.

B-5 SHOULD (test gap). Nothing fails if the worker drops the outbox flush from _poll_cycle.
My mutant removing "_flush_outbox(state, relay, drain_url)" at bin/k3dm-hermes:1187 (spec line 328): whole suite "1 failed, 557 passed", the one failure being the archive artifact. Every new test posts through World.poll (spec line 679), which calls _post_event and _flush_outbox itself. With that line missing, closing notes, the "did not fix it" note and the resolved-card retry are never sent and all tests are green. (Replacing _post_event with the old post_summary is caught by one existing test.) Fix: one test that drives _poll_cycle with a queued note and asserts it is posted before the drain.

B-6 SHOULD (narrow, upgrade only). An automatic r5 attempt recorded before the upgrade is treated as a human attempt, so the Kine guard can fire again without a resolve.
Run with the guard enabled, state holding repairs_attempted_this_incident ["r5"] and an audit entry with automatic true, no automatic_attempts key, no incident: fault clears and returns. "RB12 ... guard runs: 1". Before the upgrade the same state needed an incident resolve. It needs the opt-in guard and a pre-upgrade automatic attempt still on record, but it is an unattended GitOps pause the old rule would not have run. Fix: when automatic_attempts is absent and "r5" is attempted, seed it if the newest r5 audit entry has automatic true; add it to design decision 10 and test 20.

B-7 NIT. A partly failed resolved card repeats the whole resolved message in the same poll.
Run with two kept repairs, second repair's post failing: "RB3 ... posts in the same poll: [resolved text + r1 buttons (ok), r8 message (fail), r8 fallback (fail), resolved text + r1 buttons (ok, again), r8 message (ok)] outbox: 0". _post_event (spec line 205) queues the full text with every repair, and the flush runs immediately. Fix: queue only the repairs whose own post failed, with their short message.

B-8 NIT. With the guard on and no incident, a failed automatic r5 leaves r5 neither retried nor offered, indefinitely.
"RB5 first poll event: Hermes Kine guard | Automatic Kine guard: failed | Pending allowlisted repairs: | Approve with: ... r5-a7c4218f ... buttons: [['r5-a7c4218f']] pending: []" then after the fault cleared and returned "runs: 1 attempted: ['r5'] automatic: ['r5'] events: [None, None, None, None] r5 pending: False". The same rule exists on the base by reading (attempts cleared only at a resolved event, base bin/k3dm-hermes:276-278; not run on the base), and the dead r5 button on the guard card is also old. It deserves a Known limits line because B lists r5 as "offered alone" and that is untrue while the guard is enabled.

B-9 NIT. first_offer is true again after a poll gap ("RB9 ... marks: [{'first_offer': True}, {'first_offer': True}]"), because announced_at is carried only when the previous entry had not expired. The docstring of _mark_announced says a re-post after a new nonce is false. Matters only for the later text message (one per wake); note it there.

B-10 NIT. end_cleared_attempts calls fault_state for every attempted key; a key no longer in REPAIRS raises KeyError and would stop every poll. Not reachable today (unproven, by reading). Guard with "key in REPAIRS" as unfixed_attempts already does.

Checked and fine in B (run): the 11 to 12 December replay; standalone card once, then reused by an incident; resolve keeps holding repairs with the same nonce and withdraws cleared ones; a fully failed resolved card is retried once with its buttons and no duplicate ("RB2 next-poll event: None posts: [one interactive card with r8]"); a sleep gap re-posts a standalone card with a new nonce and drops the old press with the note (RB9); a re-sample withdraws nothing; automatic r5 written after the upgrade keeps its rule inside an incident (RB6: guard runs 0); no old, expired, foreign or unconfirmed offer executed in any sequence I tried other than A-1. The changed existing test (test_resolved_lists_withdrawn_and_clears) loses only "propose is not called at resolve", which is the intended change; one small behaviour change rides with it: expired entries are now named under "Withdrawn".

WHAT I WOULD CUT
- The approve() 12 hour refusal and mutant A7 (A-4), or keep and label as defence in depth.
- The first_offer return value of _mark_announced and tests/mutants B23, B24 until the text-message feature is specified; it already disagrees with its docstring after a poll gap (B-9).
- Queuing the whole resolved card on a partial failure (B-7).

INTENTS AND LIMITS: HONEST OR NOT
- Child A E1 intent: not honest for the "readings changed" case on the Slack path (A-1). E2, E3: accurate.
- Child A Known limits: incomplete (A-2).
- Child B E1, E2, E3, E5: accurate. E4 and M5: untrue inside an open incident (B-1). Known limits line on the lapsed note: untrue after a resolve (B-4). Missing limits: B-2, B-3, B-8.

NOT RUN / UNPROVEN
make targets, the relay worker, anything live, the whole suite for the spec mutants (targeted files only), the guide and CHANGELOG prose edits (instructions, not exact blocks), B-8's base behaviour and B-10 (by reading only).

Scratch material (outside the repo): /private/tmp/claude-501/s/637390814052/scratchpad/wA (base + A), /private/tmp/claude-501/s/637390814052/scratchpad/wB (base + A + B), /private/tmp/claude-501/s/637390814052/scratchpad/tools/review_common.py and /private/tmp/claude-501/s/637390814052/scratchpad/tools/test_zz_review_b.py (the _poll_cycle harness and sequences; copy the latter into wB/scripts/tests/hermes to rerun), /private/tmp/claude-501/s/637390814052/scratchpad/wA/scripts/tests/hermes/test_zz_review_a.py, /private/tmp/claude-501/s/637390814052/scratchpad/rb.log (sequence output).
```
