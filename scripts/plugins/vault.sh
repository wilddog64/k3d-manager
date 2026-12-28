#!/usr/bin/env bash
# shellcheck disable=SC2155,SC2184,SC2016
# k3d-manager :: HashiCorp Vault helpers (ESO-friendly)
# Style: uses command / _kubectl / _helm, no set -e, minimal locals.

# Defaults (override via env or args to the top-levels)
# shellcheck source=/dev/null
_vault_plugin_dir="${BASH_SOURCE[0]%/*}"
[[ "${_vault_plugin_dir}" == "${BASH_SOURCE[0]}" ]] && _vault_plugin_dir="."
source "${_vault_plugin_dir}/vault_app_token.sh"
VAULT_NS_DEFAULT="${VAULT_NS_DEFAULT:-secrets}"
VAULT_RELEASE_DEFAULT="${VAULT_RELEASE_DEFAULT:-vault}"
VAULT_CHART_VERSION="${VAULT_CHART_VERSION:-0.30.1}"
VAULT_SC="${VAULT_SC:-local-path}"   # k3d/k3s default

# --- primitives ----------------------------------------------------

ESO_PLUGIN="$PLUGINS_DIR/eso.sh"
if [[ ! -f "$ESO_PLUGIN" ]]; then
   _err "[vault] missing required plugin: $ESO_PLUGIN" >&2
fi

# shellcheck disable=SC1090
source "$ESO_PLUGIN"

VAULT_PKI_HELPERS="$SCRIPT_DIR/lib/vault_pki.sh"
if [[ -f "$VAULT_PKI_HELPERS" ]]; then
   # shellcheck disable=SC1090
   source "$VAULT_PKI_HELPERS"
else
   _warn "[vault] missing optional helper file: $VAULT_PKI_LIB" >&2
fi

command -v _info >/dev/null 2>&1 || _info() { printf '%s\n' "$*" >&2; }
command -v _warn >/dev/null 2>&1 || _warn() { printf '%s\n' "$*" >&2; }

declare -Ag _VAULT_CONTAINER_CACHE=()
declare -Ag _VAULT_SESSION_TOKENS=()

function __vault_exec_kubectl_read_stdin() {
   local stdin_payload=""
   stdin_payload=$(cat; printf 'x')
   stdin_payload=${stdin_payload%x}
   printf '%s' "$stdin_payload"
}

function __vault_exec_kubectl_run() {
   local buffer_stdin="${1:-0}" stdin_payload="${2-}"
   shift 2
   if (( buffer_stdin )); then
      printf '%s' "$stdin_payload" | _kubectl "$@" 2>&1
      return $?
   fi
   _kubectl "$@" 2>&1
}

function __vault_exec_kubectl_remove_container_arg() {
   local -a current_args=("$@")
   local -a fallback=()
   local skip_next=0 past_double_dash=0 removed=0
   local arg=""
   for arg in "${current_args[@]}"; do
      if (( skip_next )); then
         skip_next=0
         continue
      fi
      if (( !past_double_dash )) && [[ "$arg" == "--" ]]; then
         past_double_dash=1
      fi
      if (( !past_double_dash )) && [[ "$arg" == "-c" ]] && (( !removed )); then
         skip_next=1
         removed=1
         continue
      fi
      fallback+=("$arg")
   done
   printf '%s\0' "${fallback[@]}"
}

function __vault_exec_kubectl() {
   local buffer_stdin=0
   if [[ "${1:-}" == "--exec-stdin" ]]; then
      buffer_stdin=1
      shift
   fi
   local use_container="${1:-0}" ns="${2:-$VAULT_NS_DEFAULT}" release="${3:-$VAULT_RELEASE_DEFAULT}"
   shift 3
   local -a cmd_args=("$@")
   local output rc
   local retries=0
   local max_retries=5
   local container_removed=0
   local stdin_payload=""
   if (( buffer_stdin )); then
      stdin_payload=$(__vault_exec_kubectl_read_stdin)
   fi

   while :; do
      output=$(__vault_exec_kubectl_run "$buffer_stdin" "$stdin_payload" "${cmd_args[@]}")
      rc=$?
      if (( rc == 0 )); then
         if (( container_removed )); then
            _VAULT_CONTAINER_CACHE["${ns}/${release}"]=""
         fi
         printf '%s' "$output"
         return 0
      fi

      if [[ "$output" == *"container not found"* ]]; then
         if (( use_container )) && (( !container_removed )); then
            local -a fallback=()
            while IFS= read -r -d '' arg; do
               fallback+=("$arg")
            done < <(__vault_exec_kubectl_remove_container_arg "${cmd_args[@]}")
            cmd_args=("${fallback[@]}")
            use_container=0
            container_removed=1
            _VAULT_CONTAINER_CACHE["${ns}/${release}"]=""
            retries=$((retries + 1))
            sleep 2
            continue
         fi

         if (( retries < max_retries )); then
            retries=$((retries + 1))
            sleep 2
            continue
         fi
      fi

      printf '%s' "$output"
      return $rc
   done
}

function _vault_container_name() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local key="${ns}/${release}"

   if [[ "${VAULT_CONTAINER_NAME_OVERRIDE+x}" == x ]]; then
      local override="${VAULT_CONTAINER_NAME_OVERRIDE}"
      _VAULT_CONTAINER_CACHE["${key}"]="$override"
      printf '%s\n' "$override"
      return 0
   fi

   if [[ -n "${_VAULT_CONTAINER_CACHE[$key]:-}" ]]; then
      printf '%s\n' "${_VAULT_CONTAINER_CACHE[$key]}"
      return 0
   fi

   local pod="${release}-0"
   local name=""
   name=$(_kubectl --no-exit -n "$ns" get pod "$pod" -o jsonpath='{.spec.containers[0].name}' 2>/dev/null || true)
   if [[ -n "$name" ]]; then
      _VAULT_CONTAINER_CACHE[$key]="$name"
      printf '%s\n' "$name"
      return 0
   fi

   _VAULT_CONTAINER_CACHE[$key]=""
   printf '\n'
}

