#!/usr/bin/env bats
bats_require_minimum_version 1.5.0

setup() {
  unset DR_TEST_LIST_FAIL DR_DRILL_CLUSTER DR_DRILL_CONTEXT DR_DRILL_REPLACE DR_TEST_CLUSTER_LIST DR_TEST_HOST DR_TEST_LOCALHOST DR_TEST_DELETE_FAIL DR_TEST_STDIN DR_TEST_NOT_READY DR_TEST_CURL_RC DR_TEST_EXEC_FAIL DR_TEST_UNSEAL_FAIL DR_TEST_RESTORE_FAIL DR_TEST_VAULT_STATUS_FAIL DR_TEST_VAULT_LIST_FAIL DR_TEST_ES_NOT_READY DR_TEST_STORE_NOT_READY DR_TEST_STORE_ALWAYS_NOT_READY DR_TEST_ES_GET_FAIL
  export TEST_ROOT="$BATS_TEST_TMPDIR/root" STUB_BIN="$BATS_TEST_TMPDIR/root/bin" HOME="$BATS_TEST_TMPDIR/home"
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ]
  export KLOG="$TEST_ROOT/kubectl.log" VLOG="$TEST_ROOT/vault.log" SHARD_LOG="$TEST_ROOT/phase.log" PHASE_LOG="$TEST_ROOT/phase.log" RESTORE_LOG="$TEST_ROOT/restore.log" ORDER_LOG="$TEST_ROOT/resync-order.log"
  mkdir -p "$STUB_BIN" "$TEST_ROOT" "$HOME"
  : > "$KLOG"; : > "$VLOG"; : > "$PHASE_LOG"; : > "$RESTORE_LOG"; : > "$ORDER_LOG"
  export DR_DRILL_TEST_TTY=1 DR_DRILL_ALLOW_HOST=1 DR_DRILL_DOCKER_FREE_GB=20 DR_DRILL_EGRESS_WAIT_S=0
  DR_TEST_EXPORT_TS="$(date -u +%Y%m%dT%H%M%SZ)"; export DR_TEST_EXPORT_TS
  JQ_REAL="$(command -v jq)"; export JQ_REAL
  cat > "$STUB_BIN/hostname" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${DR_TEST_HOST:-m2-air.local}"
STUB
  # scutil stub from m4-air, macOS 26.5.2, 2026-12-08: `scutil --get LocalHostName` printed m4-air on stdout (rc 0);
  # `scutil --get HostName` printed "HostName: not set" on stderr, nothing on stdout (rc 1), as HostName was unset.
  cat > "$STUB_BIN/scutil" <<'STUB'
#!/usr/bin/env bash
if [[ "$1 $2" == '--get LocalHostName' && -n "${DR_TEST_LOCALHOST:-}" ]]; then printf '%s\n' "$DR_TEST_LOCALHOST"; exit 0; fi
printf '%s: not set\n' "${2:-name}" >&2; exit 1
STUB
  cat > "$TEST_ROOT/hub-up" <<'STUB'
#!/usr/bin/env bash
printf 'hub-up %s\n' "${DR_DRILL_CONTEXT}|${DR_DRILL_CLUSTER}|${KUBECONFIG}|${DR_DRILL_MODE}|${VAULT_UNSEAL_CACHE_SERVICE:-}" >> "$PHASE_LOG"
: > "$TEST_ROOT/drill-started"
[[ "${DR_TEST_HUB_UP_FAIL:-0}" == 1 ]] && exit 1
exit 0
STUB
  cat > "$TEST_ROOT/restore" <<'STUB'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "$DR_DRILL_CONTEXT" "$DR_DRILL_CLUSTER" "$DR_DRILL_RESTORE_STAGE" >> "$RESTORE_LOG"
[[ "${DR_TEST_RESTORE_FAIL:-0}" == 1 ]] && exit 1
if [[ "${DR_TEST_EXTRA_CREDENTIAL:-0}" == 1 ]]; then
  security find-generic-password -s hidden-service -a hidden-account -w || exit $?
fi
mkdir -p "$DR_DRILL_RESTORE_STAGE"
printf '%s\n' '{"vault_paths":["app/"],"keycloak_realm_user_count":1,"ldap_entry_count":2}' > "$DR_DRILL_RESTORE_STAGE/inventory.json"
cat > "$DR_DRILL_RESTORE_STAGE/pv-pvc.yaml" <<'YAML'
metadata:
  name: data-vault-0
  namespace: secrets
  spec:
  logicalNode: server-0
---
metadata:
  name: postgres-keycloak-pvc
  namespace: identity
spec:
  logicalNode: agent-0
---
metadata:
  name: data-openldap-0
  namespace: identity
spec:
  logicalNode: agent-1
---
YAML
exit 0
STUB
cat > "$STUB_BIN/k3d" <<'STUB'
#!/usr/bin/env bash
{ printf 'k3d'; printf ' %q' "$@"; printf '\n'; } >> "$PHASE_LOG"
if [[ "$1 $2" == 'cluster delete' ]]; then
  printf 'delete attempt for %s\n' "${3:-unknown}"
  delete_count=$(( $(cat "$TEST_ROOT/delete-count" 2>/dev/null || echo 0) + 1 )); printf '%s' "$delete_count" > "$TEST_ROOT/delete-count"
  if [[ "${DR_TEST_DELETE_FAIL:-0}" == 1 || ( "${DR_TEST_DELETE_FAIL:-0}" == first && "$delete_count" -eq 1 ) || ( "${DR_TEST_DELETE_LIES_FIRST:-0}" == 1 && "$delete_count" -eq 1 ) || ( -n "${DR_TEST_DELETE_FAIL_AFTER:-}" && "$delete_count" -gt "${DR_TEST_DELETE_FAIL_AFTER:-0}" ) ]]; then :; else
    : > "$TEST_ROOT/k3d-deleted"
  fi
fi
if [[ "$1 $2" == 'cluster list' && ( "${DR_TEST_LIST_FAIL:-0}" == 1 || ( "${DR_TEST_LIST_FAIL:-0}" == after && ( -e "$TEST_ROOT/drill-started" || -e "$TEST_ROOT/k3d-deleted" ) ) ) ]]; then
  echo 'FATA[0000] runtime failed to list nodes: docker failed to get containers' >&2; exit 1
fi
if [[ "$1 $2" == 'cluster list' && ! -e "$TEST_ROOT/k3d-deleted" && ( -n "${DR_TEST_CLUSTER_LIST:-}" || ( -e "$TEST_ROOT/drill-started" && "${DR_TEST_DELETE_FAIL:-0}" != 0 ) ) ]]; then printf '%s\n' "${DR_TEST_CLUSTER_LIST:-dr-drill}"; fi
if [[ "$1 $2" == 'cluster list' && "${DR_TEST_LIST_CLUSTER_AFTER_DELETE:-0}" == 1 && -e "$TEST_ROOT/delete-count" && ! -e "$TEST_ROOT/k3d-deleted" ]]; then printf 'dr-drill\n'; fi
STUB
  cat > "$STUB_BIN/docker" <<'STUB'
#!/usr/bin/env bash
{ printf 'docker'; printf ' %q' "$@"; printf '\n'; } >> "$PHASE_LOG"
if [[ "$1" == ps ]]; then printf 'k3d-dr-drill-serverlb 0.0.0.0:%s->6443/tcp\n' "${DR_TEST_SERVERLB_PORT:-6445}"; fi
STUB
  cat > "$STUB_BIN/git" <<'STUB'
