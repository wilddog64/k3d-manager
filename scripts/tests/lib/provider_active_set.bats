#!/usr/bin/env bats
# scripts/tests/lib/provider_active_set.bats
# v1.28.0 parallel-multi-cloud: active-provider SET semantics + flat-state migration.

# shellcheck disable=SC1091

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  load ../test_helpers
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)/scripts"
  _info() { :; }
  _warn() { :; }
  source "${REPO_ROOT}/scripts/lib/provider.sh"
  export SCRIPT_DIR
  _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/active-provider"
  _ACG_ACTIVE_PROVIDERS_DIR="${BATS_TEST_TMPDIR}/active-providers"
  unset CLUSTER_PROVIDER
}

# --- register / list / unrecord ---

@test "_acg_record_provider writes a set marker and the legacy scalar" {
  _acg_record_provider k3s-aws
  [[ -f "${_ACG_ACTIVE_PROVIDERS_DIR}/k3s-aws" ]]
  [[ "$(cat "${_ACG_ACTIVE_PROVIDER_FILE}")" == "k3s-aws" ]]
}

@test "_acg_record_provider normalizes aliases into the set" {
  _acg_record_provider hostinger
  [[ -f "${_ACG_ACTIVE_PROVIDERS_DIR}/k3s-hostinger" ]]
}

@test "_acg_list_active_providers lists every live marker" {
  _acg_record_provider k3s-aws
  _acg_record_provider k3s-hostinger
  run _acg_list_active_providers
  [[ "${status}" -eq 0 ]]
  [[ "${output}" == *"k3s-aws"* ]]
  [[ "${output}" == *"k3s-hostinger"* ]]
}

@test "_acg_unrecord_provider removes only its own marker; siblings survive" {
  _acg_record_provider k3s-aws
  _acg_record_provider k3s-hostinger
  _acg_unrecord_provider k3s-hostinger
  [[ ! -e "${_ACG_ACTIVE_PROVIDERS_DIR}/k3s-hostinger" ]]
  [[ -f "${_ACG_ACTIVE_PROVIDERS_DIR}/k3s-aws" ]]
}

@test "_acg_unrecord_provider clears the legacy scalar only when it names that provider" {
  _acg_record_provider k3s-aws          # scalar now = k3s-aws
  _acg_record_provider k3s-hostinger    # scalar now = k3s-hostinger
  _acg_unrecord_provider k3s-aws        # scalar names hostinger, not aws
  [[ "$(cat "${_ACG_ACTIVE_PROVIDER_FILE}")" == "k3s-hostinger" ]]
  _acg_unrecord_provider k3s-hostinger  # scalar names hostinger -> cleared
  [[ ! -e "${_ACG_ACTIVE_PROVIDER_FILE}" ]]
}

@test "_acg_list_active_providers falls back to the legacy scalar when no dir markers" {
  printf '%s\n' "k3s-aws" > "${_ACG_ACTIVE_PROVIDER_FILE}"
  run _acg_list_active_providers
  [[ "${status}" -eq 0 ]]
  [[ "${output}" == "k3s-aws" ]]
}

# --- resolver: set-aware fallback (no reachable context, CLUSTER_PROVIDER unset) ---

_stub_kubectl_all_unreachable() {
  kubectl() { return 1; }
}

@test "_acg_resolve_provider uses the single live set member when offline" {
  _stub_kubectl_all_unreachable
  _acg_record_provider k3s-aws
  rm -f "${_ACG_ACTIVE_PROVIDER_FILE}"   # prove the SET, not the scalar, drives it
  [[ "$(_acg_resolve_provider)" == "k3s-aws" ]]
}

@test "_acg_resolve_provider on multiple live members falls back to the legacy scalar" {
  _stub_kubectl_all_unreachable
  _acg_record_provider k3s-aws
  _acg_record_provider k3s-hostinger     # scalar last-written = k3s-hostinger
  [[ "$(_acg_resolve_provider)" == "k3s-hostinger" ]]
}

@test "_acg_resolve_provider back-compat: legacy scalar only, no dir, resolves it" {
  _stub_kubectl_all_unreachable
  printf '%s\n' "k3s-aws" > "${_ACG_ACTIVE_PROVIDER_FILE}"
  [[ "$(_acg_resolve_provider)" == "k3s-aws" ]]
}

@test "_acg_resolve_provider defaults to k3s-hostinger with no set and no scalar" {
  _stub_kubectl_all_unreachable
  [[ "$(_acg_resolve_provider)" == "k3s-hostinger" ]]
}

# --- flat-state migration ---

