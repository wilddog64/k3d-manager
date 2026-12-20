#!/usr/bin/env bash
set -uo pipefail
W=${1:?checkout}; D=${2:?work folder}; INFRA=${3:?shopping-cart-infra}; mkdir -p "$D"/{home,tmp,state} && cd "$D" || exit 1
export KUBECONFIG=$D/trial.kubeconfig HELM_CACHE_HOME=$D/hc HELM_CONFIG_HOME=$D/hcfg HELM_DATA_HOME=$D/hd
C=argo-trial-tmp; CTX=k3d-$C
cleanup(){ k3d cluster delete $C >/dev/null 2>&1; echo "cluster deleted; left: $(k3d cluster list --no-headers | wc -l | tr -d ' ')"; }
[ "$(k3d cluster list --no-headers | grep -c "^$C ")" = 0 ] || { echo "trial cluster already exists"; exit 1; }
trap cleanup EXIT
k3d cluster create $C --servers 1 --no-lb --k3s-arg '--disable=traefik@server:0' --kubeconfig-update-default=false --kubeconfig-switch-context=false --wait --timeout 180s >create.log 2>&1 || { tail -5 create.log; exit 1; }
k3d kubeconfig get $C > "$KUBECONFIG"; chmod 600 "$KUBECONFIG"
[ "$(kubectl config get-contexts -o name)" = "$CTX" ] || { echo "kubeconfig holds another cluster"; exit 1; }
K="kubectl --context $CTX -n cicd"; H="helm --kube-context $CTX -n cicd"
cmd(){ env -i HOME="$D/home" PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$D/tmp" KUBECONFIG="$KUBECONFIG" HELM_CACHE_HOME="$HELM_CACHE_HOME" HELM_CONFIG_HOME="$HELM_CONFIG_HOME" HELM_DATA_HOME="$HELM_DATA_HOME" K3DM_STATE_DIR="$D/state" ARGOCD_HUB_CONTEXT="$CTX" "$W/scripts/k3d-manager" argocd_upgrade "$@"; }
kubectl --context $CTX apply -f - <<'Y' >/dev/null || exit 1
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata: {name: servicemonitors.monitoring.coreos.com}
spec:
  group: monitoring.coreos.com
  names: {kind: ServiceMonitor, plural: servicemonitors, singular: servicemonitor}
  scope: Namespaced
  versions: [{name: v1, served: true, storage: true, schema: {openAPIV3Schema: {type: object, x-kubernetes-preserve-unknown-fields: true}}}]
Y
kubectl --context $CTX wait --for=condition=Established crd/servicemonitors.monitoring.coreos.com --timeout=60s >/dev/null || exit 1
env -i HOME="$D/home" PATH="$PATH" W="$W" bash -c 'cd "$W"; SCRIPT_DIR=$W/scripts; set -a; source scripts/etc/argocd/vars.sh; set +a; envsubst < scripts/etc/argocd/values.yaml.tmpl; printf "%s\n" "$ARGOCD_PUBLIC_URL" >&3' > v.yaml 3> url.txt || exit 1
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null || exit 1
ARGS=(argocd argo/argo-cd --version 10.10.5 -f v.yaml --set-string "configs.cm.url=$(cat url.txt)" --set-string 'redisSecretInit.podAnnotations.sidecar\.istio\.io/inject=false')
$H upgrade --install "${ARGS[@]}" --create-namespace --wait --timeout 8m >i1.log 2>&1 || { tail -5 i1.log; $K get pods; exit 1; }
hist(){ $H history argocd -o json | jq -r '.[]|"rev \(.revision) \(.status) \(.app_version) \(.description[0:70]|gsub("\n";" "))"'; }
imgs(){ $K get deploy,sts -o jsonpath='{range .items[*]}{.spec.template.spec.containers[0].image}{"\n"}{end}' | grep argoproj/argocd | sort | uniq -c; }
eso(){ cat <<Y | $K apply --server-side --force-conflicts --field-manager='externalsecrets.external-secrets.io/argocd-oidc-secret' -f - >/dev/null
apiVersion: v1
kind: Secret
metadata: {name: argocd-secret, namespace: cicd, labels: {app.kubernetes.io/name: argocd-secret, app.kubernetes.io/instance: $1, app.kubernetes.io/component: $2, app.kubernetes.io/part-of: argocd}}
stringData: {oidc.keycloak.clientSecret: trial-value}
Y
}
state(){ echo "  secret labels: $($K get secret argocd-secret -o json | jq -c '.metadata.labels|{i:."app.kubernetes.io/instance",c:."app.kubernetes.io/component"}'), data keys: $($K get secret argocd-secret -o json | jq -c '.data|keys'); policy has hermes: $($K get cm argocd-rbac-cm -o json | jq '.data["policy.csv"]|contains("hermes-readonly")'); foreign owners of policy.csv: $($K get cm argocd-rbac-cm -o json --show-managed-fields | jq -c '[.metadata.managedFields[]|select(.fieldsV1["f:data"]["f:policy.csv"])|.manager]')"; }
pre(){ $H template "${ARGS[@]}" --set-string global.image.tag=v3.5.13 --api-versions monitoring.coreos.com/v1 --no-hooks > r.yaml 2>r.err; $K apply --server-side --dry-run=server --field-manager=helm -f r.yaml > pre.out 2>&1; echo "  kubectl trial apply rc=$?; conflicts: $(grep -cE 'conflict' pre.out)"; grep -E 'conflict|^- \.' pre.out | cut -c1-170 | sed 's/^/    /'; $H upgrade "${ARGS[@]}" --reset-values --set-string global.image.tag=v3.5.13 --dry-run=server > pre2.out 2>&1; echo "  helm --dry-run=server rc=$?; conflicts: $(grep -c conflict pre2.out)"; }
echo "== control: no other writers"; state; pre
echo "== other writers as on the hub"; kubectl --context $CTX apply -f "$INFRA/argocd/config/argocd-rbac-cm.yaml" 2>&1 | head -2; eso argocd-secret argocd-credentials; state; pre
echo "== argocd_upgrade"; cmd > up.log 2>&1; echo "  rc=$?"; grep -E 'ERROR.*argocd-upgrade|conflict with|conflicts with' up.log | cut -c1-200; hist; imgs
echo "== second argocd_upgrade"; cmd > up2.log 2>&1; echo "  rc=$?: $(grep -E 'ERROR|already' up2.log | head -2 | cut -c1-160)"
echo "== repair: same values in both sources, then helm upgrade"
eso argocd server; python3 - v.yaml > rbac.yaml <<'P'
import sys,subprocess,json
v=json.loads(subprocess.check_output(["yq","-o=json",".configs.rbac",sys.argv[1]]))
print(json.dumps({"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"argocd-rbac-cm","namespace":"cicd","labels":{"app.kubernetes.io/name":"argocd-rbac-cm","app.kubernetes.io/part-of":"argocd"}},"data":{k:v[k] for k in("policy.default","scopes","policy.csv")}}))
P
kubectl --context $CTX apply -f rbac.yaml | head -2; state; pre
$H upgrade "${ARGS[@]}" --reset-values --set-string global.image.tag=v3.5.13 --wait --timeout 8m > fix.log 2>&1; echo "  helm rc=$?"; grep -E 'conflict' fix.log | head -5 | cut -c1-200; hist; imgs; state
echo "== argocd_upgrade afterwards"; cmd > up3.log 2>&1; echo "  rc=$?: $(grep -oE 'ERROR.*|already at.*' up3.log | head -2 | cut -c1-160)"
echo "== both writers run again, then another upgrade"; eso argocd server; kubectl --context $CTX apply -f rbac.yaml | head -1; $H upgrade "${ARGS[@]}" --reset-values --set-string global.image.tag=v3.5.13 --wait --timeout 8m > fix2.log 2>&1; echo "  helm rc=$?"; state; hist | tail -1
