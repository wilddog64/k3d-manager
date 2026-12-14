#!/usr/bin/env bats
# These cases use only file-backed command stubs. They run under Bash 3.2 and Bash 5.

setup() {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  REAL_JQ="$(command -v jq)"
  REAL_BASE64="$(command -v base64)"
  export REAL_JQ REAL_BASE64 BATS_TEST_TMPDIR
  STUB_BIN="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "$STUB_BIN"
  export STUB_BIN
  cat > "${STUB_BIN}/jq" <<'SH'
#!/bin/bash
printf '<%s>' "$@" >> "$BATS_TEST_TMPDIR/jq.args"
printf '\n' >> "$BATS_TEST_TMPDIR/jq.args"
tmp="$BATS_TEST_TMPDIR/jq.stdin.$$"
cat > "$tmp"
cat "$tmp" >> "$BATS_TEST_TMPDIR/jq.stdin"
"$REAL_JQ" "$@" < "$tmp"
rc=$?
rm -f "$tmp"
exit "$rc"
SH
  cat > "${STUB_BIN}/base64" <<'SH'
#!/bin/bash
printf '<%s>' "$@" >> "$BATS_TEST_TMPDIR/base64.args"
printf '\n' >> "$BATS_TEST_TMPDIR/base64.args"
tmp="$BATS_TEST_TMPDIR/base64.stdin.$$"
cat > "$tmp"
cat "$tmp" >> "$BATS_TEST_TMPDIR/base64.stdin"
"$REAL_BASE64" "$@" < "$tmp"
rc=$?
rm -f "$tmp"
exit "$rc"
SH
  cat > "${STUB_BIN}/kubectl" <<'SH'
#!/bin/bash
printf '<%s>' "$@" >> "$BATS_TEST_TMPDIR/kubectl.args"
printf '\n' >> "$BATS_TEST_TMPDIR/kubectl.args"
if [ -f "$BATS_TEST_TMPDIR/hang.match" ]; then
  match="$(cat "$BATS_TEST_TMPDIR/hang.match")"
  case "$match:$*" in
    exec:*exec*) exec /bin/sleep 30 ;;
    replace:*replace*) exec /bin/sleep 30 ;;
    get:*get\ externalsecrets.external-secrets.io*) exec /bin/sleep 30 ;;
  esac
fi
if [ -f "$BATS_TEST_TMPDIR/slow.match" ]; then
  match="$(cat "$BATS_TEST_TMPDIR/slow.match")"
  case "$match:$*" in exec:*exec*) /bin/sleep 1 ;; replace:*replace*) /bin/sleep 1 ;; get:*get\ externalsecrets.external-secrets.io*) /bin/sleep 1 ;; esac
fi
case "$*" in
  *"get endpoints external-secrets-webhook"*)
    if [ -f "$BATS_TEST_TMPDIR/webhook.ready" ]; then printf '10.0.0.4'; fi
    exit 0
    ;;
  *"get externalsecrets.external-secrets.io"*)
    count=0
    if [ -f "$BATS_TEST_TMPDIR/es.get.count" ]; then count="$(cat "$BATS_TEST_TMPDIR/es.get.count")"; fi
    count=$((count + 1))
    printf '%s\n' "$count" > "$BATS_TEST_TMPDIR/es.get.count"
    if [ -f "$BATS_TEST_TMPDIR/key-list.fail" ] && [ "$count" -eq 2 ]; then echo forbidden >&2; exit 1; fi
    if [ -f "$BATS_TEST_TMPDIR/list.fail" ]; then echo forbidden >&2; exit 1; fi
    if [ -f "$BATS_TEST_TMPDIR/sync.fail.all" ] && [ -f "$BATS_TEST_TMPDIR/write.attempted" ]; then echo unavailable >&2; exit 1; fi
    if [ -f "$BATS_TEST_TMPDIR/sync.fail.first" ] && [ -f "$BATS_TEST_TMPDIR/annotation.count" ] && [ "$(cat "$BATS_TEST_TMPDIR/annotation.count")" -eq 1 ] && [ ! -f "$BATS_TEST_TMPDIR/first.get.failed" ]; then touch "$BATS_TEST_TMPDIR/first.get.failed"; echo unavailable >&2; exit 1; fi
    if [ -f "$BATS_TEST_TMPDIR/fake.clock" ]; then
      refresh_value="$(cat "$BATS_TEST_TMPDIR/rules.refresh.value" 2>/dev/null || cat "$BATS_TEST_TMPDIR/clock.time")"
      "$REAL_JQ" --arg refresh "$refresh_value" '.items[].status.refreshTime = $refresh' "$BATS_TEST_TMPDIR/rules.json"
    elif [ -f "$BATS_TEST_TMPDIR/rules.no.refresh" ] && [ -f "$BATS_TEST_TMPDIR/rules.refresh.value" ]; then
      "$REAL_JQ" '.items[].status.refreshTime = "after-refresh"' "$BATS_TEST_TMPDIR/rules.json"
    elif [ -f "$BATS_TEST_TMPDIR/self.refresh" ] && [ -f "$BATS_TEST_TMPDIR/write.attempted" ] && [ ! -f "$BATS_TEST_TMPDIR/rules.refresh.value" ]; then
      sed 's/old-refresh/auto-refresh/g' "$BATS_TEST_TMPDIR/rules.json"
    elif [ -f "$BATS_TEST_TMPDIR/rules.refresh.value" ]; then
      refresh_value="$(cat "$BATS_TEST_TMPDIR/rules.refresh.value")"
      sed "s/old-refresh/refresh-$refresh_value/g" "$BATS_TEST_TMPDIR/rules.json"
    else
      cat "$BATS_TEST_TMPDIR/rules.json"
    fi
    exit 0
    ;;
  *"get secret vault-root"*)
    cat "$BATS_TEST_TMPDIR/root.encoded"
    exit 0
    ;;
  *"get secret vault-token"*)
    if [ -f "$BATS_TEST_TMPDIR/write.attempted" ] && [ -f "$BATS_TEST_TMPDIR/readback.fail" ]; then echo forbidden >&2; exit 1; fi
    count=0
    if [ -f "$BATS_TEST_TMPDIR/secret.get.count" ]; then count="$(cat "$BATS_TEST_TMPDIR/secret.get.count")"; fi
    count=$((count + 1))
    printf '%s\n' "$count" > "$BATS_TEST_TMPDIR/secret.get.count"
    if [ -f "$BATS_TEST_TMPDIR/store.get.fail" ] && [ "$count" -eq 2 ]; then echo forbidden >&2; exit 1; fi
    if [ -f "$BATS_TEST_TMPDIR/secret.present" ]; then cat "$BATS_TEST_TMPDIR/secret.encoded"; exit 0; fi
    echo 'Error from server (NotFound): secret not found' >&2
    exit 1
    ;;
  *"create namespace secrets"*)
    printf 'kind: Namespace\nmetadata:\n  name: secrets\n'
    exit 0
    ;;
  *"apply"*"-f -"*)
    cat > "$BATS_TEST_TMPDIR/apply.stdin"
    if grep -qF -- 'kind: Namespace' "$BATS_TEST_TMPDIR/apply.stdin" && [ -f "$BATS_TEST_TMPDIR/namespace.fail" ]; then exit 1; fi
    if grep -qF -- 'kind: ClusterSecretStore' "$BATS_TEST_TMPDIR/apply.stdin"; then
      cp "$BATS_TEST_TMPDIR/apply.stdin" "$BATS_TEST_TMPDIR/css.stdin"
      if [ -f "$BATS_TEST_TMPDIR/css.fail" ]; then exit 1; fi
      touch "$BATS_TEST_TMPDIR/css.applied"
      echo 'clustersecretstore.external-secrets.io/vault-backend configured'
    else
      echo 'namespace/secrets configured'
    fi
    exit 0
    ;;
  *"replace -f -"*|*"create -f -"*)
    cat > "$BATS_TEST_TMPDIR/store.stdin"
    touch "$BATS_TEST_TMPDIR/write.attempted"
    if [ -f "$BATS_TEST_TMPDIR/store.fail" ]; then
      case "$(cat "$BATS_TEST_TMPDIR/store.effect")" in
        new) sed -n 's/^  token: //p' "$BATS_TEST_TMPDIR/store.stdin" > "$BATS_TEST_TMPDIR/secret.encoded"; touch "$BATS_TEST_TMPDIR/secret.present" ;;
        old) : ;;
        unreadable) touch "$BATS_TEST_TMPDIR/readback.fail" ;;
      esac
      exit 1
    fi
    sed -n 's/^  token: //p' "$BATS_TEST_TMPDIR/store.stdin" > "$BATS_TEST_TMPDIR/secret.encoded"
    touch "$BATS_TEST_TMPDIR/secret.present"
    case "$*" in *replace*) echo 'secret/vault-token replaced' ;; *) echo 'secret/vault-token created' ;; esac
    exit 0
    ;;
  *"annotate clustersecretstore vault-backend"*)
    if [ -f "$BATS_TEST_TMPDIR/annotate.fail" ]; then exit 1; fi
    echo 'clustersecretstore.external-secrets.io/vault-backend annotated'
    exit 0
    ;;
  *"annotate externalsecret"*)
    if [ -f "$BATS_TEST_TMPDIR/broken.annotate.fail" ] && [ "$3" = broken ]; then exit 1; fi
    count=0
    if [ -f "$BATS_TEST_TMPDIR/annotation.count" ]; then count="$(cat "$BATS_TEST_TMPDIR/annotation.count")"; fi
    count=$((count + 1))
    printf '%s\n' "$count" > "$BATS_TEST_TMPDIR/annotation.count"
    if [ -f "$BATS_TEST_TMPDIR/sync.fail.first" ] && [ "$count" -eq 1 ]; then exit 0; fi
    if [ -f "$BATS_TEST_TMPDIR/sync.fail.all" ]; then exit 0; fi
    if [ -f "$BATS_TEST_TMPDIR/fake.clock" ]; then cat "$BATS_TEST_TMPDIR/clock.time" > "$BATS_TEST_TMPDIR/rules.refresh.value"
    elif [ ! -f "$BATS_TEST_TMPDIR/self.refresh" ]; then printf '%s\n' "$count" > "$BATS_TEST_TMPDIR/rules.refresh.value"; fi
    exit 0
    ;;
  *"exec -i vault-0"*)
    while [ "$#" -gt 0 ] && [ "$1" != -- ]; do shift; done
    [ "$#" -gt 0 ] || exit 127
    shift
    "$@"
    exit $?

