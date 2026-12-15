# Review brief — plan 3 automatic paper-cut loop, parent + children A-D rev 4 (read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable, Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`), each blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "ok, go with your suggestion" (paper-cut loop into v1.50.0 plan 3) and "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Rev 2 round:** Astra only, instead of Neon (operator, 2026-12-12: "for those three v1.50.0 can we have Astra review instead? we have that option"). Still blind.
**Intent:** An independent reviewer confirms that the paper-cut loop records tool failures without ever storing a secret, never slows or breaks a tool call, keeps its store outside the repo, and only drafts bug docs for the operator to review.

## What to review

Every spec listed first under Files (the parent and its child specs; only the children are dispatched). Check them against the code, not against their own claims: is each child buildable by one worker from its spec alone; are behaviour, tests, Files and Contract readers complete and correct (grep the callers); does every `must_not` go red on pre-fix code or on a named mutant caught by exactly the named tests; are intents honest about what each evidence item shows; is there any safety, security or secret-handling gap (the hook sees every Bash command Claude runs); is anything owed as external proof (Claude Code hook input shape) that the spec treats as settled?

Rev 4 stores fixed categories, a keyed signature and a pointer, no raw text; child D now included. Build the pure parts in a scratch copy under `$TMPDIR` from the specs alone and run their tests and mutants there. Report only findings that would make a worker fail, a guarantee false, or a tool call slower or broken. Say plainly where a guarantee or a test is more than a first useful version needs. The `create_draft` contract is the one in `docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md` rev 4. Run child B's shell tests against a scratch copy of the real `bin/k3dm-codex-dispatch` (its writer used a stand-in), and child D's route test and mutants M-w and M-x against a scratch copy of the real webhook files: those are the parts not yet proven. Do not ask for guarantees the specs do not claim.

## Files

- `docs/plans/v1.50.0-paper-cut-loop.md`
- `docs/plans/v1.50.0-paper-cut-loop-a-capture-hook.md`
- `docs/plans/v1.50.0-paper-cut-loop-b-harvest-and-skill.md`
- `docs/plans/v1.50.0-paper-cut-loop-c-weekly-grouping.md`
- `docs/plans/v1.50.0-paper-cut-loop-d-slack-and-display.md`
- `docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md`
- `docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md`
- `scripts/lib/webhook/redact.py`
- `bin/k3dm-codex-dispatch`
- `docs/ideas.md`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Do not print real secrets, and do not print `~/.claude/settings.json` values (structure only).

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; say what you checked and found fine.
