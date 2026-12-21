#!/usr/bin/env bats
setup() {
  sed '/^_load_access$/,$d' "$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh" >"$BATS_TEST_TMPDIR/functions.sh"
  . "$BATS_TEST_TMPDIR/functions.sh"
  log="$BATS_TEST_TMPDIR/patches"
  [[ "$log" == "$BATS_TEST_TMPDIR/patches" ]]
  sync='Synced|Healthy'; ready=1; image=repo@old; minimum=10
  _hub() {
    case "$*" in
      *'patch configmap'*) echo "$*" >>"$log";;
      *'.data.state}'*) echo promotion_requested;;
      *'.data.service}'*) echo shopping-cart-frontend;;
      *'.data.to_digest}'*) echo sha256:fixture;;
      *'.data.created_at}'*) echo 2024-02-29T00:00:00Z;;
      *'.status.sync.status}'*) echo "$sync";;
      *) return 1;;
    esac
  }
  _app() {
    case "$*" in
      *'.spec.minReadySeconds}'*) echo "$minimum";;
      *'.status.readyReplicas}'*) echo "$ready";;
      *'containers[0].image}'*) echo "$image";;
      *) echo 1;;
    esac
  }
}
@test "convergence failures stay pending until the bounded interval expires" {
  for reason in deployment_digest_mismatch deployment_not_fully_ready argocd_not_synced_or_healthy; do
    case "$reason" in deployment_not_fully_ready) ready=0;; argocd_not_synced_or_healthy) sync=Progressing;; esac
    : >"$log"
    VERIFY_NOW=1709165100 run _verify_event example
    [ "$status" = 0 ]; [[ "$output" == "pending example $reason" ]]; [ ! -s "$log" ]
    VERIFY_NOW=1709166100 run _verify_event example
    [ "$status" = 0 ]; grep -F "\"state\":\"failed\"" "$log"; grep -F "$reason" "$log"
  done
}
@test "a converged pin is applied immediately and manual review is immediate" {
  image=repo@sha256:fixture
  VERIFY_NOW=1709165100 _verify_event example
  grep -F verified_synced_healthy_digest "$log"
  minimum=0
  VERIFY_NOW=1709165100 _verify_event example
  grep -F min_ready_seconds_not_configured "$log"
}

@test "access loader writes a complete private kubeconfig and _app uses it" {
  local tmp="$BATS_TEST_TMPDIR/kubeconfig-tmp" capture="$BATS_TEST_TMPDIR/captured" log="$BATS_TEST_TMPDIR/kubectl-argv"
  [[ "$tmp" == "$BATS_TEST_TMPDIR/kubeconfig-tmp" ]]
  mkdir -p "$tmp"
  cat >"$BATS_TEST_TMPDIR/kubectl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$KUBECTL_TEST_LOG"
cp "$2" "$KUBECONFIG_CAPTURE"
EOF
  chmod +x "$BATS_TEST_TMPDIR/kubectl"
  KUBECTL_TEST_LOG="$log" KUBECONFIG_CAPTURE="$capture" APP_KUBECONFIG_TMPDIR="$tmp" \
    TEST_SERVER_B64="$(printf '%s' 'https://192.0.2.20:6443' | base64)" \
    TEST_CONFIG_B64="$(printf '%s' '{"bearerToken":"verify-token","tlsClientConfig":{"caData":"QUJD"}}' | base64)" \
    run bash -c '
      sed '\''/^_load_access$/,$d'\'' "$1" >"$BATS_TEST_TMPDIR/functions.sh"
      . "$BATS_TEST_TMPDIR/functions.sh"
      _hub() { case "$*" in *jsonpath*=*server*) printf %s "$TEST_SERVER_B64";; *) printf %s "$TEST_CONFIG_B64";; esac; }
      KUBECTL_BIN="$2"
      _load_access
      before="$(umask)"
      _app get ns
      [ "$(umask)" = "$before" ]
    ' _ "$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh" "$BATS_TEST_TMPDIR/kubectl"
  [ "$status" -eq 0 ]
  grep -q '^current-context: app-cluster-context$' "$capture"
  grep -q 'certificate-authority-data: "QUJD"' "$capture"
  grep -q 'token: "verify-token"' "$capture"
  grep -q -- '--kubeconfig ' "$log"
  run grep -q 'verify-token' "$log"
  [ "$status" -eq 1 ]
  [ -z "$(find "$tmp" -mindepth 1 -print -quit)" ]
}

_make_verify_access_probe() {
  local dir="$1" script="${VERIFY_SCRIPT:-$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh}"
  mkdir -p "$dir/wrappers"
  sed '/^_load_access$/,$d' "$script" >"$dir/functions.sh"
  for _cmd in base64 sed mktemp rm cp; do
    _real="$(command -v "$_cmd")"
    cat >"$dir/wrappers/$_cmd" <<EOF
#!/bin/sh
printf '%s %s\\n' '$_cmd' "\$*" >>"\$ARGV_LOG"
exec "$_real" "\$@"
EOF
    chmod +x "$dir/wrappers/$_cmd"
  done
  cat >"$dir/kubectl" <<'EOF'
#!/bin/sh
printf 'kubectl %s\n' "$*" >>"$ARGV_LOG"
case "$1" in
  --kubeconfig)
    printf '%s\n' "$2" >"$OBSERVED_FILE"
    cp "$2" "$CAPTURE_FILE"
    case "${PROBE_MODE:-ok}" in
      fail) exit 7 ;;
      term) kill -TERM "$PPID"; exit 0 ;;
    esac
    ;;
esac
exit 0
EOF
  chmod +x "$dir/kubectl"
  cat >"$dir/run.sh" <<'EOF'
