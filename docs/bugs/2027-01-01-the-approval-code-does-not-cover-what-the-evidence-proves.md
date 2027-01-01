# The approval code does not cover what the evidence proves

**Status:** OPEN — captured 2027-01-01
**Priority:** P2 (proposed; the checks themselves, the forbidden results and the files are covered)
**Introduced by:** `cd45d709`
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2027-01-01
**Prior art:** none (exact names `*approval*` in `docs/bugs/`; similarity search had no credential)
**Found by:** Copilot, PR #180 (two comments, one cause)

## What

The operator's yes counts for a code made from the spec. `_acceptance` (`scripts/lib/spec_intent.py`) keeps only `id`, `kind` and `intent` of each evidence item, and `approval_code` (`scripts/lib/approval_source.py`) hashes these with the name, `must`, `must_not` and the files.

Not covered: `proves` and `command` of an evidence item, `interface`, and all text outside Acceptance, for example `## Change`. So after a yes these parts can change, and the old yes still counts.

Covered, and a change asks again: each sentence that the operator approves, each `must` and `must_not`, and each file that the worker may change.

## Direction

Cover all fields of an evidence item and `interface`; show them in the saved text and in "what changed". Decide whether the text outside Acceptance is covered too: then each corrected word asks again. Codes change, so an approval that has not started yet is asked again. The files are in the fixed gate core: the operator approves the change, and the security lead reads it.