function _vault_exec_stream() {
   local kflags=()
   local pod_override=""
   local want_stdin=0
   while [[ $# -gt 0 ]]; do
      case "$1" in
         --no-exit|--prefer-sudo|--require-sudo)
            kflags+=("$1")
            shift
            ;;
         --stdin)
            want_stdin=1
            shift
            ;;
         --pod)
            pod_override="${2:-}"
            shift 2
            ;;
         --pod=*)
            pod_override="${1#*=}"
            shift
            ;;
         *)
            break
            ;;
      esac
   done
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   shift 2
   local pod="${pod_override:-${release}-0}"
   local container
   container=$(_vault_container_name "$ns" "$release")
   local -a args=("${kflags[@]}" --quiet -n "$ns" exec -i "$pod")
   local use_container=0
   if [[ -n "$container" ]]; then
      args+=(-c "$container")
      use_container=1
   fi
   local key="${ns}/${release}"
   local session_token="${_VAULT_SESSION_TOKENS[$key]:-}"
   if [[ -n "$session_token" ]]; then
      local -a pre_dd=() remote_cmd=()
      local seen_dd=0
      while [[ $# -gt 0 ]]; do
         local arg="$1"
         shift
         if (( !seen_dd )) && [[ "$arg" == "--" ]]; then
            seen_dd=1
            continue
         fi
         if (( seen_dd )); then
            remote_cmd+=("$arg")
         else
            pre_dd+=("$arg")
         fi
      done
      if (( !seen_dd )); then
         remote_cmd=("${pre_dd[@]}")
         pre_dd=()
      fi
      local reader='IFS= read -r __VAULT_TOKEN; export VAULT_TOKEN="$__VAULT_TOKEN"; unset __VAULT_TOKEN; exec "$@"'
      if (( want_stdin )); then
         { printf '%s\n' "$session_token"; cat; } | \
            __vault_exec_kubectl --exec-stdin "$use_container" "$ns" "$release" \
               "${args[@]}" "${pre_dd[@]}" -- sh -c "$reader" _ "${remote_cmd[@]}"
      else
         printf '%s\n' "$session_token" | \
            __vault_exec_kubectl --exec-stdin "$use_container" "$ns" "$release" \
               "${args[@]}" "${pre_dd[@]}" -- sh -c "$reader" _ "${remote_cmd[@]}"
      fi
   else
      if (( want_stdin )); then
         __vault_exec_kubectl --exec-stdin "$use_container" "$ns" "$release" "${args[@]}" "$@"
      else
         __vault_exec_kubectl "$use_container" "$ns" "$release" "${args[@]}" "$@"
      fi
   fi
}

# Write KV values through stdin without placing them in a child process argv or environment.
function _vault_kv_put_stream() (
   ns="$1" release="$2" path="$3"
   shift 3
   set +x
   umask 077
   work="$(mktemp -d)" || exit 1
   [[ -n "$work" && -d "$work" ]] || exit 1
   trap 'rm -rf -- "$work"' EXIT
   args=() filter="" i=0
   while (( $# )); do
      [[ $# -ge 2 ]] || exit 1
      printf '%s' "$2" >"$work/v$i" || exit 1
      args+=(--arg "k$i" "$1" --rawfile "v$i" "$work/v$i")
      filter+="${filter:+,}(\$k$i):\$v$i"
      i=$((i + 1))
      shift 2
   done
   (( i )) || exit 1
   jq -nc "${args[@]}" "{$filter}" >"$work/payload.json" || exit $?
   _vault_exec_stream --no-exit --stdin "$ns" "$release" -- vault kv put "$path" - <"$work/payload.json"
)

function _vault_exec() {
  local kflags=()
  while [[ "${1:-}" == "--no-exit" ]]  || \
     [[ "${1:-}" == "--prefer-sudo" ]] || \
     [[ "${1:-}" == "--require-sudo" ]]; do
     kflags+=("$1")
     shift
  done

  local ns="${1:-$VAULT_NS_DEFAULT}" cmd="${2:-sh}" release="${3:-$VAULT_RELEASE_DEFAULT}"
  local pod="${release}-0"
  local container
  container=$(_vault_container_name "$ns" "$release")
  local -a exec_args=("${kflags[@]}" --quiet -n "$ns" exec -i "$pod")
  local use_container=0
  if [[ -n "$container" ]]; then
     exec_args+=(-c "$container")
     use_container=1
  fi

  local key="${ns}/${release}"
  local session_token="${_VAULT_SESSION_TOKENS[$key]:-}"
  if [[ -n "$session_token" ]]; then
     local remote_cmd
     remote_cmd='IFS= read -r __VAULT_TOKEN; export VAULT_TOKEN="$__VAULT_TOKEN"; unset __VAULT_TOKEN; '"$cmd"
     printf '%s\n' "$session_token" | \
        __vault_exec_kubectl --exec-stdin "$use_container" "$ns" "$release" "${exec_args[@]}" -- sh -lc "$remote_cmd"
     return $?
  fi

  __vault_exec_kubectl "$use_container" "$ns" "$release" "${exec_args[@]}" -- sh -lc "$cmd"
}
function _vault_ns_ensure() {
   ns="${1:-$VAULT_NS_DEFAULT}"

   if ! _kubectl --no-exit get ns "$ns" >/dev/null 2>&1 ; then
      _kubectl create ns "$ns"
   fi
}

function _vault_repo_setup() {
   _helm repo add hashicorp https://helm.releases.hashicorp.com >/dev/null 2>&1 || true
   _helm repo update >/dev/null 2>&1
}

function _vault_cache_unseal_keys() {
   local cluster_ns="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-vault}}}"
   local cluster_release="${2:-${VAULT_RELEASE:-${VAULT_RELEASE_DEFAULT:-vault}}}"
   shift 2 || true
   local -a keys=("$@")
   local service="${VAULT_UNSEAL_CACHE_SERVICE:-k3d-manager-vault-unseal}"
   local type="vault-unseal"

   if (( ${#keys[@]} == 0 )); then
      _warn "[vault] no unseal keys provided for caching (${cluster_ns}/${cluster_release})"
      return 1
   fi

   local cluster="${cluster_ns}/${cluster_release}"

   local previous_count
   if previous_count=$(_secret_load_data "$service" "${cluster}:count" "$type" 2>/dev/null); then
      previous_count=${previous_count%$'\r'}
      if [[ "$previous_count" =~ ^[0-9]+$ ]]; then
         local i
         for (( i=1; i<=previous_count; i++ )); do
            _secret_clear_data "$service" "${cluster}:shard${i}" "$type" >/dev/null 2>&1 || true
         done
      fi
      _secret_clear_data "$service" "${cluster}:count" "$type" >/dev/null 2>&1 || true
   fi

   local count=0
   local idx
   for (( idx=0; idx<${#keys[@]}; idx++ )); do
      local shard="${keys[$idx]}"
      shard=${shard%$'\r'}
      if [[ -z "$shard" ]]; then
         _warn "[vault] unseal shard $((idx+1)) is empty; skipping cache entry"
         continue
      fi
      local shard_pos=$((count + 1))
      local shard_key="${cluster}:shard${shard_pos}"
      if ! _secret_store_data "$service" "$shard_key" "$shard" "Vault unseal shard ${shard_pos}" "$type"; then
         _warn "[vault] unable to store unseal shard ${shard_pos} for ${cluster}"
         continue
      fi
      ((count++))
   done

   if (( count == 0 )); then
      _warn "[vault] no unseal shards cached for ${cluster}"
      return 1
   fi

   if ! _secret_store_data "$service" "${cluster}:count" "$count" "Vault unseal shard count" "$type"; then
      _warn "[vault] unable to persist unseal shard count for ${cluster}"
      return 1
   fi

   _info "[vault] cached ${count} unseal shard(s) for cluster ${cluster}"
   return 0
}

function _vault_collect_unseal_shards_from_secret() {
   local cluster_ns="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-vault}}}"
   local secret_json=""

   secret_json=$(_kubectl --no-exit -n "$cluster_ns" get secret vault-unseal -o json 2>/dev/null || true)
   if [[ -z "$secret_json" ]]; then
      return 1
   fi

   local -a shards=()
   while IFS= read -r encoded; do
      [[ -z "$encoded" || "$encoded" == "null" ]] && continue
      local decoded
      decoded=$(printf '%s' "$encoded" | base64 -d 2>/dev/null || true)
      [[ -z "$decoded" ]] && continue
      shards+=("$decoded")
   done < <(printf '%s' "$secret_json" | jq -r '.data | to_entries | sort_by(.key)[] | select(.key|startswith("shard-")) | .value // ""' 2>/dev/null)

    if (( ${#shards[@]} == 0 )); then
      return 1
   fi

   printf '%s\n' "${shards[@]}"
}

function _vault_cache_unseal_from_secret() {
   local cluster_ns="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-vault}}}"
   local cluster_release="${2:-${VAULT_RELEASE:-${VAULT_RELEASE_DEFAULT:-vault}}}"
   local -a shards=()

   if ! mapfile -t shards < <(_vault_collect_unseal_shards_from_secret "$cluster_ns"); then
      _warn "[vault] secret vault-unseal not found in ${cluster_ns}; unable to cache shards"
      return 1
   fi

   if (( ${#shards[@]} == 0 )); then
      _warn "[vault] vault-unseal secret in ${cluster_ns} lacks shard data"
      return 1
   fi

   _vault_cache_unseal_keys "$cluster_ns" "$cluster_release" "${shards[@]}" >/dev/null 2>&1 || true
   return 0
}

# Durable DR copy.  Unlike the normal unseal cache this service is never
# cleared after an unseal.
function vault_dr_shards_save() {
   local ns="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-secrets}}}" release="${2:-${VAULT_RELEASE:-${VAULT_RELEASE_DEFAULT:-vault}}}"
   local -a shards=()
   local cluster="${ns}/${release}" old_count old_shard index differs=0
   mapfile -t shards < <(_vault_collect_unseal_shards_from_secret "$ns") || {
      _warn "[vault] vault-unseal secret not found in ${ns}"; return 1
   }
   (( ${#shards[@]} > 0 )) || { _warn "[vault] vault-unseal has no shards"; return 1; }
   old_count="$(_secret_load_data k3dm-vault-unseal-dr "${cluster}:count" vault-unseal-dr 2>/dev/null || true)"
   if [[ "$old_count" =~ ^[1-9][0-9]*$ && "$old_count" != "${#shards[@]}" ]]; then
      differs=1
   elif [[ "$old_count" =~ ^[1-9][0-9]*$ ]]; then
      for ((index=1; index<=old_count; index++)); do
         old_shard="$(_secret_load_data k3dm-vault-unseal-dr "${cluster}:shard${index}" vault-unseal-dr 2>/dev/null || true)"
         [[ "$old_shard" == "${shards[index-1]}" ]] || differs=1
      done
   fi
   if (( differs == 1 )); then
      if [[ "${K3DM_DR_SHARDS_PRESERVE:-0}" == 1 ]]; then
         _warn "[vault] hub recovery in progress — keeping the existing DR shards for the restore; do not export until the restore finishes"
         return 0
      fi
      _warn "[vault] replacing older DR shards; older exports need the old shards — run make hub-data-export now"
   fi
   _vault_dr_store_shards "$cluster" "${shards[@]}"
}

# A Vault unseal key is base64 or hex; anything else (a CR, a space, a
# pasted quote) is refused before it reaches the Keychain or Vault.
function _vault_dr_shard_valid() {
   [[ "${1:-}" =~ ^[A-Za-z0-9+/]+={0,2}$ ]]
}

function _vault_dr_store_shards() {
   local cluster="$1" service="k3dm-vault-unseal-dr" type="vault-unseal-dr" count=0 shard
   shift
   for shard in "$@"; do
      [[ -n "$shard" ]] || continue
      count=$((count + 1))
      _secret_store_data "$service" "${cluster}:shard${count}" "$shard" "DR Vault unseal shard ${count}" "$type" || return 1
   done
   _secret_store_data "$service" "${cluster}:count" "$count" "DR Vault unseal shard count" "$type"
}

function vault_dr_shards_export() {
   if [[ "${VAULT_DR_SHARDS_TEST_TTY:-0}" == 1 || -t 1 ]]; then
      echo '[vault] refusing to print DR shards to a terminal; pipe the export' >&2
      return 2
   fi
   local cluster="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-secrets}}/${VAULT_RELEASE:-${VAULT_RELEASE_DEFAULT:-vault}}}" service="k3dm-vault-unseal-dr" type="vault-unseal-dr" count shard i
   count="$(_secret_load_data "$service" "${cluster}:count" "$type")" || {
      echo "[vault] no DR shards for ${cluster} in Keychain service ${service}; run make vault-dr-shards-save in Terminal.app" >&2; return 1
   }
   printf '%s\n' "$count"
   for ((i=1; i<=count; i++)); do
      shard="$(_secret_load_data "$service" "${cluster}:shard${i}" "$type")" || {
         echo "[vault] DR shard ${i} of ${count} missing for ${cluster}" >&2; return 1
      }
      _vault_dr_shard_valid "$shard" || {
         echo "[vault] DR shard ${i} of ${count} for ${cluster} is not a base64 or hex unseal key; run make vault-dr-shards-save in Terminal.app" >&2; return 1
      }
      printf '%s\n' "$shard"
   done
}

function vault_dr_shards_import() {
   local cluster="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-secrets}}/${VAULT_RELEASE:-${VAULT_RELEASE_DEFAULT:-vault}}}" count shard i=0
   IFS= read -r count || { echo '[vault] DR shard import: empty input' >&2; return 1; }
   count="${count%$'\r'}"
   [[ "$count" =~ ^[1-9][0-9]*$ ]] || { echo '[vault] DR shard import: first line is not a shard count; pipe the output of make vault-dr-shards-export' >&2; return 1; }
   local -a shards=()
   while IFS= read -r shard && (( i < count )); do
      shard="${shard%$'\r'}"
      _vault_dr_shard_valid "$shard" || {
         echo "[vault] DR shard import: shard $((i + 1)) is not a base64 or hex unseal key; copy the export file unchanged, with no editor or paste" >&2; return 1
      }
      shards+=("$shard")
      i=$((i + 1))
   done
   (( i == count )) || { echo "[vault] DR shard import: expected ${count} shards, got ${i}" >&2; return 1; }
   _vault_dr_store_shards "$cluster" "${shards[@]}"
}

function _vault_parse_sealed_from_status() {
   local status="${1:-}"
   local sealed=""

   # Note: Don't use '// empty' with boolean fields - false is a valid value!
   sealed=$(printf '%s' "$status" | jq -r '.sealed' 2>/dev/null || true)
   if [[ -n "$sealed" ]] && [[ "$sealed" != "null" ]]; then
      printf '%s' "$sealed"
      return 0
   fi

   if printf '%s\n' "$status" | grep -E 'Sealed[[:space:]]+false' >/dev/null; then
      printf 'false'
      return 0
   fi

   if printf '%s\n' "$status" | grep -E 'Sealed[[:space:]]+true' >/dev/null; then
      printf 'true'
      return 0
   fi

   return 1
}

function _vault_is_sealed() {
   local cluster_ns="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-vault}}}"
   local cluster_release="${2:-${VAULT_RELEASE:-${VAULT_RELEASE_DEFAULT:-vault}}}"

   local status_json=""
   status_json=$(_vault_exec --no-exit "$cluster_ns" "vault status -format=json" "$cluster_release" 2>/dev/null || true)

   if [[ -z "$status_json" ]]; then
      # Cannot determine status - return "unknown" via exit code 2
      return 2
   fi

   local sealed=""
   sealed=$(_vault_parse_sealed_from_status "$status_json" 2>/dev/null || true)

   if [[ "$sealed" == "true" ]]; then
      # Vault is sealed
      return 0
   elif [[ "$sealed" == "false" ]]; then
      # Vault is unsealed
      return 1
   else
      # Cannot determine status
      return 2
   fi
}

# _vault_load_cached_shards
# Loads unseal shards from the k3d-manager-vault-unseal keychain service.
# Sets global: _VAULT_CACHED_SHARDS (array) _VAULT_CACHED_COUNT
# Args: $1=service $2=cluster $3=type
function _vault_load_cached_shards() {
   local service="$1" cluster="$2" type="$3"
   _VAULT_CACHED_SHARDS=()
   _VAULT_CACHED_COUNT=0

   local count=""
   count=$(_secret_load_data "$service" "${cluster}:count" "$type" 2>/dev/null || true)
   count=${count%$'\r'}

   local cached_ok=1
   if [[ "$count" =~ ^[0-9]+$ ]] && (( count > 0 )); then
      local idx
      for (( idx=1; idx<=count; idx++ )); do
         local shard=""
         shard=$(_secret_load_data "$service" "${cluster}:shard${idx}" "$type" 2>/dev/null || true)
         shard=${shard%$'\r'}
         if [[ -z "$shard" ]]; then
            cached_ok=0
            break
         fi
         _VAULT_CACHED_SHARDS+=("$shard")
      done
      (( ! cached_ok )) && _VAULT_CACHED_SHARDS=()
   else
      cached_ok=0
   fi
   _VAULT_CACHED_COUNT="${#_VAULT_CACHED_SHARDS[@]}"
}

# _vault_clear_cached_shards
# Clears unseal shards from the keychain service after a successful unseal.
# Args: $1=service $2=cluster $3=type $4=shard_count
function _vault_clear_cached_shards() {
   local service="$1" cluster="$2" type="$3" shard_count="$4"
   _secret_clear_data "$service" "${cluster}:count" "$type" >/dev/null 2>&1 || true
   local j
   for (( j=1; j<=shard_count; j++ )); do
      _secret_clear_data "$service" "${cluster}:shard${j}" "$type" >/dev/null 2>&1 || true
   done
}

function _vault_replay_cached_unseal() {
   _no_trace _vault_replay_cached_unseal_untraced "$@"
}

function _vault_replay_cached_unseal_untraced() {
   local cluster_ns="${1:-${VAULT_NS:-${VAULT_NS_DEFAULT:-vault}}}"
   local cluster_release="${2:-${VAULT_RELEASE:-${VAULT_RELEASE_DEFAULT:-vault}}}"
   local clear_after="${3:-0}"
   case "${clear_after,,}" in
      1|true|yes) clear_after=1 ;;
      *) clear_after=0 ;;
   esac
   local service="${VAULT_UNSEAL_CACHE_SERVICE:-k3d-manager-vault-unseal}"
   local type="vault-unseal"
   local cluster="${cluster_ns}/${cluster_release}"

   _vault_load_cached_shards "$service" "$cluster" "$type"
   local -a shards=("${_VAULT_CACHED_SHARDS[@]}")
   local count="${_VAULT_CACHED_COUNT}"

   (( ${#shards[@]} > 0 )) || {
      _warn "[vault] cached shards unavailable for ${cluster}; attempting vault-unseal secret"
      mapfile -t shards < <(_vault_collect_unseal_shards_from_secret "$cluster_ns") || {
         _warn "[vault] unable to read shards from vault-unseal secret in ${cluster_ns}; manual unseal required"
         return 43
      }
      (( ${#shards[@]} > 0 )) || {
         _warn "[vault] vault-unseal secret lacks shard data; manual unseal required"
         return 43
      }
      _vault_cache_unseal_keys "$cluster_ns" "$cluster_release" "${shards[@]}" >/dev/null 2>&1 || true
      count=${#shards[@]}
   }

   local pod="${cluster_release}-0"
   _kubectl --no-exit -n "$cluster_ns" get pod "$pod" >/dev/null 2>&1 || {
      _warn "[vault] pod ${pod} not found in namespace ${cluster_ns}; skipping auto-unseal"
      return 1
   }

   local status_json=""
   status_json=$(_vault_exec --no-exit "$cluster_ns" "vault status -format=json" "$cluster_release" 2>/dev/null || true)
   [[ -n "$status_json" ]] || {
      _warn "[vault] unable to query status for ${cluster}; skipping auto-unseal"
      return 1
   }

   local sealed=""
   sealed=$(printf '%s' "$status_json" | jq -r '.sealed' 2>/dev/null || true)
   [[ "$sealed" == "false" ]] && {
      _info "[vault] instance ${cluster} already unsealed"
      return 0
   }

   local threshold=""
   threshold=$(printf '%s' "$status_json" | jq -r '.t // empty' 2>/dev/null || true)
   [[ -n "$threshold" ]] && (( count < threshold )) &&       _warn "[vault] only ${count} shard(s) cached, but cluster reports threshold ${threshold}"

   _info "[vault] applying ${count} cached unseal shard(s) to ${cluster}"
   local shard_count=$count

   local shard unsealed=0 invalid_key=0
   for shard in "${shards[@]}"; do
      local unseal_output="" unseal_rc=0
      unseal_output=$(printf '%s\n' "$shard" | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$cluster_ns" "$cluster_release" -- sh -lc 'read -r SHARD; printf "%s" "$SHARD" | vault write -format=json sys/unseal key=-' 2>&1) || unseal_rc=$?
      (( unseal_rc != 0 )) && {
         _warn "[vault] unseal command returned rc=${unseal_rc}; output:"
         printf '%s\n' "$unseal_output" | while IFS= read -r line; do [[ "$line" == *"$shard"* ]] || printf '%s\n' "$line" >&2; done
      }

      [[ "$unseal_output" == *"invalid key"* || "$unseal_output" == *"failed to decrypt keys from storage"* ]] && {
         invalid_key=1
         _warn "[vault] detected stale cached shard for ${cluster}; will regenerate"
      }

      status_json=$(_vault_exec --no-exit "$cluster_ns" "vault status -format=json" "$cluster_release" 2>/dev/null || true)
      sealed=$(_vault_parse_sealed_from_status "$status_json" 2>/dev/null || true)

      [[ "$sealed" == "false" ]] && {
         unsealed=1
         _info "[vault] vault ${cluster} is now unsealed"
         (( clear_after == 1 )) && {
            _vault_clear_cached_shards "$service" "$cluster" "$type" "$shard_count"
            _info "[vault] cleared cached unseal shards for ${cluster}"
         }
         return 0
      }
      sleep 1
   done

   (( unsealed == 0 )) && {
      status_json=$(_vault_exec --no-exit "$cluster_ns" "vault status -format=json" "$cluster_release" 2>/dev/null || true)
      sealed=$(_vault_parse_sealed_from_status "$status_json" 2>/dev/null || true)
   }
   [[ "$sealed" == "false" ]] && {
      _info "[vault] vault ${cluster} is now unsealed"
      (( clear_after == 1 )) && {
         _vault_clear_cached_shards "$service" "$cluster" "$type" "$shard_count"
         _info "[vault] cleared cached unseal shards for ${cluster}"
      }
      return 0
   }

   _warn "[vault] ${cluster} remains sealed after applying cached shards; manual intervention required"
   (( invalid_key )) && return 42
   return 1
}

function _mount_vault_immediate_sc() {
   local sc="${1:-local-path-immediate}"

   if _kubectl --no-exit get sc "$sc" >/dev/null 2>&1 ; then
      local mode=$(_kubectl --no-exit get sc "$sc" -o jsonpath='{.volumeBinding.mode}' 2>/dev/null)
      local prov=$(_kubectl --no-exit get sc "$sc" -o jsonpath='{.provisioner}' 2>/dev/null)
      if [[ "$mode" == "Immediate" ]] && [[ "$prov" == "rancher.io/local-path"  ]]; then
         if ! _kubectl --no-exit get sc local-path-immediate >/dev/null 2>&1; then
            cat <<YAML | _kubectl apply -f -
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: "$sc"
  annotations:
    storageclass.kubernetes.io/is-default-class: "false"
provisioner: rancher.io/local-path
volumeBindingMode: Immediate
reclaimPolicy: Retain
allowVolumeExpansion: true
YAML
         fi
         sc="local-path-immediate"
      fi
   fi
}

function _vault_resolve_data_path() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local default_pvc="data-${release}-0"
   local pvc_name=""
   local deadline=$((SECONDS + 60))

   while (( SECONDS < deadline )); do
      pvc_name=$(_kubectl --no-exit -n "$ns" get pvc "$default_pvc" -o jsonpath='{.metadata.name}' 2>/dev/null || true)
      if [[ -n "$pvc_name" ]]; then
         break
      fi
      pvc_name=$(_kubectl --no-exit -n "$ns" get pvc -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null | grep -E "^data-${release}-[0-9]+$" | head -n1 || true)
      if [[ -n "$pvc_name" ]]; then
         break
      fi
      sleep 2
   done

   if [[ -z "$pvc_name" ]]; then
      return 0
   fi

   local pv_name=""
   pv_name=$(_kubectl --no-exit -n "$ns" get pvc "$pvc_name" -o jsonpath='{.spec.volumeName}' 2>/dev/null || true)
   if [[ -z "$pv_name" ]]; then
      return 0
   fi

   local host_path=""
   host_path=$(_kubectl --no-exit get pv "$pv_name" -o jsonpath='{.spec.local.path}' 2>/dev/null || true)
   if [[ -z "$host_path" ]]; then
      return 0
   fi

   printf '%s' "$host_path"
}

function _vault_ensure_data_path() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local host_path
   host_path=$(_vault_resolve_data_path "$ns" "$release")
   if [[ -z "$host_path" ]]; then
      return 0
   fi

   # local-path PV directories live inside the OrbStack/Docker VM on macOS.
   # Skipping host mkdir avoids permission errors like /var/lib/rancher.
   if _is_mac; then
      return 0
   fi

   if [[ ! -d "$host_path" ]]; then
      _info "[vault] creating data directory: $host_path"
      _run_command --prefer-sudo -- mkdir -p "$host_path"
   fi
}

function _vault_reset_data_path() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local host_path backup_path timestamp
   host_path=$(_vault_resolve_data_path "$ns" "$release")
   if [[ -z "$host_path" ]]; then
      _warn "[vault] unable to determine data path for $ns/$release"
      return 1
   fi

   if [[ ! -d "$host_path" ]]; then
      _warn "[vault] data path is not reachable from this host: $host_path"
      return 1
   fi

   if [[ "$host_path" != *"vault_data-"* ]]; then
      _warn "[vault] refusing to reset unexpected data path: $host_path"
      return 1
   fi

   timestamp=$(date +%s)
   backup_path="${host_path}.backup.${timestamp}"
   _info "[vault] backing up existing data directory to $backup_path"
   if ! _run_command --soft --prefer-sudo -- mv "$host_path" "$backup_path"; then
      _warn "[vault] failed to backup existing data directory"
      return 1
   fi

   if ! _run_command --soft --prefer-sudo -- mkdir -p "$host_path"; then
      _warn "[vault] failed to recreate data directory: $host_path"
      return 1
   fi
   return 0
}

function _vault_restart_pod() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local pod="${release}-0"
   _kubectl --no-exit -n "$ns" delete pod "$pod" --ignore-not-found=true >/dev/null 2>&1 || true
}

function _vault_purge_unseal_cache() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local service="${VAULT_UNSEAL_CACHE_SERVICE:-k3d-manager-vault-unseal}"
   local type="vault-unseal"
   local cluster="${ns}/${release}"
   local count

   count=$(_secret_load_data "$service" "${cluster}:count" "$type" 2>/dev/null || true)
   count=${count%$'\r'}
   if [[ "$count" =~ ^[0-9]+$ ]] && (( count > 0 )); then
      local idx
      for (( idx=1; idx<=count; idx++ )); do
         _secret_clear_data "$service" "${cluster}:shard${idx}" "$type" >/dev/null 2>&1 || true
      done
      _secret_clear_data "$service" "${cluster}:count" "$type" >/dev/null 2>&1 || true
   fi

   _kubectl --no-exit -n "$ns" delete secret vault-unseal >/dev/null 2>&1 || true
   _kubectl --no-exit -n "$ns" delete secret vault-root >/dev/null 2>&1 || true
   unset _VAULT_SESSION_TOKENS["$cluster"]
}

function __vault_plan_emit() {
   local state="$1" desc="$2" detail="${3:-}"
   printf '[%s] %s' "$state" "$desc"
   if [[ -n "$detail" ]]; then
      printf ' — %s' "$detail"
   fi
   printf '\n'
}

function __vault_plan_check_eso_operator() {
   local eso_ns="$1"
   if _kubectl --no-exit -n "$eso_ns" get deploy/external-secrets >/dev/null 2>&1; then
      __vault_plan_emit OK "External Secrets Operator present (${eso_ns})"
   else
      __vault_plan_emit TODO "External Secrets Operator missing" "Would run: deploy_eso --confirm"
   fi
}

function __vault_plan_check_namespace_exists() {
   local ns="$1"
   if _kubectl --no-exit get ns "$ns" >/dev/null 2>&1; then
      __vault_plan_emit OK "Namespace ${ns} exists"
   else
      __vault_plan_emit TODO "Namespace ${ns} missing" "Would run: kubectl create namespace ${ns}"
   fi
}

function __vault_plan_check_release_state() {
   local ns="$1" release="$2" chart_version="$3"
   if _helm --no-exit -n "$ns" status "$release" >/dev/null 2>&1; then
      __vault_plan_emit OK "Helm release ${release} installed"
      return 0
   fi
   __vault_plan_emit TODO "Helm release ${release} not found" "Would run: helm upgrade --install ${release} hashicorp/vault --version ${chart_version}"
   return 1
}

function __vault_plan_fetch_status_flags() {
   local ns="$1" release="$2"
   local status_json initialized="false" sealed="true"
   status_json=$(_vault_exec --no-exit "$ns" "vault status -format=json" "$release" 2>/dev/null || true)
   if [[ -n "$status_json" ]]; then
      initialized=$(printf '%s' "$status_json" | jq -r 'if .initialized == true then "true" elif .initialized == false then "false" else empty end' 2>/dev/null || printf '')
      sealed=$(printf '%s' "$status_json" | jq -r 'if .sealed == true then "true" elif .sealed == false then "false" else empty end' 2>/dev/null || printf '')
      [[ -z "$initialized" ]] && initialized="false"
      [[ -z "$sealed" ]] && sealed="true"
   fi
   printf '%s %s\n' "$initialized" "$sealed"
}

function __vault_plan_check_downstream() {
   local ns="$1" release="$2"
   if _vault_policy_exists "$ns" "$release" "eso-reader"; then
      __vault_plan_emit OK "ESO Kubernetes auth policies present"
   else
      __vault_plan_emit TODO "ESO policies missing" "Would run: _enable_kv2_k8s_auth"
   fi

   local mount_trim="${LDAP_VAULT_KV_MOUNT:-secret}"
   local secret_trim="${LDAP_JENKINS_SERVICE_ACCOUNT_VAULT_PATH:-ldap/service-accounts/jenkins-admin}"
   mount_trim="${mount_trim%/}"
   secret_trim="${secret_trim#/}"
   secret_trim="${secret_trim%/}"
   local full_path="${mount_trim}/${secret_trim}"
   if _vault_exec --no-exit "$ns" "vault kv get -format=json -- '${full_path}'" "$release" >/dev/null 2>&1; then
      __vault_plan_emit OK "LDAP service account secret (${full_path}) present"
   else
      __vault_plan_emit TODO "LDAP service account secret missing" "Would run: _vault_seed_ldap_service_accounts"
   fi

   if _is_vault_pki_mounted "$ns" "$release" "${VAULT_PKI_PATH:-pki}"; then
      __vault_plan_emit OK "PKI mount ${VAULT_PKI_PATH:-pki} present"
   else
      __vault_plan_emit TODO "PKI mount ${VAULT_PKI_PATH:-pki} missing" "Would run: _vault_setup_pki"
   fi
}

function _vault_plan_report() {
   local ns="${1:-$VAULT_NS_DEFAULT}"
   local release="${2:-$VAULT_RELEASE_DEFAULT}"
   local chart_version="${3:-$VAULT_CHART_VERSION}"
   local eso_ns="${ESO_NAMESPACE:-secrets}"
   printf '[vault] plan for %s/%s\n' "$ns" "$release"

   __vault_plan_check_eso_operator "$eso_ns"
   __vault_plan_check_namespace_exists "$ns"

   local release_ready=0
   if __vault_plan_check_release_state "$ns" "$release" "$chart_version"; then
      release_ready=1
   fi

   local initialized="false" sealed="true"
   if (( release_ready )); then
      read -r initialized sealed <<< "$(__vault_plan_fetch_status_flags "$ns" "$release")"
   fi

   if [[ "$initialized" == "true" && "$sealed" == "false" ]]; then
      __vault_plan_emit OK "Vault initialized and unsealed"
      __vault_plan_check_downstream "$ns" "$release"
   elif [[ "$initialized" == "true" ]]; then
      __vault_plan_emit TODO "Vault sealed" "Would run: deploy_vault --re-unseal"
      __vault_plan_emit WARN "Skipping downstream checks until Vault is unsealed"
   else
      __vault_plan_emit TODO "Vault not initialized" "Would run: deploy_vault"
      __vault_plan_emit WARN "Skipping downstream checks until Vault is initialized"
   fi

   printf '\n'
}

function _deploy_vault_ha() {
   local ns="${1:-$VAULT_NS_DEFAULT}"
   local release="${2:-$VAULT_RELEASE_DEFAULT}"
   local chart_version="${3:-$VAULT_CHART_VERSION}"
   local f="$(mktemp -t vault-ha-vaules.XXXXXX.yaml)"
   trap '$(_cleanup_trap_command "$f")' EXIT TERM

   sc="${VAULT_SC:-local-path}"
   cat >"$f" <<YAML
server:
  ha:
    enabled: true
    replicas: 1
    raft:
      enabled: true
  dataStorage:
    enabled: true
    size: 1Gi
    storageClass: "${sc}"
injector:
  enabled: false
csi:
  enabled: false
YAML
   _mount_vault_immediate_sc "$sc"
   local -a args=(upgrade --install "$release" hashicorp/vault -n "$ns" -f "$f")
   [[ -n "$chart_version" ]] && args+=("--version" "$chart_version")
   _helm "${args[@]}"

   _vault_ensure_data_path "$ns" "$release"
   _cleanup_on_success "$f"
   trap - EXIT TERM
}

# _vault_parse_deploy_opts
# Parses deploy_vault CLI args. Sets globals:
#   _VAULT_DEPLOY_NS _VAULT_DEPLOY_RELEASE _VAULT_DEPLOY_VERSION
#   _VAULT_DEPLOY_RE_UNSEAL _VAULT_DEPLOY_PLAN_MODE
# Args: all original "$@" from deploy_vault (pass after the -h|--help and CLUSTER_ROLE guards)
function _vault_parse_deploy_opts() {
   _VAULT_DEPLOY_NS="${VAULT_NS:-$VAULT_NS_DEFAULT}"
   _VAULT_DEPLOY_RELEASE="$VAULT_RELEASE_DEFAULT"
   _VAULT_DEPLOY_VERSION="$VAULT_CHART_VERSION"
   _VAULT_DEPLOY_RE_UNSEAL=0
   _VAULT_DEPLOY_PLAN_MODE=0

   local ns_set=0 release_set=0 version_set=0
   local -a positional=()

   while [[ $# -gt 0 ]]; do
      case "$1" in
         --namespace)
            [[ -z "${2:-}" ]] && _err "[vault] --namespace flag requires an argument"
            _VAULT_DEPLOY_NS="$2"; ns_set=1; shift 2; continue ;;
         --namespace=*)
            _VAULT_DEPLOY_NS="${1#*=}"
            [[ -z "$_VAULT_DEPLOY_NS" ]] && _err "[vault] --namespace flag requires a non-empty argument"
            ns_set=1; shift; continue ;;
         --release)
            [[ -z "${2:-}" ]] && _err "[vault] --release flag requires an argument"
            _VAULT_DEPLOY_RELEASE="$2"; release_set=1; shift 2; continue ;;
         --release=*)
            _VAULT_DEPLOY_RELEASE="${1#*=}"
            [[ -z "$_VAULT_DEPLOY_RELEASE" ]] && _err "[vault] --release flag requires a non-empty argument"
            release_set=1; shift; continue ;;
         --chart-version)
            [[ -z "${2:-}" ]] && _err "[vault] --chart-version flag requires an argument"
            _VAULT_DEPLOY_VERSION="$2"; version_set=1; shift 2; continue ;;
         --chart-version=*)
            _VAULT_DEPLOY_VERSION="${1#*=}"
            [[ -z "$_VAULT_DEPLOY_VERSION" ]] && _err "[vault] --chart-version flag requires a non-empty argument"
            version_set=1; shift; continue ;;
         --plan)  _VAULT_DEPLOY_PLAN_MODE=1; shift; continue ;;
         --re-unseal)  _VAULT_DEPLOY_RE_UNSEAL=1; shift; continue ;;
         --re-unseal=*)
            case "${1#*=}" in
               1|true|yes|TRUE|YES) _VAULT_DEPLOY_RE_UNSEAL=1 ;;
               0|false|no|FALSE|NO|"") _VAULT_DEPLOY_RE_UNSEAL=0 ;;
               *) _err "[vault] --re-unseal expects yes/no" ;;
            esac
            shift; continue ;;
         --) shift; while [[ $# -gt 0 ]]; do positional+=("$1"); shift; done; break ;;
         -*) _err "[vault] unknown option: $1" ;;
         *) positional+=("$1"); shift; continue ;;
      esac
   done

   local mode="" idx=0
   local positional_count="${#positional[@]}"
   if (( positional_count > 0 )); then
      case "${positional[0]}" in
         ha) mode="ha"; idx=1 ;;
         dev) _err "[vault] dev mode is no longer supported; Vault deploys in HA by default" ;;
      esac
   fi

   for (( ; idx < positional_count; idx++ )); do
      local value="${positional[idx]}"
      (( ns_set == 0 )) && { _VAULT_DEPLOY_NS="$value"; ns_set=1; continue; }
      (( release_set == 0 )) && { _VAULT_DEPLOY_RELEASE="$value"; release_set=1; continue; }
      (( version_set == 0 )) && { _VAULT_DEPLOY_VERSION="$value"; version_set=1; continue; }
      _err "[vault] too many positional arguments"
   done

   _VAULT_DEPLOY_MODE="$mode"
}

# _vault_source_optional_vars
# Sources the optional Vault vars file if present, warns otherwise.
function _vault_source_optional_vars() {
   VAULT_VARS="$SCRIPT_DIR/etc/vault/vars.sh"
   [[ -f "$VAULT_VARS" ]] || { _warn "[vault] missing optional config file: $VAULT_VARS"; return 0; }
   # shellcheck disable=SC1090
   source "$VAULT_VARS"
}

# vault_install_unseal_watchdog [ns] [context]
# Renders + applies the in-cluster auto-unseal watchdog CronJob (Tier 3 P2a).
# Idempotent; safe to apply before a Vault exists (optional secret mount + early exit).
function vault_install_unseal_watchdog() {
   local ns="${1:-${VAULT_NS:-$VAULT_NS_DEFAULT}}"
   local app_context="${2:-}"
   _vault_source_optional_vars
   local template="$SCRIPT_DIR/etc/vault/unseal-watchdog.yaml.tmpl"
   [[ -f "$template" ]] || _err "[vault] missing template: $template"
   local rendered
   rendered="$(mktemp -t vault-unseal-watchdog.XXXXXX.yaml)"
   trap '$(_cleanup_trap_command "$rendered")' EXIT TERM
   local _live_vault_image
   if [[ -n "$app_context" ]]; then
      _live_vault_image="$(kubectl --context "$app_context" -n "$ns" get statefulset "${VAULT_RELEASE:-$VAULT_RELEASE_DEFAULT}" -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)"
   else
      _live_vault_image="$(_kubectl -n "$ns" get statefulset "${VAULT_RELEASE:-$VAULT_RELEASE_DEFAULT}" -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)"
   fi
   command -v envsubst >/dev/null 2>&1 || _err "[vault] envsubst not found on PATH (brew install gettext); not applying the unseal watchdog"
   VAULT_NS="$ns" \
   VAULT_UNSEAL_IMAGE="${VAULT_UNSEAL_IMAGE:-${_live_vault_image:-hashicorp/vault:1.18.3}}" \
   VAULT_ENDPOINT="${VAULT_ENDPOINT:-http://vault.${ns}.svc:8200}" \
   envsubst '$VAULT_NS $VAULT_UNSEAL_IMAGE $VAULT_ENDPOINT' < "$template" > "$rendered"
   if [[ -n "$app_context" ]]; then
      kubectl apply --context "$app_context" -f "$rendered" \
         || _err "[vault] failed to apply unseal watchdog to context '$app_context'"
   else
      _kubectl apply -f "$rendered" \
         || _err "[vault] failed to apply unseal watchdog"
   fi
   _cleanup_on_success "$rendered"
   trap - EXIT TERM
}

function deploy_vault() {
   if [[ "$1" == "-h" || "$1" == "--help" ]]; then
      cat <<EOF
Usage: deploy_vault [options]
       deploy_vault --re-unseal [options]

Options:
  --namespace <ns>       Vault namespace (default: ${VAULT_NS_DEFAULT})
  --release <name>       Helm release name (default: ${VAULT_RELEASE_DEFAULT})
  --chart-version <ver>  Vault chart version (default: ${VAULT_CHART_VERSION})
  --re-unseal            Replay cached unseal shards and exit
  --plan                 Inspect current state and display the planned actions
  -h, --help             Show this message
EOF
      return 0
   fi

   if [[ "${CLUSTER_ROLE:-infra}" == "app" && "${HUB_VAULT_INCLUSTER:-0}" != "1" ]]; then
      _info "[vault] CLUSTER_ROLE=app — skipping deploy_vault"
      return 0
   fi

   _vault_source_optional_vars

   _vault_parse_deploy_opts "$@"
   local ns="$_VAULT_DEPLOY_NS"
   local release="$_VAULT_DEPLOY_RELEASE"
   local version="$_VAULT_DEPLOY_VERSION"
   local re_unseal="$_VAULT_DEPLOY_RE_UNSEAL"
   local plan_mode="$_VAULT_DEPLOY_PLAN_MODE"
   local mode="$_VAULT_DEPLOY_MODE"

   if (( plan_mode )) && _dry_run_active; then
      _err "[vault] --plan cannot be combined with --dry-run"
   fi

   if (( plan_mode )); then
      if (( re_unseal )); then
         _err "[vault] --plan cannot be combined with --re-unseal"
      fi
      _vault_plan_report "$ns" "$release" "$version"
      return 0
   fi

   if (( re_unseal )) && [[ -z "$mode" ]]; then
      _vault_replay_cached_unseal "$ns" "$release"
      return $?
   fi

   if [[ "$mode" == "ha" ]]; then
      _warn "[vault] positional 'ha' is deprecated; deploy_vault always provisions HA"
   fi

   deploy_eso
   _vault_ns_ensure "$ns"
   _vault_repo_setup
   _deploy_vault_ha "$ns" "$release" "$version"
   _vault_bootstrap_ha "$ns" "$release"
   _enable_kv2_k8s_auth "$ns" "$release"
   _vault_seed_ldap_service_accounts "$ns" "$release"
   _vault_setup_pki "$ns" "$release"
   vault_install_unseal_watchdog "$ns" || _warn "[vault] unseal watchdog install reported a problem — auto-unseal after restart may be unavailable"

   if (( re_unseal )); then
      _vault_replay_cached_unseal "$ns" "$release"
      return $?
   fi

   return 0
}

# Mirror the canonical app-cluster secrets from the laptop (source-of-truth) Vault into the
# in-cluster Vault of an app context, backing each up to the keyring and a native k8s Secret.
# Operator-dispatched only (no auto-caller). Gates the HUB_VAULT_PROFILE default flip.
# Usage: vault_seed_hub_into_context <app-kube-context>
function _vault_seed_hub_copy_key() {
  local _key="$1" _json=""
  _json=$(curl -sf --config "${_src_hdr}" \
    "http://localhost:${_src_port}/v1/secret/data/${_key}" | jq -c '.data.data // empty' 2>/dev/null || true)
  if [[ -z "${_json}" ]] && declare -f _secret_load_data >/dev/null 2>&1; then
    _json=$(_secret_load_data "${SEED_KEYCHAIN_SERVICE:-k3d-manager-app-cluster-secrets}" "${_key}" 2>/dev/null || true)
  fi
  if [[ -z "${_json}" ]]; then
    _warn "[vault] canonical secret '${_key}' absent in source Vault and keyring — skipping"
    _missing=$((_missing + 1))
    return 2
  fi
  if ! printf '{"data":%s}' "${_json}" | curl -sf -X POST --config "${_dst_hdr}" -H "Content-Type: application/json" \
    --data-binary @- "http://localhost:${_dst_port}/v1/secret/data/${_key}" >/dev/null; then
    _err "[vault] failed writing '${_key}' to target Vault on ${_app_ctx}"
    return 1
  fi
  if declare -f _secret_store_data >/dev/null 2>&1; then
    _secret_store_data "${SEED_KEYCHAIN_SERVICE:-k3d-manager-app-cluster-secrets}" "${_key}" "${_json}" >/dev/null 2>&1 \
      || _warn "[vault] keyring backup failed for '${_key}' (continuing)"
  fi
  local _entry
  _entry=$(printf '%s' "${_json}" | _k8s_secret_entry "${_key//\//__}") || return 1
  _k8s_data+="${_entry}"$'\n'
}

function vault_seed_hub_into_context() {
  local _app_ctx="${1:-}"
  if [[ -z "${_app_ctx}" ]]; then
    _err "[vault] vault_seed_hub_into_context requires an app cluster kube-context"
    return 1
  fi
  if ! _kubectl config get-contexts -o name 2>/dev/null | grep -x "${_app_ctx}" >/dev/null; then
    _err "[vault] kube-context '${_app_ctx}' not found in kubeconfig"
    return 1
  fi

  local _hub_ctx="k3d-k3d-cluster"
  local _vault_ns="${VAULT_NS:-secrets}"

  # Source (laptop) root token — source of truth.
  local _src_token
  _src_token=$(_kubectl get secret vault-root -n "${_vault_ns}" --context "${_hub_ctx}" \
    -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode 2>/dev/null \
    || _kubectl get secret vault-root -n "${_vault_ns}" --context "${_hub_ctx}" \
    -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -D 2>/dev/null || true)
  if [[ -z "${_src_token}" ]]; then
    _err "[vault] could not read source vault-root token from ${_hub_ctx}/${_vault_ns}"
    return 1
  fi

  # Target (in-cluster) root token — provisioned by vault_deploy_hub_into_context (P2b).
  local _dst_token
  _dst_token=$(_kubectl get secret vault-root -n "${_vault_ns}" --context "${_app_ctx}" \
    -o jsonpath='{.data.root_token}' 2>/dev/null | base64 --decode 2>/dev/null \
    || _kubectl get secret vault-root -n "${_vault_ns}" --context "${_app_ctx}" \
    -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -D 2>/dev/null || true)
  if [[ -z "${_dst_token}" ]]; then
    _err "[vault] could not read target vault-root token from ${_app_ctx}/${_vault_ns} — run vault_deploy_hub_into_context first"
    return 1
  fi

  # Token headers via curl --config files (mode 600) so the Vault tokens never appear in argv/ps.
  local _src_hdr _dst_hdr
  _src_hdr=$(mktemp) || { _err "[vault] could not create temp header file"; return 1; }
  _dst_hdr=$(mktemp) || { rm -f "${_src_hdr}" 2>/dev/null || true; _err "[vault] could not create temp header file"; return 1; }
  chmod 600 "${_src_hdr}" "${_dst_hdr}"
  printf 'header = "X-Vault-Token: %s"\n' "${_src_token}" > "${_src_hdr}"
  printf 'header = "X-Vault-Token: %s"\n' "${_dst_token}" > "${_dst_hdr}"

  # Local port-forwards to both Vaults (distinct local ports). SC2064-safe trap (single quotes).
  local _src_port=18250 _dst_port=18251
  local _src_pf_pid="" _dst_pf_pid=""
  _kubectl port-forward -n "${_vault_ns}" --context "${_hub_ctx}" svc/vault "${_src_port}:8200" >/dev/null 2>&1 &
  _src_pf_pid=$!
  _kubectl port-forward -n "${_vault_ns}" --context "${_app_ctx}" svc/vault "${_dst_port}:8200" >/dev/null 2>&1 &
  _dst_pf_pid=$!
  # shellcheck disable=SC2064
  trap '[[ -n "'"${_src_pf_pid}"'" ]] && kill "'"${_src_pf_pid}"'" >/dev/null 2>&1 || true; [[ -n "'"${_dst_pf_pid}"'" ]] && kill "'"${_dst_pf_pid}"'" >/dev/null 2>&1 || true; rm -f "'"${_src_hdr}"'" "'"${_dst_hdr}"'" 2>/dev/null || true' RETURN
  sleep 3

  local _keys=(
    redis/cart redis/orders-cache
    postgres/orders postgres/products postgres/payment
    payment/encryption payment/stripe payment/paypal
    rabbitmq/default minio/credentials
    ldap/admin keycloak/admin keycloak/clients
    github/pat
  )

  local _k8s_data=""
  local _key _key_rc _json _missing=0
  for _key in "${_keys[@]}"; do
    if _vault_seed_hub_copy_key "${_key}"; then :
    else
      _key_rc=$?
      if [[ "${_key_rc}" != 2 ]]; then return 1; fi
    fi
  done

  # native in-cluster disaster-recovery copy
  _kubectl create namespace "${SEED_K8S_BACKUP_NS:-secrets}" --context "${_app_ctx}" \
    --dry-run=client -o yaml | _kubectl apply --context "${_app_ctx}" -f - >/dev/null 2>&1 || true
  if [[ -n "${_k8s_data}" ]]; then
    local _manifest
    _manifest=$(printf '%s' "${_k8s_data}" | _k8s_secret_manifest "${SEED_K8S_BACKUP_NAME:-vault-seed-backup}" "${SEED_K8S_BACKUP_NS:-secrets}") || return 1
    printf '%s' "${_manifest}" | _kubectl apply --context "${_app_ctx}" -f - >/dev/null || return 1
  fi

  if (( _missing > 0 )); then
    _warn "[vault] seeded in-cluster Vault on ${_app_ctx} with ${_missing} canonical key(s) missing"
  else
    _info "[vault] seeded in-cluster Vault + keyring + k8s backup on ${_app_ctx} (all 13 canonical keys)"
  fi
  return 0
}

# Pure: given the active profile, echo the fallback profile (the other one).
function _vault_hub_fallback_profile() {
  case "${1:-laptop}" in
    hostinger) printf 'laptop\n' ;;
    *)         printf 'hostinger\n' ;;
  esac
}

# Pure: 0 if the Vault /sys/health HTTP status means "reachable" (mirror _is_vault_health).
function _vault_health_status_ok() {
  case "${1:-}" in
    200|429|472|473) return 0 ;;
    *)               return 1 ;;
  esac
}

# Probe the active hub Vault via a short-lived port-forward + curl /sys/health.
# laptop ⇒ probe k3d-k3d-cluster; hostinger ⇒ probe the app context.
# Returns 0 healthy, 1 unreachable. SC2064-safe RETURN trap (single-quoted, pre-expanded).
function _vault_probe_hub_endpoint() {
  local _profile="${1:-laptop}" _app_ctx="${2:-}"
  local _vault_ns="${VAULT_NS:-secrets}"
  local _probe_ctx
  case "${_profile}" in
    hostinger) _probe_ctx="${_app_ctx}" ;;
    *)         _probe_ctx="k3d-k3d-cluster" ;;
  esac
  if [[ -z "${_probe_ctx}" ]]; then
    _err "[vault] _vault_probe_hub_endpoint: hostinger profile requires an app kube-context"
    return 1
  fi
  if ! _kubectl config get-contexts -o name 2>/dev/null | grep -x "${_probe_ctx}" >/dev/null; then
    return 1
  fi
  local _port=18260 _pid="" _code
  _kubectl port-forward -n "${_vault_ns}" --context "${_probe_ctx}" svc/vault "${_port}:8200" >/dev/null 2>&1 &
  _pid=$!
  # shellcheck disable=SC2064
  trap '[[ -n "'"${_pid}"'" ]] && kill "'"${_pid}"'" >/dev/null 2>&1 || true' RETURN
  sleep 3
  _code=$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:${_port}/v1/sys/health" 2>/dev/null || true)
  _vault_health_status_ok "${_code}"
}