#!/bin/bash
set -eu
. "$VERIFY_FUNCTIONS"
KUBECTL_BIN="$VERIFY_KUBECTL_BIN"
_hub() {
  case "$*" in
    *server*) printf '%s' "$TEST_SERVER_B64" ;;
    *) printf '%s' "$TEST_CONFIG_B64" ;;
  esac
}
_before="$(umask)"
_load_access
[ "$(umask)" = "$_before" ] || exit 90
if [ -n "${APP_KUBECONFIG_DIR:-}" ]; then
  printf '%s\n' "$APP_KUBECONFIG_DIR" >"$OBSERVED_DIR"
  find "$APP_KUBECONFIG_DIR" -prune -perm 700 | grep -q . || exit 91
  find "$APP_KUBECONFIG_FILE" -prune -perm 600 | grep -q . || exit 92
fi
_app get ns
EOF
  chmod +x "$dir/run.sh"
}

_run_verify_access_probe() {
  local probe="$1" mode="$2" server="$3" config="$4"
  local server_b64
  if [ "$server" = __newline__ ]; then server_b64="$(printf 'https://192.0.2.30:6443\n' | base64)"; else server_b64="$(printf '%s' "$server" | base64)"; fi
  run env -i TMPDIR="${TMPDIR:-/tmp}" PATH="$probe/wrappers:$PATH" \
    VERIFY_FUNCTIONS="$probe/functions.sh" VERIFY_KUBECTL_BIN="$probe/kubectl" \
    APP_KUBECONFIG_TMPDIR="$BATS_TEST_TMPDIR/kubeconfig-tmp" \
    TEST_SERVER_B64="$server_b64" TEST_CONFIG_B64="$(printf '%s' "$config" | base64)" \
    PROBE_MODE="$mode" ARGV_LOG="$probe/argv.log" OBSERVED_DIR="$probe/dir" OBSERVED_FILE="$probe/file" CAPTURE_FILE="$probe/config" \
    /bin/bash "$probe/run.sh"
}

@test "verifier loader preserves umask and creates mode 0700/0600 files" {
  local probe="$BATS_TEST_TMPDIR/verify-mode"
  [[ "$BATS_TEST_TMPDIR/kubeconfig-tmp" == "$BATS_TEST_TMPDIR/kubeconfig-tmp" ]]
  mkdir -p "$BATS_TEST_TMPDIR/kubeconfig-tmp"
  _make_verify_access_probe "$probe"
  _run_verify_access_probe "$probe" ok https://192.0.2.30:6443 '{"bearerToken":"verify-argv-token"}'
  [ "$status" -eq 0 ]
  local dir file
  dir="$(cat "$probe/dir")"
  file="$(cat "$probe/file")"
  [[ "$file" == "$dir/config" ]]
  [ ! -e "$dir" ]
}

@test "verifier access directory is removed after failure and TERM exits 143" {
  local probe="$BATS_TEST_TMPDIR/verify-cleanup" mode expected
  mkdir -p "$BATS_TEST_TMPDIR/kubeconfig-tmp"
  _make_verify_access_probe "$probe"
  for mode in fail term; do
    _run_verify_access_probe "$probe" "$mode" https://192.0.2.30:6443 '{"bearerToken":"verify-argv-token","insecure":true}'
    if [ "$mode" = fail ]; then expected=7; else expected=143; fi
    [ "$status" -eq "$expected" ] || { printf 'mode=%s status=%s output=%s\n' "$mode" "$status" "$output"; return 1; }
    [ ! -e "$(cat "$probe/dir")" ]
  done
}

@test "verifier loader external argv never contains the bearer token" {
  local probe="$BATS_TEST_TMPDIR/verify-argv"
  mkdir -p "$BATS_TEST_TMPDIR/kubeconfig-tmp"
  _make_verify_access_probe "$probe"
  _run_verify_access_probe "$probe" ok https://192.0.2.30:6443 '{"bearerToken":"verify-argv-token"}'
  [ "$status" -eq 0 ]
  run grep -F 'verify-argv-token' "$probe/argv.log"
  [ "$status" -eq 1 ]
}

@test "verifier rejects malformed server and token values before writing kubeconfig" {
  local probe="$BATS_TEST_TMPDIR/verify-malformed" config failures=0
  mkdir -p "$BATS_TEST_TMPDIR/kubeconfig-tmp"
  _make_verify_access_probe "$probe"
  for config in '{"bearerToken":"valid-token"}' '{"bearerToken":"bad token"}' '{"bearerToken":"bad$token"}'; do
    : >"$probe/argv.log"
    local server=https://192.0.2.30:6443
    if [ "$config" = '{"bearerToken":"valid-token"}' ]; then server=__newline__; fi
    _run_verify_access_probe "$probe" ok "$server" "$config"
    if [ "$status" -ne 1 ] || [[ "$output" != *malformed* ]]; then failures=1; fi
    run grep -q '^kubectl --kubeconfig ' "$probe/argv.log"
    if [ "$status" -ne 1 ]; then failures=1; fi
    [ -z "$(find "$BATS_TEST_TMPDIR/kubeconfig-tmp" -mindepth 1 -print -quit)" ] || failures=1
  done
  [ "$failures" -eq 0 ]
}

@test "verifier insecure secret produces the insecure kubeconfig shape" {
  if ! sed --version >/dev/null 2>&1; then skip "insecure secret parsing needs GNU sed alternation; this host has BSD sed"; fi
  local probe="$BATS_TEST_TMPDIR/verify-insecure"
  mkdir -p "$BATS_TEST_TMPDIR/kubeconfig-tmp"
  _make_verify_access_probe "$probe"
  _run_verify_access_probe "$probe" ok https://192.0.2.30:6443 '{"bearerToken":"verify-argv-token","insecure":true}'
  [ "$status" -eq 0 ]
  [ ! -e "$(cat "$probe/file")" ]
  grep -q '^    insecure-skip-tls-verify: true$' "$probe/config"
  grep -q '^current-context: app-cluster-context$' "$probe/config"
}