#!/usr/bin/env bash
printf 'git'; printf ' %q' "$@"; printf '\n' >> "$PHASE_LOG"
  if [[ "$1" == clone ]]; then dest="${@: -1}"; mkdir -p "$dest/snapshots/${DR_TEST_EXPORT_TS:-20261009T120000Z}"; fi
STUB
cat > "$STUB_BIN/security" <<'STUB'
#!/usr/bin/env bash
{ printf 'security'; printf ' %q' "$@"; printf '\n'; } >> "$PHASE_LOG"
case "$*" in
  *'k3dm-hub-data-age'*) printf '%s' "${DR_TEST_AGE_IDENTITY-AGE-SECRET-KEY-1FAKE}" ;;
  *'secrets/vault:count'*) printf '%s' "${DR_TEST_SHARD_COUNT-1}" ;;
  *'secrets/vault:shard1'*) printf '%s' "${DR_TEST_SHARD:-SHARDSENTINEL}" ;;
  *'secrets/vault:shard'*) [[ "${DR_TEST_SHARD_MISSING:-0}" == 1 ]] || printf '%s' "${DR_TEST_SHARD:-SHARDSENTINEL}" ;;
  *) printf '%s' "${DR_TEST_SHARD:-SHARDSENTINEL}" ;;
esac
STUB
  cat > "$STUB_BIN/secret-tool" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *'service k3dm-hub-data-age'*) printf '%s' "${DR_TEST_AGE_IDENTITY-AGE-SECRET-KEY-1FAKE}" ;;
  *'name secrets/vault:count'*) printf '%s' "${DR_TEST_SHARD_COUNT-1}" ;;
  *'name secrets/vault:shard1'*) printf '%s' "${DR_TEST_SHARD:-SHARDSENTINEL}" ;;
  *'name secrets/vault:shard'*) [[ "${DR_TEST_SHARD_MISSING:-0}" == 1 ]] || printf '%s' "${DR_TEST_SHARD:-SHARDSENTINEL}" ;;
  *) printf '%s' "${DR_TEST_SHARD:-SHARDSENTINEL}" ;;
esac
STUB
cat > "$STUB_BIN/kubectl" <<'STUB'
#!/usr/bin/env bash
for arg in "$@"; do
  case "$arg" in
    --quiet|--no-exit|--prefer-sudo|--require-sudo)
      printf 'Error: unknown flag: %s\n' "$arg" >&2
      exit 1
      ;;
  esac
done
{ printf 'kubectl'; printf ' %q' "$@"; printf '\n'; } >> "$KLOG"
args="$*"
case "$args" in
  *'annotate secretstore '*) printf 'store-annotate\n' >> "$ORDER_LOG" ;;
  *'get secretstore '*) printf 'store-poll\n' >> "$ORDER_LOG" ;;
  *'annotate externalsecret --all'*) printf 'es-annotate\n' >> "$ORDER_LOG" ;;
  *'get externalsecret openldap-admin '*) printf 'es-poll\n' >> "$ORDER_LOG" ;;
  *'rollout restart statefulset/openldap'*) printf 'ldap-restart\n' >> "$ORDER_LOG" ;;
  *'rollout status statefulset/openldap'*) printf 'ldap-rollout\n' >> "$ORDER_LOG" ;;
  *'exec statefulset/openldap'*) printf 'ldap-bind\n' >> "$ORDER_LOG" ;;
esac
if [[ "$args" == *'config get-contexts'* ]]; then printf '%b' "${DR_TEST_CONTEXTS:-k3d-dr-drill}"; printf '\n'; exit 0
elif [[ "$args" == *'config view'* ]]; then printf 'https://127.0.0.1:%s\n' "${DR_TEST_SERVER_PORT:-6445}"; exit 0
elif [[ "$args" == *' run dr-egress-check-'* ]]; then exit 0
elif [[ "$args" == *'wait --for=condition=Ready pod/dr-egress-check-'* ]]; then [[ "${DR_TEST_NOT_READY:-0}" == 1 ]] && exit 1; exit 0
elif [[ "$args" == *'exec dr-egress-check-'* ]]; then [[ "${DR_TEST_EXEC_FAIL:-0}" == 1 ]] && { printf 'rc=7\n'; exit 1; }; printf 'rc=%s\n' "${DR_TEST_CURL_RC:-7}"; exit 0
elif [[ "$args" == *'delete pod dr-egress-check-'* ]]; then exit 0
elif [[ "$args" == *'exec deployment/postgres-keycloak'* ]]; then printf '1\n'; exit 0
elif [[ "$args" == *'exec statefulset/openldap'* ]]; then printf 'dn: a\ndn: b\n'; exit 0
elif [[ "$args" == *'get pods'*'app.kubernetes.io/name=postgres-keycloak'* ]]; then printf 'postgres-keycloak-abc\n'; exit 0
elif [[ "$args" == *'get pod vault-0'*'status.phase'* ]]; then
  n=$(( $(cat "$HOME/vault-phase-polls" 2>/dev/null || echo 0) + 1 )); printf '%s' "$n" > "$HOME/vault-phase-polls"
  if (( n <= ${DR_TEST_VAULT_PENDING_POLLS:-0} )); then printf Pending; else printf Running; fi; exit 0
elif [[ "$args" == *'get pod vault-0'*'nodeName'* ]]; then printf 'dr-drill-server-0\n'; exit 0
elif [[ "$args" == *'get pod postgres-keycloak-abc'*'nodeName'* ]]; then printf 'dr-drill-agent-0\n'; exit 0
elif [[ "$args" == *'get pod openldap-0'*'nodeName'* ]]; then printf 'dr-drill-agent-1\n'; exit 0
elif [[ "$args" == *'get pod'*'containers[0].name'* ]]; then exit 0
elif [[ "$args" == *'get secretstore'*'conditions'* ]]; then
  n=$(( $(cat "$HOME/store-polls" 2>/dev/null || echo 0) + 1 )); printf '%s' "$n" > "$HOME/store-polls"
  if [[ "${DR_TEST_STORE_ALWAYS_NOT_READY:-0}" == 1 || ( "${DR_TEST_STORE_NOT_READY:-0}" == 1 && "$n" -le 2 ) ]]; then printf False; else printf True; fi; exit 0
elif [[ "$args" == *'annotate externalsecret --all'* ]]; then
  : > "$HOME/es-refresh-polls"
elif [[ "$args" == *'get externalsecret'*'refreshTime'* ]]; then
  [[ "${DR_TEST_ES_GET_FAIL:-0}" == 1 ]] && exit 1
  n=$(( $(cat "$HOME/es-refresh-polls" 2>/dev/null || echo 0) + 1 )); printf '%s' "$n" > "$HOME/es-refresh-polls"
  if [[ "${DR_TEST_ES_NOT_READY:-0}" == 1 ]]; then printf old; else [[ "$n" -ge 3 ]] && printf new || printf old; fi; exit 0
elif [[ "$args" == *'get externalsecret'*'conditions'* ]]; then
  printf True; exit 0
elif [[ "$args" == *'rollout restart statefulset/openldap'* || "$args" == *'rollout status statefulset/openldap'* ]]; then exit 0
elif [[ "$args" == *' exec '* ]]; then
  command=(); marker=0
  for arg in "$@"; do [[ "$arg" == -- ]] && marker=1 && continue; (( marker == 1 )) || continue; command+=("$arg"); done
  [[ "${command[0]:-}" == sh ]] && bash -c "${command[2]}" "${command[3]:-sh}" || "${command[@]}"