# Assisted failover: probe the active hub Vault; on sustained unreachability flip
# HUB_VAULT_PROFILE to the fallback (persisted), re-seed in-cluster when flipping to
# hostinger, then re-run the Hostinger reconcile so the CSS repoints and ESO re-syncs.
# Operator-dispatched only (no auto-caller). Drives the HUB_VAULT_PROFILE flip.
# Usage: vault_failover_hub_into_context <app-kube-context> [--probe-only]
function vault_failover_hub_into_context() {
  local _app_ctx="" _probe_only=0 _arg
  for _arg in "$@"; do
    case "${_arg}" in
      --probe-only) _probe_only=1 ;;
      -*) _err "[vault] vault_failover_hub_into_context: unknown flag '${_arg}'"; return 1 ;;
      *) [[ -z "${_app_ctx}" ]] && _app_ctx="${_arg}" ;;
    esac
  done
  if [[ -z "${_app_ctx}" ]]; then
    _err "[vault] vault_failover_hub_into_context requires an app cluster kube-context"
    return 1
  fi
  if ! _kubectl config get-contexts -o name 2>/dev/null | grep -x "${_app_ctx}" >/dev/null; then
    _err "[vault] kube-context '${_app_ctx}' not found in kubeconfig"
    return 1
  fi

  # shellcheck disable=SC1091
  [[ -r "${SCRIPT_DIR}/etc/vault/vars.sh" ]] && APP_CONTEXT="${_app_ctx}" source "${SCRIPT_DIR}/etc/vault/vars.sh"

  local _active="${HUB_VAULT_PROFILE:-laptop}"
  local _threshold="${HUB_VAULT_FAILOVER_THRESHOLD:-3}"
  local _interval="${HUB_VAULT_FAILOVER_INTERVAL:-10}"

  local _attempt _healthy=0
  for ((_attempt = 1; _attempt <= _threshold; _attempt++)); do
    if _vault_probe_hub_endpoint "${_active}" "${_app_ctx}"; then
      _healthy=1
      break
    fi
    _warn "[vault] hub Vault probe ${_attempt}/${_threshold} failed (profile=${_active})"
    (( _attempt < _threshold )) && sleep "${_interval}"
  done

  if (( _healthy )); then
    _info "[vault] hub Vault healthy (profile=${_active}); no failover needed"
    return 0
  fi
  if (( _probe_only )); then
    _warn "[vault] hub Vault unreachable (profile=${_active}); --probe-only set, not flipping"
    return 1
  fi

  local _fallback
  _fallback="$(_vault_hub_fallback_profile "${_active}")"
  _warn "[vault] hub Vault unreachable after ${_threshold} probes — failing over ${_active} -> ${_fallback}"

  local _state_file="${HUB_VAULT_PROFILE_STATE_FILE:-${K3DM_STATE_DIR:-${HOME}/.local/share/k3d-manager}/hub-vault-profile}"
  if [[ "${_fallback}" == "hostinger" ]]; then
    _info "[vault] re-seeding in-cluster Vault on ${_app_ctx} before repointing CSS"
    ( vault_seed_hub_into_context "${_app_ctx}" ) \
      || _warn "[vault] re-seed reported issues — relying on existing in-cluster data / DR backup; continuing"
  fi

  unset HUB_VAULT_CSS_SERVER HUB_VAULT_USE_BRIDGE HUB_VAULT_CSS_AUTH
  export HUB_VAULT_PROFILE="${_fallback}"
  # shellcheck disable=SC1091
  [[ -r "${SCRIPT_DIR}/etc/vault/vars.sh" ]] && APP_CONTEXT="${_app_ctx}" source "${SCRIPT_DIR}/etc/vault/vars.sh"

  if declare -f _hostinger_reconcile_vault_cluster_store >/dev/null 2>&1; then
    _info "[vault] re-running Hostinger reconcile to repoint CSS (profile=${_fallback})"
    _hostinger_reconcile_vault_cluster_store \
      || { _err "[vault] reconcile failed after failover to ${_fallback}"; return 1; }
    if [[ "${_HOSTINGER_STORE_SKIPPED:-0}" == 1 ]]; then
      _err "[vault] failover to ${_fallback} switched nothing because External Secrets is absent; saved profile remains ${_active}"
      return 1
    fi
  else
    _err "[vault] _hostinger_reconcile_vault_cluster_store not loaded — CSS was not repointed; profile remains ${_active}"
    return 1
  fi

  mkdir -p "$(dirname "${_state_file}")" 2>/dev/null || { _err "[vault] failed to prepare failover profile directory"; return 1; }
  printf '%s\n' "${_fallback}" > "${_state_file}" \
    || { _err "[vault] failed to persist failover profile to ${_state_file}"; return 1; }

  _info "[vault] failover complete: HUB_VAULT_PROFILE=${_fallback} (persisted to ${_state_file})"
  return 0
}

