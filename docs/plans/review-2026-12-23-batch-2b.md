# Neon review brief: v1.51.1 batch 2b, Vault and plugin secrets out of process arguments (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `k3d-manager` `k3d-manager-v1.51.1`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a secret this batch still leaves in a process argument, a Vault or Kubernetes write that would store a different value, or a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/v1.51.1-batch-2b-vault-secrets-out-of-argv.md` against the code at the branch head. Judge it as it stands. Every probe you start must end by itself: put a
time limit on each socket, thread and command. Never print a secret value. Answer:

1. Are the 19 sites true (file:line)? Which other secret in the listed files still reaches a process argument on the Mac
   after the change? Is a site under "already safe" not safe?
2. For each replacement: does Vault or Kubernetes get the same data for values with quotes, spaces, `@` at the start,
   `$`, backslash, newline and non-ASCII letters? Does a failed write still stop the step as today, or stop it now?
3. Does standard input reach the program in each case (through `_run_command`, `kubectl exec -i`, a pipe, a function that
   already reads standard input)? Is it the same under bash 3.2?
4. Can each of the three parts land alone in the given order and leave the repo working?
5. Which must_not has no test that fails on the current code? Do the stubs see what `ps` would see?
6. Is a reader or writer missing under "Contract readers", or an existing test that breaks and is not named?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.51.1-batch-2b-vault-secrets-out-of-argv.md`
- `scripts/lib/core.sh`
- `scripts/plugins/vault.sh`
- `scripts/plugins/keycloak.sh`
- `scripts/plugins/argocd.sh`
- `scripts/plugins/shopping_cart.sh`
- `scripts/plugins/observability.sh`
- `scripts/plugins/hub_recovery.sh`
- `scripts/plugins/e2e.sh`
