# The two Argo CD field conflicts of the hub, reproduced and repaired on a throwaway cluster

Claude, m4, 2026-12-19. k3d, Helm v4.3.3, chart 10.10.5 with our `values.yaml.tmpl`, from v3.5.5 to v3.5.13. Script: `trial.sh`. Cluster deleted afterwards. External Secrets was not installed: a server-side apply under its field-manager name stands in for it.

- Same two conflicts, same failure, same five new images, same refusal of the next `argocd_upgrade` as on the hub.
- `helm upgrade --dry-run=server` ends with 0 and does not see the conflicts. `kubectl apply --server-side --dry-run=server --field-manager=helm` on the rendered chart does, and is clean where there are none.
- With equal values in both sources Helm shares the fields: no force needed, release `deployed`, the OIDC key kept, no conflict when both writers run again.
- The `conflicts: 4` beside `helm --dry-run=server` is text in the printed chart, not a conflict.

```
== control: no other writers
  secret labels: {"i":"argocd","c":"server"}, data keys: ["admin.password","admin.passwordMtime","server.secretkey"]; policy has hermes: true; foreign owners of policy.csv: ["helm"]
  kubectl trial apply rc=0; conflicts: 0
  helm --dry-run=server rc=0; conflicts: 4
== other writers as on the hub
configmap/argocd-rbac-cm configured
  secret labels: {"i":"argocd-secret","c":"argocd-credentials"}, data keys: ["admin.password","admin.passwordMtime","oidc.keycloak.clientSecret","server.secretkey"]; policy has hermes: false; foreign owners of policy.csv: ["kubect
  kubectl trial apply rc=1; conflicts: 6
    Apply failed with 2 conflicts: conflicts with "externalsecrets.external-secrets.io/argocd-oidc-secret":
    - .metadata.labels.app.kubernetes.io/component
    - .metadata.labels.app.kubernetes.io/instance
    Apply failed with 1 conflict: conflict with "kubectl-client-side-apply" using v1: .data.policy.csv
  helm --dry-run=server rc=0; conflicts: 4
== argocd_upgrade
  rc=1
level=WARN msg="upgrade failed" name=argocd error="conflict occurred while applying object cicd/argocd-secret /v1, Kind=Secret: Apply failed with 2 conflicts: conflicts with \"externalsecrets.external
Error: UPGRADE FAILED: conflict occurred while applying object cicd/argocd-secret /v1, Kind=Secret: Apply failed with 2 conflicts: conflicts with "externalsecrets.external-secrets.io/argocd-oidc-secre
- .metadata.labels.app.kubernetes.io/instance && conflict occurred while applying object cicd/argocd-rbac-cm /v1, Kind=ConfigMap: Apply failed with 1 conflict: conflict with "kubectl-client-side-apply
ERROR: [argocd-upgrade] helm failed; rollback hint: helm rollback argocd 1 -n cicd
rev 1 deployed v3.5.5 Install complete
rev 2 failed v3.5.5 Upgrade "argocd" failed: conflict occurred while applying object cicd/
      5 quay.io/argoproj/argocd:v3.5.13
== second argocd_upgrade
  rc=1: ERROR: [argocd-upgrade] release is not deployed
== repair: same values in both sources, then helm upgrade
configmap/argocd-rbac-cm configured
  secret labels: {"i":"argocd","c":"server"}, data keys: ["admin.password","admin.passwordMtime","oidc.keycloak.clientSecret","server.secretkey"]; policy has hermes: true; foreign owners of policy.csv: ["kubectl-client-side-apply"
  kubectl trial apply rc=0; conflicts: 0
  helm --dry-run=server rc=0; conflicts: 4
  helm rc=0
rev 1 superseded v3.5.5 Install complete
rev 2 failed v3.5.5 Upgrade "argocd" failed: conflict occurred while applying object cicd/
rev 3 deployed v3.5.5 Upgrade complete
      5 quay.io/argoproj/argocd:v3.5.13
  secret labels: {"i":"argocd","c":"server"}, data keys: ["admin.password","admin.passwordMtime","oidc.keycloak.clientSecret","server.secretkey"]; policy has hermes: true; foreign owners of policy.csv: ["helm","kubectl-client-side
== argocd_upgrade afterwards
  rc=0: already at 10.10.5 (v3.5.13)
== both writers run again, then another upgrade
configmap/argocd-rbac-cm unchanged
  helm rc=0
  secret labels: {"i":"argocd","c":"server"}, data keys: ["admin.password","admin.passwordMtime","oidc.keycloak.clientSecret","server.secretkey"]; policy has hermes: true; foreign owners of policy.csv: ["helm","kubectl-client-side
rev 4 deployed v3.5.5 Upgrade complete
cluster deleted; left: 0
```
