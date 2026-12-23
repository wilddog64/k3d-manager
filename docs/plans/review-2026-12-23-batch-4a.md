# Neon review brief: v1.51.1 batch 4a, dispatch status in every version folder (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `k3d-manager` `k3d-manager-v1.51.1`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a running task that stays hidden, a finished task that is listed or landed by mistake, or a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/v1.51.1-batch-4a-dispatch-status-every-version.md` against the code at the branch head. Judge it as it stands. Every probe you start must end by itself: put a
time limit on each socket, thread and command. Never print a secret value. Answer:

1. Are the facts true (file:line)? Is a reader of `status`, `stalled` or `open --count` missing under "Contract readers"?
2. With release v1.51.1 and a folder `v1.52.0`: which task is still hidden, or listed twice, after the change? Include a
   project task in the folder of the current release, and a run folder without a `project` file.
3. Can `bin/k3dm-codex-land-pending` accept the wrong task after the change?
4. Is the order of the checks in the new state helper the same as today for every state? Is it the same under bash 3.2 and
   `set -euo pipefail`?
5. Is the cost acceptable when `stalled` runs every few minutes over about 1,400 run folders?
6. Which must_not has no test that fails on the current code? Does an existing test break that is not named?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.51.1-batch-4a-dispatch-status-every-version.md`
- `bin/k3dm-codex-dispatch`
- `bin/k3dm-dispatch-stall-watch`
- `bin/k3dm-codex-land-pending`
- `scripts/tests/bin/dispatch_stall_state.bats`
- `scripts/tests/bin/codex_dispatch_project.bats`
- `scripts/tests/bin/dispatch_stall_watch.bats`
