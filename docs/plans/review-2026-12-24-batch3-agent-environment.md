# Review brief: v1.51.1 batch 3, workers without session credentials (spec)

**Status:** DONE, review brief for rev 1, 2026-12-24
**Branch:** `k3d-manager-v1.51.1`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a way in which a credential of the session still reaches a worker or a land test, for a worker or a land that stops working, and for a rule that no test covers, before the work starts.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

The spec: `docs/plans/v1.51.1-batch-3-agent-environment.md`. Change no file. Print no value of any variable. Answer:

1. Is each point of the Facts section true? Name each wrong one with file:line.
2. Is there another start of an agent, a test or a helper in `bin/k3dm-codex-dispatch` (verify, handoff, fast gate, papercut, metrics, detach) through which worker code or an agent gets the full environment?
3. Which variable that is removed do codex, agy, git, cargo, bats, node, docker or the land commands need? Name file:line or the tool's own rule.
4. Does the unset break anything after the agent in `_dispatch_worker` (exit marker, ledger, usage, metrics, papercut, notices), which runs in the same process? Is a subshell better?
5. Is `compgen -e` with `unset` right in bash 3.2 and bash 5, also for exported functions and names that are not valid?
6. Can two parts of the Change section not be true together? Which rule has no test, and which mutant would no test notice?

Report only findings with file:line. For each say BLOCKING or NOT BLOCKING. End with READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `bin/k3dm-codex-dispatch`
- `scripts/tests/bin/codex_dispatch_helpers.bash`
- `scripts/tests/bin/codex_dispatch_worker.bats`
- `scripts/tests/bin/codex_dispatch_land.bats`
- `docs/howto/codex-dispatch.md`