fi
STUB
cat > "$STUB_BIN/jq" <<'STUB'
#!/usr/bin/env bash
{ printf 'jq'; printf ' %q' "$@"; printf '\n'; } >> "$PHASE_LOG"; exec "$JQ_REAL" "$@"
STUB
  cat > "$STUB_BIN/vault" <<'STUB'
#!/usr/bin/env bash
{ printf 'vault'; printf ' %q' "$@"; printf '\n'; } >> "$VLOG"
{ printf 'vault'; printf ' %q' "$@"; printf '\n'; } >> "$PHASE_LOG"
[[ "$*" == *'auth/kubernetes/config'* ]] && printf 'auth-write\n' >> "$ORDER_LOG"
[[ "$*" == *SHARDSENTINEL* || "$*" == *ENCODED-SENTINEL* ]] && exit 97
case "$*" in
  *'operator unseal'*) printf "Error unsealing: Error making API request.\nCode: 400. Errors:\n* 'key' must be a valid hex or base64 string\n" >&2; exit 2 ;;
  *'write -format=json sys/unseal key=-'*) key="$(cat)"; printf '%s\n' "$key" >> "$SHARD_LOG"; if [[ "${DR_TEST_UNSEAL_FAIL:-0}" == 1 ]]; then printf 'Error unsealing: bad key %s\n* cipher: message authentication failed\n' "$key" >&2; exit 2; fi; exit 0 ;;
  *'-generate-otp'*) printf '{"otp":"OTP-SENTINEL"}' ;;
  *'-init'*) printf '{"nonce":"NONCE"}' ;;
  *'-decode=-'*) [[ "$*" == *OTP-SENTINEL* || "$*" == *ENCODED-SENTINEL* ]] && exit 97; cat >> "$SHARD_LOG"; printf ROOT-TOKEN ;;
  *'generate-root'*'-format=json -'*) [[ "${DR_TEST_KEY_FAIL:-0}" == 1 ]] && exit 1; cat >> "$SHARD_LOG"; printf '{"encoded_token":"ENCODED-SENTINEL"}' ;;
  *'generate-root -cancel'*) : > "${HOME}/cancel-seen" ;;
  *'status'*)
    status_polls=$(( $(cat "$HOME/vault-status-polls" 2>/dev/null || echo 0) + 1 )); printf '%s' "$status_polls" > "$HOME/vault-status-polls"
    [[ "${DR_TEST_VAULT_STATUS_FAIL:-0}" == 1 && "$status_polls" -gt 1 ]] && exit 1
    printf '{"sealed":false}'
    ;;
  *'kv list'*) [[ "${DR_TEST_VAULT_LIST_FAIL:-0}" == 1 ]] && exit 1; printf '["app/"]' ;;
  *'token revoke -self'*) : ;;