@test "verifier plain secret leaves cluster TLS fields unset" {
  local probe="$BATS_TEST_TMPDIR/verify-plain"
  mkdir -p "$BATS_TEST_TMPDIR/kubeconfig-tmp"
  _make_verify_access_probe "$probe"
  _run_verify_access_probe "$probe" ok https://192.0.2.30:6443 '{"bearerToken":"verify-argv-token"}'
  [ "$status" -eq 0 ]
  run grep -E 'certificate-authority-data|insecure-skip-tls-verify' "$probe/config"
  [ "$status" -eq 1 ]
  grep -q '^current-context: app-cluster-context$' "$probe/config"
}

@test "cve notify: cronjob manifest wires the three env vars" {
  local manifest="$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  yq e -e 'select(.metadata.name == "cve-remediation-verify") | .spec.jobTemplate.spec.template.spec.containers[] | select(.name == "verifier") | .env[] | select(.name == "K3DM_SLACK_WEBHOOK_URL") | .valueFrom.secretKeyRef | (.name == "platform-ops-notifications" and .key == "slack-incoming-webhook-url" and .optional == true)' "$manifest"
  yq e -e 'select(.metadata.name == "cve-remediation-verify") | .spec.jobTemplate.spec.template.spec.containers[] | select(.name == "verifier") | .env[] | select(.name == "CVE_REMEDIATION_NOTIFY") | .value == "all"' "$manifest"
  yq e -e 'select(.metadata.name == "cve-remediation-verify") | .spec.jobTemplate.spec.template.spec.containers[] | select(.name == "verifier") | .env[] | select(.name == "CVE_REMEDIATION_GRAFANA_URL") | .value == "https://grafana.3ai-talk.org/d/cve-autopatch"' "$manifest"
  [ "$(yq ea '[.] | length' "$manifest")" -gt 1 ]
  [ "$(yq ea '[select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.containers[].env[] | select(.name == "CVE_REMEDIATION_NOTIFY" or .name == "CVE_REMEDIATION_GRAFANA_URL" or .name == "K3DM_SLACK_WEBHOOK_URL")] | length' "$manifest")" -eq 0 ]
}

@test "cve notify: terminal transition marks the event pending in the same patch" {
  for state in applied failed manual_review; do
    : >"$log"
    _set_state synthetic "$state" fixture_reason
    [ "$(wc -l <"$log" | tr -d ' ')" -eq 1 ]
    grep -F '"notify_pending":"true"' "$log"
    grep -F '"notify_attempts":"0"' "$log"
    grep -F "\"state\":\"$state\"" "$log"
  done
}

_notify_event_json() {
  local name="$1" state="$2" pending="$3" created="$4" cves_json="${5:-\"HIGH|CVE-0001-0001|1.0\"}" reason="${6:-verified}" attempts="${7:-0}"
  jq -cn --arg name "$name" --arg state "$state" --arg pending "$pending" --arg created "$created" \
    --arg service "synthetic-cve-notify-test" --arg reason "$reason" --arg attempts "$attempts" \
    --arg ev '{"id":"event-id","service":"event-service","cluster":"ubuntu-hostinger","namespace":"shopping-cart-apps","image_repository":"ghcr.io/example/app","to_image":"ghcr.io/example/app:sha-abc@sha256:0123","requested_at":"2026-01-02T03:04:05Z","cve_ids":"HIGH|CVE-0001-0001|1.0;CRITICAL|CVE-0002-0002|2.0"}' \
    --argjson cves "$cves_json" \
    '{metadata:{name:$name,creationTimestamp:$created},data:{created_at:$created,state:$state,service:$service,to_digest:"sha256:0123",reason:$reason,notify_pending:$pending,notify_attempts:$attempts,applied_at:(if $state=="applied" then "2026-01-02T03:10:05Z" else null end),"event.json":($ev|fromjson|.cve_ids=$cves|tojson)}}'
}

_notify_fixture_init() {
  local dir="$BATS_TEST_TMPDIR/notify-fixture"
  mkdir -p "$dir/tmp" "$dir/bin"
  printf '{"items":[]}\n' >"$dir/state.json"
  : >"$dir/patches"; : >"$dir/curl.log"; : >"$dir/curl.stdin"; printf 0 >"$dir/curl.count"
  cat >"$dir/kubectl" <<'KUBECTL'
#!/bin/sh
set -eu
case "$*" in
  *'get secret cluster-ubuntu-hostinger'*server*) printf '%s' "$TEST_SERVER_B64" ;;
  *'get secret cluster-ubuntu-hostinger'*config*) printf '%s' "$TEST_CONFIG_B64" ;;
  *'get configmaps'*'-o json') cat "$NOTIFY_STATE" ;;
  *'get configmaps'*jsonpath*) jq -r '.items[] | select(.data.state=="promotion_requested") | [.data.state,.metadata.name] | @tsv' "$NOTIFY_STATE" | tr '\t' ' ' ;;
  *'patch configmap'*)
    name="$5"; patch="$9"
    printf '%s\n' "$patch" >>"$NOTIFY_PATCHES"
    jq --arg name "$name" --argjson patch "$patch" '(.items[] | select(.metadata.name==$name) | .data) += $patch.data' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp"
    mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
    ;;
  *'delete configmap'*)
    name="$5"
    jq --arg name "$name" '.items |= map(select(.metadata.name!=$name))' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp"
    mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
    ;;
  *) echo "unexpected kubectl: $*" >&2; exit 90 ;;
esac
KUBECTL
  cat >"$dir/bin/curl" <<'CURL'
#!/bin/sh
set -eu
cfg=""
printf 'argv' >>"$NOTIFY_CURL_LOG"
for arg in "$@"; do printf '\t%s' "$arg" >>"$NOTIFY_CURL_LOG"; [ "$arg" = --config ] && next=1 || { if [ "${next:-0}" = 1 ]; then cfg="$arg"; next=0; fi; }; done
printf '\n' >>"$NOTIFY_CURL_LOG"
if [ -n "$cfg" ]; then
  mode="$(python3 -c "import os,sys; print('%04o' % (os.stat(sys.argv[1]).st_mode & 0o777))" "$cfg")"
  printf 'mode=%s\n' "$mode" >>"$NOTIFY_CURL_LOG"
  cat "$cfg" >>"$NOTIFY_CURL_LOG"
