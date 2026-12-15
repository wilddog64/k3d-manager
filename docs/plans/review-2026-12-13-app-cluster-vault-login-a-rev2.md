# Review brief — app-cluster Vault login, part a1 rev 2 (blind recheck, read-only, short)

**Status:** READY — 2026-12-13 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`). Do not read another review's output, `docs/assets/` or `memory-bank/`.
**Approval:** operator 2026-12-13: "yes" (to: "May I publish the A1 spec in the public repo and send it to Astra for that recheck?")
**Intent approval words:** "yes" (2026-12-13, review run only)
**Intent approved:** operator, 2026-12-13
**Intent:** An independent reviewer confirms that the smaller plan closes the first review's findings and that a worker can build it from the text alone.

## What to review

`docs/plans/v1.50.0-security-app-cluster-vault-login-a.md` rev 2. Rev 1 was found NOT READY for: empty clusters passing the checks, no key inventory, masked failures, unclear rollback, token exposure,
bash 3.2, the sandbox seeder's credential, and the signing entry. The signing entry is now a separate part and out of scope here. Answer:

1. Is each of those closed by the text, for every caller? Is leaving the signing entry out safe, as the Purpose claims?
2. Build the helper and the switch once in a scratch copy under `$TMPDIR` with stubs, and walk the failure table. Does any row end differently?
3. Does the fixed key list match what the sandbox and Hostinger need? Can the check refuse a healthy cluster?
4. Can the order (webhook wait, read, issue, namespace, store, apply, annotate, verify) fail on a first sandbox start, on a refresh or on a failback?
5. For each must_not: is the named test red on today's code or under its mutant?

Report only findings that make the plan wrong, a test unreliable or a guarantee false. If what remains is small, say so: READY WITH FIXES is a useful answer.

## Files

- `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md`
- `scripts/plugins/shopping_cart.sh`
- `scripts/plugins/vault.sh`
- `scripts/etc/vault/vars.sh`
- `scripts/lib/providers/k3s-hostinger.sh`
- `bin/cluster-up`
- `scripts/tests/plugins/vault_app_auth.bats`
- `scripts/tests/plugins/vault_failover.bats`
- `scripts/tests/lib/provider_contract.bats`

## Rules

Read-only: no file edits in the worktree, no commits, network calls, Keychain, live clusters or hosts. Never run a `make` lifecycle target, not even with `-n`, nor `bin/cluster-*`,
`bin/k3dm-vault-failover` or a `scripts/k3d-manager` function that reaches a cluster. Use a scratch `HOME`, `KUBECONFIG=/dev/null`, and made-up secrets only. Never print an environment.
The Mac runs warm: one test command at a time, started with `nice -n 15`.

## Output

Verdict READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence, a concrete failing case and the smallest fix; mark each reproduced or
reasoning only; what you checked and found fine.
