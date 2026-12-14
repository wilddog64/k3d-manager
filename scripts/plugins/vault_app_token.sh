#!/usr/bin/env bash
# Limited orphan token used by app-cluster ESO. Bash 3.2 compatible and self-contained.

function _vault_app_reader_policy_hcl() {
  cat <<'HCL'
     # file: app-cluster-reader.hcl
     # least-privilege read for the app-cluster ESO ClusterSecretStore
     path "secret/data/postgres/*"     { capabilities = ["read"] }
     path "secret/data/payment/*"      { capabilities = ["read"] }
     path "secret/data/redis/*"        { capabilities = ["read"] }
     path "secret/data/rabbitmq/*"     { capabilities = ["read"] }
     path "secret/data/github/pat"     { capabilities = ["read"] }
     path "secret/data/keycloak/*"     { capabilities = ["read"] }
     path "secret/data/ldap/*"         { capabilities = ["read"] }
     path "secret/data/minio/*"        { capabilities = ["read"] }
     path "secret/metadata/postgres/*" { capabilities = ["read","list"] }
     path "secret/metadata/payment/*"  { capabilities = ["read","list"] }
     path "secret/metadata/redis/*"    { capabilities = ["read","list"] }
     path "secret/metadata/rabbitmq/*" { capabilities = ["read","list"] }
     path "secret/metadata/github/pat" { capabilities = ["read","list"] }
     path "secret/metadata/keycloak/*" { capabilities = ["read","list"] }
     path "secret/metadata/ldap/*"     { capabilities = ["read","list"] }
     path "secret/metadata/minio/*"    { capabilities = ["read","list"] }
     path "secret/data/cosign/public"     { capabilities = ["read"] }
     path "secret/metadata/cosign/public" { capabilities = ["read","list"] }
HCL
}

function _vault_app_hub_context() { printf '%s\n' "${HUB_VAULT_CONTEXT:-k3d-k3d-cluster}"; }

function _vault_app_limited() {
  local pid timer rc=0 had_monitor=0
  command -v perl >/dev/null 2>&1 || { printf '[vault] perl is needed to limit how long a command may run\n' >&2; return 1; }
  [[ "$-" == *m* ]] && had_monitor=1
  set -m
  "$@" <&0 & pid=$!
  (( had_monitor )) || set +m
  perl -e 'sleep shift; kill "TERM", -shift' "${VAULT_APP_CALL_LIMIT:-60}" "$pid" </dev/null >/dev/null 2>&1 & timer=$!
  wait "$pid" || rc=$?
  kill -KILL "$timer" 2>/dev/null || true
  wait "$timer" 2>/dev/null || true
  [[ "$rc" -eq 143 ]] && rc=124
  if [[ "$rc" -eq 124 ]]; then printf '[vault] command timed out after %ss: %s\n' "${VAULT_APP_CALL_LIMIT:-60}" "${1:-command}" >&2; fi
  return "$rc"
}

