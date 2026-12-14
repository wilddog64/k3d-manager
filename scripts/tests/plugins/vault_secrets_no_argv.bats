#!/usr/bin/env bats

setup() {
  SCRIPT_DIR="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  PLUGINS_DIR="${SCRIPT_DIR}/plugins"
  VAULT_SH="${PLUGINS_DIR}/vault.sh"
  RECOVERY_SH="${PLUGINS_DIR}/hub_recovery.sh"
  source "${SCRIPT_DIR}/lib/system.sh"
  source "${SCRIPT_DIR}/lib/core.sh"
  source "${VAULT_SH}"
  source "${RECOVERY_SH}"
  export REAL_JQ REC="${BATS_TEST_TMPDIR}/rec" STUB="${BATS_TEST_TMPDIR}/bin"
  REAL_JQ="$(command -v jq)"
  export KUBECONFIG=/dev/null HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "$REC" "$STUB" "$HOME"
  [[ "$REC" == "${BATS_TEST_TMPDIR}"/* && "$HOME" == "${BATS_TEST_TMPDIR}"/* ]]
  export TOKEN="hvs.""fake""Root""Token"
  export KEY1="Zmlyc3""QtZmFrZS1rZXk=" KEY2="c2Vj+b25k""/LWZha2U=" KEY3="dGhpcmQt""ZmFrZS1rZXk="
  _write_stubs
  export PATH="${STUB}:${PATH}"
  hash -r
  jq -n --arg t "$TOKEN" --arg a "$KEY1" --arg b "$KEY2" --arg c "$KEY3" \
    '{root_token:$t,key_shares:3,key_threshold:2,unseal_keys_b64:[$a,$b,$c]}' >"${BATS_TEST_TMPDIR}/init.json"
  rm -f "$REC"/*
  _info() { printf '%s\n' "$*" >&2; }
  _warn() { printf '%s\n' "$*" >&2; }
  _err() { printf '%s\n' "$*" >&2; return 1; }
  _is_mac() { return 0; }
  _is_vault_health() { return 0; }
  _vault_login() { touch "$REC/login"; }
  _vault_portforward_help() { :; }
  _vault_cache_unseal_keys() { touch "$REC/cached"; }
  vault_dr_shards_save() { :; }
  _vault_container_name() { :; }
  sleep() { :; }
}

_write_stubs() {
  cat >"$STUB/record" <<'SH'
name="$1"; shift
for arg in "$@"; do printf '%s: %s\n' "$name" "$arg"; done >>"$REC/argv"
SH
  cat >"$STUB/jq" <<'SH'
#!/bin/bash
/bin/bash "$STUB/record" jq "$@"
exec "$REAL_JQ" "$@"
SH
  cat >"$STUB/security" <<'SH'
#!/bin/bash
/bin/bash "$STUB/record" security "$@"
[[ "$1" == find-generic-password && "$*" == *" -w" ]] && { printf '%s\n' "$TOKEN"; exit 0; }
exit 44
SH
  cat >"$STUB/vault" <<'SH'
#!/bin/bash
/bin/bash "$STUB/record" vault "$@"
sealed() { if [[ "$(sort -u "$REC/accepted" 2>/dev/null | wc -l)" -ge 2 ]]; then echo false; else echo true; fi; }
if [[ $# -eq 2 && "$1" == status && "$2" == -format=json ]]; then
  printf '{"sealed":%s,"t":2}\n' "$(sealed)"; exit 0
fi
if [[ $# -eq 4 && "$1" == write && "$2" == -format=json && "$3" == sys/unseal && "$4" == key=- ]]; then key="$(cat)"
elif [[ $# -eq 3 && "$1" == operator && "$2" == unseal ]]; then key="$3"
else printf 'unexpected vault command\n' >&2; exit 2; fi
case "$key" in
  "$KEY1"|"$KEY2"|"$KEY3") printf '%s\n' "$key" >>"$REC/accepted"; printf '{"sealed":%s}\n' "$(sealed)" ;;
  *) printf 'Error writing data to sys/unseal\n* invalid key: %s\n' "$key" >&2; exit 2 ;;
esac
SH
  cat >"$STUB/kubectl" <<'SH'
#!/bin/bash
/bin/bash "$STUB/record" kubectl "$@"
args=("$@"); line=" $* "
case "$line" in
  *" exec "*)
    while [[ $# -gt 0 && "$1" != -- ]]; do shift; done
    shift
    if [[ "$1" == sh && "$2" == -lc ]]; then shift 2; exec sh -c "$@"; fi
    exec "$@" ;;
  *" create -f - "*|*" apply -f - "*)
    body="$(cat)"
    name="$(printf '%s' "$body" | "$REAL_JQ" -r .metadata.name)"
    [[ "${FAIL_SECRET:-}" != "$name" ]] || exit 1
    printf '%s\n' "$body" >"$REC/secret-$name.json"
    printf 'secret/%s created\n' "$name" ;;
  *" create secret generic "*)
    for i in "${!args[@]}"; do [[ "${args[$i]}" != generic ]] || name="${args[$((i + 1))]}"; done
    [[ "${FAIL_SECRET:-}" != "$name" ]] || exit 1
    touch "$REC/secret-$name.literal" ;;
  *" get pod "*" -o name "*) printf 'pod/vault-0\n' ;;
  *" get secret vault-root "*) exit 1 ;;
esac
exit 0
SH
  chmod +x "$STUB"/*
}

_has_secret() {
  grep -qF -e "$TOKEN" -e "$KEY1" -e "$KEY2" -e "$KEY3" -- "$@"
}

_no_secret_in_argv() {
  [ -s "$REC/argv" ] || return 1
  if _has_secret "$REC/argv"; then return 1; fi
  cp "$REC/argv" "$REC/argv.planted"
  printf 'kubectl: --from-literal=x=%s\n' "$KEY2" >>"$REC/argv.planted"
  _has_secret "$REC/argv.planted"
}

_cached_keys() {
  CACHED=("$@")
  _vault_load_cached_shards() { _VAULT_CACHED_SHARDS=("${CACHED[@]}"); _VAULT_CACHED_COUNT=${#CACHED[@]}; }
}

@test "first-time setup passes no root token or unseal key to any program as an argument" {
  run _vault_process_init_artifacts secrets vault "${BATS_TEST_TMPDIR}/init.json"
  [ "$status" -eq 0 ]
  [ -e "$REC/login" ]
  [ "$(sort -u "$REC/accepted" | wc -l | tr -d ' ')" -eq 2 ]
  grep -qF 'jq: ' "$REC/argv"
  grep -qF 'vault: ' "$REC/argv"
  _no_secret_in_argv
}

@test "the vault-root and vault-unseal Secrets keep their names, keys and values" {
  run _vault_process_init_artifacts other-ns vault "${BATS_TEST_TMPDIR}/init.json"
  [ "$status" -eq 0 ]
  "$REAL_JQ" -e --arg t "$TOKEN" '. == {apiVersion:"v1",kind:"Secret",metadata:{name:"vault-root",namespace:"other-ns"},type:"Opaque",stringData:{root_token:$t}}' "$REC/secret-vault-root.json"
  "$REAL_JQ" -e --arg a "$KEY1" --arg b "$KEY2" --arg c "$KEY3" '. == {apiVersion:"v1",kind:"Secret",metadata:{name:"vault-unseal",namespace:"other-ns"},type:"Opaque",stringData:{"key-shares":"3","key-threshold":"2","shard-1":$a,"shard-2":$b,"shard-3":$c}}' "$REC/secret-vault-unseal.json"
}

@test "hub recovery from the Keychain passes no root token as an argument and writes the same Secret" {
  run _hub_recovery_sync_vault_root_token k3d-test
  [ "$status" -eq 0 ]
  "$REAL_JQ" -e --arg t "$TOKEN" '. == {apiVersion:"v1",kind:"Secret",metadata:{name:"vault-root",namespace:"secrets"},type:"Opaque",stringData:{root_token:$t}}' "$REC/secret-vault-root.json"
  _no_secret_in_argv
  export FAIL_SECRET=vault-root
  run _hub_recovery_sync_vault_root_token k3d-test
  [ "$status" -ne 0 ]
  [[ "$output" == *"failed to write Secret vault-root"* ]]
}

@test "unsealing from cached keys passes no key as an argument and reads sealed=false" {
  _cached_keys "$KEY1" "$KEY2"
  run _vault_replay_cached_unseal secrets vault
  [ "$status" -eq 0 ]
  [[ "$output" == *"is now unsealed"* ]]
  [ "$(cat "$REC/accepted")" = "$KEY1"$'\n'"$KEY2" ]
  _no_secret_in_argv
}

@test "a key Vault rejects is still recognised as a stale cached key and is not printed" {
  local wrong="d3Jvbm""ctZmFrZQ=="
  _cached_keys "$wrong"
  run _vault_replay_cached_unseal secrets vault
  [ "$status" -eq 42 ]
  [[ "$output" == *"detected stale cached shard"* ]]
  [[ "$output" == *"Error writing data to sys/unseal"* ]]
  [[ "$output" != *"$wrong"* ]]
}

@test "no token or key appears in the trace when the caller runs with set -x, and tracing is on again afterwards" {
  local trace="${BATS_TEST_TMPDIR}/trace" out="${BATS_TEST_TMPDIR}/out" step
  _cached_keys "$KEY1" "$KEY2"
  for step in "_vault_process_init_artifacts secrets vault ${BATS_TEST_TMPDIR}/init.json" "_hub_recovery_sync_vault_root_token k3d-test" "_vault_replay_cached_unseal secrets vault"; do
    rm -f "$REC/accepted"
    (
      exec 9>"$trace"
      BASH_XTRACEFD=9
      set -x
      $step >"$out" 2>&1
      [[ $- == *x* ]] && : tracing-still-on
    )
    grep -qF 'tracing-still-on' "$trace"
    if _has_secret "$trace" "$out"; then return 1; fi
    ( exec 9>"$trace"; BASH_XTRACEFD=9; set -x; : "$KEY2" )
    _has_secret "$trace"
  done
}

@test "a failed Secret write stops first-time setup with a message that names the Secret and no value" {
  local name
  for name in vault-root vault-unseal; do
    rm -f "$REC"/*
    export FAIL_SECRET="$name"
    run _vault_process_init_artifacts secrets vault "${BATS_TEST_TMPDIR}/init.json"
    [ "$status" -ne 0 ]
    [[ "$output" == *"failed to write Secret $name"* ]]
    printf '%s\n' "$output" >"${BATS_TEST_TMPDIR}/out"
    if _has_secret "${BATS_TEST_TMPDIR}/out"; then return 1; fi
    [ ! -e "$REC/accepted" ]
    [ ! -e "$REC/cached" ]
    [ ! -e "$REC/login" ]
  done
}

@test "no plugin passes a root token or unseal key as an argument (control: a planted line is found)" {
  local dir="${BATS_TEST_TMPDIR}/plugins" pattern='from-literal="?(root_token|shard)|--arg(json)? +[a-z_]+ +"\$\{?(root_token|shard)|operator unseal +"?\$' line n=0
  mkdir -p "$dir"
  cp "${PLUGINS_DIR}"/*.sh "$dir/"
  if grep -nE -- "$pattern" "$dir"/*.sh; then return 1; fi
  for line in '--from-literal=root_token="$t"' '"--from-literal=shard-1=$s"' 'jq -n --arg root_token "$root_token"' 'vault operator unseal "$shard"' 'sh -lc "vault operator unseal $shard"'; do
    printf '%s\n' "$line" >"$dir/planted.sh"
    grep -qE -- "$pattern" "$dir/planted.sh"
    n=$((n + 1))
  done
  [ "$n" -eq 5 ]
}
