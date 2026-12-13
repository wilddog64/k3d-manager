# Review brief — Hermes says resolved while the fault remains (fix spec rev 1) (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable and Astra (`gpt-6.3-astra`), each blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "approved" (answering whether to write this spec, have Fable and Astra review it, and send the intents)
**Intent approval words:** "approved" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that Hermes keeps a repair open while its fault remains, offers it once without a second fault, and never accepts a button that should be dead.

## What to review

The fix spec in the first file below, against the code. Build it in a scratch copy under `$TMPDIR` from the spec's exact blocks, run the Hermes suite, the new tests on the
pre-fix code, and the mutants. Then try to break it with sequences of readings the spec does not test. Look hardest at: state carried across polls, approval re-samples, incidents and
upgrades; what Slack says in every combination of kept, unconfirmed, withdrawn, expired, refused and already attempted repairs; a pending entry whose command changes while its fault holds; whether any
fault can stay broken with nobody told; nonce, expiry and one-attempt rules, including whether an old or foreign button can run anything; repeated or noisy cards; whether the two changed existing tests
lose a guarantee; whether the policy questions state the code correctly; whether intents are honest. Report only findings that would make the fix wrong, a test unreliable or a guarantee false,
and say what you would cut.

## Files

- `docs/bugs/2026-12-12-hermes-withdraws-repair-and-says-resolved-while-fault-remains.md`
- `bin/k3dm-hermes`
- `scripts/lib/hermes/repairs.py`
- `scripts/lib/hermes/correlator.py`
- `scripts/lib/hermes/approvals.py`
- `scripts/lib/hermes/sensors.py`
- `scripts/lib/hermes/pager.py`
- `workers/slack-relay/index.js`
- `scripts/tests/hermes/test_approvals.py`
- `scripts/tests/hermes/test_hermes.py`
- `docs/guides/hermes.md`

## Rules

Read-only: no file edits in the worktree, commits, network calls, Keychain, live clusters or hosts.

## Output

Verdict: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; real output of what you ran; say what you checked and found fine.
