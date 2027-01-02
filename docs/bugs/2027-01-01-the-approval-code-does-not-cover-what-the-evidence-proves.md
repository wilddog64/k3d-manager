# The approval code does not cover what the evidence proves

**Status:** OPEN — captured 2027-01-01
**Priority:** P2 (proposed; the checks themselves, the forbidden results and the files are covered)
**Introduced by:** `cd45d709`
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2027-01-01
**Triage:** security track, after v1.52.1 — operator, 2027-01-01 ("yes" to "Do you agree to release v1.52.1 with this known gap, and to repair it afterwards on the security track?")
**Prior art:** `docs/bugs/2026-12-29-spec-gate-accepts-an-approval-nobody-gave.md` — read, the plan of this gate; it says "a code of exactly these checks" and does not name the parts that are left out. Similarity search not run
**Found by:** Copilot, PR #180 (two comments, one cause)

## What

The operator's yes counts for a code made from the spec. `_acceptance` (`scripts/lib/spec_intent.py`) keeps only `id`, `kind` and `intent` of each evidence item, and `approval_code` (`scripts/lib/approval_source.py`) hashes these with the name, `must`, `must_not` and the files.

Not covered: `proves` and `command` of an evidence item, `interface`, and all text outside Acceptance, for example `## Change`. So after a yes these parts can change, and the old yes still counts.

Covered, and a change asks again: each sentence that the operator approves, each `must` and `must_not`, and each file that the worker may change.

## Direction

Cover all fields of an evidence item and `interface`; show them in the saved text and in "what changed". Proposed with the security lead, for the operator's yes in the plan: cover the whole Acceptance block and Files, not the explaining text, so that a corrected word does not ask again. Codes change, so an approval that has not started yet is asked again. The files are in the fixed gate core: the operator approves the change, and the security lead reads it.