fi
cat >>"$NOTIFY_CURL_STDIN"; printf '\n' >>"$NOTIFY_CURL_STDIN"
count="$(cat "$NOTIFY_CURL_COUNT")"; count=$((count+1)); printf %s "$count" >"$NOTIFY_CURL_COUNT"
if [ "${CURL_FAIL_FIRST:-0}" = 1 ] && [ "$count" -eq 1 ]; then exit 22; fi
[ "${CURL_FAIL:-0}" = 0 ]
CURL
  chmod +x "$dir/kubectl" "$dir/bin/curl"
  VERIFY_SCRIPT="$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh"
  NOTIFY_STATE="$dir/state.json" NOTIFY_PATCHES="$dir/patches" NOTIFY_CURL_LOG="$dir/curl.log" NOTIFY_CURL_STDIN="$dir/curl.stdin" NOTIFY_CURL_COUNT="$dir/curl.count"
  KUBECTL_BIN="$dir/kubectl" APP_KUBECONFIG_TMPDIR="$dir/tmp"
  TEST_SERVER_B64="$(printf '%s' 'https://192.0.2.20:6443' | base64)"
  TEST_CONFIG_B64="$(printf '%s' '{"bearerToken":"fixture-token"}' | base64)"
  PATH="$dir/bin:$PATH"
  . "$BATS_TEST_TMPDIR/functions.sh"
  KUBECTL_BIN="$dir/kubectl"
  export NOTIFY_STATE NOTIFY_PATCHES NOTIFY_CURL_LOG NOTIFY_CURL_STDIN NOTIFY_CURL_COUNT KUBECTL_BIN APP_KUBECONFIG_TMPDIR TEST_SERVER_B64 TEST_CONFIG_B64
}

_notify_add_event() {
  local name="$1" state="$2" pending="$3" created="$4" cves="${5:-\"HIGH|CVE-0001-0001|1.0\"}" reason="${6:-verified}" attempts="${7:-0}"
  local event
  event="$(_notify_event_json "$name" "$state" "$pending" "$created" "$cves" "$reason" "$attempts")"
  jq --argjson event "$event" '.items += [$event]' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp"
  mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
}

_notify_count_curls() { grep -c '^argv' "$NOTIFY_CURL_LOG" || true; }

@test "cve notify: posts once for a pending applied event and marks it sent" {
  _notify_fixture_init
  _notify_add_event event-applied applied true 2026-01-02T03:05:00Z
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all CVE_REMEDIATION_GRAFANA_URL=https://grafana.example/cve run _notify_pending_events
  [ "$status" -eq 0 ]; [ "$(_notify_count_curls)" -eq 1 ]
  jq -e '.text | contains("synthetic-cve-notify-test") and contains("shopping-cart-apps") and contains("verified") and contains("CVE-0001-0001") and contains("sha256:0123") and contains("requested") and contains("applied") and contains("grafana.example/cve")' "$NOTIFY_CURL_STDIN"
  jq -e '.text | contains("CVE auto-patch deployed:") and (contains("CVE auto-patch applied:") | not) and contains("CVE re-scan: pending")' "$NOTIFY_CURL_STDIN"
  [ "$(jq -r '.items[0].data.notify_pending' "$NOTIFY_STATE")" = sent ]
  : >"$NOTIFY_CURL_LOG"; : >"$NOTIFY_CURL_STDIN"
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; [ "$(_notify_count_curls)" -eq 0 ]
}

@test "cve notify: applied notice shows stored re-scan state; failure and review notices omit it" {
  _notify_fixture_init
  _notify_add_event event-still applied true 2026-01-02T03:05:00Z
  jq '.items[0].data.security_verification_state="still_detected"' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp" && mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]
  jq -e '.text | contains("CVE re-scan: still_detected") and (contains("CVE re-scan: pending") | not)' "$NOTIFY_CURL_STDIN"
  _notify_fixture_init
  _notify_add_event event-failed failed true 2026-01-02T03:05:00Z
  _notify_add_event event-review manual_review true 2026-01-02T03:06:00Z
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]
  [ "$(_notify_count_curls)" -eq 2 ]
  grep -q 'action needed' "$NOTIFY_CURL_STDIN"
  run grep -c 'CVE re-scan:' "$NOTIFY_CURL_STDIN"
  [ "$output" = 0 ]
}

@test "cve notify: failures are marked action needed" {
  _notify_fixture_init
  _notify_add_event event-failed failed true 2026-01-02T03:05:00Z
  _notify_add_event event-review manual_review true 2026-01-02T03:06:00Z
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ] || { printf "notify status=%s output=%s curls=%s state=%s patches=%s\n" "$status" "$output" "$(_notify_count_curls)" "$(cat "$NOTIFY_STATE")" "$(cat "$NOTIFY_PATCHES")"; return 1; }; [ "$(_notify_count_curls)" -eq 2 ]
  grep -F 'action needed' "$NOTIFY_CURL_STDIN"
  [ "$(jq -r '[.items[].data.notify_pending] | all(. == "sent")' "$NOTIFY_STATE")" = true ]
}

