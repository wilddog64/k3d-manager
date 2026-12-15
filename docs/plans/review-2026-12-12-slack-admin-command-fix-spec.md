# Review brief — Slack admin-command authority fix, rev 1 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable, Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`), each blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "yes" (raise to P1, write the fix spec); "cluster_down hostiger or hub should be execute from console (my labtop) never from slack"; "if someone or agent execute /cluster down from slack then we should record down and identify who issues command for security audit"
**Intent approval words:** "yes" (operator, 2026-12-12; review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that after the fix no Slack path can tear down Hostinger or the hub, that every other destructive Slack command needs an admin's Approve click, that every attempt is recorded with who sent it, and that the fix does not rely on undocumented Slack message fields.

## What to review

The fix spec at the end of the bug doc listed first under Files (children 1 and 2 are dispatched; 3 and 4 are outlines). Check it against the code, not against its own claims: is each child buildable by one worker from the spec alone; is the command classification complete (every command reachable from Slack messages, thread replies, slash commands, the `k3dm` passthrough, cloud requests and Worker-reachable API routes); can any path still reach `destroy_cluster` on k3s-hostinger, `--delete-hub`, `DELETE_HUB`, `DISCARD_HUB_DATA` or `KEEP_LOCAL=0`; can an ACG teardown resolve to the wrong provider; is the Approve card unforgeable and single-use; does the audit line identify the sender on every path without message text; does every `must_not` go red on pre-fix code or a named mutant caught by exactly the named tests; are intents honest; is anything owed as proof that the spec treats as settled?

## Files

- `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`
- `bin/k3dm-webhook`
- `scripts/lib/webhook/policy.py`
- `scripts/lib/webhook/lifecycle.py`
- `scripts/lib/webhook/cloud_approval.py`
- `scripts/lib/webhook/commands.py`
- `workers/slack-relay/index.js`
- `Makefile`
- `scripts/lib/providers/k3s-hostinger.sh`

## Rules

Read-only: no file edits, commits, network calls, Slack, Keychain, live clusters or hosts. Do not print real secrets or Slack ids. Write credential-like examples as `<made-up>`.

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; say what you checked and found fine.
