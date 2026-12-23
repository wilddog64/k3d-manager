# Neon review brief: v1.51.1 batch 2c-1, status, webhook, Keychain and ArgoCD login secrets (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `k3d-manager` `k3d-manager-v1.51.1`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a secret this batch still leaves in a process argument, a Keychain write that would store a different value, or a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/v1.51.1-batch-2c1-status-webhook-keychain-secrets.md` against the code at the branch head. Every probe you start must end by itself: put a time
limit on each socket and command. Never print a secret value, never read or write the login Keychain. Answer:

1. Are the sites true (file:line)? Which other secret in the listed files still reaches a process argument on the Mac? Is a line under "already safe" or "no secret" wrong?
2. Does each service and the Keychain get the same data as before? Do the messages and exit codes stay the same under `set -euo pipefail`, in the Makefile recipes and under launchd?
3. Does the helper work under bash 3.2 when sourced from a Makefile recipe? Can it hang, or report success for a failed write?
4. Which must_not has no test that fails on the current code or on a mutant? Do the stubs see what `ps` would see?
5. Is a reader or writer missing under "Contract readers", or an existing test that breaks and is not named?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.51.1-batch-2c1-status-webhook-keychain-secrets.md`
- `bin/cluster-status`
- `bin/cluster-status-summary`
- `bin/cluster-sync-apps`
- `bin/rotate-webhook-token`
- `bin/k3dm-webhook-setup`
- `bin/k3dm-worker-setup`
- `bin/smoke-test-webhook`
- `Makefile`
- `scripts/plugins/argocd.sh`
