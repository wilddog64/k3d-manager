#!/usr/bin/env bash
set -uo pipefail
D=${1:?work folder with argo-cd-10.10.5.tgz and v.yaml (our rendered values)}; cd "$D" || exit 1
export KUBECONFIG=$D/trial.kubeconfig HELM_CACHE_HOME=$D/hc HELM_CONFIG_HOME=$D/hcfg HELM_DATA_HOME=$D/hd
C=argo-trial-tmp; CTX=k3d-$C; PF=; PR=
cleanup(){ [ -n "$PF" ] && kill $PF 2>/dev/null; [ -n "$PR" ] && kill $PR 2>/dev/null; k3d cluster delete $C >/dev/null 2>&1; echo "cluster deleted; left: $(k3d cluster list --no-headers | wc -l | tr -d ' ')"; }
trap cleanup EXIT
k3d cluster create $C --servers 1 --no-lb --k3s-arg '--disable=traefik@server:0' --kubeconfig-update-default=false --kubeconfig-switch-context=false --wait --timeout 180s >create.log 2>&1 || { tail -5 create.log; exit 1; }
k3d kubeconfig get $C > $KUBECONFIG; chmod 600 $KUBECONFIG
K="kubectl --context $CTX -n cicd"
kubectl --context $CTX version 2>/dev/null | tail -1
H="helm --kube-context $CTX -n cicd"
$H upgrade --install argocd argo-cd-10.10.5.tgz --create-namespace -f v.yaml --wait --timeout 8m >i1.log 2>&1 || { tail -5 i1.log; $K get pods; exit 1; }
ver(){ curl -sk --max-time 2 "$1/api/version" | grep -o '"Version":"[^"]*"'; }
for i in 1 2 3; do $K get deploy,sts -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}' > before.txt && break; done; cat before.txt
cat <<'Y' | $K apply -f - 
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata: {name: trial, namespace: cicd}
spec:
  project: default
  source: {repoURL: https://github.com/argoproj/argocd-example-apps.git, path: guestbook, targetRevision: HEAD}
  destination: {server: https://kubernetes.default.svc, namespace: default}
  syncPolicy: {automated: {}}
Y
for i in $(seq 60); do s=$($K get app trial -o jsonpath='{.status.sync.status}/{.status.health.status}'); [ "$s" = Synced/Healthy ] && break; sleep 3; done; echo "app before: $s"
( while :; do kubectl --context $CTX -n cicd port-forward svc/argocd-server 18480:80 >>pf.log 2>&1; echo "$(date +%s) restarted" >>pfr.log; sleep 1; done ) & PF=$!
$K run inprobe --image=curlimages/curl:8.10.1 --restart=Never --command -- sh -c 'while :; do c=$(curl -sk -o /dev/null -w "%{http_code}" --max-time 2 http://argocd-server/healthz); echo "$(date +%s) $c"; sleep 1; done' >/dev/null
$K wait --for=condition=Ready pod/inprobe --timeout=90s >/dev/null || exit 1
( while :; do echo "$(date +%s) $(curl -sk -o /dev/null -w '%{http_code}' --max-time 2 http://127.0.0.1:18480/healthz)"; sleep 1; done ) > outside.txt & PR=$!
sleep 15
up(){ local t0=$(date +%s); "$@" >step.log 2>&1; local rc=$?; echo "rc=$rc took $(( $(date +%s)-t0 ))s window=$t0"; [ $rc = 0 ] || tail -5 step.log; }
gaps(){ awk -v t=$1 '$1>=t{n++; if($2!="200"){b++; if(!f)f=$1; l=$1}} END{printf "%d probes, %d failed", n,b+0; if(b)printf ", from +%ds to +%ds",f-t,l-t; print ""}' $2; }
echo "== upgrade to v3.5.13"; T=$(date +%s); up $H upgrade argocd argo-cd-10.10.5.tgz -f v.yaml --set-string global.image.tag=v3.5.13 --wait --timeout 8m
sleep 20; $K logs inprobe > inside.txt
echo "inside (service): $(gaps $T inside.txt)"; echo "port-forward path: $(gaps $T outside.txt)"
$K get deploy,sts -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image} ready={.status.readyReplicas}{"\n"}{end}'
echo "version: $(ver http://127.0.0.1:18480)"; $K annotate app trial argocd.argoproj.io/refresh=hard --overwrite >/dev/null; sleep 20; echo "app after: $($K get app trial -o jsonpath='{.status.sync.status}/{.status.health.status} reconciled {.status.reconciledAt}')"
$K get pods --no-headers | awk '{print $1,$2,$3,"restarts",$4}'
echo "== rollback"; T=$(date +%s); up $H rollback argocd 1 --wait --timeout 8m; sleep 15; $K logs inprobe > inside.txt
echo "inside: $(gaps $T inside.txt)"; echo "port-forward: $(gaps $T outside.txt)"; echo "version: $(ver http://127.0.0.1:18480)"; echo "app: $($K get app trial -o jsonpath='{.status.sync.status}/{.status.health.status}')"