@test "cve notify: modes, unknown values and missing URL" {
  _notify_fixture_init
  _notify_add_event off-event failed true 2026-01-02T03:05:00Z
  CVE_REMEDIATION_NOTIFY=off run _notify_pending_events
  [ "$status" -eq 0 ]; [ "$(_notify_count_curls)" -eq 0 ]; [ "$(jq -r '.items[0].data.notify_pending' "$NOTIFY_STATE")" = skipped ]; [ -z "$output" ]
  _notify_fixture_init; _notify_add_event unknown-event failed true 2026-01-02T03:05:00Z
  CVE_REMEDIATION_NOTIFY=bogus run _notify_pending_events
  [ "$status" -eq 0 ]; [ "$(_notify_count_curls)" -eq 0 ]; [ "$output" = "[cve-notify] unknown mode 'bogus', treating as off" ]
  _notify_fixture_init
  for i in 1 2 3 4 5 6; do _notify_add_event "applied-$i" applied true "2026-01-02T03:0$i:00Z"; done
  _notify_add_event failed-event failed true 2026-01-02T03:07:00Z
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=failures run _notify_pending_events
  [ "$status" -eq 0 ]; [ "$(_notify_count_curls)" -eq 1 ]; [ "$(jq -r '[.items[]|select(.data.state=="applied")|.data.notify_pending] | all(.=="skipped")' "$NOTIFY_STATE")" = true ]; jq -e '.items[] | select(.metadata.name=="failed-event") | .data.notify_pending=="sent"' "$NOTIFY_STATE"
  _notify_fixture_init; _notify_add_event missing-url failed true 2026-01-02T03:05:00Z
  CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 1 ]; [[ "$output" == *'Slack webhook URL not configured; 1 event(s) pending'* ]]
  [ "$(jq -r '.items[0].data.notify_attempts' "$NOTIFY_STATE")" = 1 ]; [ "$(jq -r '.items[0].data.notify_pending' "$NOTIFY_STATE")" = true ]
  _notify_fixture_init; CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "cve notify: Slack failure retries, gives up and never fails the job" {
  _notify_fixture_init; _notify_add_event end-to-end applied true 2026-01-02T03:05:00Z
  script="$VERIFY_SCRIPT"; CURL_FAIL=1; export CURL_FAIL
  before_all="$(jq -c '.items[0].data | {state,reason,applied_at}' "$NOTIFY_STATE")"
  for expected in 1 2 3 4 5; do
    run env K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all NOTIFY_STATE="$NOTIFY_STATE" NOTIFY_PATCHES="$NOTIFY_PATCHES" NOTIFY_CURL_LOG="$NOTIFY_CURL_LOG" NOTIFY_CURL_STDIN="$NOTIFY_CURL_STDIN" NOTIFY_CURL_COUNT="$NOTIFY_CURL_COUNT" APP_KUBECONFIG_TMPDIR="$APP_KUBECONFIG_TMPDIR" TEST_SERVER_B64="$TEST_SERVER_B64" TEST_CONFIG_B64="$TEST_CONFIG_B64" KUBECTL_BIN="$KUBECTL_BIN" PATH="$PATH" /bin/sh "$script"
    [ "$status" -eq 0 ]; [ "$(jq -r '.items[0].data.notify_attempts' "$NOTIFY_STATE")" -eq "$expected" ]
  done
  [ "$(jq -r '.items[0].data.notify_pending' "$NOTIFY_STATE")" = failed ]
  [ "$(jq -c '.items[0].data | {state,reason,applied_at}' "$NOTIFY_STATE")" = "$before_all" ]
  before="$(jq -c '.items[0].data | {state,reason,applied_at}' "$NOTIFY_STATE")"
  curl_before="$(_notify_count_curls)"
  run env K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all NOTIFY_STATE="$NOTIFY_STATE" NOTIFY_PATCHES="$NOTIFY_PATCHES" NOTIFY_CURL_LOG="$NOTIFY_CURL_LOG" NOTIFY_CURL_STDIN="$NOTIFY_CURL_STDIN" NOTIFY_CURL_COUNT="$NOTIFY_CURL_COUNT" APP_KUBECONFIG_TMPDIR="$APP_KUBECONFIG_TMPDIR" TEST_SERVER_B64="$TEST_SERVER_B64" TEST_CONFIG_B64="$TEST_CONFIG_B64" KUBECTL_BIN="$KUBECTL_BIN" PATH="$PATH" /bin/sh "$script"
  [ "$status" -eq 0 ]; [ "$(_notify_count_curls)" -eq "$curl_before" ]; [ "$(jq -c '.items[0].data | {state,reason,applied_at}' "$NOTIFY_STATE")" = "$before" ]
  _notify_fixture_init; _notify_add_event first failed true 2026-01-02T03:05:00Z; _notify_add_event second failed true 2026-01-02T03:06:00Z
  CURL_FAIL_FIRST=1; CURL_FAIL=0; export CURL_FAIL_FIRST CURL_FAIL; K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all _notify_pending_events || true
  [ "$(jq -r '.items[]|select(.metadata.name=="first").data.notify_pending' "$NOTIFY_STATE")" = true ] || { cat "$NOTIFY_STATE"; cat "$NOTIFY_CURL_LOG"; return 1; }
  [ "$(jq -r '.items[]|select(.metadata.name=="first").data.notify_attempts' "$NOTIFY_STATE")" = 1 ]
  [ "$(jq -r '.items[]|select(.metadata.name=="second").data.notify_pending' "$NOTIFY_STATE")" = sent ]
}

@test "cve notify: only pending events are posted" {
  _notify_fixture_init
  _notify_add_event historical-a applied null 2026-01-02T03:01:00Z
  _notify_add_event historical-b applied null 2026-01-02T03:02:00Z
  _notify_add_event historical-c applied null 2026-01-02T03:03:00Z
  _notify_add_event only-pending applied true 2026-01-02T03:04:00Z
  jq '.items |= map(if .metadata.name|startswith("historical-") then del(.data.notify_pending) else . end)' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp" && mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; jq -e 'select(.text|contains("only-pending"))' "$NOTIFY_CURL_STDIN"; [ -z "$(grep 'historical-' "$NOTIFY_CURL_STDIN")" ]; [ "$(wc -l <"$NOTIFY_CURL_STDIN" | tr -d ' ')" -eq 1 ]
}

