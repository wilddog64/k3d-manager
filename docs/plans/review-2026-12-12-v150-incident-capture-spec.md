# Review brief — plan 5 autonomous incident investigation, design + children A1, A2 rev 3 (read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable, Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`), each blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Rev 2 round:** Astra only, instead of Neon (operator, 2026-12-12: "for those three v1.50.0 can we have Astra review instead? we have that option"). Still blind.
**Intent:** An independent reviewer confirms that incident evidence capture only reads, stays within its size and retention limits, keeps secrets out of every bundle, and that the plan's split into children is sound.

## What to review

Every spec listed first under Files (the plan and its child specs; only the children are dispatched). Check them against the code, not against their own claims: is each child buildable by one worker from its spec alone; are behaviour, tests, Files and Contract readers complete and correct (grep the callers); does every `must_not` go red on pre-fix code or on a named mutant caught by exactly the named test; are intents honest about what each evidence item shows; is there any safety, security or secret-handling gap; is anything owed as external proof that the spec treats as settled?

Rev 3 stores facts only, no log text, and splits the child in two. Build A1 and A2 in a scratch copy under `$TMPDIR` from the specs alone, run their tests and every mutant, and report only findings that would make a worker fail, a guarantee false, or Hermes unsafe. Say so plainly if a guarantee is stronger than it needs to be.

## Files

- `docs/plans/v1.50.0-autonomous-incident-investigation.md`
- `docs/plans/v1.50.0-autonomous-incident-investigation-child-a-evidence-capture.md`
- `docs/plans/v1.50.0-autonomous-incident-investigation-child-a2-evidence-capture-wiring.md`
- `bin/k3dm-hermes`
- `scripts/lib/hermes/sensors.py`
- `bin/public-endpoint-probe`
- `scripts/plugins/tunnel.sh`
- `scripts/lib/webhook/redact.py`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Do not print real secrets.

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; say what you checked and found fine.