esac
exit 0
SH
  chmod +x "$STUB_BIN/jq" "$STUB_BIN/base64" "$STUB_BIN/kubectl"
  cat > "${STUB_BIN}/vault" <<'SH'
#!/bin/bash
printf '<%s>' "$@" >> "$BATS_TEST_TMPDIR/vault.calls"; printf '\n' >> "$BATS_TEST_TMPDIR/vault.calls"
printf '%s\n' "${VAULT_TOKEN:-}" >> "$BATS_TEST_TMPDIR/vault.stdin"
if [ "$1" = policy ] && [ "$2" = write ] && [ "$3" = app-cluster-reader ] && [ "$4" = - ]; then cat > "$BATS_TEST_TMPDIR/policy.stdin"; exit 0; fi
if [ "$1" = token ] && [ "$2" = create ] && [ "$3" = -format=json ] && [ "$4" = -orphan ] && [ "$5" = -policy=app-cluster-reader ] && [ "$6" = -period=768h ]; then
  if [ -f "$BATS_TEST_TMPDIR/no-accessor" ]; then printf '{"auth":{"client_token":"%s"}}' "$NEW_TOKEN"
  else printf '{"auth":{"client_token":"%s","accessor":"%s"}}' "$NEW_TOKEN" "$NEW_ACCESSOR"; fi
  exit 0
fi
if [ "$1" = token ] && [ "$2" = capabilities ] && [ "$#" -eq 3 ]; then
  path="$3"; printf '%s\n' "$path" >> "$BATS_TEST_TMPDIR/cap.paths"
  if [ -f "$BATS_TEST_TMPDIR/cap.write.key" ] && [ "$path" = "$(cat "$BATS_TEST_TMPDIR/cap.write.key")" ]; then echo 'create, read, update'; exit 0; fi
  if [ -f "$BATS_TEST_TMPDIR/cap.missing.fixed" ] && [ "$path" = secret/data/payment/paypal ]; then echo deny; exit 0; fi
  if [ -f "$BATS_TEST_TMPDIR/cap.root.key" ] && [ "$path" = secret/data/payment/paypal ]; then echo root; exit 0; fi
  if [ -f "$BATS_TEST_TMPDIR/cap.unexpected" ] && { [ "$path" = secret/data/argocd/admin ] || [ "$path" = secret/data/cosign/signing ]; }; then echo unknown; exit 0; fi
  if [ -f "$BATS_TEST_TMPDIR/cap.argocd" ] && [ "$path" = secret/data/argocd/admin ]; then echo read; exit 0; fi
  if [ -f "$BATS_TEST_TMPDIR/cap.cosign" ] && [ "$path" = secret/data/cosign/signing ]; then echo root; exit 0; fi
  if [ -f "$BATS_TEST_TMPDIR/cap.write" ] && [ "$path" = secret/data/minio/credentials ]; then echo 'read, update'; exit 0; fi
  if [ -f "$BATS_TEST_TMPDIR/cap.no-write-answer" ] && [ "$path" = secret/data/minio/credentials ]; then cat "$BATS_TEST_TMPDIR/cap.no-write-answer"; exit 0; fi
  case "$path" in secret/data/argocd/admin|secret/data/cosign/signing) echo deny ;; *) echo read ;; esac
  exit 0
fi
if [ "$1" = token ] && [ "$2" = lookup ] && [ "$3" = -format=json ] && [ "$#" -eq 3 ]; then
  case "$VAULT_TOKEN" in
    "$NEW_TOKEN") printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"accessor":"%s"}}' "$VAULT_TOKEN" "$NEW_ACCESSOR" ;;
    "$PREVIOUS_TOKEN"|"$ROOT_TOKEN") case "$PREVIOUS_MODE" in
      limited) printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"accessor":"previous-accessor"}}' "$VAULT_TOKEN" ;;
      identity) printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"identity_policies":["admin"],"accessor":"previous-accessor"}}' "$VAULT_TOKEN" ;;
      identity-null) printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"identity_policies":null,"accessor":"previous-accessor"}}' "$VAULT_TOKEN" ;;
      identity-empty) printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"identity_policies":[],"accessor":"previous-accessor"}}' "$VAULT_TOKEN" ;;
      identity-absent) printf '{"data":{"id":"%s","policies":["default","app-cluster-reader"],"accessor":"previous-accessor"}}' "$VAULT_TOKEN" ;;
      root) printf '{"data":{"id":"%s","policies":["root","default"],"accessor":"root-accessor"}}' "$VAULT_TOKEN" ;;
      unknown) printf '{"data":{"id":"%s","policies":["other"],"accessor":"unknown-accessor"}}' "$VAULT_TOKEN" ;; esac ;;
    *) echo usage >&2; exit 127 ;;
  esac
  exit 0
