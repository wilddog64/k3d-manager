# Review brief — incident investigation children B and C, and the capture-never-closes fix (read-only)

**Status:** READY — 2026-12-14 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-14: "Get B and C Started"
**Intent approval words:** "Get B and C Started" (review run only; the three specs' own intents are asked separately)
**Intent approved:** operator, 2026-12-14
**Intent:** An independent reviewer confirms that the plans for parts B and C and the small fix before them can be built as written, only read from the systems they look at, and never show a failed check as healthy.

## What to review

The three specs listed first under Files, against the code and not against their own claims. They are built one after another: the fix, then B, then C.

1. Can one worker build each from its spec alone? Name anything that must be guessed.
2. Are the callers and readers complete? Grep every changed function, field, record key and file.
3. Does every `must_not` go red on the code before it, or on a named mutant caught by exactly the named test?
4. B's rule table: work through every combination of failing hosts, local answers and tunnel state. Is any pair of causes contradictory, or any combination wrong?
5. B's message table: compare each phrase with the real output in the proofs file, and check the order in which the phrases match.
6. C: does counting a loop as down have an effect the spec does not list? Follow the record into the correlator, the repair offers and the pager. Does the time budget hold?
7. Existing tests that will break and are not listed.
8. Are the intents honest about what each piece of evidence shows?

## Files

- `docs/bugs/2026-12-14-hermes-incident-capture-never-sees-an-outage-end.md`
- `docs/plans/v1.50.0-autonomous-incident-investigation-child-b-origin-and-classification.md`
- `docs/plans/v1.50.0-autonomous-incident-investigation-child-c-blind-spot-probes-and-views.md`
- `docs/plans/v1.50.0-autonomous-incident-investigation.md`
- `docs/assets/2026-12-14-incident-bc-proofs.txt`
- `bin/k3dm-hermes`
- `bin/public-endpoint-probe`
- `scripts/lib/hermes/incident_capture.py`
- `scripts/lib/hermes/sensors.py`
- `scripts/lib/hermes/repairs.py`
- `scripts/lib/hermes/correlator.py`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Do not print real secrets.

## Output

A verdict per spec: READY / READY WITH FIXES / NOT READY. Findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix. Say what you checked and found fine.