@test "_acg_migrate_flat_state moves flat state under the legacy owner" {
  local base="${BATS_TEST_TMPDIR}/state"
  mkdir -p "${base}/run" "${base}/logs" "${base}/checkpoints"
  printf 'pid\n' > "${base}/run/vault-pf.pid"
  printf '%s\n' "k3s-hostinger" > "${base}/active-provider"
  _acg_migrate_flat_state "${base}" "k3s-aws"
  [[ -f "${base}/k3s-hostinger/run/vault-pf.pid" ]]
  [[ ! -e "${base}/run" ]]
}

@test "_acg_migrate_flat_state claims flat state for the run provider when its context is reachable (no marker)" {
  _acg_context_reachable() { return 0; }
  local base="${BATS_TEST_TMPDIR}/state"
  mkdir -p "${base}/logs"
  _acg_migrate_flat_state "${base}" "k3s-aws"
  [[ -d "${base}/k3s-aws/logs" ]]
}

@test "_acg_migrate_flat_state leaves flat state untouched when no marker AND run provider context unreachable" {
  _acg_context_reachable() { return 1; }
  local base="${BATS_TEST_TMPDIR}/state"
  mkdir -p "${base}/run"
  printf 'pid\n' > "${base}/run/vault-pf.pid"
  _acg_migrate_flat_state "${base}" "k3s-aws"
  [[ -f "${base}/run/vault-pf.pid" ]]          # not misattributed to k3s-aws
  [[ ! -e "${base}/k3s-aws" ]]
}

@test "_acg_migrate_flat_state is a no-op when there is no flat state" {
  local base="${BATS_TEST_TMPDIR}/state"
  mkdir -p "${base}"
  _acg_migrate_flat_state "${base}" "k3s-aws"
  [[ ! -e "${base}/k3s-aws" ]]
}

@test "_acg_migrate_flat_state skips when the target subdir already exists" {
  _acg_context_reachable() { return 0; }
  local base="${BATS_TEST_TMPDIR}/state"
  mkdir -p "${base}/run" "${base}/k3s-aws"
  printf 'pid\n' > "${base}/run/vault-pf.pid"
  _acg_migrate_flat_state "${base}" "k3s-aws"
  [[ -f "${base}/run/vault-pf.pid" ]]          # left in place, not moved
  [[ ! -e "${base}/k3s-aws/run" ]]
}

@test "_acg_provider_state_dir returns the scoped per-provider path" {
  _ACG_STATE_BASE="${BATS_TEST_TMPDIR}/base"
  [[ "$(_acg_provider_state_dir k3s-aws)" == "${BATS_TEST_TMPDIR}/base/k3s-aws" ]]
  [[ "$(_acg_provider_state_dir hostinger)" == "${BATS_TEST_TMPDIR}/base/k3s-hostinger" ]]
}

# --- Phase 4: hub bootstrap lock (mkdir-based; macOS has no flock) ---

@test "_acg_lock_acquire creates the lock and records the pid; release removes it" {
  local lk="${BATS_TEST_TMPDIR}/hub.lock"
  _acg_lock_acquire "${lk}" 5
  [[ -d "${lk}" ]]
  [[ "$(cat "${lk}/pid")" == "$$" ]]
  _acg_lock_release "${lk}"
  [[ ! -e "${lk}" ]]
}

@test "_acg_lock_acquire reclaims a stale lock whose owner is dead" {
  local lk="${BATS_TEST_TMPDIR}/hub.lock"
  mkdir "${lk}"
  sh -c 'exit 0' & local dead=$!
  wait "${dead}" 2>/dev/null || true
  printf '%s\n' "${dead}" > "${lk}/pid"
  _acg_lock_acquire "${lk}" 5
  [[ "$(cat "${lk}/pid")" == "$$" ]]   # reclaimed and now owned by us
  _acg_lock_release "${lk}"
}

@test "_acg_lock_acquire with an empty lock dir is a no-op success" {
  run _acg_lock_acquire "" 5
  [[ "${status}" -eq 0 ]]
}

@test "_acg_lock_acquire creates a missing parent directory instead of spinning" {
  local lk="${BATS_TEST_TMPDIR}/absent/state/hub.lock"
  require_timeout
  run timeout 10 bash -c 'source "$1"; _warn() { :; }; _acg_lock_acquire "$2" 600' _ "${BATS_TEST_DIRNAME}/../../lib/provider.sh" "${lk}"
  [ "$status" -eq 0 ]
  [ -d "${lk}" ]
  [ -f "${lk}/pid" ]
}

# --- Phase 3: per-provider port offset ---

@test "_acg_provider_port_offset is 0 for the default provider (k3s-aws)" {
  [[ "$(_acg_provider_port_offset k3s-aws)" == "0" ]]
  [[ "$(_acg_provider_port_offset aws)" == "0" ]]
}

