#!/usr/bin/env bash
set -uo pipefail
W=${1:?worktree with the built command}; D=${2:?empty work folder}; mkdir -p "$D"/{home,tmp,state} && cd "$D" || exit 1
export KUBECONFIG=$D/trial.kubeconfig HELM_CACHE_HOME=$D/hc HELM_CONFIG_HOME=$D/hcfg HELM_DATA_HOME=$D/hd
C=argo-trial-tmp; CTX=k3d-$C; PF=; PR=
cleanup(){ [ -n "$PF" ] && kill $PF 2>/dev/null; [ -n "$PR" ] && kill $PR 2>/dev/null; k3d cluster delete $C >/dev/null 2>&1; echo "cluster deleted; left: $(k3d cluster list --no-headers | wc -l | tr -d ' ')"; }
[ "$(k3d cluster list --no-headers | grep -c "^$C ")" = 0 ] || { echo "trial cluster already exists"; exit 1; }
trap cleanup EXIT
echo "start $(date -u +%FT%TZ), load $(sysctl -n vm.loadavg)"
k3d cluster create $C --servers 1 --no-lb --k3s-arg '--disable=traefik@server:0' --kubeconfig-update-default=false --kubeconfig-switch-context=false --wait --timeout 180s >create.log 2>&1 || { tail -5 create.log; exit 1; }
k3d kubeconfig get $C > "$KUBECONFIG"; chmod 600 "$KUBECONFIG"
[ "$(kubectl config get-contexts -o name)" = "$CTX" ] || { echo "kubeconfig holds another cluster"; exit 1; }
K="kubectl --context $CTX -n cicd"; H="helm --kube-context $CTX -n cicd"
cmd(){ env -i HOME="$D/home" PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$D/tmp" KUBECONFIG="$KUBECONFIG" HELM_CACHE_HOME="$HELM_CACHE_HOME" HELM_CONFIG_HOME="$HELM_CONFIG_HOME" HELM_DATA_HOME="$HELM_DATA_HOME" \
  K3DM_STATE_DIR="$D/state" ARGOCD_HUB_CONTEXT="$CTX" ${TAG+ARGOCD_IMAGE_TAG="$TAG"} "$W/scripts/k3d-manager" argocd_upgrade "$@"; }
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
$H upgrade --install argocd argo/argo-cd --version 10.10.5 --create-namespace -f v.yaml --set-string "configs.cm.url=$(cat url.txt)" --set-string 'redisSecretInit.podAnnotations.sidecar\.istio\.io/inject=false' --wait --timeout 8m >i1.log 2>&1 || { tail -5 i1.log; $K get pods; exit 1; }
images(){ $K get deploy,sts -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image} ready={.status.readyReplicas}{"\n"}{end}'; }
monitors(){ $K get servicemonitors.monitoring.coreos.com -o json | jq -r '[.items[].metadata.labels["app.kubernetes.io/version"]]|group_by(.)|map("\(length) ServiceMonitors \(.[0])")|join(", ")'; }
echo "== before"; images; monitors
cat <<'Y' | $K apply -f - >/dev/null
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata: {name: trial, namespace: cicd}
spec:
  project: default
  source: {repoURL: https://github.com/argoproj/argocd-example-apps.git, path: guestbook, targetRevision: HEAD}
  destination: {server: https://kubernetes.default.svc, namespace: default}
  syncPolicy: {automated: {}}
Y
app(){ $K get app trial -o jsonpath='{.status.sync.status}/{.status.health.status}'; }
for i in $(seq 90); do [ "$(app)" = Synced/Healthy ] && break; sleep 2; done; echo "app before: $(app)"; [ "$(app)" = Synced/Healthy ] || exit 1
( while :; do kubectl --context $CTX -n cicd port-forward svc/argocd-server 18480:80 >>pf.log 2>&1; sleep 1; done ) & PF=$!
$K run inprobe --image=curlimages/curl:8.10.1 --restart=Never --command -- sh -c 'while :; do c=$(curl -sk -o /dev/null -w "%{http_code}" --max-time 2 http://argocd-server/healthz); echo "$(date +%s) $c"; sleep 1; done' >/dev/null
$K wait --for=condition=Ready pod/inprobe --timeout=90s >/dev/null || exit 1
( while :; do echo "$(date +%s) $(curl -sk -o /dev/null -w '%{http_code}' --max-time 2 http://127.0.0.1:18480/healthz)"; sleep 1; done ) > outside.txt & PR=$!
for i in $(seq 60); do [ "$(tail -n 5 outside.txt | grep -c ' 200$')" = 5 ] && [ "$($K logs inprobe --tail=5 | grep -c ' 200$')" = 5 ] && break; sleep 1; done
ver(){ local i v; for i in $(seq 15); do v=$(curl -sk --max-time 2 http://127.0.0.1:18480/api/version | jq -r .Version 2>/dev/null); [ -n "$v" ] && break; sleep 1; done; echo "$v"; }
gaps(){ awk -v t=$1 '$1>=t{n++; if($2!="200"){b++; if(!f)f=$1; l=$1}} END{printf "%d probes, %d failed", n,b+0; if(b)printf ", from +%ds to +%ds",f-t,l-t; print ""}' $2; }
report(){ for i in $(seq 60); do [ "$(tail -n 10 outside.txt | grep -c ' 200$')" = 10 ] && break; sleep 1; done; $K logs inprobe > inside.txt; echo "in the cluster: $(gaps $1 inside.txt)"; echo "port-forward:   $(gaps $1 outside.txt)"; echo "version: $(ver); app: $(app)"; images; monitors; }
rev(){ $H status argocd -o json | jq -r .version; }
echo "== dry run"; cmd --dry-run > dry.log 2>&1; echo "rc=$? revision still $(rev)"; grep 'helm upgrade' dry.log
echo "== upgrade, load $(sysctl -n vm.loadavg)"; T=$(date +%s); cmd > up.log 2>&1; R=$?; echo "rc=$R took $(( $(date +%s)-T ))s"; grep -E 'ERROR|WARN|completed|rollback' up.log; [ $R = 0 ] || tail -15 up.log; echo "jq errors: $(grep -c "jq: error" up.log); recorded chart: $(jq -r .chart_version state/argocd-upgrade/*/metadata.json | sort | uniq -c | tr -s " " | tr "\n" ";")"; report $T
echo "== second run"; cmd > again.log 2>&1; echo "rc=$? revision $(rev): $(grep -o 'already at.*' again.log)"
echo "== older version refused"; TAG=v3.5.12 cmd > old.log 2>&1; echo "rc=$? revision $(rev): $(grep ERROR old.log)"
echo "== older chart refused"; cmd --to 10.10.4 > oldc.log 2>&1; echo "rc=$? revision $(rev): $(grep ERROR oldc.log)"
echo "== rollback"; T=$(date +%s); $H rollback argocd 1 --wait --timeout 8m > rb.log 2>&1; echo "rc=$? took $(( $(date +%s)-T ))s"; report $T
echo "leftover values files: $(find "$D/tmp" -name 'argocd-values-*' | wc -l | tr -d ' ')"; echo "end $(date -u +%FT%TZ)"
