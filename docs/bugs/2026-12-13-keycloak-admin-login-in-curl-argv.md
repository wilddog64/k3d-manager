# The Keycloak admin login and client secrets are passed as process arguments

**Status:** OPEN — captured 2026-12-13
**Priority:** P2 (security, so not parked below P2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.1 — operator, 2026-12-13 ("yes", to the older P2 bugs; this one was split from the root token bug)
**Branch:** `k3d-manager-v1.50.1`
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** `docs/bugs/2026-10-01-cloudflared-credentials-exposed-in-process-argv.md` (0.76) — read, same class, other call sites

## What happens (from the code, not seen live)

- `scripts/plugins/keycloak.sh` puts the admin token in a `curl -H "Authorization: Bearer ..."` argument 30 times.
- `scripts/plugins/keycloak.sh:352` and `:416` pass a client secret and a user password to `jq --arg`.
- `bin/cluster-up:1177` and `:1620` pass the admin password to `curl -d`.
- Single uses of a login in a `curl` header: `bin/cluster-status`, `bin/cluster-status-summary`, `bin/cluster-up`, `bin/rotate-webhook-token`,
  `bin/smoke-test-webhook`, `scripts/plugins/argocd.sh`. Not checked one by one.
- `scripts/plugins/e2e.sh:833-846` passes test passwords to `kubectl --from-literal`.

While these run, any program on the same Mac can read the values with `ps`.

## Fix direction

One helper that gives `curl` its header from a private file or stdin (`curl --config`, as the Vault seeder does), used at every place, and a repo check that
refuses new ones. Keep it in one plan, because the check is what stops this class from coming back.
