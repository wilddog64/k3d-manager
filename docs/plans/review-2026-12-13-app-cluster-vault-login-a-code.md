# Review brief — app-cluster Vault login, part a1, finished code (blind, read-only)

**Status:** READY — 2026-12-13 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`). Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator go for the build 2026-12-13, which includes this review (see the spec's Status line)
**Intent approval words:** "yes" (2026-12-13, review run only)
**Intent approved:** operator, 2026-12-13
**Intent:** An independent reviewer looks for a way the finished switch can still leave the root token on an app cluster, break syncing, or report success after a failure.

## What to review

Commit `768edec7` against `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md` rev 3. Answer:

1. Can any path leave the root token, or a token that is not proven limited, in `secrets/vault-token`, also after a failed or interrupted switch?
2. Can any failure return 0, or leave both tokens without saying so? Check callers that use `||`, `if` or a subshell, and the real `_err`, which exits.
3. Can the order fail on a first sandbox start, a Hostinger refresh or a failback with the real tools, where the test stubs would not show it? An earlier round
   ran `vault vault ...` in the pod and every stub passed. Compare each real command line with what `kubectl`, `vault` 1.18/1.20 and `jq` accept.
4. Can a token reach an argument, a trace, an error message or an annotation?
5. Which named test passes for the wrong reason?

Report only findings that make the code wrong, a test unreliable or a guarantee false, each with file:line and a way to reproduce it.

## Files

- `scripts/plugins/vault_app_token.sh`
- `scripts/plugins/shopping_cart.sh`
- `scripts/plugins/vault.sh`
- `scripts/lib/providers/k3s-hostinger.sh`
- `scripts/tests/plugins/vault_app_token.bats`
- `scripts/tests/plugins/vault_app_token_integration.bats`
- `scripts/tests/lib/provider_contract.bats`

## Rules

Read-only: no file edits in the worktree, no commits, network calls, Keychain, live clusters or hosts. Never run a `make` lifecycle target, not even with `-n`, nor `bin/cluster-*`,
`bin/k3dm-vault-failover` or a `scripts/k3d-manager` function that reaches a cluster. Use a scratch `HOME`, `KUBECONFIG=/dev/null`, and made-up secrets only. Never print an environment.
The Mac runs warm: one test command at a time, started with `nice -n 15`.
