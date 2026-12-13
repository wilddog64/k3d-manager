# Review brief — Hermes repair offers, children A, B and C (fix spec rev 7) (blind, read-only)

**Status:** READY — 2026-12-13 (Claude)
**Reviewers:** Fable and Astra (`gpt-6.3-astra`), each blind to the other's review of this revision. Do not read anything in `docs/assets/`; the findings tables in the specs are fine to read.
**Approval:** operator 2026-12-12, standing request: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "approved" (this bug's spec and its Fable and Astra review)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that a Hermes Approve button runs only the repair that was shown, while it is still valid, and that Hermes never says a fault is resolved, or offers a repair again, when it should not.

## What to review

The parent and three child specs below, against the code at `e04a6aac` or later (later commits are documents only). Your rev 6 review (do not open the saved copy) found old buttons that still worked, repeated runs after a failed save, and CI states read as cleared. Rev 7 changes three rules:

- a button works only while every reading Hermes has still matches its card; a missing reading counts neither way;
- a repair is recorded as started and saved before it runs, and an interrupted one is reported once and never rerun by itself;
- closing notes are gone: an old card simply stops working, and a press says why.

Claude reran all three stages (628, 663 and 739 tests pass) and checked 1,500 random histories with 9,528 simulated crashes: no repair started without being saved first, and none started again for a fault that had not cleared. Both checks fail on deliberately broken code.

Build it in a scratch copy under `$TMPDIR` from the exact blocks (A, then B, then C) and run the Hermes suite after each. Then try to break it with new sequences through the real poll cycle. Look hardest at: those three rules; state written by the current release and by each earlier stage; a card that is missing, repeated or stuck; a message that claims something that is not true; the command line path. A must not be deployed without B, nor B without C: that is stated and is not a finding.

Some repositories' fixtures run git in temporary folders: that is allowed inside your scratch copy.

This is meant to be the last full review. Report only findings that would make the fix wrong, a test unreliable or a guarantee false, and separate what must change before building from what can be a known limit. READY WITH FIXES is a useful answer. Check also that the parent's list of undecided behaviours is correct and can be answered by a non-specialist. Say what you would cut.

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

Read-only: no file edits in the worktree, commits, network calls, Keychain, live clusters or hosts. Do not run `make` targets. Never print an environment. The Mac runs warm: one test command at a time, started with `nice -n 15`.

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence, a concrete failing sequence and the smallest fix; real output of what you ran; say what you checked and found fine.
