# Review brief — Hermes repair offers, children A, B and C (fix spec rev 3) (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable and Astra (`gpt-6.3-astra`), each blind to the other's review of this revision. Do not read anything in `docs/assets/`; the findings tables in the specs are fine to read.
**Approval:** operator 2026-12-12, standing request: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "approved" (this bug's spec and its Fable and Astra review)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that a Hermes Approve button runs only the repair that was shown, while it is still valid, and that Hermes never says a fault is resolved, or offers a repair again, when it should not.

## What to review

The parent and three child specs below, against the code at `e04a6aac` or later (later commits are documents only). Rev 3 replaces the rev 2 design: an offer is a fixed snapshot, a press re-samples read-only, messages are composed each poll from state, and an attempt ends only when the fault has cleared.

Build it in a scratch copy under `$TMPDIR` from the exact blocks (A, then B, then C), and run the Hermes suite after each. Then try to break it with sequences the specs do not test, driving the real poll cycle. Look hardest at: each child landed alone; an old, expired, foreign or changed offer that still runs; notes and cards lost, repeated or sent with the wrong buttons, including when a second event happens before the first message was delivered; an attempt that ends too early or never; state written before the upgrade; the automatic Kine guard; a fault that stays broken with nobody told; existing tests that lose a guarantee; a lower bound on noise. Check that the parent's list of behaviours the operator has not decided is complete and described correctly. Report only findings that would make the fix wrong, a test unreliable or a guarantee false, and say what you would cut.

## Files

- `docs/bugs/2026-12-12-hermes-withdraws-repair-and-says-resolved-while-fault-remains.md`
- `docs/plans/v1.50.0-hermes-repair-offers-child-a-offer-snapshot.md`
- `docs/plans/v1.50.0-hermes-repair-offers-child-b-what-is-said-and-when.md`
- `docs/plans/v1.50.0-hermes-repair-offers-child-c-attempts.md`
- `bin/k3dm-hermes`
- `scripts/lib/hermes/repairs.py`
- `scripts/lib/hermes/correlator.py`
- `scripts/lib/hermes/approvals.py`
- `scripts/lib/hermes/sensors.py`
- `workers/slack-relay/index.js`
- `scripts/tests/hermes/test_approvals.py`
- `scripts/tests/hermes/test_hermes.py`
- `docs/guides/hermes.md`

## Rules

Read-only: no file edits in the worktree, commits, network calls, Keychain, live clusters or hosts. Do not run `make` targets. The Mac runs warm: one test command at a time, started with `nice -n 15`.

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence, a concrete failing sequence and the smallest fix; real output of what you ran; say what you checked and found fine.
