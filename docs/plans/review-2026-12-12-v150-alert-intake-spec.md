# Review brief — plan 4 alert intake drafts bugs, rev 4 (umbrella + children A, B) (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable, Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`), each blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Rev 4 round:** Astra only, instead of Neon (operator, 2026-12-12: "for those three v1.50.0 can we have Astra review instead? we have that option"). Still blind.
**Intent:** An independent reviewer confirms that drafting bug docs from alerts keeps attacker-controllable alert text as inert, scrubbed data and never writes to the repo without the operator promoting a draft.

## What to review

Every spec listed first under Files (the plan and its child specs; only the children are dispatched). Check them against the code, not against their own claims: is each child buildable by one worker from its spec alone; are behaviour, tests, Files and Contract readers complete and correct (grep the callers); does every `must_not` go red on pre-fix code or on a named mutant caught by exactly the named test; are intents honest about what each evidence item shows; is there any safety, security or secret-handling gap; is anything owed as external proof that the spec treats as settled?

Rev 4: build both children together in a scratch copy under `$TMPDIR` from the specs alone, with a scratch HOME, and run their tests and mutants there (that is allowed; only the worktree is read-only). Report only findings that would make a worker fail, a stated guarantee false, or today's alert message change. Do not ask for guarantees the spec does not claim; say what you would cut instead. The paper-cut caller is being moved to the rev 4 `create_draft` signature separately: do not report it.

## Files

- `docs/plans/v1.50.0-alert-intake-draft-bugs.md`
- `docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md`
- `docs/plans/v1.50.0-alert-intake-draft-bugs-child-b-webhook-trigger.md`
- `bin/k3dm-webhook`
- `scripts/lib/webhook/redact.py`
- `scripts/tests/fixtures/webhook/alertmanager-analyze-batch.json`
- `scripts/tests/bin/test_webhook_analyze_routing.py`
- `docs/architecture/webhook-server.md`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Do not print real secrets.

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; say what you checked and found fine.