fi
if [ "$1" = token ] && [ "$2" = revoke ] && [ "$3" = -self ] && [ "$#" -eq 3 ]; then
  if { [ -f "$BATS_TEST_TMPDIR/revoke.fail.old" ] && [ "$VAULT_TOKEN" = "$PREVIOUS_TOKEN" ]; } || { [ -f "$BATS_TEST_TMPDIR/revoke.fail.new" ] && [ "$VAULT_TOKEN" = "$NEW_TOKEN" ]; }; then echo revoke-failed >&2; exit 1; fi
  printf '%s\n' "$VAULT_TOKEN" >> "$BATS_TEST_TMPDIR/revoked.tokens"; exit 0
fi
echo usage >&2
exit 127
SH
  chmod +x "$STUB_BIN/vault"
  cat > "${STUB_BIN}/sleep" <<'SH'
#!/bin/bash
if [ -f "$BATS_TEST_TMPDIR/fake.clock" ]; then
  value="$(cat "$BATS_TEST_TMPDIR/clock.time")"
  printf '%s\n' "$((value + 1))" > "$BATS_TEST_TMPDIR/clock.time"
fi
exit 0
SH
  chmod +x "$STUB_BIN/sleep"
  PATH="$STUB_BIN:$PATH"
  export PATH
  SCRIPT_DIR="${REPO_ROOT}/scripts"
  export SCRIPT_DIR
  source "${REPO_ROOT}/scripts/plugins/shopping_cart.sh"
  _shopping_cart_resolve_app_context() { printf '%s\n' app-context; }
  _vault_app_auth_mount() { printf '%s\n' kubernetes-app; }
  _info() { :; }
  _warn() { printf '%s\n' "$*" >&2; }
  _err() { printf '%s\n' "$*" >&2; exit 1; }
  ROOT_TOKEN="root-"; ROOT_TOKEN="${ROOT_TOKEN}master"
  NEW_TOKEN="limited-"; NEW_TOKEN="${NEW_TOKEN}issued"
  NEW_ACCESSOR="accessor-"; NEW_ACCESSOR="${NEW_ACCESSOR}new"
  PREVIOUS_TOKEN="previous-"; PREVIOUS_TOKEN="${PREVIOUS_TOKEN}value"
  export ROOT_TOKEN NEW_TOKEN NEW_ACCESSOR PREVIOUS_TOKEN
  printf '%s' "$ROOT_TOKEN" | "$REAL_BASE64" | tr -d '\n' > "$BATS_TEST_TMPDIR/root.encoded"
  printf '%s' '{"items":[]}' > "$BATS_TEST_TMPDIR/rules.json"
  : > "$BATS_TEST_TMPDIR/revoked.tokens"
  printf 'old\n' > "$BATS_TEST_TMPDIR/store.effect"
  PREVIOUS_MODE=root
  export PREVIOUS_MODE
  _default_rules
}

_default_rules() {
  cat > "$BATS_TEST_TMPDIR/rules.json" <<'JSON'
{"items":[{"metadata":{"namespace":"shop","name":"orders"},"spec":{"secretStoreRef":{"name":"vault-backend","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/postgres/orders"}}]},"status":{"conditions":[{"type":"Ready","status":"True"}],"refreshTime":"old-refresh"}}]}
JSON
  touch "$BATS_TEST_TMPDIR/webhook.ready"
}

_set_previous() {
  PREVIOUS_MODE="$1"
  export PREVIOUS_MODE
  previous_value="$PREVIOUS_TOKEN"
  if [ "$PREVIOUS_MODE" = root ]; then previous_value="$ROOT_TOKEN"; fi
  printf '%s' "$previous_value" | "$REAL_BASE64" | tr -d '\n' > "$BATS_TEST_TMPDIR/secret.encoded"
  touch "$BATS_TEST_TMPDIR/secret.present"
}

_run_switch_ok() {
  if shopping_cart_apply_vault_token_and_cluster_secret_store; then return 0
  else rc=$?; return "$rc"
  fi
}

@test "a kubectl call that never answers ends the switch with a message" {
  export VAULT_APP_CALL_LIMIT=1
  for target in exec replace get; do
    rm -f "$BATS_TEST_TMPDIR/hang.match" "$BATS_TEST_TMPDIR/slow.match" "$BATS_TEST_TMPDIR/kubectl.args" "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/css.applied"
    printf '%s\n' "$target" > "$BATS_TEST_TMPDIR/hang.match"
    if [ "$target" = replace ]; then _set_previous root; fi
    started="$(date +%s)"
    run shopping_cart_apply_vault_token_and_cluster_secret_store
    elapsed=$(( $(date +%s) - started ))
    [ "$status" -eq 1 ] || return 1
    [ "$elapsed" -lt 15 ] || return 1
    [[ "$output" == *"command timed out after 1s"* ]] || return 1
  done
  rm -f "$BATS_TEST_TMPDIR/hang.match" "$BATS_TEST_TMPDIR/kubectl.args" "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/write.attempted"
  printf 'exec\n' > "$BATS_TEST_TMPDIR/slow.match"
  export VAULT_APP_CALL_LIMIT=3
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  kubectl() { exec /bin/sleep 30; }
  export VAULT_APP_CALL_LIMIT=1
  run _vault_app_limited kubectl
  [ "$status" -eq 124 ] || return 1
  [[ "$output" == *"command timed out after 1s"* ]] || return 1
}