# Install the periodic failover watchdog LaunchAgent (control-plane laptop, macOS).
# Idempotent: re-render + bootout/bootstrap. Operator-dispatched.
# Usage: vault_install_failover_watchdog [<app-kube-context>]
function vault_install_failover_watchdog() {
  local _app_ctx="${1:-${HUB_VAULT_FAILOVER_APP_CONTEXT:-ubuntu-hostinger}}"
  local _label="com.k3d-manager.vault-failover"
  local _tmpl="${SCRIPT_DIR}/etc/launchd/${_label}.plist.tmpl"
  local _dst="${HOME}/Library/LaunchAgents/${_label}.plist"
  local _repo_root
  _repo_root="$(cd "${SCRIPT_DIR}/.." && pwd)"
  [[ -f "${_tmpl}" ]] || { _err "[vault] missing template: ${_tmpl}"; return 1; }
  sed \
    -e "s|{{K3DM_REPO_ROOT}}|${_repo_root}|g" \
    -e "s|{{HOME}}|${HOME}|g" \
    -e "s|{{HUB_VAULT_FAILOVER_APP_CONTEXT}}|${_app_ctx}|g" \
    "${_tmpl}" > "${_dst}" \
    || { _err "[vault] failed to render ${_dst}"; return 1; }
  if [[ "${K3DM_AGENT_LOAD:-1}" != 0 ]]; then
    launchctl bootout "gui/$(id -u)/${_label}" >/dev/null 2>&1 || true
    launchctl bootstrap "gui/$(id -u)" "${_dst}" \
      || { _err "[vault] failed to bootstrap ${_label}"; return 1; }
  fi
  _info "[vault] failover watchdog installed (${_label}); probes ${_app_ctx} every 300s"
}