@test "_acg_provider_port_offset gives distinct non-zero offsets to other providers" {
  [[ "$(_acg_provider_port_offset k3s-hostinger)" == "10" ]]
  [[ "$(_acg_provider_port_offset k3s-az)" == "20" ]]
  [[ "$(_acg_provider_port_offset k3s-gcp)" == "30" ]]
  [[ "$(_acg_provider_port_offset k3s-oci)" == "40" ]]
}

@test "_acg_provider_port_offset defaults to 0 for unknown providers" {
  [[ "$(_acg_provider_port_offset foo)" == "0" ]]
}

# --- Phase 3b: require-unambiguous-provider guard (bin) ---

@test "require-unambiguous-provider refuses when >1 live and provider not explicit" {
  local dir="${BATS_TEST_TMPDIR}/active-providers"
  mkdir -p "${dir}"; : > "${dir}/k3s-aws"; : > "${dir}/k3s-hostinger"
  run env _ACG_ACTIVE_PROVIDERS_DIR="${dir}" \
          _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/none" \
          "${REPO_ROOT}/bin/require-unambiguous-provider" 0
  [[ "${status}" -eq 3 ]]
  [[ "${output}" == *"providers are live"* ]]
  [[ "${output}" == *"k3s-aws"* ]]
}

@test "require-unambiguous-provider allows >1 live when provider is explicit" {
  local dir="${BATS_TEST_TMPDIR}/active-providers"
  mkdir -p "${dir}"; : > "${dir}/k3s-aws"; : > "${dir}/k3s-hostinger"
  run env _ACG_ACTIVE_PROVIDERS_DIR="${dir}" \
          _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/none" \
          "${REPO_ROOT}/bin/require-unambiguous-provider" 1
  [[ "${status}" -eq 0 ]]
}

@test "require-unambiguous-provider allows a single live provider" {
  local dir="${BATS_TEST_TMPDIR}/active-providers"
  mkdir -p "${dir}"; : > "${dir}/k3s-aws"
  run env _ACG_ACTIVE_PROVIDERS_DIR="${dir}" \
          _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/none" \
          "${REPO_ROOT}/bin/require-unambiguous-provider" 0
  [[ "${status}" -eq 0 ]]
}

@test "require-unambiguous-provider down allows aws plus hostinger" {
  local dir="${BATS_TEST_TMPDIR}/active-providers"
  mkdir -p "${dir}"; : > "${dir}/k3s-aws"; : > "${dir}/k3s-hostinger"
  run env MAKE_TARGET=down _ACG_ACTIVE_PROVIDERS_DIR="${dir}" \
          _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/none" \
          "${REPO_ROOT}/bin/require-unambiguous-provider" 0
  [[ "${status}" -eq 0 ]]
}

@test "require-unambiguous-provider down refuses two sandboxes plus hostinger" {
  local dir="${BATS_TEST_TMPDIR}/active-providers"
  mkdir -p "${dir}"; : > "${dir}/k3s-aws"; : > "${dir}/k3s-gcp"; : > "${dir}/k3s-hostinger"
  run env MAKE_TARGET=down _ACG_ACTIVE_PROVIDERS_DIR="${dir}" \
          _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/none" \
          "${REPO_ROOT}/bin/require-unambiguous-provider" 0
  [[ "${status}" -eq 3 ]]
  [[ "${output}" == *"2 providers are live"* ]]
  [[ "${output}" == *"k3s-aws"* ]]
  [[ "${output}" == *"k3s-gcp"* ]]
  if [[ "${output}" == *"k3s-hostinger"* ]]; then false; fi
}

@test "require-unambiguous-provider down allows hostinger only" {
  local dir="${BATS_TEST_TMPDIR}/active-providers"
  mkdir -p "${dir}"; : > "${dir}/k3s-hostinger"
  run env MAKE_TARGET=down _ACG_ACTIVE_PROVIDERS_DIR="${dir}" \
          _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/none" \
          "${REPO_ROOT}/bin/require-unambiguous-provider" 0
  [[ "${status}" -eq 0 ]]
}

@test "require-unambiguous-provider status still refuses aws plus hostinger" {
  local dir="${BATS_TEST_TMPDIR}/active-providers"
  mkdir -p "${dir}"; : > "${dir}/k3s-aws"; : > "${dir}/k3s-hostinger"
  run env MAKE_TARGET=status _ACG_ACTIVE_PROVIDERS_DIR="${dir}" \
          _ACG_ACTIVE_PROVIDER_FILE="${BATS_TEST_TMPDIR}/none" \
          "${REPO_ROOT}/bin/require-unambiguous-provider" 0
  [[ "${status}" -eq 3 ]]
}
