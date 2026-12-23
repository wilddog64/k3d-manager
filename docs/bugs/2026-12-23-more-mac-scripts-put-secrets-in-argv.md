# More scripts on the Mac put secrets in process arguments: the Vault backend, ldap.sh and the k3s join token

**Status:** OPEN — captured 2026-12-23, not triaged
**Priority:** P2 (proposed; security, so not parked below P2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-23
**Prior art:** `docs/bugs/2026-12-13-vault-seed-puts-secret-values-in-argv.md` — same class; batches 2a to 2c repair its sites, and these are in no batch

## What happens (from the code, 2026-12-23; not seen live)

Every local user on the Mac can read these values with `ps` while the command runs.

- `scripts/lib/secret_backends/vault.sh:64-71` `_secret_backend_vault_put`: every value is in the `_vault_exec` command string. Callers:
  `scripts/plugins/ldap.sh:405`, `:537`, `scripts/lib/dirservices/activedirectory.sh:69`, `scripts/plugins/jenkins.sh:2155`.
- `scripts/plugins/ldap.sh`: Vault writes at `:420`, `:543`, `:774`; the `bash -c` decodes of the admin and config passwords; `ldapsearch`,
  `ldapadd` and `ldappasswd` with `-w` or `-s` through `kubectl exec`.
- `scripts/plugins/shopping_cart.sh:1863-1864` with `scripts/plugins/ssm.sh:95-101`: the k3s join token is in `jq --arg` and in
  `aws ssm send-command --parameters`. It is used when the sandbox runs in SSM mode. AWS also keeps the command text in the command
  history of that account. (Found by Neon, `docs/reviews/2026-12-23-batch2b-r1-neon.md`, finding 1.)
- `scripts/lib/providers/k3s-oci.sh:565`: the join token in `ssh` arguments. This provider is descoped.

## Fix options (for triage)

1. One more batch (2d) with the method of 2b: JSON on stdin for Vault, password files or stdin for the LDAP tools. For SSM: the agent reads the
   token from a place that only it can read, so that the token is not in the command text.
2. Close the k3s-oci item with the descoped provider.