@test "cve notify: payload is built safely and bounded" {
  _notify_fixture_init
  tricky='quote " slash \\ newline
$(touch "'$BATS_TEST_TMPDIR'/injected")'
  _notify_add_event dangerous failed true 2026-01-02T03:05:00Z '"HIGH|CVE-0001-0001|1;HIGH|CVE-0001-0001|1;HIGH|CVE-0002-0002|1"' "$tricky"
  jq --arg bad "$tricky" '.items[0].data.service=$bad | (.items[0].data["event.json"] |= (fromjson | .cve_ids=$bad | tojson))' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp" && mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; [ ! -e "$BATS_TEST_TMPDIR/injected" ]; jq -e 'keys==["text"]' <(cat "$NOTIFY_CURL_STDIN"); jq -e --arg bad "$tricky" '.text|contains($bad)' <(cat "$NOTIFY_CURL_STDIN")
  _notify_fixture_init
  cve_list=""; i=1; while [ "$i" -le 15 ]; do cve_list="${cve_list}${cve_list:+;}HIGH|CVE-$(printf '%04d' "$i")-0001|1"; i=$((i+1)); done
  i=1; while [ "$i" -le 10 ]; do cve_list="${cve_list};CRITICAL|CVE-$(printf '%04d' "$i")-0001|1"; i=$((i+1)); done
  _notify_add_event many failed true 2026-01-02T03:05:00Z "\"$cve_list\"" "$(printf '%0400d' 1)"
  _notify_add_event plain failed true 2026-01-02T03:06:00Z '"3 HIGH/CRITICAL CVEs"' reason
  _notify_add_event nonstring failed true 2026-01-02T03:07:00Z '42' reason 07
  _notify_add_event nonstring-array failed true 2026-01-02T03:08:00Z '["CVE-1"]' reason x
  _notify_add_event nonstring-object failed true 2026-01-02T03:09:00Z '{"a":"CVE-1"}' reason 0
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; grep -F '+5 more' "$NOTIFY_CURL_STDIN"; grep -F '3 HIGH/CRITICAL CVEs' "$NOTIFY_CURL_STDIN"; jq -e -s '[.[].text | select(contains("event: many")) | contains("CVE-0001-0001, CVE-0002-0001, CVE-0003-0001, CVE-0004-0001, CVE-0005-0001, CVE-0006-0001, CVE-0007-0001, CVE-0008-0001, CVE-0009-0001, CVE-0010-0001 +5 more")] | any' "$NOTIFY_CURL_STDIN"
  [ "$(jq -r '.items[]|select(.metadata.name=="nonstring").data.notify_attempts' "$NOTIFY_STATE")" = 07 ]
  [ "$(jq -r '.items[]|select(.metadata.name=="nonstring-array").data.notify_pending' "$NOTIFY_STATE")" = sent ]
  jq -e -s '[.[].text | select(contains("reason: ")) | split("\n")[] | select(startswith("reason: ")) | length==300] | any' "$NOTIFY_CURL_STDIN"
  [ ! -e "$BATS_TEST_TMPDIR/injected" ]
  _notify_fixture_init
  _notify_add_event missing-applied applied true 2026-01-02T03:05:00Z '"HIGH|CVE-1|1"' reason 0
  _notify_add_event nonobject failed true 2026-01-02T03:06:00Z '"HIGH|CVE-1|1"' reason 0
  _notify_add_event before-requested applied true 2026-01-02T03:07:00Z '"HIGH|CVE-1|1"' reason 0
  _notify_add_event empty-fields failed true 2026-01-02T03:08:00Z '"HIGH|CVE-1|1"' reason 0
  jq --arg encoded '"decoded string"' ' .items |= map(if .metadata.name=="nonobject" then .data["event.json"]=$encoded elif .metadata.name=="missing-applied" then .data.to_digest="" | del(.data.applied_at) elif .metadata.name=="before-requested" then .data.applied_at="2026-01-02T03:00:00Z" elif .metadata.name=="empty-fields" then .data.service="" | .data.to_digest="" | .data.reason="" | (.data["event.json"] |= (fromjson | .service="event-fallback" | .namespace="" | .requested_at="" | .to_image="repo@sha256:fallback" | tojson)) else . end)' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp" && mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; [ "$(jq -r '.items[]|select(.metadata.name=="nonobject").data.notify_pending' "$NOTIFY_STATE")" = sent ]
  jq -e -s '[.[].text | select(contains("event: nonobject")) | contains("namespace: shopping-cart-apps")] | any' "$NOTIFY_CURL_STDIN"
  jq -e -s '[.[].text | select(contains("event: missing-applied")) | contains("digest: sha256:0123")] | any' "$NOTIFY_CURL_STDIN"
  jq -e -s '[.[].text | select(contains("event: before-requested")) | contains("minutes")] | .[0]==false' "$NOTIFY_CURL_STDIN"
  jq -e -s '[.[].text | select(contains("event: empty-fields")) | contains("event-fallback") and contains("namespace: shopping-cart-apps") and contains("requested: 2026-01-02T03:08:00Z") and contains("digest: sha256:fallback") and (contains("reason: ")|not)] | any' "$NOTIFY_CURL_STDIN"
  _notify_fixture_init
  for i in 1 2 3 4 5 6 7; do _notify_add_event "cap-$i" failed true "2026-01-02T03:0$i:00Z" '"HIGH|CVE-CAP|1"'; done
  K3DM_SLACK_WEBHOOK_URL="https://hooks.example.invalid/SENTINEL-$RANDOM" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; [ "$(_notify_count_curls)" -eq 5 ]
  [ "$(jq -r '[.items[]|select(.data.notify_pending=="sent")]|length' "$NOTIFY_STATE")" -eq 5 ]
  [ "$(jq -r '[.items[]|select(.data.notify_pending=="sent")|.metadata.name]|join(",")' "$NOTIFY_STATE")" = cap-1,cap-2,cap-3,cap-4,cap-5 ]
}

