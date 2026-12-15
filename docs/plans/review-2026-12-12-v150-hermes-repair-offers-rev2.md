# Review brief — Hermes repair offers, children A and B (fix spec rev 2) (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable and Astra (`gpt-6.3-astra`), each blind to the other's review of this revision. The rev 1 reviews are summarised in the parent doc and may be read there.
**Approval:** operator 2026-12-12, standing request: "then write specs, review by fable/astra/neon then send me intents"; and "approved" for this bug's spec and its Fable and Astra review
**Intent approval words:** "approved" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that a Hermes Approve button runs only the repair that was shown, while it is still valid, and that Hermes never says a fault is resolved while its repair is still needed.

## What to review

The parent and its two child specs below, against the code. Build them in a scratch copy under `$TMPDIR` from the exact blocks (A on the base, then B on A), run the Hermes suite after each, the new
tests on the pre-fix code, and a sample of the mutants you consider most important. First check that each rev 1 finding marked accepted in the parent is really closed, not only described. Then try to
break the result with sequences the specs do not test. Look hardest at: child A landed alone; any path by which an old, expired, foreign or changed offer still runs; the bound copy against the pending
entry the re-sample replaced; the 12 hour limit across revision changes and cleared faults; notes and cards lost, repeated or sent with the wrong buttons; state from before the upgrade; the automatic
r5 rule; a fault that stays broken with nobody told; whether the changed existing tests lose a guarantee; whether intents and known limits are honest. Report only findings that would make the fix
wrong, a test unreliable or a guarantee false, and say what you would cut.

## Files

- `docs/bugs/2026-12-12-hermes-withdraws-repair-and-says-resolved-while-fault-remains.md`
- `docs/plans/v1.50.0-hermes-repair-offers-child-a-approval-binding-and-lifetime.md`
- `docs/plans/v1.50.0-hermes-repair-offers-child-b-resolve-and-offer-behaviour.md`
- `docs/bugs/2026-11-18-hermes-approve-repropose-voids-digest-and-expiry-checks.md`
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

Read-only: no file edits in the worktree, commits, network calls, Keychain, live clusters or hosts. Do not run `make` targets.

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; real output of what you ran; say what you checked and found fine.