function vault_deploy_hub_into_context() {
   local app_context="${1:-}"
   [[ -n "${app_context}" ]] || _err "[vault] vault_deploy_hub_into_context requires an app cluster kube-context"
   shift || true
   kubectl config get-contexts "${app_context}" >/dev/null 2>&1 \
      || _err "[vault] kube-context '${app_context}' not found in kubeconfig"

   local prev_ctx
   prev_ctx="$(kubectl config current-context 2>/dev/null || true)"
   _VAULT_DEPLOY_PREV_CTX="${prev_ctx}"
   trap '[[ -n "${_VAULT_DEPLOY_PREV_CTX:-}" ]] && kubectl config use-context "${_VAULT_DEPLOY_PREV_CTX}" >/dev/null 2>&1 || true' EXIT TERM

   kubectl config use-context "${app_context}" >/dev/null 2>&1 \
      || _err "[vault] failed to switch to kube-context '${app_context}'"
   _info "[vault] deploying hub Vault into '${app_context}' (in-cluster relocation)"

   local rc=0
   HUB_VAULT_INCLUSTER=1 CLUSTER_ROLE=infra deploy_vault "$@" || rc=$?

   if [[ -n "${prev_ctx}" ]] && kubectl config get-contexts "${prev_ctx}" >/dev/null 2>&1; then
      kubectl config use-context "${prev_ctx}" >/dev/null 2>&1 || true
   fi
   trap - EXIT TERM
   unset _VAULT_DEPLOY_PREV_CTX
   return "${rc}"
}

function _vault_wait_ready() {
   ns="${1:-$VAULT_NS_DEFAULT}"
   release="${2:-$VAULT_RELEASE_DEFAULT}"
   # StatefulSet name is <release>-server per chart
   _kubectl --no-exit -n "$ns" rollout status statefulset/"$release"-server --timeout=180s || true

   _kubectl -n "$ns" wait --for=condition=ready pod \
   -l "app.kubernetes.io/name=vault,app.kubernetes.io/instance=$release" \
   --timeout=180s
}

function _is_vault_deployed() {
   local ns="${1:?}" release="${2:?}"
   _helm --no-exit -n "$ns" status "$release" >/dev/null 2>&1
}

# _vault_reinit_from_reset
# Purges unseal cache, resets data path, restarts pod, re-initializes Vault.
# Returns 0 (and warns) unless K3DM_VAULT_ALLOW_REINIT is exactly 1.
# Args: $1=message
function _vault_reinit_refused() {
   [[ "${K3DM_VAULT_ALLOW_REINIT:-}" == "1" ]] && return 1
   _warn "$1"
   return 0
}

# Args: $1=ns $2=release
function _vault_reinit_from_reset() {
   local ns="$1" release="$2"
   if ! _vault_reset_data_path "$ns" "$release"; then
      _warn "[vault] failed to reset data directory; manual intervention required"
      return 1
   fi
   _vault_purge_unseal_cache "$ns" "$release"
   _vault_restart_pod "$ns" "$release"
   local jsonfile=""
   jsonfile=$(_vault_operator_init "$ns" "$release")
   if [[ -z "$jsonfile" || ! -f "$jsonfile" ]]; then
      _cleanup_on_success "$jsonfile"
      _err "[vault] operator init did not produce artifacts"
   fi
   trap '$(_cleanup_trap_command "$jsonfile")' EXIT TERM
   _vault_process_init_artifacts "$ns" "$release" "$jsonfile"
   trap - EXIT TERM
   _vault_clear_init_json "$jsonfile"
   _info "[vault] vault data directory reset and cluster re-initialized"
}

function _vault_bootstrap_ha() {
  local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
  if _dry_run_active; then
     _info "[vault] dry-run requested; skipping bootstrap phase for ${ns}/${release}"
     return 0
  fi
  _info "[vault] bootstrap sequence starting for ${ns}/${release}"
  _is_vault_deployed "$ns" "$release" || _err "[vault] not deployed in ns=$ns release=$release" >&2

  local status_output sealed_state init_state
  status_output=$(_vault_exec --no-exit "$ns" "vault status -format=json 2>/dev/null || vault status 2>&1 || true" "$release")
  sealed_state=$(_vault_parse_sealed_from_status "$status_output" 2>/dev/null || true)
  init_state=$(printf '%s' "$status_output" | jq -r '.initialized // empty' 2>/dev/null || true)

  local root_secret_present=0
  _kubectl --no-exit -n "$ns" get secret vault-root >/dev/null 2>&1 && root_secret_present=1

  if [[ "${init_state,,}" == "true" ]]; then
     if [[ "${sealed_state,,}" == "true" ]]; then
        _vault_cache_unseal_from_secret "$ns" "$release" >/dev/null 2>&1 || true
        local replay_rc
        _vault_replay_cached_unseal "$ns" "$release" 1
        replay_rc=$?
        _info "[vault] cached unseal replay exit=${replay_rc}"
        if (( replay_rc == 0 )); then
           _vault_login "$ns" "$release"
           _info "[vault] already initialized; applied cached unseal shards"
           return 0
        fi
        if (( replay_rc == 42 )); then
           _vault_reinit_refused "[vault] Vault is initialized and sealed; cached unseal shards were rejected (42). Nothing was changed. Recover with ./scripts/k3d-manager hub_data_unseal_dr (DR shard copy) or unseal by hand." && return 1
           _warn "[vault] cached unseal shards rejected; resetting data directory and re-initializing"
        elif (( replay_rc == 43 )); then
           _vault_reinit_refused "[vault] Vault is initialized and sealed; cached unseal shards were missing (43). Nothing was changed. Recover with ./scripts/k3d-manager hub_data_unseal_dr (DR shard copy) or unseal by hand." && return 1
           _warn "[vault] cached unseal shards missing; resetting data directory and re-initializing"
        fi
        if (( replay_rc == 42 || replay_rc == 43 )); then
           _vault_reinit_from_reset "$ns" "$release" || return 1
           return 0
        fi
        _warn "[vault] already initialized (sealed) but automatic unseal failed; manual intervention required"
        return 1
     fi
     if (( !root_secret_present )); then
        _vault_reinit_refused "[vault] root token Secret is missing; nothing was changed. Create a new root token with vault operator generate-root." && return 1
        _warn "[vault] root token secret missing; resetting data directory and re-initializing"
        _vault_reinit_from_reset "$ns" "$release" || return 1
        return 0
     fi
     _vault_login "$ns" "$release"
     _info "[vault] already initialized and unsealed"
     return 0
  fi

  local jsonfile=""
  jsonfile=$(_vault_operator_init "$ns" "$release")
  if [[ -z "$jsonfile" || ! -f "$jsonfile" ]]; then
     _cleanup_on_success "$jsonfile"
     _err "[vault] operator init did not produce artifacts"
  fi
  trap '$(_cleanup_trap_command "$jsonfile")' EXIT TERM
  _vault_process_init_artifacts "$ns" "$release" "$jsonfile"
  trap - EXIT TERM
  _vault_clear_init_json "$jsonfile"
}

function _vault_portforward_help() {
   ns="${1:-$VAULT_NS_DEFAULT}"
   release="${2:-$VAULT_RELEASE_DEFAULT}"
   cat <<EOF
[vault] Port-forward UI/API (run in another terminal):
  _kubectl -n ${ns} port-forward svc/${release} 8200:8200

Then:
  export VAULT_ADDR='http://127.0.0.1:8200'
  # For dev mode, get token:
  _kubectl -n ${ns} exec -it sts/${release}-server -- printenv VAULT_DEV_ROOT_TOKEN_ID
  # Or from logs:
  _kubectl -n ${ns} logs sts/${release}-server -c vault | grep -m1 'Root Token'
  # For HA mode, use stored secret:
  export VAULT_TOKEN="\$(_kubectl -n ${ns} get secret vault-root -o jsonpath='{.data.root_token}' | base64 -d)"
EOF
}

# Waits until the Vault API answers (status exit 0 or 2: unsealed or sealed).
# A pod reports Running before its listener and raft leader are up.
function _vault_wait_api() {
   local ns="$1" release="$2" deadline=$((SECONDS + ${VAULT_API_WAIT_S:-120}))
   while (( SECONDS < deadline )); do
      if _vault_exec --no-exit "$ns" 'vault status -format=json >/dev/null 2>&1; rc=$?; [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ]' "$release" >/dev/null 2>&1; then
         return 0
      fi
      _info "[vault] waiting for the $release API to answer"
      sleep 3
   done
   return 1
}

# Prints only error lines from a failed init's output, never key material.
function _vault_pod_sh() {
   local ns="$1" release="$2" container="$3" script="$4"
   local -a args=(--no-exit -n "$ns" exec -i "${release}-0")
   if [[ -n "$container" ]]; then
      args+=(-c "$container")
   fi
   _kubectl "${args[@]}" -- sh -c "$script"
}

# Init runs detached inside the pod and writes its output there, so a dropped exec stream
# cannot lose the keys. Returns 3 when init succeeded but its output could not be read back.
function _vault_init_once() {
   local ns="$1" release="$2" jsonfile="$3" errfile="$4"
   local f="${VAULT_INIT_POD_FILE:-/tmp/k3dm-vault-init}" container rc=""
   container=$(_vault_container_name "$ns" "$release")
   _vault_pod_sh "$ns" "$release" "$container" "rm -f $f.json $f.err $f.rc; umask 077; nohup sh -lc 'vault operator init -key-shares=1 -key-threshold=1 -format=json >$f.json 2>$f.err; echo \$? >$f.rc' >/dev/null 2>&1 &" >/dev/null 2>"$errfile" || true
   local deadline=$((SECONDS + ${VAULT_INIT_WAIT_S:-120}))
   while (( SECONDS < deadline )); do
      rc=$(_vault_pod_sh "$ns" "$release" "$container" "cat $f.rc 2>/dev/null" 2>/dev/null) || rc=""
      [[ "$rc" =~ ^[0-9]+$ ]] && break
      rc=""
      sleep 2
   done
   if [[ -z "$rc" ]]; then
      printf 'error: vault operator init did not finish within %ss\n' "${VAULT_INIT_WAIT_S:-120}" >>"$errfile"
      return 1
   fi
   for _ in 1 2 3 4 5; do
      _vault_pod_sh "$ns" "$release" "$container" "cat $f.err" >>"$errfile" 2>/dev/null && break
      sleep 2
   done
   if (( rc != 0 )); then
      _vault_pod_sh "$ns" "$release" "$container" "rm -f $f.json $f.err $f.rc" >/dev/null 2>&1 || true
      return "$rc"
   fi
   for _ in 1 2 3 4 5; do
      if _vault_pod_sh "$ns" "$release" "$container" "cat $f.json" >"$jsonfile" 2>/dev/null \
         && command grep -q unseal_keys_b64 "$jsonfile"; then
         _vault_pod_sh "$ns" "$release" "$container" "rm -f $f.json $f.err $f.rc" >/dev/null 2>&1 || true
         return 0
      fi
      sleep 2
   done
   : >"$jsonfile"
   return 3
}

function _vault_is_initialized() {
   local ns="$1" release="$2"
   _vault_exec --no-exit "$ns" 'vault status -format=json 2>/dev/null; exit 0' "$release" 2>/dev/null \
      | command grep -q -E '"initialized":[[:space:]]*true'
}

function _vault_init_error_lines() {
   command grep -i -E '^(error|warning)|error:' "$1" 2>/dev/null \
      | command grep -v -i -E 'key|token|b64' | head -5 | sed 's/^/[vault] init: /'
}

function _vault_operator_init() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local leader="${release}-0"
   local jsonfile

   jsonfile=$(mktemp -t vault-init.XXXXXX.json)
   trap '$(_cleanup_trap_command "$jsonfile")' EXIT TERM

   local pod_deadline=$((SECONDS + 180))
   while (( SECONDS < pod_deadline )); do
      if _kubectl --no-exit -n "$ns" get pod "$leader" >/dev/null 2>&1; then
         break
      fi
      sleep 2
   done
   if (( SECONDS >= pod_deadline )); then
      _cleanup_on_success "$jsonfile"
      _err "[vault] pod $leader did not appear within timeout"
   fi

   local vault_state=""
   local end_time=$((SECONDS + 240))
   while (( SECONDS < end_time )); do
      vault_state=$(_kubectl --no-exit -n "$ns" get pod "$leader" -o jsonpath='{.status.phase}' 2>/dev/null || true)
      if [[ "$vault_state" == "Running" ]]; then
         break
      fi
      _info "[vault] waiting for $leader to be Running (current=${vault_state:-unknown})"
      sleep 3
   done
   if [[ "$vault_state" != "Running" ]]; then
      _cleanup_on_success "$jsonfile"
      _err "[vault] timeout waiting for $leader to be Running (last=${vault_state:-unknown})"
   fi

   if ! _vault_wait_api "$ns" "$release"; then
      _cleanup_on_success "$jsonfile"
      _err "[vault] $leader is Running but its API did not answer within ${VAULT_API_WAIT_S:-120}s"
   fi

   local errfile attempt=1
   errfile=$(mktemp -t vault-init-err.XXXXXX)
   trap '_cleanup_on_success "$jsonfile"; _cleanup_on_success "$errfile"' EXIT TERM
   local init_rc
   while true; do
      init_rc=0
      _vault_init_once "$ns" "$release" "$jsonfile" "$errfile" || init_rc=$?
      (( init_rc == 0 )) && break
      _vault_init_error_lines "$errfile" >&2
      if (( init_rc == 3 )); then
         _cleanup_on_success "$jsonfile"; _cleanup_on_success "$errfile"
         _err "[vault] init succeeded but its output could not be read back; the keys are still in $leader at ${VAULT_INIT_POD_FILE:-/tmp/k3dm-vault-init}.json. Do not delete the pod until they are copied out."
      fi
      if _vault_is_initialized "$ns" "$release"; then
         _cleanup_on_success "$jsonfile"; _cleanup_on_success "$errfile"
         _err "[vault] init failed but $leader is now initialised; its unseal keys were not returned and cannot be recovered. Delete the cluster and start again."
      fi
      if (( attempt >= ${VAULT_INIT_ATTEMPTS:-3} )); then
         _cleanup_on_success "$jsonfile"; _cleanup_on_success "$errfile"
         _err "[vault] failed to execute vault operator init"
      fi
      attempt=$((attempt + 1))
      _info "[vault] $leader is still uninitialised; retrying init (attempt $attempt)"
      sleep 5
   done
   _cleanup_on_success "$errfile"

   trap - EXIT TERM
   printf '%s\n' "$jsonfile"
}

