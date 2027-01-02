#!/usr/bin/env bats
# agent-audit: allow assert-removed the kubectl download and the scan without curl were the fault itself

SCAN_SCRIPT="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/cve-scan.sh"
CRONJOB_MANIFEST="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/cve-scan-cronjob.yaml"
RBAC_MANIFEST="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/rbac.yaml"
HUB='{"version":"10.21.2","app_version":"v3.6.7"}'
# Report form: trivy 0.63.0, M4, 2027-01-02. CVE-1 is there twice, with both severities; CVE-4 is new.
RUNNING='{"SchemaVersion":2,"Results":[{"Class":"os-pkgs","Vulnerabilities":[{"VulnerabilityID":"CVE-1","Severity":"HIGH"},{"VulnerabilityID":"CVE-2","Severity":"HIGH"}]},{"Class":"lang-pkgs","Vulnerabilities":[{"VulnerabilityID":"CVE-1","Severity":"CRITICAL"},{"VulnerabilityID":"CVE-3","Severity":"CRITICAL"},{"VulnerabilityID":"CVE-5","Severity":"HIGH"}]}]}'
NEWEST='{"SchemaVersion":2,"Results":[{"Class":"os-pkgs","Vulnerabilities":[{"VulnerabilityID":"CVE-2","Severity":"HIGH"},{"VulnerabilityID":"CVE-4","Severity":"HIGH"}]}]}'
CLEAN='{"SchemaVersion":2,"Results":[{"Class":"os-pkgs"}]}'
NO_OS='{"SchemaVersion":2,"Results":[{"Class":"lang-pkgs","Vulnerabilities":[]}]}'

setup() {
  B="${BATS_TEST_TMPDIR}"
  [ -n "$B" ] && [ -d "$B" ]
  mkdir -p "$B/bin"
  ln -s "$(command -v jq)" "$B/bin/jq"
  cat >"$B/bin/kubectl" <<'EOF'
#!/bin/sh
case " $* " in
  *" patch "*) printf '%s\n' "$*" >>"$B/patch.log"; [ "${STUB_PATCH_FAIL:-0}" = 0 ] ;;
  *"helm"*"chart"*) printf '%s' 'argo-cd-10.10.5' ;;
  *"containers[0].image"*) printf '%s' 'quay.io/argoproj/argocd:v3.5.13' ;;
  *"metadata.name"*) printf '%s' cluster-dev ;;
  *"argocd-chart-version"*) printf '%s' "${STUB_DEV_CHART:-10.10.5}" ;;
esac
EOF
  cat >"$B/bin/trivy" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$B/trivy.log"
case "$*" in *argocd:v3.5.13) report="$STUB_RUNNING" ;; *argocd:v3.6.7) report="$STUB_NEWEST" ;; *) exit 9 ;; esac
[ "$report" != fail ] || { printf '%s' '{"SchemaVersion":2,"Results":[{"Class":"os-pkgs"}]}'; exit 1; }
printf '%s' "$report"
EOF
  cat >"$B/bin/curl" <<'EOF'
#!/bin/sh
out=""; data=""; method=GET; fail=0; limit=""; proto=""; url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --fail) fail=1; shift ;;
    -o) out="$2"; shift 2 ;;
    -X) method="$2"; shift 2 ;;
    --data-binary) data="$2"; shift 2 ;;
    --max-time) limit="$2"; shift 2 ;;
    --proto) proto="$2"; shift 2 ;;
    *) url="$1"; shift ;;
  esac
done
case "$method $fail $limit $proto $url" in
  "GET 1 60 =https https://artifacthub.io/api/v1/packages/helm/argo/argo-cd") printf '%s' "$STUB_HUB" >"$out" ;;
  "PUT 1 15  http://push.invalid/metrics/job/k3dm-argocd-cve-scan") [ "${STUB_PUSH_FAIL:-0}" = 0 ] || exit 22; cp "${data#@}" "$B/metrics" ;;
  *) echo "curl stand-in refused: $method $fail $limit $proto $url" >&2; exit 2 ;;
esac
EOF
  cat >"$B/bin/wget" <<'EOF'
#!/bin/sh
printf '%s' "$STUB_HUB"
EOF
  chmod +x "$B/bin/kubectl" "$B/bin/trivy" "$B/bin/curl" "$B/bin/wget"
}

