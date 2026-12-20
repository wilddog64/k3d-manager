# Hub Argo CD chart upgrade

Check the `argo/argo-cd` chart repository for a newer version and read that version's release notes for breaking changes. Patch bumps within `10.10.x` are routine. A minor or major chart bump needs its own plan.

On the release branch, update `ARGOCD_HELM_CHART_VERSION` in `scripts/etc/argocd/vars.sh` and review the change. Preview the exact operation and baseline snapshot:

`ARGOCD_IMAGE_TAG` defaults to `v3.5.13` as a temporary security override for chart 10.10.5. It must be a `vX.Y.Z` tag or empty. Empty uses the chart's own `appVersion`. The same setting is used for a new environment and the dev hub. Remove the override once the selected chart carries the desired Argo CD version; an override older than the chart appVersion is refused.

```sh
make argocd-upgrade DRY_RUN=1
```

The preview reads the cluster, renders the target chart, and runs a server side dry run using the Helm field manager. It saves a snapshot on the Mac and changes nothing on the cluster. A conflict stops before the upgrade and reports the Kubernetes object, field, and owner. The rendered chart is temporary because it contains Secrets.

Run the upgrade in the operator's tmux session. It refuses unless the current kube context is the hub (`ARGOCD_HUB_CONTEXT`, default `k3d-k3d-cluster`):

```sh
make argocd-upgrade
# or select an explicit version:
make argocd-upgrade TO=10.10.6
```

### Conflict on `argocd-rbac-cm`

When the preview names `argocd-rbac-cm` `.data.policy.csv`, another writer holds an older policy. Give it the value the chart renders, from the repository folder on the hub. The first line shows the difference, the second applies it; the object holds no secret:

```sh
render() { bash -c 'set -o pipefail; source scripts/etc/argocd/vars.sh && envsubst "\$ARGOCD_RBAC_DEFAULT_POLICY" < scripts/etc/argocd/values.yaml.tmpl | helm template argocd argo-cd --repo "$ARGOCD_HELM_REPO_URL" --version "$ARGOCD_HELM_CHART_VERSION" -n cicd --values - --show-only templates/argocd-configs/argocd-rbac-cm.yaml'; }
render > /tmp/argocd-rbac-cm.yaml && kubectl --context k3d-k3d-cluster -n cicd diff -f /tmp/argocd-rbac-cm.yaml
kubectl --context k3d-k3d-cluster -n cicd apply -f /tmp/argocd-rbac-cm.yaml
```

The command records Application sync and health states plus the prior chart version and last deployed Helm revision under `${K3DM_STATE_DIR}/argocd-upgrade/<UTC timestamp>/`. A failed release can be repaired by running the command again when its history includes a deployed revision; pending, uninstalling, and other unclear states are refused. Before repairing, the command prints applications that were already not Synced and Healthy. Read `before.json`, `after.json`, and the command result. If the postcheck reports a regression, review the affected Applications and snapshot, then roll back manually using the printed `helm rollback` command, which names the chart version it restores. The command never rolls back automatically.

If Helm reports an error, the command reads the five Argo CD part images and reports how many already run the wanted version, or says the images could not be read. Fix the cause and run the command again; do not use the rollback hint without checking its named version.

An equal target reports `already at <version>` without changing the release. A downgrade is refused unless explicitly invoked with `--allow-downgrade` through `argocd_upgrade`.