@test "cve notify: webhook URL never appears outside curl's config file" {
  _notify_fixture_init; _notify_add_event safe failed true 2026-01-02T03:05:00Z
  sentinel="https://hooks.example.invalid/SENTINEL-$RANDOM"
  K3DM_SLACK_WEBHOOK_URL="$sentinel" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 0 ]; grep -F "url = \"$sentinel\"" "$NOTIFY_CURL_LOG"; grep -F 'mode=0600' "$NOTIFY_CURL_LOG"
  [ -z "$(printf '%s' "$output" | grep -F "$sentinel")" ]; [ -z "$(grep -F "$sentinel" "$NOTIFY_PATCHES")" ]; [ -z "$(grep -F "$sentinel" "$NOTIFY_CURL_LOG" | grep -v 'url = ')" ]
  [ -z "$(find "$APP_KUBECONFIG_TMPDIR" -mindepth 1 -print -quit)" ]
  _notify_fixture_init; _notify_add_event delivery-failed failed true 2026-01-02T03:05:00Z
  sentinel="https://hooks.example.invalid/SENTINEL-$RANDOM"
  CURL_FAIL=1; export CURL_FAIL
  K3DM_SLACK_WEBHOOK_URL="$sentinel" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events
  [ "$status" -eq 1 ]; grep -F "url = \"$sentinel\"" "$NOTIFY_CURL_LOG"; [ "$(jq -r '.items[0].data.notify_attempts' "$NOTIFY_STATE")" = 1 ]
  [ -z "$(grep -F "$sentinel" "$NOTIFY_PATCHES")" ]; [ -z "$(printf '%s' "$output" | grep -F "$sentinel")" ]
  [ -z "$(find "$APP_KUBECONFIG_TMPDIR" -mindepth 1 -print -quit)" ]
  for bad in "https://hooks.example.invalid/$RANDOM
second" "https://hooks.example.invalid/$RANDOM$(printf '\r')second"; do
    _notify_fixture_init; _notify_add_event rejected failed true 2026-01-02T03:05:00Z
    attempts_before="$(jq -r '.items[0].data.notify_attempts' "$NOTIFY_STATE")"
    K3DM_SLACK_WEBHOOK_URL="$bad" CVE_REMEDIATION_NOTIFY=all run _notify_pending_events || true
    [[ "$output" == *'Slack webhook URL rejected'* ]]; [[ "$output" != *'hooks.example.invalid'* ]] || false
    [ "$(_notify_count_curls)" -eq 0 ]; [ "$(jq -r '.items[0].data.notify_pending' "$NOTIFY_STATE")" = true ]
    [ "$(jq -r '.items[0].data.notify_attempts' "$NOTIFY_STATE")" = "$attempts_before" ]
  done
}

@test "cve notify: gc keeps pending events" {
  _notify_fixture_init
  _notify_add_event a-pending failed true 2026-01-02T03:07:00Z
  _notify_add_event b-terminal failed sent 2026-01-02T03:06:00Z
  _notify_add_event c-terminal failed sent 2026-01-02T03:05:00Z
  _notify_add_event d-terminal failed sent 2026-01-02T03:04:00Z
  _notify_add_event e-terminal failed sent 2026-01-02T03:03:00Z
  _notify_add_event f-terminal failed sent 2026-01-02T03:02:00Z
  _notify_add_event g-historical failed null 2026-01-02T03:01:00Z
  jq '.items |= map(if .metadata.name=="g-historical" then del(.data.notify_pending) else . end)' "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp" && mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
  _gc_events
  [ "$(jq '[.items[]]|length' "$NOTIFY_STATE")" -eq 6 ]
  [ "$(jq '[.items[]|select(.metadata.name=="a-pending")]|length' "$NOTIFY_STATE")" -eq 1 ]
  [ "$(jq '[.items[]|select(.metadata.name=="b-terminal")]|length' "$NOTIFY_STATE")" -eq 1 ]
  [ "$(jq '[.items[]|select(.metadata.name=="g-historical")]|length' "$NOTIFY_STATE")" -eq 0 ]
}

_gc_put() {
  local name="$1" state="$2" created="$3" service="${4:-shopping-cart-frontend}"
  _notify_add_event "$name" "$state" sent "$created"
  jq --arg name "$name" --arg service "$service" '.items |= map(if .metadata.name==$name then .data.service=$service | (if .data.state=="applied" then .data.security_verification_state="verified_eliminated" else . end) else . end)' \
    "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp" && mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
}
_gc_edit() {
  jq "$@" "$NOTIFY_STATE" >"$NOTIFY_STATE.tmp" && mv "$NOTIFY_STATE.tmp" "$NOTIFY_STATE"
}
_gc_left() {
  jq -r '[.items[].metadata.name] | sort | join(" ")' "$NOTIFY_STATE"
}
_gc_seven() {
  _notify_fixture_init
  _gc_put cve-remediation-zzzzz failed 2026-11-01T09:00:00Z
  _gc_put cve-remediation-yyyyy failed 2026-11-02T09:00:00Z
  _gc_put cve-remediation-9k2mm failed 2026-11-03T09:00:00Z
  _gc_put cve-remediation-x4c7d failed 2026-11-04T09:00:00Z
  _gc_put cve-remediation-5tq8w failed 2026-11-05T09:00:00Z
  _gc_put cve-remediation-m6nbv failed 2026-11-06T09:00:00Z
  _gc_put cve-remediation-2f9lt applied 2026-12-20T09:02:00Z
  [ "$(jq '.items|length' "$NOTIFY_STATE")" -eq 7 ]
}
_gc_seven_left="cve-remediation-2f9lt cve-remediation-5tq8w cve-remediation-9k2mm cve-remediation-m6nbv cve-remediation-x4c7d"