# _scan RUNNING NEWEST HUB [NAME=VALUE...]
_scan() {
  local running="$1" newest="$2" hub="$3"
  shift 3
  rm -f "$B/metrics" "$B/patch.log" "$B/trivy.log"
  run env PATH="$B/bin:/usr/bin:/bin" B="$B" KUBECTL_BIN="$B/bin/kubectl" \
    K3DM_ARGOCD_CVE_SCAN_PUSHGATEWAY_URL=http://push.invalid/metrics/job/k3dm-argocd-cve-scan \
    STUB_RUNNING="$running" STUB_NEWEST="$newest" STUB_HUB="$hub" "$@" /bin/sh "$SCAN_SCRIPT"
  echo "$output"
}

_scans() { wc -l <"$B/trivy.log" | tr -d ' '; }

_stopped_clean() {
  [ "$status" -eq 1 ] && [[ "$output" == *FATAL* ]] && [ ! -e "$B/metrics" ] && [ ! -e "$B/patch.log" ]
}

@test "T1 distinct CVEs are counted once, and only those that the newest version removes" {
  _scan "$RUNNING" "$NEWEST" "$HUB"
  [ "$status" -eq 0 ]
  grep -qxF 'k3dm_argocd_cve_open{severity="HIGH"} 2' "$B/metrics"
  grep -qxF 'k3dm_argocd_cve_open{severity="CRITICAL"} 2' "$B/metrics"
  grep -qxF 'k3dm_argocd_cve_removed_by_upgrade{current="v3.5.13",newest="v3.6.7",chart="10.21.2"} 3' "$B/metrics"
  grep -qxE 'k3dm_argocd_cve_scan_last_success_timestamp_seconds [0-9]{10}' "$B/metrics"
  [ "$(_scans)" = 2 ]
}

@test "T2 the running app version is the newest one: one scan, removed 0, the stages start" {
  _scan "$RUNNING" "$NEWEST" '{"version":"10.21.2","app_version":"v3.5.13"}'
  [ "$status" -eq 0 ]
  [ "$(_scans)" = 1 ]
  grep -qxF 'k3dm_argocd_cve_removed_by_upgrade{current="v3.5.13",newest="v3.5.13",chart="10.21.2"} 0' "$B/metrics"
  [ -s "$B/patch.log" ]
  _scan "$RUNNING" "$NEWEST" '{"version":"10.10.5","app_version":"v3.5.13"}'
  [ "$status" -eq 0 ]
  [ -s "$B/metrics" ]
  [ ! -e "$B/patch.log" ]
}

@test "T3 no CVE: one scan, zeros are pushed, no stage starts" {
  _scan "$CLEAN" "$NEWEST" "$HUB"
  [ "$status" -eq 0 ]
  [ "$(_scans)" = 1 ]
  grep -qxF 'k3dm_argocd_cve_open{severity="HIGH"} 0' "$B/metrics"
  grep -qxF 'k3dm_argocd_cve_open{severity="CRITICAL"} 0' "$B/metrics"
  grep -qxF 'k3dm_argocd_cve_removed_by_upgrade{current="v3.5.13",newest="v3.6.7",chart="10.21.2"} 0' "$B/metrics"
  [ ! -e "$B/patch.log" ]
}

@test "T4 a bad report of either version ends the job without a push or a patch" {
  for bad in "$NO_OS" 'not json' '{"SchemaVersion":2}' '' fail; do
    _scan "$bad" "$NEWEST" "$HUB"
    _stopped_clean
    _scan "$RUNNING" "$bad" "$HUB"
    _stopped_clean
  done
}

@test "T5 a bad answer of Artifact Hub ends the job without a push or a patch" {
  for bad in '' nope '{"version":"10.21.2\"}","app_version":"v3.6.7"}' \
    '{"version":"10.21.2","app_version":"v3.6.7;id"}' \
    '{"version":"10.21.2\n","app_version":"v3.6.7"}' \
    '{"version":"10.21.2","app_version":"v3.6.7\n"}' \
    '{"version":"x10.21.2","app_version":"v3.6.7"}' \
    '{"version":"10.21.2","app_version":"id;v3.6.7"}' \
    '{"version":"10.21.2"}'; do
    _scan "$RUNNING" "$NEWEST" "$bad"
    _stopped_clean
    [ "$(_scans)" = 1 ]
  done
}

@test "T6 a failed push ends the job before any patch" {
  _scan "$RUNNING" "$NEWEST" "$HUB" STUB_PUSH_FAIL=1
  _stopped_clean
  [ "$(_scans)" = 2 ]
}