@test "a finished command does not wait for its timer, even when the timer ignores TERM" {
  cat > "$STUB_BIN/perl" <<'SH'
#!/bin/bash
trap '' TERM
for target_pid do :; done
printf '%s %s\n' "$target_pid" "$$" >> "$BATS_TEST_TMPDIR/timer.pids"
exec /bin/sleep 20
SH
  chmod +x "$STUB_BIN/perl"
  cat > "$STUB_BIN/wait-for-own-timer" <<'SH'
#!/bin/bash
printf '%s\n' "$$" >> "$BATS_TEST_TMPDIR/command.pids"
attempt=0
timer_pid=""
while [ "$attempt" -lt 50 ]; do
  while read target found_timer; do
    if [ "$target" = "$$" ]; then timer_pid="$found_timer"; break; fi
  done < "$BATS_TEST_TMPDIR/timer.pids"
  [ -n "$timer_pid" ] && break
  /bin/sleep 0.1
  attempt=$((attempt + 1))
done
[ -n "$timer_pid" ] || exit 9
if [ "${1:-}" = check-alive ]; then
  if kill -0 "$timer_pid" 2>/dev/null; then : > "$BATS_TEST_TMPDIR/timer-was-alive"; else exit 9; fi
fi
if [ "${1:-}" = copy ]; then cat; else printf 'left\n'; fi
SH
  chmod +x "$STUB_BIN/wait-for-own-timer"
  : > "$BATS_TEST_TMPDIR/timer.pids"
  : > "$BATS_TEST_TMPDIR/command.pids"
  export VAULT_APP_CALL_LIMIT=20
  cleanup_stubs() {
    if [ -s "$BATS_TEST_TMPDIR/timer.pids" ]; then
      while read target_pid timer_pid; do kill -KILL "$timer_pid" 2>/dev/null || true; done < "$BATS_TEST_TMPDIR/timer.pids"
    fi
    if [ -s "$BATS_TEST_TMPDIR/command.pids" ]; then
      while read command_pid; do kill -KILL "$command_pid" 2>/dev/null || true; done < "$BATS_TEST_TMPDIR/command.pids"
    fi
    if [ "${call_pid:-}" ]; then kill -KILL "$call_pid" 2>/dev/null || true; wait "$call_pid" 2>/dev/null || true; call_pid=""; fi
  }
  single_status=""
  ( if _vault_app_limited "$STUB_BIN/wait-for-own-timer"; then printf '0\n' > "$BATS_TEST_TMPDIR/single.status"; else printf '%s\n' "$?" > "$BATS_TEST_TMPDIR/single.status"; fi ) &
  call_pid=$!
  attempt=0
  while [ ! -f "$BATS_TEST_TMPDIR/single.status" ] && [ "$attempt" -lt 100 ]; do /bin/sleep 0.1; attempt=$((attempt + 1)); done
  single_elapsed="$attempt"
  if [ -f "$BATS_TEST_TMPDIR/single.status" ]; then single_status="$(cat "$BATS_TEST_TMPDIR/single.status")"; wait "$call_pid" 2>/dev/null; call_pid=""; else single_status=timeout; fi
  cleanup_stubs

  : > "$BATS_TEST_TMPDIR/timer.pids"
  : > "$BATS_TEST_TMPDIR/command.pids"
  ( if (set -o pipefail; _vault_app_limited "$STUB_BIN/wait-for-own-timer" | _vault_app_limited "$STUB_BIN/wait-for-own-timer" copy > "$BATS_TEST_TMPDIR/pipe.output"); then printf '0\n' > "$BATS_TEST_TMPDIR/pipe.status"; else printf '%s\n' "$?" > "$BATS_TEST_TMPDIR/pipe.status"; fi ) &
  call_pid=$!
  attempt=0
  while [ ! -f "$BATS_TEST_TMPDIR/pipe.status" ] && [ "$attempt" -lt 100 ]; do /bin/sleep 0.1; attempt=$((attempt + 1)); done
  pipe_elapsed="$attempt"
  if [ -f "$BATS_TEST_TMPDIR/pipe.status" ]; then pipe_status="$(cat "$BATS_TEST_TMPDIR/pipe.status")"; wait "$call_pid" 2>/dev/null; call_pid=""; else pipe_status=timeout; fi
  cleanup_stubs
  [ "$single_status" = 0 ] || return 1
  [ "$single_elapsed" -lt 100 ] || return 1
  [ "$pipe_status" = 0 ] || return 1
  [ "$pipe_elapsed" -lt 100 ] || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/pipe.output")" = left ]
}

@test "no timer process is left after a limited call" {
  cat > "$STUB_BIN/perl" <<'SH'
#!/bin/bash
trap '' TERM
for target_pid do :; done
printf '%s %s\n' "$target_pid" "$$" >> "$BATS_TEST_TMPDIR/timer.pids"
exec /bin/sleep 20
SH
  chmod +x "$STUB_BIN/perl"
  cat > "$STUB_BIN/wait-for-own-timer" <<'SH'
#!/bin/bash
printf '%s\n' "$$" >> "$BATS_TEST_TMPDIR/command.pids"
attempt=0
timer_pid=""
while [ "$attempt" -lt 50 ]; do
  while read target found_timer; do
    if [ "$target" = "$$" ]; then timer_pid="$found_timer"; break; fi
  done < "$BATS_TEST_TMPDIR/timer.pids"
  [ -n "$timer_pid" ] && break
  /bin/sleep 0.1
  attempt=$((attempt + 1))
done
[ -n "$timer_pid" ] || exit 9
if kill -0 "$timer_pid" 2>/dev/null; then : > "$BATS_TEST_TMPDIR/timer-was-alive"; else exit 9; fi
SH
  chmod +x "$STUB_BIN/wait-for-own-timer"
  export VAULT_APP_CALL_LIMIT=20
  : > "$BATS_TEST_TMPDIR/timer.pids"
  : > "$BATS_TEST_TMPDIR/command.pids"
  cleanup_stubs() {
    if [ -s "$BATS_TEST_TMPDIR/timer.pids" ]; then
      while read target_pid timer_pid; do kill -KILL "$timer_pid" 2>/dev/null || true; done < "$BATS_TEST_TMPDIR/timer.pids"
    fi
    if [ -s "$BATS_TEST_TMPDIR/command.pids" ]; then
      while read command_pid; do kill -KILL "$command_pid" 2>/dev/null || true; done < "$BATS_TEST_TMPDIR/command.pids"
    fi
    if [ "${call_pid:-}" ]; then kill -KILL "$call_pid" 2>/dev/null || true; wait "$call_pid" 2>/dev/null || true; call_pid=""; fi
  }
  call_status=""
  started="$(date +%s)"
  ( if _vault_app_limited "$STUB_BIN/wait-for-own-timer"; then printf '0\n' > "$BATS_TEST_TMPDIR/call.status"; else printf '%s\n' "$?" > "$BATS_TEST_TMPDIR/call.status"; fi ) &
  call_pid=$!
  attempt=0
  while [ ! -f "$BATS_TEST_TMPDIR/call.status" ] && [ "$attempt" -lt 100 ]; do /bin/sleep 0.1; attempt=$((attempt + 1)); done
  elapsed=$(( $(date +%s) - started ))
  if [ -f "$BATS_TEST_TMPDIR/call.status" ]; then call_status="$(cat "$BATS_TEST_TMPDIR/call.status")"; wait "$call_pid" 2>/dev/null; call_pid=""; else call_status=timeout; fi
  timer_was_alive=0
  [ -f "$BATS_TEST_TMPDIR/timer-was-alive" ] && timer_was_alive=1
  timer_gone=1
  if [ -s "$BATS_TEST_TMPDIR/timer.pids" ]; then
    while read target_pid timer_pid; do if kill -0 "$timer_pid" 2>/dev/null; then timer_gone=0; fi; done < "$BATS_TEST_TMPDIR/timer.pids"
  fi
  cleanup_stubs
  [ "$call_status" = 0 ] || return 1
  [ "$elapsed" -lt 10 ] || return 1
  [ "$timer_was_alive" -eq 1 ] || return 1
  [ "$timer_gone" -eq 1 ]
}

@test "a switch that works but cannot cancel the old token returns 0 and warns with its accessor" {
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/revoke.fail.old"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  [[ "$output" == *"WARNING: could not cancel the previous app-cluster token (accessor previous-accessor)"* ]] || return 1
  [[ "$output" != *"previous token was revoked"* ]] || return 1

  _set_previous limited
  export -f _shopping_cart_resolve_app_context _vault_app_auth_mount _info _warn _err
  run bash -c 'set -euo pipefail; source "$SCRIPT_DIR/plugins/shopping_cart.sh"; shopping_cart_apply_vault_token_and_cluster_secret_store; printf "after-switch\n"'
  [ "$status" -eq 0 ] || return 1
  [[ "$output" == *after-switch* ]] || return 1
}

@test "a rollback that cannot cancel the new token does not say it was revoked" {
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/css.fail" "$BATS_TEST_TMPDIR/revoke.fail.new"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [[ "$output" == *"WARNING: could not cancel the new app-cluster token (accessor accessor-new)"* ]] || return 1
  [[ "$output" != *"the new one revoked"* ]] || return 1
  rm -f "$BATS_TEST_TMPDIR/revoke.fail.new" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/css.applied"
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/css.fail"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [[ "$output" == *"the new one revoked"* ]] || return 1
}