@test "cve notify: gc deletes the two oldest records and keeps the newest, whatever the names are" {
  _gc_seven
  _gc_events
  [ "$(_gc_left)" = "$_gc_seven_left" ]
}

@test "cve notify: gc keeps the last applied record although six failed ones are newer" {
  _notify_fixture_init
  _gc_put a-old-applied applied 2026-11-01T09:00:00Z
  _gc_put m-last-applied applied 2026-11-02T09:00:00Z
  for i in 1 2 3 4 5 6; do _gc_put "f-failed-$i" failed "2026-11-1${i}T09:00:00Z"; done
  _gc_events
  [ "$(_gc_left)" = "f-failed-2 f-failed-3 f-failed-4 f-failed-5 f-failed-6 m-last-applied" ]
}

@test "cve notify: gc counts only valid times, falls back to the creation time, and breaks ties by name" {
  local bad
  for bad in '"bad"' 7 '"2026-12-20T09:00:00Z\n"' null; do
    _notify_fixture_init
    _gc_put a-good failed 2026-11-02T09:00:00Z
    _gc_put z-bad failed 2026-11-01T09:00:00Z
    _gc_edit --argjson bad "$bad" '.items |= map(if .metadata.name=="z-bad" then .data.created_at=$bad else . end)'
    REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
    [ "$(_gc_left)" = a-good ]
    _notify_fixture_init
    _gc_put a-fallback failed 2026-11-03T09:00:00Z
    _gc_put z-good failed 2026-11-02T09:00:00Z
    _gc_edit --argjson bad "$bad" '.items |= map(if .metadata.name=="a-fallback" then .data.created_at=$bad else . end)'
    REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
    [ "$(_gc_left)" = a-fallback ]
  done
  _notify_fixture_init
  _gc_put a-good failed 2026-11-02T09:00:00Z
  _gc_put z-none failed 2026-11-03T09:00:00Z
  _gc_edit '.items |= map(if .metadata.name=="z-none" then del(.data.created_at, .metadata.creationTimestamp) else . end)'
  REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
  [ "$(_gc_left)" = a-good ]
  _notify_fixture_init
  _gc_put a-same failed 2026-11-02T09:00:00Z
  _gc_put b-same failed 2026-11-02T09:00:00Z
  REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
  [ "$(_gc_left)" = b-same ]
}

@test "cve notify: gc works for each service alone and never deletes a record without a service" {
  _notify_fixture_init
  for i in 1 2 3 4 5 6; do
    _gc_put "a-$((7 - i))" failed "2026-11-0${i}T09:00:00Z" alpha
    _gc_put "b-$((7 - i))" failed "2026-11-1${i}T09:00:00Z" beta
  done
  for i in 1 2 3 4 5 6; do
    _gc_put "n-$i" failed "2026-10-0${i}T09:00:00Z"
    _gc_put "o-$i" failed "2026-10-1${i}T09:00:00Z"
  done
  _gc_edit '.items |= map(if (.metadata.name|startswith("n-")) then del(.data.service) elif (.metadata.name|startswith("o-")) then .data.service="" else . end)'
  _gc_events
  [ "$(_gc_left)" = "a-1 a-2 a-3 a-4 a-5 b-1 b-2 b-3 b-4 b-5 n-1 n-2 n-3 n-4 n-5 n-6 o-1 o-2 o-3 o-4 o-5 o-6" ]
}

@test "cve notify: gc deletes nothing when the list is cut off, broken, or no list" {
  local deletes="$BATS_TEST_TMPDIR/gc-deletes" list_rc=0 list_file
  _gc_seven
  list_file="$NOTIFY_STATE"
  _hub() {
    case "$*" in
      *'get configmaps'*) cat "$list_file"; return "$list_rc" ;;
      *'delete configmap'*) printf '%s\n' "$5" >>"$deletes" ;;
      *) return 90 ;;
    esac
  }
  : >"$deletes"; _gc_events
  [ "$(sort "$deletes" | tr '\n' ' ')" = "cve-remediation-yyyyy cve-remediation-zzzzz " ]
  : >"$deletes"; list_rc=1; _gc_events
  [ ! -s "$deletes" ]
  list_rc=0
  for bad in 'not json' '{"items":{}}' '{}' '' '{"items":[7]}'; do
    list_file="$BATS_TEST_TMPDIR/gc-bad"; printf '%s' "$bad" >"$list_file"
    : >"$deletes"; _gc_events
    [ ! -s "$deletes" ]
  done
}

@test "cve notify: gc counts a wrong keep number as five" {
  local keep
  for keep in '' 0 00 -1 abc; do
    _gc_seven
    REMEDIATION_EVENT_KEEP_PER_SERVICE="$keep" _gc_events
    [ "$(_gc_left)" = "$_gc_seven_left" ]
  done
  _gc_seven
  REMEDIATION_EVENT_KEEP_PER_SERVICE=2 _gc_events
  [ "$(_gc_left)" = "cve-remediation-2f9lt cve-remediation-m6nbv" ]
}

@test "cve notify: gc keeps records that still wait, although they are the oldest" {
  _notify_fixture_init
  _gc_put w-requested promotion_requested 2026-10-01T09:00:00Z
  _gc_put w-no-scan applied 2026-10-02T09:00:00Z
  _gc_put w-pending applied 2026-10-03T09:00:00Z
  _gc_put z-applied applied 2026-10-04T09:00:00Z
  for i in 1 2 3 4 5 6; do _gc_put "f-$i" failed "2026-11-0${i}T09:00:00Z"; done
  _gc_edit '.items |= map(if .metadata.name=="w-no-scan" then del(.data.security_verification_state) elif .metadata.name=="w-pending" then .data.security_verification_state="pending_scan" else . end)'
  _gc_events
  [ "$(_gc_left)" = "f-2 f-3 f-4 f-5 f-6 w-no-scan w-pending w-requested z-applied" ]
}