@test "T7 a missing program or address is named before any scan" {
  for missing in kubectl trivy jq curl; do
    mkdir -p "$B/only"
    for item in kubectl trivy jq curl; do ln -s "$B/bin/$item" "$B/only/$item"; done
    rm "$B/only/$missing"
    _scan "$RUNNING" "$NEWEST" "$HUB" PATH="$B/only"
    _stopped_clean
    [[ "$output" == *"missing: $missing"* ]] || false
    [ ! -e "$B/trivy.log" ]
    rm -r "$B/only"
  done
  _scan "$RUNNING" "$NEWEST" "$HUB" K3DM_ARGOCD_CVE_SCAN_PUSHGATEWAY_URL=
  _stopped_clean
  [[ "$output" == *"missing: K3DM_ARGOCD_CVE_SCAN_PUSHGATEWAY_URL"* ]] || false
  [ ! -e "$B/trivy.log" ]
}

@test "T8 a major upgrade is held, the same major is patched, a failed patch fails the job" {
  _scan "$RUNNING" "$NEWEST" "$HUB" STUB_DEV_CHART=7.8.1
  [ "$status" -eq 0 ]
  [[ "$output" == *"major upgrade 7.8.1 -> 10.21.2 held"* ]] || false
  [[ "$output" == *"Done: no cluster patched to 10.21.2"* ]] || false
  [ ! -e "$B/patch.log" ]
  _scan "$RUNNING" "$NEWEST" "$HUB"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Done: patched to 10.21.2"* ]] || false
  grep -qF 'patch secret cluster-dev' "$B/patch.log"
  grep -qF '"argocd-chart-version":"10.21.2"' "$B/patch.log"
  _scan "$RUNNING" "$NEWEST" "$HUB" STUB_PATCH_FAIL=1
  [ "$status" -eq 1 ]
  [[ "$output" == *"STAGE dev: patch failed"* ]] || false
}

@test "T9 the job has no key, its own tools, fixed images and limits" {
  _q() { yq -r "$1" "$CRONJOB_MANIFEST"; }
  spec='.spec.jobTemplate.spec'; pod="$spec.template.spec"
  run grep -c secretKeyRef "$CRONJOB_MANIFEST"
  [ "$output" = 0 ]
  [ "$(_q "$spec.activeDeadlineSeconds")" = 1800 ]
  [ "$(_q "$spec.ttlSecondsAfterFinished")" = 90000 ]
  [ "$(_q "$pod.securityContext.fsGroup")" = 65534 ]
  [ "$(_q "$pod.securityContext.runAsNonRoot")" = true ]
  [ "$(_q "$pod.securityContext.runAsUser")" = 65534 ]
  run grep -E 'runAsNonRoot: false|runAsUser: 0' "$CRONJOB_MANIFEST"
  [ "$status" -eq 1 ]
  [ "$(_q "$pod.initContainers[0].image")" = aquasec/trivy:0.63.0 ]
  [[ "$(_q "$pod.initContainers[0].command[2]")" == "cp /usr/local/bin/trivy /tools/trivy"* ]] || false
  [ "$(_q "$pod.containers[0].image")" = docker.io/alpine/k8s:1.33.13@sha256:e521cee1f1cb8699bc6e906b4ce6fe50e84addae97f52d5dcf05d3974002ac26 ]
  [ "$(_q "$pod.containers[0].volumeMounts[] | select(.name == \"tools\") | .mountPath + \" \" + (.readOnly | tostring)")" = "/tools true" ]
  [[ "$(_q "$pod.containers[0].env[] | select(.name == \"PATH\") | .value")" == /tools:* ]] || false
  [ "$(_q "$pod.containers[0].env[] | select(.name == \"HOME\") | .value")" = /tmp ]
  [ "$(_q "$pod.containers[0].env[] | select(.name == \"K3DM_ARGOCD_CVE_SCAN_PUSHGATEWAY_URL\") | .value")" = http://prometheus-pushgateway.monitoring:9091/metrics/job/k3dm-argocd-cve-scan ]
}

@test "cve scan does not create or patch an infra cluster-secret stage" {
  _scan "$RUNNING" "$NEWEST" "$HUB"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Hub self-upgrade is external"* ]] || false
  [ "$(wc -l <"$B/patch.log" | tr -d ' ')" = 1 ]
}

@test "cve scanner is authorized only to read the Hub deployment" {
  run grep -A2 -F 'resources: ["deployments"]' "$RBAC_MANIFEST"
  [ "$status" -eq 0 ]
  [[ "$output" == *'verbs: ["get"]'* ]]
}
