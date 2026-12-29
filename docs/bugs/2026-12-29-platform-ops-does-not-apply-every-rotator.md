# `make platform-ops` does not apply every credential rotator in its folder

**Status:** OPEN — part 2 repaired in v1.52.0, part 1 open
**Priority:** P2
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-29
**Prior art:** docs/bugs/2026-11-01-rotators-outside-platform-ops-miss-release-deploy.md — read; same kind of gap, repaired there for Grafana and LDAP only
**Triage:** patch → v1.52.1 (security track)

## What happened

Found by reading the code, 2026-12-29.

1. `scripts/etc/argocd/platform-ops/keycloak-credential-rotator.yaml` lies in the platform-ops folder, but `_argocd_platform_ops_rotators` (`scripts/plugins/argocd.sh`) applies only the ArgoCD, Grafana and LDAP rotators. The Keycloak one is applied only by a full Keycloak deploy (`_keycloak_apply_credential_rotator`), so a refresh of platform-ops does not update it.
2. In the same manifest, a failed write of the old value during a rollback was ignored, so the alert "rollback failed" was not sent.

## Direction

1. To decide first: shall platform-ops start this rotation where it does not exist yet, or only update it where it exists? A first rotation changes the admin password, so it needs a rehearsal and a way back. Then `_argocd_platform_ops_rotators` handles the Keycloak rotator too, and `_keycloak_apply_credential_rotator` returns an error when the apply fails. A test: every `*-credential-rotator.yaml` in the folder has at least one caller from platform-ops.
2. Done: the failed write counts as a failed rollback. Two tests run the script of the job with stubs: the alert is sent when the write fails (red on the old manifest), and not sent when the rollback is complete.
