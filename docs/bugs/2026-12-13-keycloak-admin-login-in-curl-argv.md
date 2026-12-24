# The Keycloak admin login and client secrets are passed as process arguments

**Status:** LANDED — parts 1 (`018950ad`), 2b (last part `74d28c97`), 2c-1 (`cbd9c6f4`, LIVE-VERIFIED) and 2c-2 (`10d79d1d`, a check that refuses new places), 2026-12-23; live check SH-E2 waits for the next real cluster-up. Places still open have their own bugs, see `scripts/etc/agent/secret-argv-allowlist`
**Priority:** P2 (security, so not parked below P2)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Passes admin tokens and passwords in process arguments readable via `ps` on the local host."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** live check — since 2026-12-23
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
