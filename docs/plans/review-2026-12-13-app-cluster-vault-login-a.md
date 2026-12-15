# Review brief — app-cluster Vault login, part a (blind, read-only)

**Status:** READY — 2026-12-13 (Claude)
**Reviewers:** Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`), separately. Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator 2026-12-13: "yes" (to: "May I send part A to Astra and Neon for a read-only security review?")
**Intent approval words:** "yes" (2026-12-13, review run only)
**Intent approved:** operator, 2026-12-13
**Intent:** Two independent reviewers confirm that the plan for a limited Vault login on app clusters is correct and complete, cannot stop app secrets from syncing, and has tests that would catch a wrong build.

## What to review

The spec `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md`, checked against the code and not against its own claims:

1. Is the list of callers, readers and writers complete for every provider? Trace each caller to the new helper, including the order of steps in a first-time sandbox start.
2. Does the limited login cover every key the shipped ExternalSecrets and the seeding code need, and nothing more?
3. Walk each failure and interrupt point of issue, store, apply and verify. Does each one end in the state the spec promises, and is the operator told?
4. Can a value reach an argument, output, log, trace or annotation, including through `_run_command`, `set -x`, `kubectl` and the Vault exec helpers? Both bash 3.2 and 5.
5. Is the signing-entry change safe in the stated order on the hub and on an app cluster, for a new install, an existing install and the Hermes r7 repair?
6. Does changing the policy helper alter `configure_vault_app_auth` for its existing users?
7. Could Luna build this from the text alone? Name every ambiguity, missing file and existing test that must change.
8. For each must_not, would the named test go red on today's code or under its mutant? Is any must untested?

You may prototype in a scratch copy under `$TMPDIR` with stub `kubectl` and `vault` commands. Report only findings that make the plan wrong, a test unreliable or a guarantee false.

## Files

- `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md`
- `docs/bugs/2026-12-13-app-cluster-secret-store-used-the-hub-vault-root-token.md`
- `scripts/plugins/shopping_cart.sh`
- `scripts/plugins/vault.sh`
- `scripts/plugins/signing.sh`
- `scripts/plugins/argocd.sh`
- `scripts/etc/vault/vars.sh`
- `scripts/lib/providers/k3s-hostinger.sh`
- `scripts/lib/hermes/repairs.py`
- `scripts/tests/plugins/vault_app_auth.bats`
- `scripts/tests/plugins/vault_role_policy_merge.bats`
- `scripts/tests/plugins/signing.bats`
- `scripts/tests/lib/provider_contract.bats`

## Rules

Read-only: no file edits in the worktree, no commits, network calls, Keychain, live clusters or hosts. Never run a `make` lifecycle target, not even with `-n`, nor `bin/cluster-*`,
`bin/k3dm-vault-failover` or a `scripts/k3d-manager` function that reaches a cluster. Use a scratch `HOME`, `KUBECONFIG=/dev/null`, and made-up secrets only. Never print an environment.
The Mac runs warm: one test command at a time, started with `nice -n 15`.

## Output

Verdict READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence, a concrete failing case and the smallest fix; mark each reproduced or
reasoning only; what you checked and found fine.