@test "an unknown login mode stops before any cluster call" {
  : > "$BATS_TEST_TMPDIR/kubectl.args"
  for mode in TOKEN kube; do
    HUB_VAULT_CSS_AUTH="$mode" run shopping_cart_apply_vault_token_and_cluster_secret_store
    [ "$status" -eq 1 ] || return 1
    [[ "$output" == *HUB_VAULT_CSS_AUTH* ]] || return 1
    [ ! -s "$BATS_TEST_TMPDIR/kubectl.args" ] || return 1
  done
  HUB_VAULT_CSS_AUTH= run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  unset HUB_VAULT_CSS_AUTH
  rm -f "$BATS_TEST_TMPDIR/write.attempted"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
}

@test "a token that can write any needed key is refused" {
  for key in secret/data/postgres/orders secret/data/postgres/payment secret/data/github/pat; do
    rm -f "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/cap.paths" "$BATS_TEST_TMPDIR/revoked.tokens" "$BATS_TEST_TMPDIR/cap.write.key"
    : > "$BATS_TEST_TMPDIR/revoked.tokens"
    printf '%s\n' "$key" > "$BATS_TEST_TMPDIR/cap.write.key"
    run shopping_cart_apply_vault_token_and_cluster_secret_store
    [ "$status" -eq 1 ] || return 1
    [ ! -f "$BATS_TEST_TMPDIR/secret.present" ] || return 1
    grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || return 1
    [[ "$output" == *"${key#secret/data/}"* ]] || return 1
  done
}

@test "a key name with a space or a star is checked as one key" {
  cat > "$BATS_TEST_TMPDIR/rules.json" <<'JSON'
{"items":[{"metadata":{"namespace":"shop","name":"special"},"spec":{"secretStoreRef":{"name":"vault-backend","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/a b*c"}}]},"status":{"conditions":[{"type":"Ready","status":"True"}],"refreshTime":"old-refresh"}}]}
JSON
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  [ "$(grep -Fxc -- 'secret/data/a b*c' "$BATS_TEST_TMPDIR/cap.paths")" -eq 1 ] || return 1
}

@test "a token with identity policies is not treated as limited" {
  _set_previous identity
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  [ ! -s "$BATS_TEST_TMPDIR/revoked.tokens" ] || return 1

  rm -f "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/css.applied" "$BATS_TEST_TMPDIR/annotation.count" "$BATS_TEST_TMPDIR/first.get.failed"
  _set_previous identity
  touch "$BATS_TEST_TMPDIR/sync.fail.first"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ "$("$REAL_BASE64" -d < "$BATS_TEST_TMPDIR/secret.encoded")" = "$NEW_TOKEN" ] || return 1
  [[ "$output" == *"previous token is absent or not proven limited"* ]] || return 1

  for mode in identity-null identity-empty identity-absent; do
    rm -f "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/sync.fail.first" "$BATS_TEST_TMPDIR/revoked.tokens"
    : > "$BATS_TEST_TMPDIR/revoked.tokens"
    _set_previous "$mode"
    run shopping_cart_apply_vault_token_and_cluster_secret_store
    [ "$status" -eq 0 ] || return 1
    [ "$(cat "$BATS_TEST_TMPDIR/revoked.tokens")" = "$PREVIOUS_TOKEN" ] || return 1
  done
}

@test "a ready rule without a refresh time, and two refreshes in the same second, are judged correctly" {
  cat > "$BATS_TEST_TMPDIR/rules.json" <<'JSON'
{"items":[{"metadata":{"namespace":"shop","name":"orders"},"spec":{"secretStoreRef":{"name":"vault-backend","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/postgres/orders"}}]},"status":{"conditions":[{"type":"Ready","status":"True"}]}}]}
JSON
  touch "$BATS_TEST_TMPDIR/rules.no.refresh"
  ready=""; refresh="present"
  _vault_app_sync_rule_state "$(cat "$BATS_TEST_TMPDIR/rules.json")" shop orders ready refresh || return 1
  [ "$ready" = true ] || return 1
  [ -z "$refresh" ] || return 1
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  after="$(_vault_app_sync_snapshot app-context)"
  [[ "$after" == *after-refresh* ]] || return 1

  _default_rules
  rm -f "$BATS_TEST_TMPDIR/rules.no.refresh" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/annotation.count" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/clock.time" "$BATS_TEST_TMPDIR/fake.sleep.count"
  printf '100\n' > "$BATS_TEST_TMPDIR/clock.time"
  touch "$BATS_TEST_TMPDIR/fake.clock"
  sleep() {
    value="$(cat "$BATS_TEST_TMPDIR/clock.time")"
    printf '%s\n' "$((value + 1))" > "$BATS_TEST_TMPDIR/clock.time"
    count=0
    [ ! -f "$BATS_TEST_TMPDIR/fake.sleep.count" ] || count="$(cat "$BATS_TEST_TMPDIR/fake.sleep.count")"
    count=$((count + 1)); printf '%s\n' "$count" > "$BATS_TEST_TMPDIR/fake.sleep.count"
    if [ "$count" -eq 1 ]; then SECONDS=$((SECONDS + 1)); else SECONDS=$((SECONDS + 120)); fi
  }
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/clock.time")" -gt 100 ] || return 1
}

@test "a refresh stores a limited token and never the root token" {
  if ! _run_switch_ok; then return 1; fi
  [ -f "$BATS_TEST_TMPDIR/secret.present" ] || return 1
  stored="$("$REAL_BASE64" -d < "$BATS_TEST_TMPDIR/secret.encoded")"
  [ "$stored" = "$NEW_TOKEN" ] || return 1
  grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/vault.stdin" || return 1
  if grep -qF -- "$ROOT_TOKEN" "$BATS_TEST_TMPDIR/store.stdin"; then return 1; fi
}

@test "a fresh cluster with one fixed key missing from the policy stops before the switch" {
  if grep -qF "payment/paypal" "$BATS_TEST_TMPDIR/rules.json"; then return 1; fi
  touch "$BATS_TEST_TMPDIR/cap.missing.fixed"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/css.applied" ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/secret.present" ] || return 1
  grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || { cat "$BATS_TEST_TMPDIR/kubectl.args" "$BATS_TEST_TMPDIR/vault.stdin" "$BATS_TEST_TMPDIR/revoked.tokens" >&2; return 1; }
}