# Capture command traces before handling any credentials. Only policy write consumes stdin.
function _vault_app_exec() {
  local context="$1" outvar="$2" token="" exec_output="" rc=0 command_name="" had_xtrace=0
  shift 2
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  token=$(_vault_app_limited kubectl get secret vault-root -n secrets --context "$context" -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d 2>/dev/null) || rc=1
  if (( rc == 0 )) && [[ -z "$token" ]]; then rc=1; fi
  command_name="${1:-} ${2:-} ${3:-}"
  if (( rc == 0 )) && [[ "$command_name" == "vault policy write" ]]; then
    exec_output=$({ printf '%s\n' "$token"; cat; } | _vault_app_limited kubectl exec -i vault-0 -n secrets --context "$context" -- sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec "$@"' sh "$@") || rc=$?
  elif (( rc == 0 )); then
    exec_output=$(printf '%s\n' "$token" | _vault_app_limited kubectl exec -i vault-0 -n secrets --context "$context" -- sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec "$@"' sh "$@") || rc=$?
  fi
  token=""
  if (( rc == 0 )); then printf -v "$outvar" '%s' "$exec_output"; fi
  exec_output=""
  if (( had_xtrace )); then set -x; fi
  return "$rc"
}

# One jq selection is shared by key discovery and sync snapshots. It emits only store-backed rules.
function _vault_app_store_rules_filter() {
  cat <<'JQ'
.items[] as $rule
| (($rule.spec.secretStoreRef // {}) as $defaultStore
   | ([($rule.spec.data // [])[]? | {kind:"data",item:.,store:(.sourceRef.storeRef // $defaultStore)}]
      + [($rule.spec.dataFrom // [])[]? | {kind:"from",item:.,store:(.sourceRef.storeRef // $defaultStore)}])[]
   | select(.store.name == "vault-backend" and .store.kind == "ClusterSecretStore")
   | {rule:$rule,kind:.kind,item:.item})
JQ
}

function _vault_app_required_keys() {
  local ctx="$1" rules="" rows="" key="" broken="" find_rules="" fixed
  local had_xtrace=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  fixed=$(printf '%s\n' postgres/orders postgres/products postgres/payment rabbitmq/default redis/cart redis/orders-cache minio/credentials payment/encryption payment/stripe payment/paypal github/pat)
  rules=$(_vault_app_limited kubectl get externalsecrets.external-secrets.io -A --context "$ctx" -o json) || {
    printf '[vault] failed to list ExternalSecrets on %s while discovering app token keys\n' "$ctx" >&2
    (( had_xtrace )) && set -x
    return 1
  }
  broken=$(printf '%s' "$rules" | jq -r "[$(_vault_app_store_rules_filter) | select([.rule.status.conditions[]? | select(.type==\"Ready\" and .status==\"True\")] | length==0)] | unique_by([.rule.metadata.namespace,.rule.metadata.name])[] | \"\\(.rule.metadata.namespace)/\\(.rule.metadata.name)\"" 2>/dev/null) || { printf '[vault] failed to inspect store-backed ExternalSecret readiness on %s\n' "$ctx" >&2; (( had_xtrace )) && set -x; return 1; }
  [[ -z "$broken" ]] || printf '[vault] pre-existing broken ExternalSecrets (not checked): %s\n' "$broken" >&2
  find_rules=$(printf '%s' "$rules" | jq -r "$(_vault_app_store_rules_filter)
    | select(.rule.status.conditions[]? | select(.type==\"Ready\" and .status==\"True\"))
    | select(.kind == \"from\" and .item.find != null)
    | \"\\(.rule.metadata.namespace)/\\(.rule.metadata.name)\"" 2>/dev/null) || { printf '[vault] failed to find dataFrom.find rules on %s\n' "$ctx" >&2; (( had_xtrace )) && set -x; return 1; }
  if [[ -n "$find_rules" ]]; then
    printf '[vault] dataFrom.find is unsupported for app token key discovery: %s\n' "$(printf '%s' "$find_rules" | tr '\n' ' ')" >&2
    (( had_xtrace )) && set -x
    return 1
  fi
  rows=$(printf '%s' "$rules" | jq -r "$(_vault_app_store_rules_filter)
    | select(.rule.status.conditions[]? | select(.type==\"Ready\" and .status==\"True\"))
    | if .kind == \"data\" then .item.remoteRef.key // empty
      else .item.extract.key // empty end" 2>/dev/null) || { printf '[vault] failed to discover app token keys on %s\n' "$ctx" >&2; (( had_xtrace )) && set -x; return 1; }
  while IFS= read -r key; do
    [[ -n "$key" ]] || continue
    key=${key#secret/data/}; key=${key#secret/}
    printf '%s\n' "$key"
  done <<EOF
$fixed
$rows
EOF
  if (( had_xtrace )); then set -x; fi
}

function _vault_app_token_build() {
  # shellcheck disable=SC2034 # token_json is held for parse_token's indirect input.
  local ctx="$1" keys="$2" built_token="" built_accessor="" token_json="" rc=0 had_xtrace=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  if (( rc == 0 )); then _vault_app_write_policy || { printf '[vault] failed to write app-cluster-reader policy\n' >&2; rc=1; }; fi
  if (( rc == 0 )); then _vault_app_create_token token_json || { printf '[vault] failed to create app-cluster token\n' >&2; rc=1; }; fi
  if (( rc == 0 )); then _vault_app_parse_token token_json built_token built_accessor || { printf '[vault] token response lacked token/accessor; cancellation was attempted\n' >&2; rc=1; }; fi
  if (( rc != 0 )); then
    if [[ -n "$built_token" ]]; then _vault_app_token_revoke built_token new || true; fi
    built_token=""; built_accessor=""; token_json=""
    if (( had_xtrace )); then set -x; fi
    return 1
  fi
  printf -v "$3" '%s' "$built_token"
  printf -v "$4" '%s' "$built_accessor"
  built_token=""; built_accessor=""
  # shellcheck disable=SC2034 # token_json is cleared after its indirect parse.
  token_json=""
  if (( had_xtrace )); then set -x; fi
  return 0
}

function _vault_app_token_validate() {
  local tokenvar="$1" keys="$2" key="" caps="" rc=0
  while IFS= read -r key; do
    [[ -n "$key" ]] || continue
    if ! _vault_app_capabilities "$tokenvar" "secret/data/$key" caps || ! _vault_app_caps_read_only "$caps"; then printf '[vault] app token does not have read-only access to %s\n' "$key" >&2; rc=1; break; fi
  done <<EOF
$keys
EOF
  if (( rc == 0 )) && ! _vault_app_check_denied "$tokenvar" secret/data/argocd/admin; then printf '[vault] app token can read argocd/admin\n' >&2; rc=1; fi
  if (( rc == 0 )) && ! _vault_app_check_denied "$tokenvar" secret/data/cosign/signing; then printf '[vault] app token can read cosign/signing\n' >&2; rc=1; fi
  return "$rc"
}

function _vault_app_caps_read_only() {
  local caps="$1" word="" count=0 has_read=0
  while IFS= read -r word; do
    [[ -n "$word" ]] || continue
    count=$((count + 1))
    case "$word" in read) has_read=1 ;; list) ;; *) return 1 ;; esac
  done <<EOF
$(printf '%s' "$caps" | tr ', ' '\n\n')
EOF
  (( count > 0 && has_read == 1 ))
}

function _vault_app_token_issue() {
  local ctx="$1" outvar="$2" keys="" issued_token="" issued_accessor="" had_xtrace=0 rc=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  keys=$(_vault_app_required_keys "$ctx") || rc=1
  if (( rc == 0 )); then _vault_app_token_build "$ctx" "$keys" issued_token issued_accessor || rc=1; fi
  if (( rc == 0 )); then printf '[vault] new app-cluster token accessor: %s\n' "$issued_accessor" >&2; fi
  if (( rc == 0 )); then _vault_app_token_validate issued_token "$keys" || { _vault_app_token_revoke issued_token new || true; rc=1; }; fi
  if (( rc == 0 )); then printf -v "$outvar" '%s' "$issued_token"; fi
  issued_token=""
  if (( had_xtrace )); then set -x; fi
  [[ "$rc" -eq 0 ]] || return 1
}

function _vault_app_write_policy() {
  local output="" policy=""
  policy=$(_vault_app_reader_policy_hcl) || return 1
  printf '%s\n' "$policy" | _vault_app_exec "$(_vault_app_hub_context)" output vault policy write app-cluster-reader -
}

function _vault_app_create_token() {
  local outvar="$1" output="" had_xtrace=0 rc=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  _vault_app_exec "$(_vault_app_hub_context)" output vault token create -format=json -orphan -policy=app-cluster-reader -period=768h || rc=1
  if (( rc != 0 )); then (( had_xtrace )) && set -x; return 1; fi
  printf -v "$outvar" '%s' "$output"
  output=""
  (( had_xtrace )) && set -x
  return 0
}

function _vault_app_parse_token() {
  local jsonvar="$1" tokenvar="$2" accessorvar="$3" json="" parsed_token="" accessor="" had_xtrace=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  json="${!jsonvar:-}"
  parsed_token=$(printf '%s' "$json" | jq -r '.auth.client_token // empty' 2>/dev/null) || parsed_token=""
  accessor=$(printf '%s' "$json" | jq -r '.auth.accessor // empty' 2>/dev/null) || accessor=""
  if [[ -z "$parsed_token" || -z "$accessor" ]]; then
    if [[ -n "$parsed_token" ]]; then _vault_app_token_revoke parsed_token new || true; fi
    (( had_xtrace )) && set -x
    return 1
  fi
  printf -v "$tokenvar" '%s' "$parsed_token"
  printf -v "$accessorvar" '%s' "$accessor"
  parsed_token=""; json=""
  (( had_xtrace )) && set -x
  return 0
}

function _vault_app_capabilities() {
  local tokenvar="$1" path="$2" outvar="$3" secret_value="" output="" rc=0
  [[ "$-" == *x* ]] && local had_xtrace=1 || local had_xtrace=0
  set +x
  secret_value="${!tokenvar:-}"
  [[ -n "$secret_value" ]] || rc=1
  if (( rc == 0 )); then
    output=$(printf '%s\n' "$secret_value" | _vault_app_limited kubectl exec -i vault-0 -n secrets --context "$(_vault_app_hub_context)" -- sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault token capabilities "$1"' sh "$path" 2>/dev/null) || rc=$?
  fi
  secret_value=""
  if (( rc == 0 )); then printf -v "$outvar" '%s' "$output"; fi
  output=""
  if (( had_xtrace )); then set -x; fi
  return "$rc"
}

function _vault_app_check_read() {
  local tokenvar="$1" path="$2" caps="" words=""
  _vault_app_capabilities "$tokenvar" "$path" caps || return 1
  words=$(printf '%s' "$caps" | tr ' ' ',')
  case ",${words}," in *,root,*) return 1 ;; *,read,*) return 0 ;; *) return 1 ;; esac
}

function _vault_app_check_denied() {
  local tokenvar="$1" path="$2" caps=""
  _vault_app_capabilities "$tokenvar" "$path" caps || return 1
  [[ "$caps" == deny ]]
}

function _vault_app_check_no_write() {
  local tokenvar="$1" path="$2" caps="" words="" word="" count=0
  _vault_app_capabilities "$tokenvar" "$path" caps || return 1
  words=$(printf '%s' "$caps" | tr ', ' '\n\n') || return 1
  while IFS= read -r word; do
    [[ -n "$word" ]] || continue
    count=$((count + 1))
    case "$word" in read|list|deny) ;; *) return 1 ;; esac
  done <<EOF
$words
EOF
  (( count > 0 ))
}

function _vault_app_revoke_raw() {
  local tokenvar="$1" secret_value=""
  [[ "$-" == *x* ]] && local had_xtrace=1 || local had_xtrace=0
  set +x
  secret_value="${!tokenvar:-}"
  if [[ -n "$secret_value" ]]; then
    printf '%s\n' "$secret_value" | _vault_app_limited kubectl exec -i vault-0 -n secrets --context "$(_vault_app_hub_context)" -- sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault token revoke -self' sh >/dev/null 2>&1 || { local revoke_rc=$?; secret_value=""; (( had_xtrace )) && set -x; return "$revoke_rc"; }
  else
    secret_value=""
    (( had_xtrace )) && set -x
    return 1
  fi
  secret_value=""
  if (( had_xtrace )); then set -x; fi
}

function _vault_app_token_revoke() {
  local tokenvar="$1" which="${2:-app-cluster}" revoked_accessor="unknown"
  if _vault_app_revoke_raw "$tokenvar"; then return 0; fi
  _vault_app_token_accessor "$tokenvar" revoked_accessor || revoked_accessor=unknown
  printf '[vault] WARNING: could not cancel the %s app-cluster token (accessor %s); it is read-only and ends by itself within 32 days\n' "$which" "$revoked_accessor" >&2
  return 1
}

function _vault_app_token_lookup() {
  local tokenvar="$1" outvar="$2" token="" output="" rc=0
  [[ "$-" == *x* ]] && local had_xtrace=1 || local had_xtrace=0
  set +x
  token="${!tokenvar:-}"
  [[ -n "$token" ]] || rc=1
  if (( rc == 0 )); then
    output=$(printf '%s\n' "$token" | _vault_app_limited kubectl exec -i vault-0 -n secrets --context "$(_vault_app_hub_context)" -- sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault token lookup -format=json' sh 2>/dev/null) || rc=$?
  fi
  token=""
  if (( rc == 0 )); then printf -v "$outvar" '%s' "$output"; fi
  output=""
  if (( had_xtrace )); then set -x; fi
  return "$rc"
}

function _vault_app_token_is_limited() {
  local tokenvar="$1" lookup="" policies="" identity_policies="" had_xtrace=0 rc=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  _vault_app_token_lookup "$tokenvar" lookup || rc=1
  if (( rc == 0 )); then policies=$(printf '%s' "$lookup" | jq -r '.data.policies | sort | join(",")' 2>/dev/null) || rc=1; fi
  if (( rc == 0 )); then identity_policies=$(printf '%s' "$lookup" | jq -r '.data.identity_policies // [] | map(select(length > 0)) | length' 2>/dev/null) || rc=1; fi
  if (( rc == 0 )) && { [[ "$policies" != app-cluster-reader,default ]] || [[ "$identity_policies" != 0 ]]; }; then rc=1; fi
  lookup=""; policies=""; identity_policies=""
  if (( had_xtrace )); then set -x; fi
  return "$rc"
}

function _vault_app_token_accessor() {
  local tokenvar="$1" outvar="$2" lookup="" accessor="" had_xtrace=0 rc=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  _vault_app_token_lookup "$tokenvar" lookup || rc=1
  if (( rc == 0 )); then accessor=$(printf '%s' "$lookup" | jq -r '.data.accessor // empty' 2>/dev/null) || rc=1; fi
  if (( rc == 0 )) && [[ -z "$accessor" ]]; then rc=1; fi
  if (( rc == 0 )); then printf -v "$outvar" '%s' "$accessor"; fi
  lookup=""; accessor=""
  if (( had_xtrace )); then set -x; fi
  return "$rc"
}

function _vault_app_token_store() {
  local ctx="$1" tokenvar="$2" token="" encoded="" exists="" err="" manifest="" error_file="" rc=0
  [[ "$-" == *x* ]] && local had_xtrace=1 || local had_xtrace=0
  set +x
  token="${!tokenvar:-}"
  [[ -n "$token" ]] || rc=1
  if (( rc == 0 )); then encoded=$(printf '%s' "$token" | base64 | tr -d '\n') || rc=1; fi
  if (( rc == 0 )); then
    error_file=$(mktemp "${TMPDIR:-/tmp}/vault-app-token-get-error.XXXXXX") || rc=1
  fi
  if (( rc == 0 )); then
    if _vault_app_limited kubectl get secret vault-token -n secrets --context "$ctx" >/dev/null 2>"$error_file"; then
      exists=yes
    else
      err=$(cat "$error_file" 2>/dev/null || true)
      case "$err" in *NotFound*) exists=no ;; *) rc=1 ;; esac
    fi
    rm -f "$error_file" 2>/dev/null || true
  fi
  if (( rc == 0 )); then
    manifest=$(printf 'apiVersion: v1\nkind: Secret\nmetadata:\n  name: vault-token\n  namespace: secrets\ntype: Opaque\ndata:\n  token: %s\n' "$encoded") || rc=1
  fi
  if (( rc == 0 )) && [[ "$exists" == yes ]]; then printf '%s\n' "$manifest" | _vault_app_limited kubectl replace -f - --context "$ctx" >/dev/null || rc=$?; fi
  if (( rc == 0 )) && [[ "$exists" == no ]]; then printf '%s\n' "$manifest" | _vault_app_limited kubectl create -f - --context "$ctx" >/dev/null || rc=$?; fi
  token=""; encoded=""; manifest=""
  if (( had_xtrace )); then set -x; fi
  return "$rc"
}

function _vault_app_store_readback() {
  local ctx="$1" tokenvar="$2" statusvar="$3" previous_encodedvar="$4" previous_present="$5" old_encoded="" encoded="" err="" error_file="" state="unreadable" had_xtrace=0
  [[ "$-" == *x* ]] && had_xtrace=1
  set +x
  old_encoded="${!previous_encodedvar:-}"
  error_file=$(mktemp "${TMPDIR:-/tmp}/vault-app-token-readback-error.XXXXXX") || { if (( had_xtrace )); then set -x; fi; return 1; }
  if encoded=$(_vault_app_limited kubectl get secret vault-token -n secrets --context "$ctx" -o jsonpath='{.data.token}' 2>"$error_file" ); then
    if [[ "$encoded" == "$(printf '%s' "${!tokenvar:-}" | base64 | tr -d '\n')" ]]; then state=new
    elif [[ "$previous_present" == no && -z "$encoded" ]]; then state=old
    elif [[ "$encoded" == "$old_encoded" ]]; then state=old
    fi
  else
    err=$(cat "$error_file" 2>/dev/null || true)
    if [[ "$err" == *NotFound* && "$previous_present" == no ]]; then state=absent; fi
  fi
  rm -f "$error_file" 2>/dev/null || true
  printf -v "$statusvar" '%s' "$state"
  encoded=""; old_encoded=""
  if (( had_xtrace )); then set -x; fi
  [[ "$state" == new ]]
}

function _vault_app_sync_filter() {
  _vault_app_store_rules_filter
}

function _vault_app_sync_snapshot() {
  local ctx="$1" json="" output="" rc=0 filter=""
  json=$(_vault_app_limited kubectl get externalsecrets.external-secrets.io -A --context "$ctx" -o json) || {
    printf '[vault] failed to snapshot ExternalSecrets on %s before the app token switch\n' "$ctx" >&2
    return 1
  }
  filter=$(_vault_app_sync_filter)
  output=$(printf '%s' "$json" | jq -r "[$filter] | unique_by([.rule.metadata.namespace,.rule.metadata.name])[] | [.rule.metadata.namespace,.rule.metadata.name,([.rule.status.conditions[]? | select(.type==\"Ready\" and .status==\"True\")] | length > 0),(.rule.status.refreshTime // \"\")] | @tsv") || rc=$?
  if (( rc != 0 )); then
    printf '[vault] failed to snapshot store-backed ExternalSecret rules on %s\n' "$ctx" >&2
    return "$rc"
  fi
  printf '%s\n' "$output"
}

function _vault_app_sync_verify() {
  # shellcheck disable=SC2034 # current_ready is populated while the snapshot rule is validated.
  local ctx="$1" snapshot="${2-}" name="" ns="" initial_ready="" old="" stamp="" json="" pending="" state="" current_ready="" current_stamp="" start=$SECONDS
  local -a snapshot_rules=() store_rules=() ready=()
  if (( $# < 2 )); then snapshot=$(_vault_app_sync_snapshot "$ctx") || return 1; fi
  [[ "$snapshot" == __EMPTY__ ]] && snapshot=""
  while IFS=$'\t' read -r ns name initial_ready old; do
    [[ -n "$name" ]] || continue
    snapshot_rules+=("$ns/$name|$initial_ready")
  done <<EOF
$snapshot
EOF
  ((${#snapshot_rules[@]} == 0)) && return 0
  json=$(_vault_app_limited kubectl get externalsecrets.external-secrets.io -A --context "$ctx" --request-timeout=15s -o json) || {
    printf '[vault] failed to read store-backed ExternalSecrets before force-sync on %s\n' "$ctx" >&2
    return 1
  }
  for state in "${snapshot_rules[@]}"; do
    ns=${state%%/*}; name=${state#*/}; initial_ready=${name#*|}; name=${name%%|*}
    _vault_app_sync_rule_state "$json" "$ns" "$name" current_ready current_stamp || {
      printf '[vault] failed to read refresh time for ExternalSecret %s/%s before force-sync\n' "$ns" "$name" >&2
      return 1
    }
    store_rules+=("$ns/$name|$initial_ready|$current_stamp")
    if [[ "$initial_ready" == true ]]; then ready+=("$ns/$name|$current_stamp"); fi
  done
  sleep 1
  stamp=$(date -u +%Y%m%dT%H%M%SZ) || return 1
  _vault_app_sync_annotate "$ctx" "$stamp" "${store_rules[@]}" || return 1
  ((${#ready[@]} == 0)) && return 0
  while (( SECONDS - start < 120 )); do
    json=$(_vault_app_limited kubectl get externalsecrets.external-secrets.io -A --context "$ctx" --request-timeout=15s -o json) || {
      printf '[vault] failed to list ExternalSecrets while waiting for app token sync on %s\n' "$ctx" >&2
      return 1
    }
    pending=0
    for state in "${ready[@]}"; do
      ns=${state%%/*}; name=${state#*/}; old=${name#*|}; name=${name%%|*}
      if ! _vault_app_sync_rule_ready "$json" "$ns" "$name" "$old"; then pending=1; fi
    done
    (( pending == 0 )) && return 0
    sleep 1
  done
  printf '[vault] app-cluster ExternalSecrets did not refresh and become Ready within 120 seconds\n' >&2
  return 1
}

function _vault_app_sync_annotate() {
  local ctx="$1" stamp="$2" state="" ns="" name="" was_ready=""
  shift 2
  for state in "$@"; do
    ns=${state%%/*}; name=${state#*/}; was_ready=${name#*|}; name=${name%%|*}; was_ready=${was_ready%%|*}
    if ! _vault_app_limited kubectl annotate externalsecret "$name" -n "$ns" --context "$ctx" "force-sync=$stamp" --overwrite >/dev/null; then
      if [[ "$was_ready" == true ]]; then
        printf '[vault] failed to force-sync ready ExternalSecret %s/%s\n' "$ns" "$name" >&2
        return 1
      fi
      printf '[vault] could not force-sync pre-existing broken ExternalSecret %s/%s (continuing)\n' "$ns" "$name" >&2
    fi
  done
}

function _vault_app_sync_rule_state() {
  local json="$1" ns="$2" name="$3" readyvar="$4" stampvar="$5" filter="" row="" ready_value="" stamp_value=""
  filter=$(_vault_app_sync_filter)
  row=$(printf '%s' "$json" | jq -r --arg ns "$ns" --arg name "$name" "[$filter | select(.rule.metadata.namespace==\$ns and .rule.metadata.name==\$name)] | unique_by([.rule.metadata.namespace,.rule.metadata.name])[] | [([.rule.status.conditions[]? | select(.type==\"Ready\" and .status==\"True\")] | length > 0),(.rule.status.refreshTime // \"\")] | @tsv") || return 1
  [[ -n "$row" ]] || return 1
  IFS=$'\t' read -r ready_value stamp_value <<EOF
$row
EOF
  printf -v "$readyvar" '%s' "$ready_value"
  printf -v "$stampvar" '%s' "$stamp_value"
}

function _vault_app_sync_rule_ready() {
  local json="$1" ns="$2" name="$3" old="$4" filter=""
  filter=$(_vault_app_sync_filter)
  printf '%s' "$json" | jq -e --arg ns "$ns" --arg name "$name" --arg old "$old" "[$filter | select(.rule.metadata.namespace==\$ns and .rule.metadata.name==\$name)] | unique_by([.rule.metadata.namespace,.rule.metadata.name])[] | select(.rule.status.conditions[]? | select(.type==\"Ready\" and .status==\"True\")) | select((.rule.status.refreshTime // \"\") != \$old)" >/dev/null 2>&1
}
