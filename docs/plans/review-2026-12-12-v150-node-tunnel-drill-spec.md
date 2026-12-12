# Review brief — plan 3 node-tunnel fault drill, rev 1 (parent + children A, B) (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable, Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`), each blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms the node-tunnel fault drill can only ever touch its own throwaway cluster and that its tests prove the hub's watchdog really detects and repairs a dead node tunnel.

## What to review

Every spec listed first under Files (the plan and its child specs; only the children are dispatched). Check them against the code, not against their own claims: is each child buildable by one worker from its spec alone; are behaviour, tests, Files and Contract readers complete and correct (grep the callers); does every `must_not` go red on pre-fix code or on a named mutant caught by exactly the named test; are intents honest about what each evidence item shows; is there any safety, security or secret-handling gap; is anything owed as external proof that the spec treats as settled?

## Files

- `docs/plans/v1.50.0-node-tunnel-fault-drill.md`
- `docs/plans/v1.50.0-node-tunnel-fault-drill-child-a-script.md`
- `docs/plans/v1.50.0-node-tunnel-fault-drill-child-b-docs.md`
- `docs/assets/2026-12-12-node-tunnel-drill-proof.txt`
- `bin/k3dm-node-health-watch`
- `scripts/tests/bin/node_health_watch.bats`
- `scripts/etc/cluster.yaml.tmpl`
- `bin/dr-drill`
- `Makefile`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Do not print real secrets.

## Output

Verdict per child: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; say what you checked and found fine.