@test "both key spellings, per-item store references and dataFrom extract are checked" {
  cat > "$BATS_TEST_TMPDIR/rules.json" <<'JSON'
{"items":[{"metadata":{"namespace":"shop","name":"keys"},"spec":{"secretStoreRef":{"name":"other","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/one/a"},"sourceRef":{"storeRef":{"name":"vault-backend","kind":"ClusterSecretStore"}}},{"remoteRef":{"key":"secret/two/b"},"sourceRef":{"storeRef":{"name":"vault-backend","kind":"ClusterSecretStore"}}},{"remoteRef":{"key":"secret/ignored"},"sourceRef":{"storeRef":{"name":"other","kind":"ClusterSecretStore"}}}],"dataFrom":[{"extract":{"key":"secret/data/three/c"},"sourceRef":{"storeRef":{"name":"vault-backend","kind":"ClusterSecretStore"}}}]},"status":{"conditions":[{"type":"Ready","status":"True"}],"refreshTime":"old-refresh"}},{"metadata":{"namespace":"other","name":"not-vault"},"spec":{"secretStoreRef":{"name":"other","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/outside/store"}}]},"status":{"conditions":[{"type":"Ready","status":"True"}],"refreshTime":"old-refresh"}}]}
JSON
  if ! _run_switch_ok; then return 1; fi
  grep -qF -- 'secret/data/one/a' "$BATS_TEST_TMPDIR/cap.paths" || return 1
  grep -qF -- 'secret/data/three/c' "$BATS_TEST_TMPDIR/cap.paths" || return 1
  grep -qF -- 'secret/data/two/b' "$BATS_TEST_TMPDIR/cap.paths" || return 1
  grep -qF -- 'secret/data/postgres/orders' "$BATS_TEST_TMPDIR/cap.paths" || return 1
  grep -qF -- '<--context><app-context>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  grep -qF -- '<get><externalsecrets.external-secrets.io><-A><--context><app-context>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  key_list_count="$(awk 'index($0, "<get><secret><vault-root>") { exit } index($0, "<get><externalsecrets.external-secrets.io><-A><--context><app-context>") { n++ } END { print n+0 }' "$BATS_TEST_TMPDIR/kubectl.args")"
  [ "$key_list_count" -eq 2 ] || return 1
  if grep -qF -- 'secret/data/ignored' "$BATS_TEST_TMPDIR/cap.paths"; then return 1; fi
  if grep -qF -- '<annotate><externalsecret><not-vault>' "$BATS_TEST_TMPDIR/kubectl.args"; then return 1; fi
}

@test "dataFrom find and a failed listing stop, and a failed listing is not an empty one" {
  cat > "$BATS_TEST_TMPDIR/rules.json" <<'JSON'
{"items":[{"metadata":{"namespace":"shop","name":"find"},"spec":{"secretStoreRef":{"name":"vault-backend","kind":"ClusterSecretStore"},"dataFrom":[{"find":{"path":"secret/data"}}]},"status":{"conditions":[{"type":"Ready","status":"True"}]}}]}
JSON
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/css.applied" ] || return 1
  rm -f "$BATS_TEST_TMPDIR/cap.paths"
  touch "$BATS_TEST_TMPDIR/list.fail"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/css.applied" ] || return 1
  rm -f "$BATS_TEST_TMPDIR/list.fail" "$BATS_TEST_TMPDIR/es.get.count" "$BATS_TEST_TMPDIR/vault.calls" "$BATS_TEST_TMPDIR/secret.present"
  cat > "$BATS_TEST_TMPDIR/rules.json" <<'JSON'
{"items":[]}
JSON
  touch "$BATS_TEST_TMPDIR/key-list.fail"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/es.get.count")" -eq 2 ] || return 1
  [ ! -f "$BATS_TEST_TMPDIR/secret.present" ] || return 1
  if grep -qF 'token><create>' "$BATS_TEST_TMPDIR/vault.calls"; then return 1; fi
}

@test "a token that can read argocd/admin or cosign/signing or write is revoked with nothing stored" {
  for mode in argocd cosign write unexpected root.key; do
    rm -f "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/revoked.tokens" "$BATS_TEST_TMPDIR"/cap.*
    : > "$BATS_TEST_TMPDIR/revoked.tokens"
    touch "$BATS_TEST_TMPDIR/cap.$mode"
    run shopping_cart_apply_vault_token_and_cluster_secret_store
    [ "$status" -eq 1 ] || return 1
    [ ! -f "$BATS_TEST_TMPDIR/secret.present" ] || return 1
    grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || return 1
    rm -f "$BATS_TEST_TMPDIR/cap.$mode"
  done
  rm -f "$BATS_TEST_TMPDIR/revoked.tokens" "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/no-accessor"
  : > "$BATS_TEST_TMPDIR/revoked.tokens"
  touch "$BATS_TEST_TMPDIR/no-accessor"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || { cat "$BATS_TEST_TMPDIR/kubectl.args" "$BATS_TEST_TMPDIR/vault.stdin" "$BATS_TEST_TMPDIR/revoked.tokens" >&2; return 1; }
  [ ! -f "$BATS_TEST_TMPDIR/secret.present" ] || return 1
  local probe_token="probe-token"
  for answer in "read, delete" "" "unknown"; do
    printf '%s' "$answer" > "$BATS_TEST_TMPDIR/cap.no-write-answer"
    if _vault_app_check_no_write probe_token secret/data/minio/credentials; then return 1; fi
  done
  for answer in deny "read, list"; do
    printf '%s' "$answer" > "$BATS_TEST_TMPDIR/cap.no-write-answer"
    _vault_app_check_no_write probe_token secret/data/minio/credentials || return 1
  done
}

@test "a failed store, apply, annotate or verify returns 1 when the caller uses ||" {
  touch "$BATS_TEST_TMPDIR/store.fail"
  printf 'old\n' > "$BATS_TEST_TMPDIR/store.effect"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  rm -f "$BATS_TEST_TMPDIR/store.fail"
  rm -f "$BATS_TEST_TMPDIR/secret.get.count" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/revoked.tokens"
  : > "$BATS_TEST_TMPDIR/revoked.tokens"
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/store.get.fail"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || return 1
  rm -f "$BATS_TEST_TMPDIR/store.get.fail" "$BATS_TEST_TMPDIR/secret.get.count" "$BATS_TEST_TMPDIR/write.attempted"
  rm -f "$BATS_TEST_TMPDIR/store.fail" "$BATS_TEST_TMPDIR/write.attempted"
  _set_previous root
  touch "$BATS_TEST_TMPDIR/css.fail"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  rm -f "$BATS_TEST_TMPDIR/css.fail" "$BATS_TEST_TMPDIR/write.attempted"
  _set_previous root
  touch "$BATS_TEST_TMPDIR/annotate.fail"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  rm -f "$BATS_TEST_TMPDIR/annotate.fail" "$BATS_TEST_TMPDIR/write.attempted"
  _set_previous root
  touch "$BATS_TEST_TMPDIR/sync.fail.all"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  rm -f "$BATS_TEST_TMPDIR/sync.fail.all" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/kubectl.args"
  touch "$BATS_TEST_TMPDIR/css.fail"
  rm -f "$BATS_TEST_TMPDIR/webhook.ready"
  run _shopping_cart_app_webhook_wait app-context
  [ "$status" -eq 0 ] || return 1
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ -f "$BATS_TEST_TMPDIR/write.attempted" ] || return 1
  rm -f "$BATS_TEST_TMPDIR/css.fail" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/kubectl.args"
  HUB_VAULT_CSS_AUTH=kubernetes run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  namespace_line="$(grep -nF '<create><namespace><secrets>' "$BATS_TEST_TMPDIR/kubectl.args" | head -1 | cut -d: -f1)"
  webhook_line="$(grep -nF '<get><endpoints><external-secrets-webhook>' "$BATS_TEST_TMPDIR/kubectl.args" | head -1 | cut -d: -f1)"
  [ -n "$namespace_line" ] && [ -n "$webhook_line" ] || return 1
  [ "$namespace_line" -lt "$webhook_line" ] || return 1
}

@test "a failed sync puts a limited previous token back and revokes the new one" {
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/sync.fail.first"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  stored="$("$REAL_BASE64" -d < "$BATS_TEST_TMPDIR/secret.encoded")"
  [ "$stored" = "$PREVIOUS_TOKEN" ] || return 1
  grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/revoked.tokens")" = "$NEW_TOKEN" ] || return 1
  grep -qF -- "previous login was restored and the new one revoked" <<< "$output" || return 1
}