esac
STUB
  chmod +x "$STUB_BIN"/*
  chmod +x "$STUB_BIN"/* "$TEST_ROOT/hub-up" "$TEST_ROOT/restore"
  export PATH="$STUB_BIN:$PATH" DR_SECURITY_REAL="$STUB_BIN/security" DR_DRILL_HUB_UP_CMD="$TEST_ROOT/hub-up" DR_DRILL_RESTORE_CMD="$TEST_ROOT/restore"
}

run_drill() { rm -f "$TEST_ROOT/k3d-deleted" "$TEST_ROOT/delete-count"; run "$PWD/bin/dr-drill" <"${DR_TEST_STDIN:-/dev/null}" || true; }

@test "dr drill: hostname drift passes when LocalHostName is m2-air" {
  export DR_DRILL_ALLOW_HOST=0 DR_TEST_HOST=Mac DR_TEST_LOCALHOST=m2-air
  run_drill
  [ "$status" -eq 0 ]
  [[ "$output" == *'Phase 1/6'* && "$output" == *'Phase 2/6'* ]]
  grep -q '^hub-up ' "$PHASE_LOG"
}

@test "dr drill: host guard refuses when neither name matches and prints the fix" {
  export DR_DRILL_ALLOW_HOST=0 DR_TEST_HOST=Mac DR_TEST_LOCALHOST=other
  run_drill
  [ "$status" -eq 2 ]
  [[ "$output" == *'hostname=Mac LocalHostName=other'* ]]
  [[ "$output" == *'sudo scutil --set HostName m2-air.local && sudo scutil --set LocalHostName m2-air'* ]]
  [ "$(grep -c k3d "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: host guard refuses when scutil has no LocalHostName" {
  export DR_DRILL_ALLOW_HOST=0 DR_TEST_HOST=Mac
  run_drill
  [ "$status" -eq 2 ]
  [[ "$output" == *'hostname=Mac LocalHostName=unset'* ]]
  [ "$(grep -c k3d "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: leftover cluster is deleted after yes and the drill runs" {
  export DR_TEST_CLUSTER_LIST=dr-drill DR_TEST_STDIN="$TEST_ROOT/yes"
  printf 'yes\n' > "$DR_TEST_STDIN"
  run_drill
  [ "$status" -eq 0 ]
  [[ "$output" == *'delete it and continue? [y/N]'* ]]
  grep -q '^k3d cluster delete dr-drill$' "$PHASE_LOG"
  grep -q '^hub-up ' "$PHASE_LOG"
  [ "$(grep -n '^k3d cluster delete' "$PHASE_LOG" | head -1 | cut -d: -f1)" -lt "$(grep -n '^hub-up ' "$PHASE_LOG" | head -1 | cut -d: -f1)" ]
}

@test "dr drill: leftover cluster and its kubeconfig are kept on no, empty or closed input" {
  export DR_TEST_CLUSTER_LIST=dr-drill
  mkdir -p "$(dirname "$HOME/.k3dm/dr-drill/kubeconfig")"; : > "$HOME/.k3dm/dr-drill/kubeconfig"
  printf 'n\n' > "$TEST_ROOT/no"; DR_TEST_STDIN="$TEST_ROOT/no" run_drill
  [ "$status" -eq 2 ]; [ ! -e "$TEST_ROOT/k3d-deleted" ]; [ -f "$HOME/.k3dm/dr-drill/kubeconfig" ]
  : > "$PHASE_LOG"; : > "$TEST_ROOT/empty"; DR_TEST_STDIN="$TEST_ROOT/empty" run_drill
  [ "$status" -eq 2 ]; [ ! -e "$TEST_ROOT/k3d-deleted" ]; [ -f "$HOME/.k3dm/dr-drill/kubeconfig" ]
  : > "$PHASE_LOG"; unset DR_TEST_STDIN; run_drill
  [ "$status" -eq 2 ]; [ ! -e "$TEST_ROOT/k3d-deleted" ]; [ -f "$HOME/.k3dm/dr-drill/kubeconfig" ]
}

@test "dr drill: DR_DRILL_REPLACE=1 deletes the leftover cluster without asking" {
  export DR_TEST_CLUSTER_LIST=dr-drill DR_DRILL_REPLACE=1
  run_drill
  [ "$status" -eq 0 ]
  [[ "$output" != *'delete it and continue? [y/N]'* ]]
  grep -q '^k3d cluster delete dr-drill$' "$PHASE_LOG"
  grep -q '^hub-up ' "$PHASE_LOG"
}

@test "dr drill: a leftover cluster with another name is never deleted" {
  export DR_TEST_CLUSTER_LIST=some-other-cluster DR_DRILL_CLUSTER=some-other-cluster DR_DRILL_REPLACE=1 DR_TEST_STDIN="$TEST_ROOT/yes"
  printf 'yes\n' > "$DR_TEST_STDIN"
  run_drill
  [ "$status" -eq 2 ]
  [ "$(grep -c '^k3d cluster delete' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: a leftover cluster that survives delete refuses before hub-up" {
  export DR_TEST_CLUSTER_LIST=dr-drill DR_DRILL_REPLACE=1 DR_TEST_DELETE_FAIL=1
  mkdir -p "$(dirname "$HOME/.k3dm/dr-drill/kubeconfig")"; : > "$HOME/.k3dm/dr-drill/kubeconfig"
  run_drill
  [ "$status" -eq 2 ]
  [[ "$output" == *'leftover drill cluster could not be deleted'* ]]
  [ -f "$HOME/.k3dm/dr-drill/kubeconfig" ]
  [ "$(grep -c '^hub-up ' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: a refusal before the drill starts never deletes a kept kubeconfig" {
  export DR_TEST_CLUSTER_LIST='' DR_DRILL_ALLOW_HOST=1
  mkdir -p "$(dirname "$HOME/.k3dm/dr-drill/kubeconfig")" "$HOME/.k3dm/e2e"
  : > "$HOME/.k3dm/dr-drill/kubeconfig"; : > "$HOME/.k3dm/e2e/runner.lock"
  run_drill
  [ "$status" -eq 2 ]
  [ -f "$HOME/.k3dm/dr-drill/kubeconfig" ]
  [ "$(grep -c '^hub-up ' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: full green run follows phases and writes success" {
  run_drill
  [ "$status" -eq 0 ]
  for pair in "1 2" "2 3" "3 4" "4 5" "5 6"; do read -r before after <<<"$pair"; [ "$(grep -n "Phase $before/6" <<<"$output" | cut -d: -f1)" -lt "$(grep -n "Phase $after/6" <<<"$output" | cut -d: -f1)" ]; done
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  [ "$(jq -r .success "$result")" = true ]
  [ "$(jq -r '.credentials_unexpected | length' "$result")" -eq 0 ]
  [ "$(grep -Ec 'rollout restart (deployment/(keycloak|kube-prometheus-stack-grafana|argocd-server))' "$KLOG" || true)" -eq 0 ]
  [ "$(grep -Ec 'k3dm-vault-root-token' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill retries a delete that leaves the cluster and exits successfully once gone" {
  export DR_TEST_DELETE_FAIL=first
  run_drill
  [ "$status" -eq 0 ]
  [ "$(grep -c '^k3d cluster delete dr-drill$' "$PHASE_LOG")" -eq 2 ]
}

@test "dr drill reports failure when the cluster survives both deletes" {
  export DR_TEST_DELETE_FAIL=1
  run_drill
  [ "$status" -ne 0 ]
  [[ "$output" == *'WARNING: test hub remains; delete manually with: k3d cluster delete dr-drill'* ]]
}

@test "dr drill: teardown warns and keeps the kubeconfig when k3d cannot list clusters" {
  export DR_TEST_LIST_FAIL=after
  mkdir -p "$HOME/.k3dm/dr-drill"; : > "$HOME/.k3dm/dr-drill/kubeconfig"
  run_drill
  echo "$output"
  [ -e "$TEST_ROOT/drill-started" ]
  [ "$status" -eq 1 ]
  [[ "$output" == *'could not check that the test hub is gone'* ]] || return 1
  [ -e "$HOME/.k3dm/dr-drill/kubeconfig" ]
}

@test "dr drill: preflight refuses when k3d cannot list clusters" {
  export DR_TEST_LIST_FAIL=1
  run_drill
  echo "$output"
  [ "$status" -eq 2 ]
  [[ "$output" == *'k3d cannot list its clusters'* ]] || return 1
  [ ! -e "$TEST_ROOT/drill-started" ]
}

@test "dr drill: a leftover cluster whose delete cannot be checked refuses before hub-up" {
  export DR_DRILL_REPLACE=1 DR_TEST_CLUSTER_LIST=dr-drill DR_TEST_LIST_FAIL=after
  run_drill
  echo "$output"
  [ "$status" -eq 2 ]
  [[ "$output" == *'could not be deleted'* ]] || return 1
  [ ! -e "$TEST_ROOT/drill-started" ]
}

@test "dr drill how-to uses a classic age key on age 1.4" {
  run bash -c 'grep -F "age-keygen -pq=false -o ~/k3dm-hub-data.age" docs/howto/hub-dr-drill.md && ! grep -E "age-keygen -o" docs/howto/hub-dr-drill.md'
  [ "$status" -eq 0 ]
}

@test "dr drill: LDAP resync orders SecretStore readiness, ExternalSecret refresh and restart before V1" {
  export DR_TEST_STORE_NOT_READY=1 K3DM_HUB_DATA_ESO_POLL_S=1 K3DM_HUB_DATA_ESO_WAIT_S=5
  run_drill
  [ "$status" -eq 0 ]
  auth_write="$(grep -n '^auth-write$' "$ORDER_LOG" | cut -d: -f1)"
  store_sync="$(grep -n '^store-annotate$' "$ORDER_LOG" | cut -d: -f1)"
  store_poll_1="$(grep -n '^store-poll$' "$ORDER_LOG" | sed -n '1p' | cut -d: -f1)"
  store_poll_3="$(grep -n '^store-poll$' "$ORDER_LOG" | sed -n '3p' | cut -d: -f1)"
  es_sync="$(grep -n '^es-annotate$' "$ORDER_LOG" | cut -d: -f1)"
  es_poll_last="$(grep -n '^es-poll$' "$ORDER_LOG" | tail -1 | cut -d: -f1)"
  ldap_restart="$(grep -n '^ldap-restart$' "$ORDER_LOG" | cut -d: -f1)"
  ldap_rollout="$(grep -n '^ldap-rollout$' "$ORDER_LOG" | cut -d: -f1)"
  ldap_bind="$(grep -n '^ldap-bind$' "$ORDER_LOG" | tail -1 | cut -d: -f1)"
  [ "$auth_write" -lt "$store_sync" ]
  [ "$store_sync" -lt "$store_poll_1" ]
  [ "$store_poll_3" -lt "$es_sync" ]
  [ "$es_sync" -lt "$es_poll_last" ]
  [ "$es_poll_last" -lt "$ldap_restart" ]
  [ "$ldap_restart" -lt "$ldap_rollout" ]
  [ "$ldap_rollout" -lt "$ldap_bind" ]
}

@test "dr drill: SecretStore timeout reports ldap_resync and continues through report and teardown" {
  export DR_TEST_STORE_ALWAYS_NOT_READY=1 K3DM_HUB_DATA_ESO_POLL_S=1 K3DM_HUB_DATA_ESO_WAIT_S=1
  run_drill
  [ "$status" -ne 0 ]
  [[ "$output" == *'LDAP admin re-sync failed at store-wait'* ]]
  [[ "$output" == *'Phase 5/6'* && "$output" == *'Phase 6/6'* ]]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  [ "$(jq -r .failed "$result")" = ldap_resync ]
  [ "$(jq -r .checks.V4 "$result")" = false ]
  [ "$(grep -c 'annotate externalsecret --all' "$KLOG" || true)" -eq 0 ]
}

@test "dr drill: failed ExternalSecret read records ldap_resync and still evaluates V4 and phases 5 and 6" {
  export DR_TEST_ES_GET_FAIL=1 K3DM_HUB_DATA_ESO_POLL_S=1 K3DM_HUB_DATA_ESO_WAIT_S=2
  run_drill
  [ "$status" -ne 0 ]
  [[ "$output" == *'Phase 5/6'* && "$output" == *'Phase 6/6'* ]]
  [[ "$output" == *'LDAP admin re-sync failed at mark'* ]]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  [ "$(jq -r .failed "$result")" = ldap_resync ]
  [ "$(jq -r '.checks | has("V4")' "$result")" = true ]
  [ "$(jq -r .checks.V4 "$result")" = false ]
}

@test "dr drill: stale Ready and a failed refresh records ldap_resync and still reaches phases 5 and 6" {
  export DR_TEST_ES_NOT_READY=1 K3DM_HUB_DATA_ESO_POLL_S=0 K3DM_HUB_DATA_ESO_WAIT_S=0
  run_drill
  [ "$status" -ne 0 ]
  [[ "$output" == *'Phase 5/6'* && "$output" == *'Phase 6/6'* ]]
  [[ "$output" == *'LDAP admin re-sync failed at wait'* ]]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  [ "$(jq -r .failed "$result")" = ldap_resync ]
  [ "$(jq -r .checks.V4 "$result")" = false ]
  [ "$(jq -r .checks.V6 "$result")" = true ]
  jq -e '.checks | [.V1,.V2,.V3,.V4,.V5,.V6,.V7] | all(. != null)' "$result" >/dev/null
}

@test "dr drill: empty age identity refuses before export clone and hub-up" {
  export DR_TEST_AGE_IDENTITY=""
  run_drill
  [ "$status" -eq 2 ]
  [[ "$output" == *"login Keychain locked over SSH"* ]]
  [[ "$output" == *"security unlock-keychain ~/Library/Keychains/login.keychain-db"* ]]
  if grep -q 'git clone' "$PHASE_LOG"; then return 1; fi
  if grep -q '^hub-up ' "$PHASE_LOG"; then return 1; fi
}

@test "dr drill: valid age identity stays private under bash trace" {
  export DR_TEST_AGE_IDENTITY='AGE-SECRET-KEY-1DRILL-SENTINEL'
  run bash -x "$PWD/bin/dr-drill"
  [ "$status" -ne 2 ]
  [[ "$output" == *'Phase 2/6'* ]]
  [[ "$output" != *'AGE-SECRET-KEY-1DRILL-SENTINEL'* ]]
  if grep -R -q 'AGE-SECRET-KEY-1DRILL-SENTINEL' "$TEST_ROOT" "$HOME" 2>/dev/null; then return 1; fi
}

@test "dr drill: supplied age identity skips the Keychain read" {
  run env K3DM_HUB_DATA_AGE_IDENTITY=AGE-SECRET-KEY-1SUPPLIED "$PWD/bin/dr-drill"
  [ "$status" -eq 0 ]
  [[ "$output" == *'Phase 2/6'* ]]
  if grep -q 'k3dm-hub-data-age' "$PHASE_LOG"; then return 1; fi
}

@test "dr drill: hub-up inherits its dedicated Vault cache service and teardown purges it" {
  cat > "$STUB_BIN/secret-tool" <<'STUB'
#!/usr/bin/env bash
{ printf 'secret-tool'; printf ' %q' "$@"; printf '\n'; } >> "$PHASE_LOG"
[[ "$1" == lookup ]] || exit 0
exec "$DR_SECURITY_REAL" find-generic-password -s "$3" -a "$5" -w
STUB
  chmod +x "$STUB_BIN/secret-tool"
  run_drill
  [ "$status" -eq 0 ]
  grep -q 'hub-up k3d-dr-drill|dr-drill|.*|1|k3dm-vault-unseal-drill' "$PHASE_LOG"
  grep -Eq '(security|secret-tool) .*k3dm-vault-unseal-drill' "$PHASE_LOG"
  [ "$(grep -Ec '(security|secret-tool) .*k3d-manager-vault-unseal' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: teardown uses the drill service even when its environment is unset" {
  local harness="$TEST_ROOT/teardown-only"
  sed '/^if _dr_drill_run; then/,$d' "$PWD/bin/dr-drill" | sed "s#^REPO_ROOT=.*#REPO_ROOT=\"$PWD\"#" > "$harness"
  cat >> "$harness" <<'STUB'
_vault_purge_unseal_cache() { printf '%s\n' "${VAULT_UNSEAL_CACHE_SERVICE:-unset}" > "$PURGE_LOG"; }
_dr_drill_started=1
_dr_drill_preflight_refused=0
DR_DRILL_KEEP=1
unset VAULT_UNSEAL_CACHE_SERVICE
_dr_drill_teardown 0
STUB
  chmod +x "$harness"
  export PURGE_LOG="$TEST_ROOT/purge.log"
  run "$harness"
  [ "$status" -eq 0 ]
  [ "$(cat "$PURGE_LOG")" = k3dm-vault-unseal-drill ]
}

@test "dr drill: KEEP preserves kubeconfig and removes staging data" {
  local harness="$TEST_ROOT/teardown-keep"
  local kubeconfig="$TEST_ROOT/dr-drill-kubeconfig" stage="$TEST_ROOT/stage"
  sed '/^if _dr_drill_run; then/,$d' "$PWD/bin/dr-drill" | sed "s#^REPO_ROOT=.*#REPO_ROOT=\"$PWD\"#" > "$harness"
  cat >> "$harness" <<STUB
_vault_purge_unseal_cache() { :; }
_dr_drill_started=1
_dr_drill_preflight_refused=0
DR_DRILL_KEEP=1
DR_DRILL_KUBECONFIG="$kubeconfig"
DR_DRILL_STAGE="$stage"
mkdir -p "\$DR_DRILL_STAGE"
: > "\$DR_DRILL_KUBECONFIG"
_dr_drill_teardown 0
STUB
  chmod +x "$harness"
  run "$harness"
  [ "$status" -eq 0 ]
  [[ "$output" == *"kubeconfig kept: $kubeconfig; use: kubectl --kubeconfig $kubeconfig --context k3d-dr-drill"* ]]
  [ -f "$kubeconfig" ]
  [ ! -e "$stage" ]
  [ "$(grep -c '^k3d cluster delete' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: deleting cluster removes kubeconfig" {
  local harness="$TEST_ROOT/teardown-delete"
  local kubeconfig="$TEST_ROOT/dr-drill-kubeconfig" stage="$TEST_ROOT/stage"
  sed '/^if _dr_drill_run; then/,$d' "$PWD/bin/dr-drill" | sed "s#^REPO_ROOT=.*#REPO_ROOT=\"$PWD\"#" > "$harness"
  cat >> "$harness" <<STUB
_vault_purge_unseal_cache() { :; }
_dr_drill_started=1
_dr_drill_preflight_refused=0
DR_DRILL_KEEP=0
DR_DRILL_KUBECONFIG="$kubeconfig"
DR_DRILL_STAGE="$stage"
mkdir -p "\$DR_DRILL_STAGE"
: > "\$DR_DRILL_KUBECONFIG"
_dr_drill_teardown 0
STUB
  chmod +x "$harness"
  run "$harness"
  [ "$status" -eq 0 ]
  [ ! -e "$kubeconfig" ]
  [ ! -e "$stage" ]
  [ "$(grep -c 'cluster delete dr-drill' "$PHASE_LOG" || true)" -ge 1 ]
}

@test "dr drill: name and host guards refuse before k3d" {
  export DR_DRILL_CLUSTER=k3d-cluster
  run_drill; [ "$status" -eq 2 ]; [ "$(grep -c k3d "$PHASE_LOG" || true)" -eq 0 ]
  : > "$PHASE_LOG"; unset DR_DRILL_CLUSTER; export DR_TEST_HOST=not-m2 DR_DRILL_ALLOW_HOST=0
  run_drill; [ "$status" -eq 2 ]; [ "$(grep -c k3d "$PHASE_LOG" || true)" -eq 0 ]
  : > "$PHASE_LOG"; : > "$KLOG"; unset DR_TEST_HOST; export DR_DRILL_ALLOW_HOST=1 DR_DRILL_CONTEXT=k3d-k3d-cluster
  run_drill; [ "$status" -eq 2 ]; [ "$(grep -c k3d "$PHASE_LOG" || true)" -eq 0 ]; [ "$(grep -c kubectl "$KLOG" || true)" -eq 0 ]
}

@test "dr drill: clean preflight passes and a leftover cluster refuses" {
  run_drill; [ "$status" -eq 0 ]
  : > "$PHASE_LOG"; export DR_TEST_CLUSTER_LIST=dr-drill
  run_drill
  [ "$status" -eq 2 ]
  [ "$(grep -c 'hub-up' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: restore child receives drill identity" {
  run_drill; [ "$status" -eq 0 ]; [ "$(cut -d'|' -f1 "$RESTORE_LOG")" = k3d-dr-drill ]; [ "$(cut -d'|' -f2 "$RESTORE_LOG")" = dr-drill ]; [ -n "$(cut -d'|' -f3 "$RESTORE_LOG")" ]
}

@test "dr drill: V0 handles readiness, curl codes, deletion, and exact image" {
  export DR_TEST_NOT_READY=1
  : > "$KLOG"; : > "$VLOG"
  run_drill; [ "$status" -ne 0 ]; [ "$(grep -c 'sys/unseal' "$VLOG" || true)" -eq 0 ]; [ "$(grep -c 'delete pod dr-egress-check-secrets' "$KLOG" || true)" -eq 1 ]; [ "$(grep -c 'delete pod dr-egress-check-identity' "$KLOG" || true)" -eq 1 ]
  unset DR_TEST_NOT_READY; export DR_TEST_CURL_RC=7
  : > "$KLOG"; : > "$VLOG"
  run_drill; [ "$status" -eq 0 ]; [ "$(grep -c 'image=curlimages/curl:8.10.1' "$KLOG" || true)" -eq 2 ]; [ "$(grep -c 'delete pod dr-egress-check-secrets' "$KLOG" || true)" -eq 1 ]; [ "$(grep -c 'delete pod dr-egress-check-identity' "$KLOG" || true)" -eq 1 ]
  : > "$KLOG"; : > "$VLOG"; export DR_TEST_EXEC_FAIL=1
  run_drill; [ "$status" -ne 0 ]; [ "$(grep -c 'sys/unseal' "$VLOG" || true)" -eq 0 ]; [ "$(grep -c 'delete pod dr-egress-check-secrets' "$KLOG" || true)" -eq 1 ]; [ "$(grep -c 'delete pod dr-egress-check-identity' "$KLOG" || true)" -eq 1 ]
}

@test "dr drill: unseal and restore failures report and tear down" {
  export DR_TEST_UNSEAL_FAIL=1
  run_drill; result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"; [ "$status" -ne 0 ]; [ "$(jq -r .success "$result")" = false ]; grep -q unseal "$result"; grep -q 'cluster delete dr-drill' "$PHASE_LOG"
  : > "$PHASE_LOG"; rm -rf "$HOME/.k3dm/dr-drill"; unset DR_TEST_UNSEAL_FAIL; export DR_TEST_RESTORE_FAIL=1
  run_drill; result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"; [ "$status" -ne 0 ]; [ "$(jq -r .success "$result")" = false ]; grep -q phase3 "$result"; grep -q 'cluster delete dr-drill' "$PHASE_LOG"
}

@test "dr drill: V2 uses the fixed restored inventory" {
  run_drill; [ "$status" -eq 0 ]; grep -q 'inventory.json' "$PHASE_LOG"
}

@test "dr drill: Vault checks run under nounset and retain true and false results" {
  run grep -c 'set +u' "$PWD/bin/dr-drill"
  [ "$status" -eq 1 ]; [ "$output" = 0 ]

  run_drill
  [ "$status" -eq 0 ]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  [ "$(jq -r '.checks.V1' "$result")" = true ]
  [ "$(jq -r '.checks.V2' "$result")" = true ]

  rm -rf "$HOME/.k3dm/dr-drill" "$HOME/vault-status-polls"
  export DR_TEST_VAULT_STATUS_FAIL=1 DR_TEST_VAULT_LIST_FAIL=1
  run_drill
  [ "$status" -ne 0 ]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  [ "$(jq -r '.checks.V1' "$result")" = false ]
  [ "$(jq -r '.checks.V2' "$result")" = false ]
}

@test "dr drill: V3-V5 use live workload names and label lookup" {
  run_drill; [ "$status" -eq 0 ]; grep -q 'exec deployment/postgres-keycloak' "$KLOG"; grep -q 'exec statefulset/openldap' "$KLOG"; grep -q 'app.kubernetes.io/name=postgres-keycloak' "$KLOG"; [ "$(grep -c postgres-keycloak-0 "$KLOG" || true)" -eq 0 ]; [ "$(grep -c data-openldap "$KLOG" || true)" -eq 0 ]; [ "$(grep -c 'get keycloak' "$KLOG" || true)" -eq 0 ]
}

@test "dr drill: every kubectl call is isolated to the drill context" {
  run_drill; [ "$status" -eq 0 ]
  while IFS= read -r line; do [[ "$line" == *'--kubeconfig '* && "$line" == *'--context k3d-dr-drill'* ]]; done < "$KLOG"
  [ "$(grep -c use-context "$KLOG" || true)" -eq 0 ]
}

@test "dr drill: unattended mode bypasses TTY and refuses unsafe settings" {
  unset DR_DRILL_TEST_TTY
  run "$PWD/bin/dr-drill" </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *'ERROR: [dr-drill] interactive TTY required'* ]]

  export DR_DRILL_UNATTENDED=1
  for setting in policy keep cluster; do
    unset DR_DRILL_CREDENTIAL_POLICY DR_DRILL_KEEP DR_DRILL_CLUSTER
    case "$setting" in
      policy) export DR_DRILL_CREDENTIAL_POLICY=audit ;;
      keep) export DR_DRILL_KEEP=1 ;;
      cluster) export DR_DRILL_CLUSTER=other-cluster ;;
    esac
    run "$PWD/bin/dr-drill" </dev/null
    [ "$status" -eq 2 ]
    [[ "$output" == *'ERROR:'* ]]
    [ "$(grep -c '^hub-up ' "$PHASE_LOG" || true)" -eq 0 ]
  done
  unset DR_DRILL_CREDENTIAL_POLICY DR_DRILL_KEEP DR_DRILL_CLUSTER
  run "$PWD/bin/dr-drill" </dev/null
  [ "$status" -eq 0 ]
  unset DR_DRILL_UNATTENDED
}

@test "dr drill: held lock refuses before touching the other drill" {
  mkdir -p "$HOME/.k3dm/dr-drill"
  printf 'other drill result\n' > "$HOME/.k3dm/dr-drill/other.json"
  for mode in EX SH; do
    rm -f "$TEST_ROOT/lock-ready"
    python3 -c 'import fcntl, os, sys, time; f=os.open(os.environ["HOME"]+"/.k3dm/dr-drill/drill.lock", os.O_CREAT|os.O_RDWR, 0o600); fcntl.flock(f, getattr(fcntl, "LOCK_"+sys.argv[1])); open(os.environ["TEST_ROOT"]+"/lock-ready", "w").close(); time.sleep(30)' "$mode" &
    lock_pid=$!
    for _ in {1..100}; do [ -e "$TEST_ROOT/lock-ready" ] && break; sleep 0.01; done
    [ -e "$TEST_ROOT/lock-ready" ]
    run "$PWD/bin/dr-drill" </dev/null
    [ "$status" -eq 75 ]
    [[ "$output" == *'ERROR: [dr-drill] another drill is running'* ]]
    [ "$(grep -c '^hub-up ' "$PHASE_LOG" || true)" -eq 0 ]
    [ "$(cat "$HOME/.k3dm/dr-drill/other.json")" = 'other drill result' ]
    [ "$(grep -c '^k3d cluster delete' "$PHASE_LOG" || true)" -eq 0 ]
    kill "$lock_pid" 2>/dev/null || true
    wait "$lock_pid" 2>/dev/null || true
  done
}

@test "dr drill: broken lock helper is an ERROR refusal, never exit 75" {
  cat > "$TEST_ROOT/broken-python3" <<'STUB'
#!/usr/bin/env bash
exit 42
STUB
  chmod +x "$TEST_ROOT/broken-python3"
  cat > "$STUB_BIN/python3" <<STUB
#!/usr/bin/env bash
exec "$TEST_ROOT/broken-python3" "\$@"
STUB
  chmod +x "$STUB_BIN/python3"
  run "$PWD/bin/dr-drill" </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *'ERROR: [dr-drill] cannot take the drill lock'* ]]
  [[ "$output" != *'another drill is running'* ]]
  [ "$(grep -c '^hub-up ' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: surviving test hub warns and makes a passed drill fail" {
  export DR_TEST_DELETE_LIES_FIRST=1 DR_TEST_LIST_CLUSTER_AFTER_DELETE=1
  run_drill
  [ "$status" -eq 0 ]
  [ "$(grep -c '^k3d cluster delete dr-drill$' "$PHASE_LOG" || true)" -eq 2 ]

  : > "$PHASE_LOG"
  unset DR_TEST_DELETE_LIES_FIRST
  export DR_TEST_DELETE_FAIL_AFTER=0 DR_TEST_LIST_CLUSTER_AFTER_DELETE=1
  run_drill
  [ "$status" -eq 1 ] || { printf 'status=%s output=%s\n' "$status" "$output"; return 1; }
  [ "$(grep -c '^k3d cluster delete dr-drill$' "$PHASE_LOG" || true)" -eq 2 ]
  [[ "$output" == *'WARNING:'*'k3d cluster delete dr-drill'* ]]
  [[ "$output" == *'delete attempt for dr-drill'* ]]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  [ "$(jq -r .success "$result")" = true ]
}

@test "dr drill: unseal waits until the restored vault-0 is Running" {
  export DR_TEST_VAULT_PENDING_POLLS=2 DR_DRILL_POLL_S=0
  run_drill; [ "$status" -eq 0 ]
  [ "$(cat "$HOME/vault-phase-polls")" -eq 3 ]
  [ "$(grep -c 'sys/unseal' "$VLOG")" -eq 1 ]
}

@test "dr drill: a vault-0 that never runs fails unseal with a reason and no unseal call" {
  export DR_TEST_VAULT_PENDING_POLLS=1000 DR_DRILL_POLL_S=0 DR_DRILL_VAULT_START_S=1
  run_drill; [ "$status" -ne 0 ]
  [[ "$output" == *"vault-0 is not Running after 1s (phase: Pending)"* ]]
  [ "$(grep -c 'sys/unseal' "$VLOG" || true)" -eq 0 ]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"; [ "$(jq -r .failed "$result")" = unseal ]
}

@test "dr drill: an empty Keychain shard count fails unseal and says so" {
  export DR_TEST_SHARD_COUNT=
  run_drill; [ "$status" -ne 0 ]
  [[ "$output" == *"no DR shard count in Keychain service k3dm-vault-unseal-dr"* ]]
  [ "$(grep -c 'sys/unseal' "$VLOG" || true)" -eq 0 ]
}

@test "dr drill: a non-numeric shard count fails unseal and says so" {
  export DR_TEST_SHARD_COUNT=abc
  run_drill; [ "$status" -ne 0 ]
  [[ "$output" == *"is not a positive number"* ]]
  [ "$(grep -c 'sys/unseal' "$VLOG" || true)" -eq 0 ]
}

@test "dr drill: a missing shard is named without printing any shard" {
  export DR_TEST_SHARD_COUNT=2 DR_TEST_SHARD_MISSING=1
  run_drill; [ "$status" -ne 0 ]
  [[ "$output" == *"DR shard 2 of 2 is missing or empty"* ]]
  [[ "$output" != *SHARDSENTINEL* ]]
}

@test "dr drill: a rejected shard names the unseal step" {
  export DR_TEST_UNSEAL_FAIL=1
  run_drill; [ "$status" -ne 0 ]
  [[ "$output" == *"vault operator unseal failed for shard 1 of 1"* ]]
  [[ "$output" == *"cipher: message authentication failed"* ]]
  [[ "$output" != *SHARDSENTINEL* ]]
}

@test "dr drill: a malformed Keychain shard is refused before Vault sees it" {
  export DR_TEST_SHARD='SHARD"SENTINEL'
  run_drill; [ "$status" -ne 0 ]
  [[ "$output" == *"DR shard 1 of 1 in Keychain is not a base64 or hex unseal key"* ]]
  [[ "$output" != *'SHARD"SENTINEL'* ]]
  [ "$(grep -c 'sys/unseal' "$VLOG" || true)" -eq 0 ]
}

@test "dr drill: a trailing CR on a Keychain shard is stripped before unseal" {
  export DR_TEST_SHARD=$'SHARDSENTINEL\r'
  run_drill; [ "$status" -eq 0 ]
  grep -qx SHARDSENTINEL "$SHARD_LOG"
}

@test "dr drill: unseal shard is executed through stdin only" {
  export DR_TEST_SHARD=SHARDSENTINEL
  run_drill; [ "$status" -eq 0 ]
}

@test "dr drill: generate-root order and cancel are exercised" {
  run_drill; [ "$status" -eq 0 ]
  otp_line="$(grep -n -m1 -- '-generate-otp' "$VLOG" | cut -d: -f1)"
  init_line="$(grep -n -m1 -- ' -init ' "$VLOG" | cut -d: -f1)"
  key_line="$(grep -n -m1 -- ' -nonce ' "$VLOG" | cut -d: -f1)"
  decode_line="$(grep -n -m1 -- '-decode=-' "$VLOG" | cut -d: -f1)"
  revoke_line="$(grep -n -m1 -- 'token revoke -self' "$VLOG" | cut -d: -f1)"
  [ "$otp_line" -lt "$init_line" ]; [ "$init_line" -lt "$key_line" ]; [ "$key_line" -lt "$decode_line" ]; [ "$decode_line" -lt "$revoke_line" ]
}

@test "dr drill: generate-root key failure cancels" {
  export DR_TEST_KEY_FAIL=1
  run_drill
  [ -f "$HOME/cancel-seen" ]
}

@test "dr drill: deny-list remains absent" {
  run grep -En 'hub-restore|hub_recovery_reconcile|install-.*port-forward|launchctl|cloudflared' bin/dr-drill
  [ "$status" -eq 1 ]
}

@test "dr drill: free disk is measured inside Docker, not on the host" {
  unset DR_DRILL_DOCKER_FREE_GB
  cat > "$STUB_BIN/docker" <<'STUB'
#!/usr/bin/env bash
{ printf 'docker'; printf ' %q' "$@"; printf '\n'; } >> "$PHASE_LOG"
if [[ "$1" == run && " $* " == *" --entrypoint df "* ]]; then
  printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
  printf 'overlay 382205952 23533724 %s 6%% /\n' "$DR_TEST_DOCKER_AVAIL_KB"
fi
if [[ "$1" == ps ]]; then printf 'k3d-dr-drill-serverlb 0.0.0.0:6445->6443/tcp\n'; fi
STUB
  chmod +x "$STUB_BIN/docker"
  DR_TEST_DOCKER_AVAIL_KB=358672228 run_drill
  [ "$status" -eq 0 ]
  DR_TEST_DOCKER_AVAIL_KB=5242880 run_drill
  [ "$status" -eq 2 ]
  [[ "$output" == *"Docker free disk is below 10 GB"* ]]
}

@test "dr drill: a failed clone of the data repo says so" {
  cat > "$STUB_BIN/git" <<'STUB'
#!/usr/bin/env bash
printf 'git'; printf ' %q' "$@"; printf '\n' >> "$PHASE_LOG"
[[ "$1" == clone ]] && exit 128
exit 0
STUB
  chmod +x "$STUB_BIN/git"
  run_drill
  [ "$status" -eq 2 ]
  [[ "$output" == *"cannot clone the snapshots branch"* ]]
  [[ "$output" != *"older than 26h"* ]]
}

@test "dr drill: audit records an unexpected credential and still succeeds" {
  export DR_TEST_EXTRA_CREDENTIAL=1 DR_DRILL_CREDENTIAL_POLICY=audit
  run_drill
  [ "$status" -eq 0 ]
  result="$(find "$HOME/.k3dm/dr-drill" -type f -name '*.json' -print | head -1)"
  jq -e '.credentials_unexpected[] | select(.service == "hidden-service" and .account == "hidden-account")' "$result" >/dev/null
}

@test "dr drill: enforce rejects an unexpected credential before the real security" {
  export DR_TEST_EXTRA_CREDENTIAL=1 DR_DRILL_CREDENTIAL_POLICY=enforce
  run_drill
  [ "$status" -ne 0 ]
  [ "$(grep -c '^security .*hidden-service' "$PHASE_LOG" || true)" -eq 0 ]
  [[ "$output" != *"hidden-service"* ]]
}

@test "dr drill: the credential policy defaults to enforce" {
  unset DR_DRILL_CREDENTIAL_POLICY
  export DR_TEST_EXTRA_CREDENTIAL=1
  run_drill
  [ "$status" -ne 0 ]
  [ "$(grep -c '^security .*hidden-service' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: target guard refuses bad contexts and ports before restore or delete" {
  export DR_TEST_CONTEXTS=$'k3d-dr-drill\nk3d-cluster'
  run_drill
  [ "$status" -eq 2 ]; [[ "$output" == *"target is not the drill cluster"* ]]
  [ "$(grep -c '^k3d cluster delete' "$PHASE_LOG" || true)" -eq 0 ]
  : > "$PHASE_LOG"; unset DR_TEST_CONTEXTS; export DR_TEST_SERVER_PORT=6446
  run_drill
  [ "$status" -eq 2 ]; [[ "$output" == *"target is not the drill cluster"* ]]
  [ "$(grep -c '^k3d cluster delete' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: killed owner releases lock while a child still runs" {
  cat > "$TEST_ROOT/slow-hub" <<'STUB'
#!/usr/bin/env bash
sleep 30 &
printf '%s\n' "$!" > "$TEST_ROOT/child.pid"
: > "$TEST_ROOT/hub-started"
wait
STUB
  chmod +x "$TEST_ROOT/slow-hub"
  export DR_DRILL_HUB_UP_CMD="$TEST_ROOT/slow-hub"
  "$PWD/bin/dr-drill" >"$TEST_ROOT/first.out" 2>&1 &
  drill_pid=$!
  for _ in {1..200}; do [ -e "$TEST_ROOT/hub-started" ] && break; sleep 0.01; done
  [ -e "$TEST_ROOT/hub-started" ]
  child_pid="$(cat "$TEST_ROOT/child.pid")"
  kill -9 "$drill_pid"
  wait "$drill_pid" 2>/dev/null || true
  kill -0 "$child_pid"
  cat > "$TEST_ROOT/fast-hub" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
  chmod +x "$TEST_ROOT/fast-hub"
  export DR_DRILL_HUB_UP_CMD="$TEST_ROOT/fast-hub"
  run "$PWD/bin/dr-drill"
  [ "$status" -eq 0 ]
  kill "$child_pid" 2>/dev/null || true
}

@test "dr drill: teardown deletes only the literal test hub name" {
  export DR_TEST_CLUSTER_LIST=$'other-cluster\ndr-drill' DR_DRILL_REPLACE=1
  run_drill
  [ "$status" -eq 0 ]
  [ "$(grep -c '^k3d cluster delete dr-drill$' "$PHASE_LOG" || true)" -eq 2 ]
  [ "$(grep -c '^k3d cluster delete other-cluster$' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: security stand-in sees reads and no Keychain changes" {
  [[ "$(uname -s)" == Darwin ]] || skip "the Keychain is macOS only; Linux reads through secret-tool"
  run_drill
  [ "$status" -eq 0 ]
  grep -q '^security .*find-generic-password' "$PHASE_LOG"
  [ "$(grep -Eic '^security .*unlock-keychain|^security .*set-generic-password-partition-list|^security .* -T( |$)' "$PHASE_LOG" || true)" -eq 0 ]
}

@test "dr drill: TERM removes the test hub and exits 143" {
  cat > "$TEST_ROOT/slow-hub" <<'STUB'
#!/usr/bin/env bash
: > "$TEST_ROOT/hub-started"
sleep 1
STUB
  chmod +x "$TEST_ROOT/slow-hub"
  export DR_DRILL_HUB_UP_CMD="$TEST_ROOT/slow-hub"
  "$PWD/bin/dr-drill" >"$TEST_ROOT/term.out" 2>&1 &
  drill_pid=$!
  for _ in {1..200}; do [ -e "$TEST_ROOT/hub-started" ] && break; sleep 0.01; done
  [ -e "$TEST_ROOT/hub-started" ]
  kill -TERM "$drill_pid"
  wait "$drill_pid" || drill_status=$?
  [ "${drill_status:-0}" -eq 143 ]
  grep -q '^k3d cluster delete dr-drill$' "$PHASE_LOG"
}
