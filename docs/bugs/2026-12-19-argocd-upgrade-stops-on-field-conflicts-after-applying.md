# `make argocd-upgrade` reports failure on two field conflicts, after most of the upgrade is already applied

**Status:** OPEN — 2026-12-19 (Claude); captured, no fix spec yet
**Priority:** P2 (proposed)
**Severity:** Medium
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-19
**Prior art:** `docs/issues/2026-06-29-argocd-helm-ssa-conflict-sso-cm.md` (same conflict on `argocd-rbac-cm`, found by name search) — known since June, not carried into `argocd_upgrade`

## Evidence (hub, operator's run on m5 read from the terminal; page probe from m4, every 2 to 3 s)

- 16:57:50 PST `make argocd-upgrade` started; ended after 47 s with `helm failed; rollback hint: helm rollback argocd 4 -n cicd`.
- Helm named two objects in namespace `cicd`:
  - Secret `argocd-secret`: labels `app.kubernetes.io/component` and `app.kubernetes.io/instance`, owned by `externalsecrets.external-secrets.io/argocd-oidc-secret`.
  - ConfigMap `argocd-rbac-cm`: `.data.policy.csv`, owned by `kubectl-client-side-apply`.
- The public page: `v3.5.5` until 16:59:24, HTTP 502 from 16:59:26 to 16:59:33, `v3.5.13` from 16:59:35.

## Cause

1. Helm v4.3.3 `pkg/kube/client.go:575-655` collects update errors and goes on with the other objects. So the images changed although the command failed. It returns before it deletes objects that left the chart.
2. Three writers disagree. The External Secret in `shopping-cart-infra` (`argocd/config/argocd-secret.yaml`) sets other labels on `argocd-secret` than the chart. `bin/cluster-up:1589-1591` applies the `argocd-rbac-cm.yaml` of that repository, which lacks the three Hermes lines of our `values.yaml.tmpl`.
3. The trial cluster had neither of these writers, so it passed (`docs/captures/2026-12-19-argocd-upgrade-trial/README.md`).

## Effect

- All five parts run v3.5.13 and no app is unhealthy (read on the hub, 17:02 PST).
- The command stopped before its own checks, and Helm revision 5 is `failed` (revision 4 still `deployed`). `argocd_upgrade` refuses a release that is not `deployed`, so the next upgrade is blocked until this is repaired.
- Running the printed rollback would bring back v3.5.5 and its known holes. The hint is wrong for this case.

## Direction for the fix (to be specified)

- One owner for each field: the same labels in the External Secret as in the chart, and one source for the RBAC policy.
- Before changing anything, `argocd_upgrade` asks the server for a trial apply and stops on a conflict, naming object, field and owner.
- After a Helm error it reads the running images and says what was applied; the rollback hint is not the first advice.
- No `--force-conflicts` without a review of each field: earlier documents forbid it.
- The trial cluster gets both writers, so that the conflict appears there first.