@test "a failed sync never puts back a root, unknown or empty previous token" {
  for mode in root unknown empty; do
    rm -f "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/revoked.tokens" "$BATS_TEST_TMPDIR/sync.fail.all"
    : > "$BATS_TEST_TMPDIR/revoked.tokens"
    if [ "$mode" != empty ]; then _set_previous "$mode"; else : > "$BATS_TEST_TMPDIR/secret.encoded"; touch "$BATS_TEST_TMPDIR/secret.present"; PREVIOUS_MODE=unknown; export PREVIOUS_MODE; fi
    touch "$BATS_TEST_TMPDIR/css.fail"
    run shopping_cart_apply_vault_token_and_cluster_secret_store
    [ "$status" -eq 1 ] || return 1
    stored="$("$REAL_BASE64" -d < "$BATS_TEST_TMPDIR/secret.encoded" 2>/dev/null || true)"
    [ "$stored" = "$NEW_TOKEN" ] || return 1
    [ ! -s "$BATS_TEST_TMPDIR/revoked.tokens" ] || return 1
    grep -qF -- "secrets are not syncing; previous token is absent or not proven limited" <<< "$output" || return 1
    rm -f "$BATS_TEST_TMPDIR/css.fail"
  done
}

@test "a store write that times out is read back before deciding" {
  for effect in old new unreadable; do
    rm -f "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/readback.fail" "$BATS_TEST_TMPDIR/css.applied" "$BATS_TEST_TMPDIR/revoked.tokens" "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/annotation.count" "$BATS_TEST_TMPDIR/secret.get.count" "$BATS_TEST_TMPDIR/rules.refresh.value"
    : > "$BATS_TEST_TMPDIR/revoked.tokens"
    _set_previous limited
    touch "$BATS_TEST_TMPDIR/store.fail"
    printf '%s\n' "$effect" > "$BATS_TEST_TMPDIR/store.effect"
    run shopping_cart_apply_vault_token_and_cluster_secret_store
    if [ "$effect" = old ]; then
      [ "$status" -eq 1 ] || return 1
      grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || { cat "$BATS_TEST_TMPDIR/kubectl.args" "$BATS_TEST_TMPDIR/vault.stdin" "$BATS_TEST_TMPDIR/revoked.tokens" >&2; return 1; }
    elif [ "$effect" = new ]; then
      [ "$status" -eq 0 ] || return 1
      [ -f "$BATS_TEST_TMPDIR/css.applied" ] || return 1
    else
      [ "$status" -eq 1 ] || return 1
      grep -qF -- 'previous=previous-accessor' <<< "$output" || return 1
      grep -qF -- 'new=accessor-new' <<< "$output" || return 1
      [ ! -s "$BATS_TEST_TMPDIR/revoked.tokens" ] || return 1
    fi
    rm -f "$BATS_TEST_TMPDIR/store.fail"
  done
}

@test "the token is created as an orphan with the exact policy and period" {
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  grep -qF -- '<-format=json>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  grep -qF -- '<-orphan>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  grep -qF -- '<-policy=app-cluster-reader>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  grep -qF -- '<-period=768h>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  [ "$(grep -cF '[vault] new app-cluster token accessor: accessor-new' <<< "$output")" -eq 1 ] || return 1
  [ "$(grep -xcF 'accessor-new' <<< "$output")" -eq 0 ] || return 1
  if grep -qF -- '-no-default-policy' "$BATS_TEST_TMPDIR/kubectl.args"; then return 1; fi
  # shellcheck disable=SC2034 # Filled by _vault_app_exec's indirect output parameter.
  local direct="" remaining=""
  printf 'caller-sentinel\n' | {
    _vault_app_exec k3d-k3d-cluster direct vault token create -format=json -orphan -policy=app-cluster-reader -period=768h
    IFS= read -r remaining
    printf '%s\n' "$remaining" > "$BATS_TEST_TMPDIR/caller.stdin.remaining"
  }
  [ "$(cat "$BATS_TEST_TMPDIR/caller.stdin.remaining")" = caller-sentinel ] || return 1
  rm -f "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/secret.get.count" "$BATS_TEST_TMPDIR/cap.argocd"
  touch "$BATS_TEST_TMPDIR/cap.argocd"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ "$(grep -cF '[vault] new app-cluster token accessor: accessor-new' <<< "$output")" -eq 1 ] || return 1
  [ "$(grep -xcF 'accessor-new' <<< "$output")" -eq 0 ] || return 1
}

@test "no raw or encoded token appears in arguments, output or trace with set -x on" {
  encoded_root="$(cat "$BATS_TEST_TMPDIR/root.encoded")"
  _set_previous limited
  encoded_new="$(printf '%s' "$NEW_TOKEN" | "$REAL_BASE64" | tr -d '\n')"
  encoded_previous="$(printf '%s' "$PREVIOUS_TOKEN" | "$REAL_BASE64" | tr -d '\n')"
  # shellcheck disable=SC2034 # The helper fills this indirectly; expanding it under xtrace would leak it.
  if ( set -x; local_direct=""; direct_limited=""; direct_accessor=""; _vault_app_token_issue app-context local_direct; _vault_app_token_is_limited local_direct; _vault_app_token_accessor local_direct direct_accessor; _vault_app_token_build app-context postgres/orders built built_accessor; shopping_cart_apply_vault_token_and_cluster_secret_store ) > "$BATS_TEST_TMPDIR/switch.out" 2> "$BATS_TEST_TMPDIR/xtrace"; then rc=0; else rc=$?; fi
  [ "$rc" -eq 0 ] || return 1
  for file in "$BATS_TEST_TMPDIR/kubectl.args" "$BATS_TEST_TMPDIR/jq.args" "$BATS_TEST_TMPDIR/base64.args" "$BATS_TEST_TMPDIR/switch.out" "$BATS_TEST_TMPDIR/xtrace" "$BATS_TEST_TMPDIR/css.stdin"; do
    if grep -qF -- "$ROOT_TOKEN" "$file" || grep -qF -- "$encoded_root" "$file" || grep -qF -- "$NEW_TOKEN" "$file" || grep -qF -- "$PREVIOUS_TOKEN" "$file" || grep -qF -- "$encoded_new" "$file" || grep -qF -- "$encoded_previous" "$file"; then printf 'secret matched in %s\n' "$file" >&2; return 1; fi
  done
  grep -qF -- "$ROOT_TOKEN" "$BATS_TEST_TMPDIR/vault.stdin" || return 1
}

@test "the stored Secret has no last-applied annotation" {
  if ! _run_switch_ok; then return 1; fi
  if grep -qiF -- 'last-applied' "$BATS_TEST_TMPDIR/store.stdin"; then return 1; fi
  grep -qF -- 'kind: Secret' "$BATS_TEST_TMPDIR/store.stdin" || return 1
}