function _vault_process_init_artifacts() {
   _no_trace _vault_process_init_artifacts_untraced "$@"
}

function _vault_process_init_artifacts_untraced() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}" jsonfile="${3:?json file required}"

   local root_token
   local key_shares
   local key_threshold
   local -a unseal_keys=()

   root_token=$(jq -r '.root_token' "$jsonfile")
   key_shares=$(jq -r '.key_shares' "$jsonfile")
   key_threshold=$(jq -r '.key_threshold' "$jsonfile")
   while IFS= read -r shard; do
      shard=${shard%$'\r'}
      [[ -z "$shard" ]] && continue
      unseal_keys+=("$shard")
   done < <(jq -r '.unseal_keys_b64[]' "$jsonfile")

   if (( ${#unseal_keys[@]} == 0 )); then
      _err "[vault] no unseal keys returned during init"
   fi

   if [[ ! "$key_shares" =~ ^[0-9]+$ || $key_shares -le 0 ]]; then
      key_shares=${#unseal_keys[@]}
   fi

   if [[ ! "$key_threshold" =~ ^[0-9]+$ || $key_threshold -le 0 ]]; then
      key_threshold=1
   fi

   local threshold=$key_threshold
   if (( threshold > ${#unseal_keys[@]} )); then
      threshold=${#unseal_keys[@]}
   fi

   _kubectl --no-exit -n "$ns" delete secret vault-root >/dev/null 2>&1 || true
   local secret_json=""
   if ! secret_json=$(printf '%s' "$root_token" | jq -Rs --arg ns "$ns" '{apiVersion:"v1",kind:"Secret",metadata:{name:"vault-root",namespace:$ns},type:"Opaque",stringData:{root_token:.}}'); then
      _err '[vault] failed to write Secret vault-root'
      return 1
   fi
   printf '%s\n' "$secret_json" | _kubectl --no-exit -n "$ns" create -f - || { _err '[vault] failed to write Secret vault-root'; return 1; }
   secret_json=""
   _kubectl --no-exit -n "$ns" delete secret vault-unseal >/dev/null 2>&1 || true
   if ! secret_json=$(printf '%s\n' "$key_shares" "$key_threshold" "${unseal_keys[@]}" | jq -Rn --arg ns "$ns" '[inputs] as $v | {apiVersion:"v1",kind:"Secret",metadata:{name:"vault-unseal",namespace:$ns},type:"Opaque",stringData:({"key-shares":$v[0],"key-threshold":$v[1]} + ([$v[2:] | to_entries[] | {key:("shard-" + ((.key + 1)|tostring)),value:.value}] | from_entries))}'); then
      _err '[vault] failed to write Secret vault-unseal'
      return 1
   fi
   printf '%s\n' "$secret_json" | _kubectl --no-exit -n "$ns" create -f - || { _err '[vault] failed to write Secret vault-unseal'; return 1; }
   if [[ "${DR_DRILL_MODE:-0}" != 1 ]]; then
      vault_dr_shards_save "$ns" "$release" >/dev/null ||
         _warn "[vault] unable to save durable DR unseal shards"
   fi

  _vault_cache_unseal_keys "$ns" "$release" "${unseal_keys[@]}"

  local i shard
  for pod in $(_kubectl --no-exit -n "$ns" get pod -l "app.kubernetes.io/name=vault,app.kubernetes.io/instance=${release}" -o name); do
      pod="${pod#pod/}"
      for (( i=0; i<threshold; i++ )); do
         shard="${unseal_keys[$i]}"
         printf '%s\n' "$shard" | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- \
            sh -lc 'read -r SHARD; printf "%s" "$SHARD" | vault write -format=json sys/unseal key=-' >/dev/null 2>&1 || true
      done
      _info "[vault] unsealed $pod"
   done

  if ! _is_vault_health "$ns" "$release" ; then
     _err "[vault] vault not healthy after init/unseal"
  else
     _info "[vault] vault is ready to serve"
     _vault_portforward_help "$ns" "$release"
  fi

  _vault_login "$ns" "$release"
}

function _vault_clear_init_json() {
   local jsonfile="${1:-}"
   [[ -z "$jsonfile" ]] && return 0
   _cleanup_on_success "$jsonfile"
}

function _is_vault_health() {
  local ns="${1:?}" release="${2:?}" scheme="${3:-http}" port="${4:-8200}"
  local host="${release}.${ns}.svc" status_marker="VAULT_HTTP_STATUS"
  local rc status attempt max_attempts=3

  for ((attempt = 1; attempt <= max_attempts; attempt++)); do
    local name="vault-health-$RANDOM$RANDOM"
    rc=$(_kubectl --no-exit -n "$ns" run "$name" --rm -i --restart=Never \
      --image=curlimages/curl:8.10.1 --command -- sh -c \
      "curl -o /dev/null -s -w '${status_marker}:%{http_code}' '${scheme}://${host}:${port}/v1/sys/health'")

    # kubectl may emit interactive prompts and deletion messages before or after
    # the command output; locate the explicit status marker to avoid false hits.
    rc=${rc//$'\r'/}

    local status_line
    status_line=$(printf '%s\n' "$rc" | grep -Eo "${status_marker}:[0-9]{3}" | tail -n1)
    status="${status_line##*:}"
    if [[ "$status" == "$status_line" ]]; then
      status=""
    fi

    local status_display="${status:-<missing>}"

    case "$status" in
      200|429|472|473)
        _info "return code: $status_display"
        return 0
        ;;
      *)
        _info "return code: $status_display"
        if (( attempt < max_attempts )); then
          _warn "[vault] health check attempt ${attempt}/${max_attempts} returned ${status_display}; retrying"
        fi
        ;;
    esac
  done

  return 1
}

function _vault_login() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local token_b64 token=""

   if _dry_run_active; then
      _info "[vault] dry-run requested; skipping login for ${ns}/${release}"
      return 0
   fi

   token_b64=$(_no_trace _kubectl --no-exit -n "$ns" get secret vault-root -o jsonpath='{.data.root_token}' 2>/dev/null || true)
   if [[ -z "$token_b64" ]]; then
      _err "[vault] root token secret vault-root missing in ${ns}"
   fi

  token=$( ( set +x; printf '%s' "$token_b64" | base64 -d 2>/dev/null ) )
  if [[ -z "$token" ]]; then
     _err "[vault] unable to decode root token from secret vault-root"
  fi
  token=${token//$'\r'/}
  token=${token//$'\n'/}
  if [[ -z "$token" ]]; then
      _err "[vault] decoded root token is empty for namespace ${ns}"
  fi

  local login_rc=0
  local login_output=""
  _VAULT_SESSION_TOKENS["${ns}/${release}"]="$token"
  login_output=$(_no_trace _vault_exec_stream --no-exit "$ns" "$release" -- vault token lookup -format=json 2>&1) || login_rc=$?
  if (( login_rc != 0 )); then
      unset _VAULT_SESSION_TOKENS["${ns}/${release}"]
      login_output=${login_output//$'\n'/ }
      login_output=${login_output//$'\r'/ }
      _err "[vault] failed to login to ${release} in namespace ${ns}: ${login_output:-unknown error}"
  fi
}

function _vault_policy_exists() {
  local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}" name="${3:-eso-reader}"

  if _vault_exec --no-exit "$ns" "vault policy list" "$release" | grep "^${name}\$" >/dev/null; then
     return 0
  fi

  return 1
}

function _enable_kv2_k8s_auth() {
  local ns="${1:-$VAULT_NS_DEFAULT}"
  local release="${2:-$VAULT_RELEASE_DEFAULT}"
  local eso_sa="${3:-external-secrets}"
  local eso_ns="${4:-${ESO_NAMESPACE:-secrets}}"

  _vault_set_eso_reader "$ns" "$release" "$eso_sa" "$eso_ns"
  _vault_set_eso_writer "$ns" "$release" "$eso_sa" "$eso_ns"
  if [[ "${ENABLE_JENKINS:-0}" == "1" ]]; then
    _vault_set_eso_init_jenkins_writer "$ns" "$release" "$eso_sa" "$eso_ns"
  fi
}

function configure_vault_app_auth() {
  local ns="${VAULT_NS:-$VAULT_NS_DEFAULT}"
  local release="${VAULT_RELEASE:-$VAULT_RELEASE_DEFAULT}"
  local app_api_url="${APP_CLUSTER_API_URL:-}"
  local app_ca_path="${APP_CLUSTER_CA_CERT_PATH:-}"
  local mount="${APP_K8S_AUTH_MOUNT:-kubernetes-app}"
  local role="${APP_ESO_VAULT_ROLE:-eso-app-cluster}"
  local eso_sa="${APP_ESO_SA_NAME:-external-secrets}"
  local eso_ns="${APP_ESO_SA_NS:-secrets}"

  if [[ -z "$app_api_url" ]]; then
    _err "[vault] APP_CLUSTER_API_URL is required for configure_vault_app_auth"
  fi

  if [[ -z "$app_ca_path" ]]; then
    _err "[vault] APP_CLUSTER_CA_CERT_PATH is required for configure_vault_app_auth"
  fi

  if [[ ! -f "$app_ca_path" ]]; then
    _err "[vault] app cluster CA cert file not found at $app_ca_path"
  fi

  _info "[vault] configuring app cluster auth at mount: ${mount}"

  # Ensure we are logged in
  _vault_login "$ns" "$release"

  # a. Copy CA cert into vault-0 pod
  _kubectl -n "$ns" cp "$app_ca_path" "${release}-0:/tmp/app-cluster-ca.crt"

  # b. Enable kubernetes auth mount (idempotent)
  local auth_json=""
  auth_json=$(_vault_exec --no-exit "$ns" "vault auth list -format=json" "$release" 2>/dev/null || true)
  if ! printf '%s' "$auth_json" | jq -e --arg mount "${mount}/" 'has($mount)' >/dev/null 2>&1; then
     _vault_exec --no-exit "$ns" "vault auth enable -path=${mount} kubernetes" "$release" || true
  fi

  # c. Configure mount with app cluster API server + CA cert
  #    Vault calls TokenReview on kubernetes_host on every login.
  _vault_exec "$ns" "vault write auth/${mount}/config \
    kubernetes_host=${app_api_url} \
    kubernetes_ca_cert=@/tmp/app-cluster-ca.crt" "$release"

  # d. Ensure eso-reader policy exists
  if ! _vault_policy_exists "$ns" "$release" "eso-reader"; then
    _info "[vault] creating policy 'eso-reader'"
    cat <<'HCL' | _vault_exec_stream --no-exit --stdin --pod "${release}-0" "$ns" "$release" -- \
      vault policy write eso-reader -
       # file: eso-reader.hcl
       # read any keys under eso/*
       path "secret/data/eso/*"      { capabilities = ["read"] }
       path "secret/metadata/eso"    { capabilities = ["list"] }
       path "secret/metadata/eso/*"  { capabilities = ["read","list"] }
HCL
  fi

  # d2. Ensure app-cluster-reader policy exists (least-privilege: app business paths only)
  _info "[vault] ensuring policy 'app-cluster-reader'"
  _vault_app_reader_policy_hcl | _vault_exec_stream --no-exit --stdin --pod "${release}-0" "$ns" "$release" -- vault policy write app-cluster-reader - || return 1

  # e. Create ESO role bound to app cluster ESO service account
  local audience="${APP_K8S_TOKEN_AUDIENCE:-https://kubernetes.default.svc.cluster.local}"
  local safe_mount_role safe_eso_sa safe_eso_ns safe_audience
  printf -v safe_mount_role '%s' "auth/${mount}/role/${role}"
  printf -v safe_eso_sa '%q' "$eso_sa"
  printf -v safe_eso_ns '%q' "$eso_ns"
  printf -v safe_audience '%q' "$audience"
  local safe_policies
  safe_policies=$(_vault_role_merged_policies "$ns" "$release" "auth/${mount}/role/${role}" "app-cluster-reader")
  _vault_exec "$ns" "vault write ${safe_mount_role} \
    bound_service_account_names=${safe_eso_sa} \
    bound_service_account_namespaces=${safe_eso_ns} \
    audience=${safe_audience} \
    policies=${safe_policies} \
    ttl=1h" "$release"

  _info "[vault] app cluster auth configured successfully"
}

function _vault_resolve_app_api_url() {
  local server="$1" override="${APP_VAULT_KUBERNETES_HOST:-}" host
  if [[ -n "${override}" ]]; then
    if [[ ! "${override}" =~ ^https://[A-Za-z0-9.-]+:[0-9]+$ ]]; then
      _warn "[vault] unsafe APP_VAULT_KUBERNETES_HOST — skipping app-cluster Vault auth"
      [[ "${APP_VAULT_AUTH_REQUIRED:-false}" == "true" ]] && return 1
      return 2
    fi
    server="${override}"
  fi
  host="${server#https://}"
  if [[ "${host}" == \[*\]:* ]]; then
    host="${host#[}"
    host="${host%%\]*}"
  else
    host="${host%%:*}"
  fi
  if [[ "${HUB_VAULT_USE_BRIDGE:-1}" != "0" && ( "${host}" == "localhost" || "${host}" == "::1" || "${host}" == "[::1]" || "${host}" == 127.* ) ]]; then
    _warn "[vault] loopback Kubernetes API URL cannot be reached by hub Vault — skipping app-cluster Vault auth"
    [[ "${APP_VAULT_AUTH_REQUIRED:-false}" == "true" ]] && return 1
    return 2
  fi
  printf '%s' "${server}"
}

function configure_vault_app_auth_for_context() {
  local app_context="${1:-}"
  local app_kubeconfig="${2:-${KUBECONFIG:-}}"
  if [[ -z "${app_context}" ]]; then
    _err "[vault] configure_vault_app_auth_for_context requires an app cluster kube-context"
  fi

  local -a kctl=(kubectl)
  case "${app_kubeconfig}" in
    *:*) kctl=(env "KUBECONFIG=${app_kubeconfig}" kubectl) ;;
    ?*) kctl=(kubectl --kubeconfig "${app_kubeconfig}") ;;
  esac

  local cluster_name
  cluster_name="$("${kctl[@]}" config view --raw \
    -o jsonpath="{.contexts[?(@.name==\"${app_context}\")].context.cluster}" 2>/dev/null)"
  [[ -n "${cluster_name}" ]] || cluster_name="${app_context}"

  local server ca_data ca_file
  server="$("${kctl[@]}" config view --raw \
    -o jsonpath="{.clusters[?(@.name==\"${cluster_name}\")].cluster.server}" 2>/dev/null)"
  ca_data="$("${kctl[@]}" config view --raw \
    -o jsonpath="{.clusters[?(@.name==\"${cluster_name}\")].cluster.certificate-authority-data}" 2>/dev/null)"
  ca_file="$("${kctl[@]}" config view --raw \
    -o jsonpath="{.clusters[?(@.name==\"${cluster_name}\")].cluster.certificate-authority}" 2>/dev/null)"

  if [[ -z "${server}" ]]; then
    _warn "[vault] no API server for context '${app_context}' — skipping app-cluster Vault auth"
    [[ "${APP_VAULT_AUTH_REQUIRED:-false}" == "true" ]] && return 1
    return 0
  fi

  local resolved_server=""
  resolved_server="$(_vault_resolve_app_api_url "${server}")" || {
    local resolve_rc=$?
    [[ "${resolve_rc}" -eq 2 ]] && return 0
    return 1
  }
  server="${resolved_server}"

  local tmp_ca="" ca_path=""
  if [[ -n "${ca_data}" ]]; then
    tmp_ca="$(mktemp "${TMPDIR:-/tmp}/app-cluster-ca.XXXXXX")" || return 1
    printf '%s' "${ca_data}" | base64 --decode > "${tmp_ca}" 2>/dev/null \
      || printf '%s' "${ca_data}" | base64 -D > "${tmp_ca}" 2>/dev/null || {
      rm -f "${tmp_ca}"
      _warn "[vault] could not decode CA data for '${app_context}' — skipping app-cluster Vault auth"
      [[ "${APP_VAULT_AUTH_REQUIRED:-false}" == "true" ]] && return 1
      return 0
    }
    ca_path="${tmp_ca}"
  elif [[ -n "${ca_file}" && -f "${ca_file}" ]]; then
    ca_path="${ca_file}"
  else
    _warn "[vault] no CA for context '${app_context}' — skipping app-cluster Vault auth"
    [[ "${APP_VAULT_AUTH_REQUIRED:-false}" == "true" ]] && return 1
    return 0
  fi

  local rc=0
  local _prev_ctx="" _switched_ctx=0
  if [[ "${HUB_VAULT_USE_BRIDGE:-1}" == "0" ]]; then
    _prev_ctx="$("${kctl[@]}" config current-context 2>/dev/null || true)"
    if [[ -n "${_prev_ctx}" && "${_prev_ctx}" != "${app_context}" ]]; then
      if "${kctl[@]}" config use-context "${app_context}" >/dev/null 2>&1; then
        _switched_ctx=1
        _info "[vault] in-cluster profile: configuring app-cluster auth on '${app_context}' Vault"
      else
        _warn "[vault] could not switch to context '${app_context}' for in-cluster Vault auth"
      fi
    fi
  fi
  local app_mount
  app_mount="$(_vault_app_auth_mount "${app_context}")"
  _info "[vault] app-cluster auth mount for '${app_context}': ${app_mount}"
  (
    APP_CLUSTER_API_URL="${server}" \
    APP_CLUSTER_CA_CERT_PATH="${ca_path}" \
    APP_K8S_AUTH_MOUNT="${app_mount}" \
    configure_vault_app_auth
  ) || rc=$?
  if (( _switched_ctx )) && [[ -n "${_prev_ctx}" ]]; then
    "${kctl[@]}" config use-context "${_prev_ctx}" >/dev/null 2>&1 || true
  fi

  [[ -n "${tmp_ca}" ]] && rm -f "${tmp_ca}"

  if (( rc != 0 )); then
    _warn "[vault] app-cluster Vault auth for '${app_context}' did not complete (rc=${rc})"
    [[ "${APP_VAULT_AUTH_REQUIRED:-false}" == "true" ]] && return "${rc}"
  fi
  return 0
}

function _vault_set_eso_reader() {
  local ns="${1:-$VAULT_NS_DEFAULT}"
  local release="${2:-$VAULT_RELEASE_DEFAULT}"
  local eso_sa="${3:-external-secrets}"
  local eso_ns="${4:-${ESO_NAMESPACE:-secrets}}"
  local pod="${release}-0"

  if _vault_policy_exists "$ns" "$release" "eso-reader"; then
     _info "[vault] policy 'eso-reader' already exists, skipping k8s auth setup"
     return 0
  fi

  _vault_login "$ns" "$release"
  # kubernetes auth so no token stored in k8s
  cat <<'SH' | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- \
    sh -
set -e
vault secrets enable -path=secret kv-v2 || true
vault auth enable kubernetes || true

vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc:443" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt
SH

  _kubectl create clusterrolebinding vault-auth-delegator \
    --clusterrole=system:auth-delegator \
    --serviceaccount="${ns}:${release}" \
    --dry-run=client -o yaml | _kubectl apply -f -

  # create a policy -- eso-reader
  cat <<'HCL' | _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- \
    vault policy write eso-reader -
     # file: eso-reader.hcl
     # read any keys under eso/*
     path "secret/data/eso/*"      { capabilities = ["read"] }
     path "secret/metadata/eso"    { capabilities = ["list"] }
     path "secret/metadata/eso/*"  { capabilities = ["read","list"] }

HCL

  # map ESO service account to the policy
  _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
    vault write auth/kubernetes/role/eso-reader \
      bound_service_account_names="$eso_sa" \
      bound_service_account_namespaces="$eso_ns" \
      policies=eso-reader \
      ttl=1h
}

function _vault_set_eso_writer() {
  local ns="${1:-$VAULT_NS_DEFAULT}"
  local release="${2:-$VAULT_RELEASE_DEFAULT}"
  local eso_sa="${3:-external-secrets}"
  local eso_ns="${4:-${ESO_NAMESPACE:-secrets}}"
  local pod="${release}-0"

  if _vault_policy_exists "$ns" "$release" "eso-writer"; then
     _info "[vault] policy 'eso-writer' already exists, skipping k8s auth setup"
     return 0
  fi

  # create a policy -- eso-writer
  cat <<'HCL' | _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- sh - \
    vault policy write eso-writer
     # file: eso-writer.hcl
     path "secret/data/eso/*"      { capabilities = ["create","update","read"] }
     path "secret/metadata/eso"    { capabilities = ["list"] }
     path "secret/metadata/eso/*"  { capabilities = ["read","list"] }
HCL

  # map ESO service account to the policy
  _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
    sh - \
    vault write auth/kubernetes/role/eso-writer \
      bound_service_account_names="$eso_sa" \
      bound_service_account_namespaces="$eso_ns" \
      policies=eso-writer \
      ttl=30m
}

function _vault_set_eso_init_jenkins_writer() {
  local ns="${1:-$VAULT_NS_DEFAULT}"
  local release="${2:-$VAULT_RELEASE_DEFAULT}"
  local eso_sa="${3:-external-secrets}"
  local eso_ns="${4:-${ESO_NAMESPACE:-secrets}}"
  local pod="${release}-0"

  if _vault_policy_exists "$ns" "$release" "eso-init-jenkins-writer"; then
     _info "[vault] policy 'eso-writer' already exists, skipping k8s auth setup"
     return 0
  fi

  # create a policy -- eso-writer
  _vault_login "$ns" "$release"
  cat <<'HCL' | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- \
    vault policy write eso-init-jenkins-writer -
     # file: eso-writer.hcl
     path "secret/data/eso/jenkins-admin"     { capabilities = ["create","update","read"] }
     path "secret/metadata/eso/jenkins-admin" { capabilities = ["read","list"] }

HCL

  # map ESO service account to the policy
  _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
    vault write auth/kubernetes/role/eso-writer \
      bound_service_account_names="$eso_sa" \
      bound_service_account_namespaces="$eso_ns" \
      policies=eso-writer \
      ttl=15m
}

# _vault_build_policy_hcl
# Builds a Vault policy HCL string granting read on a list of secret prefixes.
# Sets global: _VAULT_POLICY_HCL
# Args: $1=mount_path, remaining args=prefix list
function _vault_build_policy_hcl() {
   local mount_path="$1"; shift
   local -a secret_prefixes=("$@")

   _VAULT_POLICY_HCL=""
   local prefixes_added=0
   local -a metadata_paths=()

   local prefix
   for prefix in "${secret_prefixes[@]}"; do
      local prefix_trimmed="${prefix#/}"
      prefix_trimmed="${prefix_trimmed%/}"
      [[ -z "$prefix_trimmed" ]] && continue

      local data_block
      printf -v data_block '%s\n%s\n%s\n%s' \
        "path \"${mount_path}/data/${prefix_trimmed}\"       { capabilities = [\"read\"] }" \
        "path \"${mount_path}/data/${prefix_trimmed}/*\"     { capabilities = [\"read\"] }" \
        "path \"${mount_path}/metadata/${prefix_trimmed}\"   { capabilities = [\"read\", \"list\"] }" \
        "path \"${mount_path}/metadata/${prefix_trimmed}/*\" { capabilities = [\"read\", \"list\"] }"

      (( prefixes_added )) && _VAULT_POLICY_HCL+=$'\n'
      _VAULT_POLICY_HCL+="$data_block"
      prefixes_added=1

      local parent_prefix="${prefix_trimmed%/*}"
      while [[ -n "$parent_prefix" && "$parent_prefix" != "$prefix_trimmed" ]]; do
         local skip_parent=0
         local seen_prefix
         for seen_prefix in "${metadata_paths[@]}"; do
            [[ "$seen_prefix" == "$parent_prefix" ]] && { skip_parent=1; break; }
         done
         if (( ! skip_parent )); then
            metadata_paths+=("$parent_prefix")
            _VAULT_POLICY_HCL+=$'\n'
            local metadata_block
            printf -v metadata_block '%s\n%s' \
              "path \"${mount_path}/metadata/${parent_prefix}\"   { capabilities = [\"read\", \"list\"] }" \
              "path \"${mount_path}/metadata/${parent_prefix}/*\" { capabilities = [\"read\", \"list\"] }"
            _VAULT_POLICY_HCL+="$metadata_block"
         fi
         local next_parent="${parent_prefix%/*}"
         [[ "$next_parent" == "$parent_prefix" ]] && break
         parent_prefix="$next_parent"
      done
   done

   if (( ! prefixes_added )); then
      _err "[vault] secret prefix required for role configuration"
   fi
}

function _vault_role_merged_policies() {
  local ns="$1" release="$2" role_path="$3" desired="$4"
  local role_json="" existing="" safe_role_path=""
  printf -v safe_role_path '%q' "$role_path"
  role_json=$(_vault_exec --no-exit "$ns" "vault read -format=json ${safe_role_path}" "$release" 2>/dev/null || true)
  existing=$(printf '%s' "$role_json" | jq -r '(.data.token_policies // [])[]' 2>/dev/null || true)
  printf '%s\n%s\n' "${desired//,/$'\n'}" "$existing" \
    | awk '/^[A-Za-z0-9._-]+$/ && $0 != "default" && !seen[$0]++' \
    | paste -sd, -
}

function _vault_configure_secret_reader_role() {
  local ns="${1:-$VAULT_NS_DEFAULT}"
  local release="${2:-$VAULT_RELEASE_DEFAULT}"
  local service_account="${3:-secrets}"
  local service_namespace="${4:-secrets}"
  local mount="${5:-secret}"
  local secret_prefix_arg="${6:-ldap}"
  local role="${7:-eso-ldap-directory}"
  local policy="${8:-${role}}"
  local role_namespaces_override="${9:-}"
  local pod="${release}-0"

  local sanitized_prefixes="${secret_prefix_arg//,/ }"
  local -a secret_prefixes=()
  if [[ -n "$sanitized_prefixes" ]]; then
     read -r -a secret_prefixes <<< "$sanitized_prefixes"
  fi

  if (( ${#secret_prefixes[@]} == 0 )); then
     _err "[vault] secret prefix required for role configuration"
  fi

  _vault_login "$ns" "$release"

  local mount_path="${mount%/}"
  local mount_json=""
  mount_json=$(_vault_exec --no-exit "$ns" "vault secrets list -format=json" "$release" 2>/dev/null || true)
  if [[ -z "$mount_json" ]] || ! printf '%s' "$mount_json" | jq -e --arg PATH "${mount_path}/" 'has($PATH)' >/dev/null 2>&1; then
     _vault_exec "$ns" "vault secrets enable -path=${mount_path} kv-v2" "$release" ||         _err "[vault] failed to enable kv engine at ${mount_path}"
  fi

  local auth_json=""
  auth_json=$(_vault_exec --no-exit "$ns" "vault auth list -format=json" "$release" 2>/dev/null || true)
  if [[ -z "$auth_json" ]] || ! printf '%s' "$auth_json" | jq -e --arg PATH "kubernetes/" 'has($PATH)' >/dev/null 2>&1; then
     _vault_exec "$ns" "vault auth enable kubernetes" "$release" ||         _err "[vault] failed to enable kubernetes auth method"
  fi

  cat <<'SH' | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- sh -
set -e
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc:443" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt
SH

  _kubectl create clusterrolebinding vault-auth-delegator     --clusterrole=system:auth-delegator     --serviceaccount="${ns}:${release}"     --dry-run=client -o yaml | _kubectl apply -f -

  _vault_build_policy_hcl "$mount_path" "${secret_prefixes[@]}"
  local policy_hcl="$_VAULT_POLICY_HCL"

  if ! printf '%s\n' "$policy_hcl" | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" --     vault policy write "${policy}" -; then
     _err "[vault] failed to apply policy ${policy}"
  fi

  local token_audience="${K8S_TOKEN_AUDIENCE:-https://kubernetes.default.svc.cluster.local}"
  local bound_namespaces="$service_namespace"
  if [[ -n "$role_namespaces_override" ]]; then
     bound_namespaces="$role_namespaces_override"
  elif [[ "$role" == "eso-ldap-directory" && "$service_namespace" != "identity" ]]; then
     bound_namespaces="${service_namespace},identity"
  fi

  local role_cmd=""
  local role_policies="$policy"
  local apps_policy="${VAULT_ESO_APPS_POLICY-eso-apps}"
  if [[ "$role" == "eso-ldap-directory" && -n "$apps_policy" ]]; then
     role_policies="${apps_policy},${policy}"
  fi
  role_policies=$(_vault_role_merged_policies "$ns" "$release" "auth/kubernetes/role/${role}" "$role_policies")
  printf -v role_cmd 'vault write "auth/kubernetes/role/%s" bound_service_account_names="%s" bound_service_account_namespaces="%s" policies="%s" ttl=1h token_audiences="%s"'      "$role" "$service_account" "$bound_namespaces" "$role_policies" "$token_audience"

  _vault_exec "$ns" "$role_cmd" "$release"
}

function _vault_ensure_eso_apps_policy() {
  local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}" mount="${3:-secret}"
  local policy="${VAULT_ESO_APPS_POLICY:-eso-apps}"
  local prefixes="${VAULT_ESO_APPS_PREFIXES:-github/pat,minio,payment,postgres,rabbitmq,redis}"
  local pod="${release}-0"
  local -a secret_prefixes=()
  read -r -a secret_prefixes <<< "${prefixes//,/ }"
  _vault_build_policy_hcl "${mount%/}" "${secret_prefixes[@]}"
  _vault_login "$ns" "$release"
  if ! printf '%s\n' "$_VAULT_POLICY_HCL" | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- vault policy write "$policy" -; then
     _err "[vault] failed to apply policy ${policy}"
     return 1
  fi
  _info "[vault] policy ${policy} applied (${prefixes})"
}

function _vault_configure_secret_writer_role() {
  local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
  local service_account="${3:-grafana-credential-rotator}" service_namespace="${4:-monitoring}"
  local mount="${5:-secret}" secret_path="${6:-observability/grafana}"
  local role="${7:-grafana-rotation}" pod="${release}-0"
  local policy="${8:-${role}}"
  _vault_login "$ns" "$release"
  local mount_path="${mount%/}"
  local enable_cmd
  printf -v enable_cmd 'vault secrets enable -path=%q kv-v2' "$mount_path"
  _vault_exec "$ns" "vault secrets list -format=json" "$release" | jq -e --arg path "${mount_path}/" 'has($path)' >/dev/null 2>&1 ||
    _vault_exec "$ns" "$enable_cmd" "$release"
  cat <<HCL | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- vault policy write "$policy" -
path "${mount_path}/data/${secret_path}" { capabilities = ["create", "read", "update"] }
HCL
  local token_audience="${K8S_TOKEN_AUDIENCE:-https://kubernetes.default.svc.cluster.local}"
  local role_cmd
  printf -v role_cmd 'vault write "auth/kubernetes/role/%s" bound_service_account_names="%s" bound_service_account_namespaces="%s" policies="%s" ttl=1h audience="%s"' \
    "$role" "$service_account" "$service_namespace" "$policy" "$token_audience"
  _vault_exec "$ns" "$role_cmd" "$release"
}

# _vault_build_parent_metadata_policy
# Appends parent-path metadata policy blocks to an existing policy HCL string.
# Sets global: _VAULT_PARENT_POLICY_HCL (appended)
# Args: $1=mount_trim $2=secret_trim $3=metadata_path (to skip if already present)
function _vault_build_parent_metadata_policy() {
   local mount_trim="$1" secret_trim="$2" metadata_path="$3"

   local parent="${secret_trim%/*}"
   while [[ -n "$parent" && "$parent" != "$secret_trim" ]]; do
      local parent_metadata="${mount_trim}/metadata/${parent}"
      if [[ "$parent_metadata" != "$metadata_path" ]]; then
         _VAULT_PARENT_POLICY_HCL+=$'\n'
         _VAULT_PARENT_POLICY_HCL+=$(cat <<EOF
path "${parent_metadata}" {
  capabilities = ["read", "list"]
}
EOF
)
      fi
      [[ "$parent" == "${parent%/*}" ]] && break
      parent="${parent%/*}"
   done
}

function _vault_seed_ldap_service_accounts() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local mount="${LDAP_VAULT_KV_MOUNT:-secret}"
   local secret_path="${LDAP_JENKINS_SERVICE_ACCOUNT_VAULT_PATH:-ldap/service-accounts/jenkins-admin}"
   local username="${LDAP_JENKINS_SERVICE_ACCOUNT_USERNAME:-jenkins-admin}"
   local group_cn="${LDAP_JENKINS_SERVICE_ACCOUNT_GROUP:-it develop}"
   local username_key="${LDAP_JENKINS_SERVICE_ACCOUNT_USERNAME_KEY:-username}"
   local password_key="${LDAP_JENKINS_SERVICE_ACCOUNT_PASSWORD_KEY:-password}"
   local group_key="${LDAP_JENKINS_SERVICE_ACCOUNT_GROUP_KEY:-group_cn}"
   local policy="${LDAP_JENKINS_SERVICE_ACCOUNT_POLICY:-jenkins-ldap-service-account}"
   local description="${LDAP_JENKINS_SERVICE_ACCOUNT_DESCRIPTION:-Jenkins LDAP service account}"

   local mount_trim="${mount%/}"
   local secret_trim="${secret_path#/}"
   secret_trim="${secret_trim%/}"

   [[ -z "$mount_trim" ]] && _err "[vault] KV mount required for LDAP service account seed"
   [[ -z "$secret_trim" ]] && _err "[vault] LDAP service account path required"
   [[ -z "$policy" ]] && _err "[vault] LDAP service account policy name required"

   local full_path="${mount_trim}/${secret_trim}"
   local pod="${release}-0"

   _vault_login "$ns" "$release"

   local check_cmd=""
   printf -v check_cmd 'vault kv get -format=json %q >/dev/null 2>&1' "$full_path"

   local secret_exists=0
   _vault_exec --no-exit "$ns" "$check_cmd" "$release" >/dev/null 2>&1 && secret_exists=1

   if (( !secret_exists )); then
      local password=""
      password=$(_no_trace bash -c 'openssl rand -base64 24 | tr -d "\n"' 2>/dev/null || true)
      [[ -z "$password" ]] && _err "[vault] failed to generate password for ${full_path}"

      local _seed_json
      _seed_json=$(printf '%s' "$password" | jq -Rsc \
         --arg username_key "$username_key" \
         --arg username "$username" \
         --arg password_key "$password_key" \
         --arg group_key "$group_key" \
         --arg group_cn "$group_cn" \
         --arg description "$description" \
         '. as $password | {($username_key):$username,($password_key):$password,($group_key):$group_cn} + (if $description == "" then {} else {description:$description} end)') || {
         _err "[vault] failed to seed service account secret at ${full_path}"
         return 1
      }
      if ! printf '%s' "$_seed_json" | _no_trace _vault_exec_stream --stdin "$ns" "$release" -- vault kv put "$full_path" -; then
         _err "[vault] failed to seed service account secret at ${full_path}"
      fi
      _info "[vault] seeded LDAP service account secret ${full_path}"
   else
      _info "[vault] service account secret ${full_path} already present; skipping seed"
   fi

   local data_path="${mount_trim}/data/${secret_trim}"
   local metadata_path="${mount_trim}/metadata/${secret_trim}"
   local policy_hcl
   policy_hcl=$(cat <<EOF
path "${data_path}" {
  capabilities = ["read"]
}
path "${metadata_path}" {
  capabilities = ["read", "list"]
}
EOF
)

   _VAULT_PARENT_POLICY_HCL=""
   _vault_build_parent_metadata_policy "$mount_trim" "$secret_trim" "$metadata_path"
   policy_hcl+="$_VAULT_PARENT_POLICY_HCL"

   if ! printf '%s\n' "$policy_hcl" | _no_trace _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- vault policy write "$policy" -; then
      _err "[vault] failed to write policy ${policy}"
   fi
   _info "[vault] ensured policy ${policy} for ${data_path}"
}

function _is_vault_pki_mounted() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}" path="${3:-pki}"
   _vault_exec --no-exit "$ns" "vault secrets list -format=json" "$release" |
      jq -e --arg PATH "${path}/" 'has($PATH) and .[$PATH].type == "pki"' >/dev/null 2>&1
}

function _vault_enable_pki() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local path="${3:-${VAULT_PKI_PATH:-pki}}"

   if ! _is_vault_pki_mounted "$ns" "$release" "$path"; then
      _vault_login "$ns" "$release"
      _vault_exec "$ns" "vault secrets enable -path=$path pki" "$release" || \
         _err "[vault] failed to enable pki at $path"
   fi

   _vault_exec "$ns" \
      "vault secrets tune -max-lease-ttl=${VAULT_PKI_MAX_TTL:-87600h} $path" "$release"
}

function _vault_pki_config_urls() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local path="${3:-${VAULT_PKI_PATH:-pki}}"
   local host="${release}.${ns}.svc"
   local base="http://${host}:8200"

   _vault_exec "$ns" \
      "vault write $path/config/urls \
        issuing_certificates=\"${base}/v1/${path}/ca\" \
        crl_distribution_points=\"${base}/v1/${path}/crl\"" "$release" || \
        _err "[vault] failed to configure pki URLs"
}

function _vault_ensure_pki_root_ca() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local path="${3:-${VAULT_PKI_PATH:-pki}}"
   local cn="${4:-${VAULT_PKI_CN:-dev.k3d.internal}}" ttl="${5:-${VAULT_PKI_MAX_TTL:-87600h}}"

   if _vault_exec --no-exit "$ns" "vault read -format=json $path/cert/ca" "$release" >/dev/null 2>&1; then
      _info "[vault] root CA already exists at $path, skipping creation"
      return 0
   fi

   _vault_exec "$ns" \
      "vault write -format=json $path/root/generate/internal \
        common_name=\"$cn\" ttl=\"$ttl\"" "$release" >/dev/null 2>&1 || \
        _err "[vault] failed to create root CA at $path"
}

function _vault_upsert_pki_role() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local path="${3:-${VAULT_PKI_PATH:-pki}}"
   local role="${4:-${VAULT_PKI_ROLE:-jenkins-tls}}"
   local ttl="${5:-${VAULT_PKI_ROLE_TTL:-720h}}"
   local allowed="${6:-${VAULT_PKI_ALLOWED:-}}"
   local enforce_hostnames="${7:-${VAULT_PKI_ENFORCE_HOSTNAMES:-true}}"

   local args=()
   if [[ -n "$allowed" ]]; then
      args+=("allowed_domains=${allowed}")
      [[ "$allowed" == *","* ]] || [[ "$allowed" == *"*"* ]] || args+=("allow_subdomains=true")
   else
      args+=("allow_any_name=true")
   fi
   args+=("enforce_hostnames=${enforce_hostnames}")
   args+=("max_ttl=${ttl}")

   _vault_exec "$ns" \
      "vault write $path/roles/$role ${args[*]}" "$release" || \
      _err "[vault] failed to create/update role $role at $path"
}

function _vault_post_revoke_request() {
   local method="$1" path="$2" payload="$3" ns="$4" release="$5"

   if [[ "$method" != "POST" ]]; then
      return 1
   fi

   local serial=$(printf '%s' "$payload" | jq -r '.serial_number // empty')
   if [[ -z "$serial" ]]; then
      _err "[vault] missing serial_number in payload"
   fi

   local mount="${path%/revoke}" serial_plain="${serial//:/}"
   if ! _vault_exec --no-exit "$ns" "vault read -format=json ${mount}/cert/${serial_plain}" >/dev/null 2>&1; then
      _warn "[vault] certificate with serial_number $serial not found at $mount/cert/"
      return 0
   fi

   if ! _vault_exec "$ns" "VAULT_HTTP_DEBUG=\${VAULT_HTTP_DEBUG:-1} vault write ${path} serial_number=${serial}" "$release"; then
      _warn "[vault] failed to revoke certificate with serial_number $serial at ${path}"
      return 1
   fi

   return 0
}

function _vault_issue_pki_tls_secret() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local path="${3:-${VAULT_PKI_PATH:-pki}}"
   local role="${4:-${VAULT_PKI_ROLE:-jenkins-tls}}"
   local host="${5:-${VAULT_PKI_LEAF_HOST:-jenkins.dev.k3d.internal}}"
   local secret_ns="${6:-${VAULT_PKI_SECRET_NS:-istio-system}}"
   local secret_name="${7:-${VAULT_PKI_SECRET_NAME:-jenkins-tls}}"

   local existing_serial="" existing_cert_file=""
   local secret_json cert_b64
   if secret_json=$(_kubectl -n "$secret_ns" get secret "$secret_name" -o json 2>/dev/null); then
      cert_b64=$(printf '%s' "$secret_json" | jq -r '.data["tls.crt"] // empty')
      if [[ -n "$cert_b64" ]]; then
         existing_cert_file=$(mktemp -t vault-existing-cert.XXXXXX)
         trap '$(_cleanup_trap_command "$existing_cert_file")' EXIT TERM
         if printf '%s' "$cert_b64" | base64 -d >"$existing_cert_file" 2>/dev/null; then
            if ! existing_serial=$(_vault_pki_extract_certificate_serial "$existing_cert_file"); then
               existing_serial=""
            fi
         else
            existing_cert_file=""
         fi
      fi
   fi

   local json="$(_vault_exec "$ns" "vault write -format=json ${path}/issue/${role} common_name=\"${host}\" alt_names=\"${host}\" ttl=\"${VAULT_PKI_ROLE_TTL:-720h}\"" "$release")"

   # Extract leaf cert, key, and CA chain
   local cert=$(printf '%s' "$json" | jq -r '.data.certificate')
   local key=$(printf '%s' "$json" | jq -r '.data.private_key')
   local ca=$(printf '%s' "$json" | jq -r '.data.issuing_ca')

   if [[ -z "$cert" || -z "$key" || -z "$ca" ]]; then
      _err "[vault] failed to issue certificate from role $role at $path"
   fi

   local manifest
   manifest="$(mktemp -t vault-pki-secret.XXXXXX)"
   trap '$(_cleanup_trap_command "$manifest" "$existing_cert_file")' EXIT TERM

   {
      printf 'apiVersion: v1\n'
      printf 'kind: Secret\n'
      printf 'metadata:\n'
      printf '  name: %s\n' "$secret_name"
      printf '  namespace: %s\n' "$secret_ns"
      printf 'type: kubernetes.io/tls\n'
      printf 'stringData:\n'
      printf '  tls.crt: |\n'
      printf '%s\n' "$cert" | sed 's/^/    /'
      printf '  tls.key: |\n'
      printf '%s\n' "$key" | sed 's/^/    /'
      printf '  ca.crt: |\n'
      printf '%s\n' "$ca" | sed 's/^/    /'
   } >"$manifest"

   _kubectl apply -f "$manifest" || \
      _err "[vault] failed to apply TLS secret manifest ${secret_ns}/${secret_name}"

   _cleanup_on_success "$manifest"
   if [[ -n "$existing_cert_file" ]]; then
      _cleanup_on_success "$existing_cert_file"
   fi
   trap - EXIT TERM

   if [[ -n "$existing_serial" ]]; then
      if ! _vault_pki_revoke_certificate_serial "$existing_serial" "$path" _vault_post_revoke_request "$ns" "$release"; then
         _warn "[vault] failed to revoke previous certificate serial $existing_serial"
      fi
   fi
}

# Verifies PKI mount and role exist; call _err to exit on failure.
function _is_vault_pki_ready() {
  local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
  local path="${3:-${VAULT_PKI_PATH:-pki}}" role="${4:-${VAULT_PKI_ROLE:-jenkins-tls}}"

  # mount present?
  _vault_exec "$ns" "vault secrets list -format=json" "$release" \
    | jq -e --arg p "${path}/" 'has($p)' >/dev/null 2>&1 \
    || _err "[vault] PKI mount '${path}/' not found (ns=${ns}, release=${release})"

  # role present?
  _vault_exec "$ns" "vault list -format=json ${path}/roles" "$release" \
    | jq -e --arg r "$role" '.[] | select(. == $r)' >/dev/null 2>&1 \
    || _err "[vault] PKI role '${role}' not found at ${path}/roles"
}
function _vault_setup_pki() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local path="${3:-${VAULT_PKI_PATH:-pki}}"
   local ca_cn="${4:-${VAULT_PKI_CN:-dev.k3d.internal}}"
   local allowd="${5:-${VAULT_PKI_ALLOWED:-}}"
   local role_ttl="${6:-${VAULT_PKI_ROLE_TTL:-720h}}"
   local role="${7:-${VAULT_PKI_ROLE:-jenkins-tls}}"

   if [[ "${VAULT_ENABLE_PKI:-0}" != 1 ]]; then
      _info "[vault] PKI setup disabled (VAULT_ENABLE_PKI=0), skipping"
      return 0
   fi

   _vault_enable_pki "$ns" "$release" "$path"
   _vault_pki_config_urls "$ns" "$release" "$path"
   _vault_ensure_pki_root_ca "$ns" "$release" "$path" "$ca_cn" "$VAULT_PKI_MAX_TTL"
   _vault_upsert_pki_role "$ns" "$release" "$path" "$role" "$role_ttl" "$allowd"

}

function _vault_pki_issue_tls_secret() {
   local ns="${1:-$VAULT_NS_DEFAULT}" release="${2:-$VAULT_RELEASE_DEFAULT}"
   local path="${3:-${VAULT_PKI_PATH:-pki}}"
   local role="${4:-${VAULT_PKI_ROLE:-jenkins-tls}}"
   local host="${5:-${VAULT_PKI_LEAF_HOST:-jenkins.dev.k3d.internal}}"
   local secret_ns="${6:-${VAULT_PKI_SECRET_NS:-istio-system}}"
   local secret_name="${7:-${VAULT_PKI_SECRET_NAME:-jenkins-tls}}"

   if [[ "${VAULT_PKI_ISSUE_SECRET:-0}" -eq 0 ]]; then
      _info "[vault] PKI issue secret disabled (VAULT_PKI_ISSUE_SECRET=0), skipping"
      return 0
   fi

   _is_vault_pki_ready "$ns" "$release" "$path"

   _vault_issue_pki_tls_secret "$ns" "$release" "$path" "$role" \
      "$host" "$secret_ns" "$secret_name"

   _info "[vault] PKI setup complete (path=$path, role=$role)"
}
