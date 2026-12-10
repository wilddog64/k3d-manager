# The intent gate lets a spec with an old `**Filed:**` date dispatch with no intents

**Status:** VERIFIED — 2aedc170 (2026-12-07, Luna; Claude verify outside the sandbox: 33/33, 7 red on pre-fix, 3/3 mutants killed; all evidence E1-E3 is offline by spec)
**Priority:** P2
**Classified:** P2 by Neon (gemini-4-neon-medium), 2026-12-06 — bypasses the intent gate; raised from P3 (operator accepted)
**Triage:** fix now → v1.49.0 (operator, groom 2026-12-06)
**Branch:** `k3d-manager-v1.49.0`
**Introduced by:** aa1196ed (v1.43.15, squash of the intent-verification work)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-11-08-codex-dispatch-tests-fail-after-intent-rule-date.md (pass 2, identifier `INTENT_RULE_DATE`) — read, different root cause (fixture lacked approval); pass 3 not run

## What happened

`scripts/lib/spec_intent.py:229-233` (`check`, read on m4, 2026-12-05, branch `k3d-manager-v1.49.0` at `cbf9029a`) takes
the date from the spec's own `**Filed:**` line, falling back to the first-commit date, and returns no gaps when it is
before `INTENT_RULE_DATE` (2026-11-08, `:14`). The exemption was meant for specs written before the intent rule
existed, but it also covers a spec filed earlier and dispatched now. Example:
`docs/plans/v1.49.0-host-control-plane-lifecycle-management.md` says `**Filed:** 2026-10-26`, has no evidence `intent`
and no `**Intent approved:**` line, and `codex-dispatch start` would accept it. Found by the Fable blind review of
that spec (2026-12-05); confirmed by Claude reading the code. Not exercised: no such dispatch was started.

Workaround: dispatch old plans only as new child specs filed on the dispatch date (done for plans 4 and 5 on
2026-12-05).

## Fix options (for triage)

- Apply the gate to every spec started after the rule date, whatever its Filed date (the start time is what matters).
- Or exempt only specs that already have a dispatch record from before the rule date.