@test "a rule that was broken before does not fail the refresh and is listed" {
  cat > "$BATS_TEST_TMPDIR/rules.json" <<'JSON'
{"items":[{"metadata":{"namespace":"shop","name":"broken"},"spec":{"secretStoreRef":{"name":"vault-backend","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/private/broken"}}]},"status":{"conditions":[{"type":"Ready","status":"False"}]}},{"metadata":{"namespace":"shop","name":"ready"},"spec":{"secretStoreRef":{"name":"vault-backend","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/orders/value"}}]},"status":{"conditions":[{"type":"Ready","status":"True"}],"refreshTime":"old-refresh"}}, {"metadata":{"namespace":"else","name":"other-broken"},"spec":{"secretStoreRef":{"name":"other","kind":"ClusterSecretStore"},"data":[{"remoteRef":{"key":"secret/data/other/key"}}]},"status":{"conditions":[{"type":"Ready","status":"False"}]}}]}
JSON
  touch "$BATS_TEST_TMPDIR/broken.annotate.fail"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 0 ] || return 1
  grep -qF -- 'shop/broken' <<< "$output" || return 1
  if grep -qF -- 'else/other-broken' <<< "$output"; then return 1; fi
  grep -qF -- '<annotate><externalsecret><broken>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  grep -qF -- '<--request-timeout=15s>' "$BATS_TEST_TMPDIR/kubectl.args" || return 1
  if grep -qF -- 'secret/data/private/broken' "$BATS_TEST_TMPDIR/cap.paths"; then return 1; fi
  [ "$(grep -cF '[vault] new app-cluster token accessor: accessor-new' <<< "$output")" -eq 1 ] || return 1
  [ "$(grep -xcF 'accessor-new' <<< "$output")" -eq 0 ] || return 1
}

@test "no code outside the helper writes the vault-token Secret (control: a planted writer is found)" {
  has_vault_token_writer() {
    local scan_root="$1" writer_file normalized
    for writer_file in $(find "$scan_root" -type f -print 2>/dev/null); do
      case "$writer_file" in *vault_app_token.bats|*scripts/plugins/vault_app_token.sh) continue ;; esac
      case "$writer_file" in */tests/*) continue ;; esac
      normalized="$(perl -0777 -pe 's/\\\n/ /g' "$writer_file" 2>/dev/null)" || continue
      if printf '%s\n' "$normalized" | grep -Eiq '(kubectl|_kubectl)([[:space:]]+[^[:space:]]+)*[[:space:]]+create[[:space:]]+secret[[:space:]]+generic[[:space:]]+vault-token'; then return 0; fi
      if printf '%s\n' "$normalized" | perl -0777 -ne 's/\\\n/ /g; if (/(?:kubectl|_kubectl)(?:[ \t]+[^ \t\n]+)*[ \t]+(?:replace|create|apply)(?:[ \t]+[^ \t\n]+)*[ \t]+-f[ \t]+-[^\n]*<<["\x27]?([A-Za-z_][A-Za-z0-9_]*)["\x27]?[ \t]*\n(.*?)^\1[ \t]*$/ms) { my $manifest=$2; exit 0 if $manifest =~ /kind:[ \t]*Secret/ && $manifest =~ /name:[ \t]*vault-token/; } exit 1'; then return 0; fi
    done
    return 1
  }
  if has_vault_token_writer "$REPO_ROOT/scripts"; then return 1; fi
  if has_vault_token_writer "$REPO_ROOT/bin"; then return 1; fi
  mkdir -p "$BATS_TEST_TMPDIR/planted"
  local plant_file form command
  for form in generic namespace replace create apply helper-generic helper-namespace helper-replace helper-create helper-apply continued; do
    rm -f "$BATS_TEST_TMPDIR/planted"/*
    plant_file="$BATS_TEST_TMPDIR/planted/$form.sh"
    case "$form" in
      generic) printf '%s\n' 'kubectl create secret generic vault-token' > "$plant_file" ;;
      namespace) printf '%s\n' 'kubectl -n secrets create secret generic vault-token' > "$plant_file" ;;
      replace|create|apply) printf '%s\n' "kubectl --context X $form -f - <<EOF" 'apiVersion: v1' 'kind: Secret' 'metadata:' '  name: vault-token' 'EOF' > "$plant_file" ;;
      helper-generic) printf '%s\n' '_kubectl create secret generic vault-token' > "$plant_file" ;;
      helper-namespace) printf '%s\n' '_kubectl -n secrets create secret generic vault-token' > "$plant_file" ;;
      helper-replace|helper-create|helper-apply) command=${form#helper-}; printf '%s\n' "_kubectl --context X $command -f - <<EOF" 'kind: Secret' 'metadata:' '  name: vault-token' 'EOF' > "$plant_file" ;;
      continued) printf '%s\n' 'kubectl \' '  --context X apply \' '  -f - <<EOF' 'kind: Secret' 'metadata:' '  name: vault-token' 'EOF' > "$plant_file" ;;
    esac
    has_vault_token_writer "$BATS_TEST_TMPDIR/planted" || return 1
  done
}

@test "a failed namespace step and a failed resync after rollback end as the table says" {
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/namespace.fail"
  # Namespace apply is the first apply after token issuance.
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  grep -qF -- "$NEW_TOKEN" "$BATS_TEST_TMPDIR/revoked.tokens" || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/revoked.tokens")" = "$NEW_TOKEN" ] || return 1
  grep -qF -- "failed to create secrets namespace" <<< "$output" || return 1
  rm -f "$BATS_TEST_TMPDIR/namespace.fail" "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/revoked.tokens"
  : > "$BATS_TEST_TMPDIR/revoked.tokens"
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/css.fail" "$BATS_TEST_TMPDIR/sync.fail.all"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ ! -s "$BATS_TEST_TMPDIR/revoked.tokens" ] || return 1
  grep -qF -- "previous token restored, but secrets are not syncing" <<< "$output" || return 1
  grep -qF -- 'previous=previous-accessor' <<< "$output" || return 1
  grep -qF -- 'new=accessor-new' <<< "$output" || return 1
}

@test "a successful switch revokes a limited previous token and never a root or unknown one" {
  for mode in limited root unknown; do
    rm -f "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/rules.refresh.value" "$BATS_TEST_TMPDIR/revoked.tokens" "$BATS_TEST_TMPDIR/secret.present"
    : > "$BATS_TEST_TMPDIR/revoked.tokens"
    _set_previous "$mode"
    if ! _run_switch_ok; then return 1; fi
    if [ "$mode" = limited ]; then
      [ "$(cat "$BATS_TEST_TMPDIR/revoked.tokens")" = "$PREVIOUS_TOKEN" ] || return 1
    else
      [ ! -s "$BATS_TEST_TMPDIR/revoked.tokens" ] || return 1
    fi
  done
}

@test "a rule that refreshed by itself before the check does not count as proof" {
  sleep() { SECONDS=$((SECONDS + 120)); }
  touch "$BATS_TEST_TMPDIR/self.refresh"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/secret.encoded" | "$REAL_BASE64" -d)" = "$NEW_TOKEN" ] || return 1
  [ ! -s "$BATS_TEST_TMPDIR/revoked.tokens" ] || return 1
  grep -qF -- "secrets are not syncing" <<< "$output" || return 1

  rm -f "$BATS_TEST_TMPDIR/write.attempted" "$BATS_TEST_TMPDIR/secret.present" "$BATS_TEST_TMPDIR/secret.get.count" "$BATS_TEST_TMPDIR/annotation.count" "$BATS_TEST_TMPDIR/revoked.tokens" "$BATS_TEST_TMPDIR/css.applied"
  : > "$BATS_TEST_TMPDIR/revoked.tokens"
  _set_previous limited
  touch "$BATS_TEST_TMPDIR/self.refresh"
  run shopping_cart_apply_vault_token_and_cluster_secret_store
  [ "$status" -eq 1 ] || return 1
  [ "$(cat "$BATS_TEST_TMPDIR/secret.encoded" | "$REAL_BASE64" -d)" = "$PREVIOUS_TOKEN" ] || return 1
  [ ! -s "$BATS_TEST_TMPDIR/revoked.tokens" ] || return 1
  grep -qF -- "previous token restored, but secrets are not syncing" <<< "$output" || return 1
}
