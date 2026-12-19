#!/usr/bin/env bats
setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME/.kube"
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ]
  SCRIPT_DIR="$REPO/scripts"
  source "$REPO/scripts/lib/providers/k3s-hostinger.sh"
  _HOSTINGER_KUBE_CONTEXT=ubuntu-hostinger
  _HOSTINGER_KUBECONFIG="$BATS_TEST_TMPDIR/hostinger.config"
  HOSTINGER_HOST=srv.example
  _HOSTINGER_SSH_USER=ubuntu
  _info() { :; }
  _warn() { :; }
  _dry_guard() { local description="$1"; shift; _dry_run_active && return 0; "$@"; }
  _dry_run_active() { return 1; }
}

@test "k3sup install asks for the host SAN and pinned version" {
  _hostinger_resolve_ip() { printf '203.0.113.10'; }
  _ensure_k3sup() { :; }
  _run_command() { printf '%s\n' "$*"; }
  run _hostinger_k3sup_install srv.example ubuntu /tmp/key
  [ "$status" -eq 0 ]
  [[ "$output" == *"--tls-san host.k3d.internal"* ]] || false
  [[ "$output" == *"--k3s-version v1.36.5+k3s1"* ]] || false
  HOSTINGER_K3S_VERSION=v9.9.9+k3s1 run _hostinger_k3sup_install srv.example ubuntu /tmp/key
  [ "$status" -eq 0 ]
  [[ "$output" == *"--k3s-version v9.9.9+k3s1"* ]] || false
}

@test "port wait fails closed and succeeds when nc answers" {
  nc() { return 1; }
  HOSTINGER_TUNNEL_WAIT_SECONDS=2
  run _hostinger_wait_tunnel_port
  [ "$status" -eq 1 ]
  [[ "$output" == *6443* ]] || false
  count=0
  nc() { (( ++count >= 2 )); }
  run _hostinger_wait_tunnel_port
  [ "$status" -eq 0 ]
}

@test "pointing both scratch kubeconfigs at the tunnel preserves CA and current contexts" {
  REAL_KUBECTL_BIN=""
  for candidate in /opt/homebrew/bin/kubectl /usr/local/bin/kubectl /usr/bin/kubectl; do
    if [ -x "$candidate" ]; then
      REAL_KUBECTL_BIN="$candidate"
      break
    fi
  done
  [ -n "$REAL_KUBECTL_BIN" ]
  kubectl() { "$REAL_KUBECTL_BIN" "$@"; }
  tunnel_start() { :; }
  nc() { return 0; }
  _hub_ensure_host_k3d_internal() { :; }
  export KUBECONFIG="$HOME/.kube/config"
  [ "$KUBECONFIG" = "$BATS_TEST_TMPDIR/home/.kube/config" ]
  cat > "$KUBECONFIG" <<'EOF'
apiVersion: v1
kind: Config
current-context: hub-current
clusters:
- name: ubuntu-hostinger
  cluster:
    server: https://203.0.113.10:6443
    certificate-authority-data: Y2E=
contexts:
- name: ubuntu-hostinger
  context:
    cluster: ubuntu-hostinger
    user: host-user
- name: hub-current
  context:
    cluster: ubuntu-hostinger
    user: host-user
users:
- name: host-user
  user:
    token: fixture
EOF
  cp "$KUBECONFIG" "$_HOSTINGER_KUBECONFIG"
  [ -f "$_HOSTINGER_KUBECONFIG" ]
  _hostinger_point_hub_at_tunnel
  [ "$(kubectl config view --raw -o jsonpath='{.clusters[?(@.name=="ubuntu-hostinger")].cluster.server}')" = "https://127.0.0.1:6443" ]
  [ "$(kubectl config view --raw -o jsonpath='{.clusters[?(@.name=="ubuntu-hostinger")].cluster.certificate-authority-data}')" = "Y2E=" ]
  [ "$(kubectl config current-context)" = "hub-current" ]
  [ "$(kubectl --kubeconfig "$_HOSTINGER_KUBECONFIG" config current-context)" = "hub-current" ]
  [ "$(kubectl --kubeconfig "$_HOSTINGER_KUBECONFIG" config view --raw -o jsonpath='{.clusters[?(@.name=="ubuntu-hostinger")].cluster.server}')" = "https://127.0.0.1:6443" ]
}

@test "pointing kubeconfigs at the same tunnel is byte-idempotent" {
  REAL_KUBECTL_BIN=""
  for candidate in /opt/homebrew/bin/kubectl /usr/local/bin/kubectl /usr/bin/kubectl; do
    if [ -x "$candidate" ]; then
      REAL_KUBECTL_BIN="$candidate"
      break
    fi
  done
  [ -n "$REAL_KUBECTL_BIN" ]
  kubectl() { "$REAL_KUBECTL_BIN" "$@"; }
  tunnel_start() { :; }
  nc() { return 0; }
  _hub_ensure_host_k3d_internal() { :; }
  export KUBECONFIG="$HOME/.kube/config"
  [ "$KUBECONFIG" = "$BATS_TEST_TMPDIR/home/.kube/config" ]
  cat > "$KUBECONFIG" <<'EOF'
apiVersion: v1
kind: Config
current-context: ubuntu-hostinger
clusters:
- name: ubuntu-hostinger
  cluster:
    server: https://203.0.113.10:6443
    certificate-authority-data: Y2E=
contexts:
- name: ubuntu-hostinger
  context:
    cluster: ubuntu-hostinger
    user: host-user
users:
- name: host-user
  user:
    token: fixture
EOF
  cp "$KUBECONFIG" "$_HOSTINGER_KUBECONFIG"
  _hostinger_point_hub_at_tunnel
  cp "$KUBECONFIG" "$BATS_TEST_TMPDIR/first.config"
  cp "$_HOSTINGER_KUBECONFIG" "$BATS_TEST_TMPDIR/first-hostinger.config"
  _hostinger_point_hub_at_tunnel
  cmp -s "$KUBECONFIG" "$BATS_TEST_TMPDIR/first.config"
  cmp -s "$_HOSTINGER_KUBECONFIG" "$BATS_TEST_TMPDIR/first-hostinger.config"
}

@test "dry run starts no tunnel and does not wait" {
  DRY_RUN=1
  tunnel_start() { touch "$BATS_TEST_TMPDIR/tunnel-called"; }
  nc() { touch "$BATS_TEST_TMPDIR/nc-called"; }
  _dry_run_active() { return 0; }
  _hostinger_point_hub_at_tunnel
  [ ! -e "$BATS_TEST_TMPDIR/tunnel-called" ]
  [ ! -e "$BATS_TEST_TMPDIR/nc-called" ]
}

@test "tunnel start receives the Hostinger destination and restores scope" {
  export TUNNEL_SSH_HOST=previous TUNNEL_SCOPE=previous-scope
  tunnel_start() {
    printf '%s|%s|%s\n' "$TUNNEL_SSH_HOST" "$TUNNEL_SCOPE" "$TUNNEL_FORCE_HOST" > "$BATS_TEST_TMPDIR/tunnel.log"
  }
  nc() { return 0; }
  _hostinger_rewrite_hub_kubeconfigs() { printf '%s\n' "$1" > "$BATS_TEST_TMPDIR/server.log"; }
  _hub_ensure_host_k3d_internal() { return 0; }
  _hostinger_point_hub_at_tunnel
  [ "$(cat "$BATS_TEST_TMPDIR/tunnel.log")" = "ubuntu@srv.example||1" ]
  [ "$TUNNEL_SSH_HOST" = "previous" ]
  [ "$TUNNEL_SCOPE" = "previous-scope" ]
  [ "$(cat "$BATS_TEST_TMPDIR/server.log")" = "https://127.0.0.1:6443" ]
}

@test "deploy points the hub at the tunnel before the first kubectl" {
  local calls="$BATS_TEST_TMPDIR/deploy.log" key="$BATS_TEST_TMPDIR/ssh-key"
  : > "$calls"
  : > "$key"
  _HOSTINGER_SSH_KEY="$key"
  _hostinger_wait_for_ssh() { printf 'ssh_wait\n' >> "$calls"; }
  _hostinger_k3sup_install() { printf 'install\n' >> "$calls"; }
  _hostinger_merge_kubeconfig() { printf 'merge\n' >> "$calls"; }
  tunnel_start() { printf 'tunnel_start\n' >> "$calls"; }
  nc() { printf 'nc %s\n' "$*" >> "$calls"; return 0; }
  kubectl() {
    printf 'kubectl %s\n' "$*" >> "$calls"
    case "$*" in
      *"config set-cluster"*) return 0 ;;
      *"get nodes --no-headers"*) printf 'host-node\n'; return 0 ;;
      *"get nodes"*) printf 'host-node Ready\n'; return 0 ;;
      *) return 0 ;;
    esac
  }
  _hub_ensure_host_k3d_internal() { printf 'nodehosts\n' >> "$calls"; }
  _hostinger_register_cluster() { printf 'register\n' >> "$calls"; }
  _acg_record_provider() { printf 'record\n' >> "$calls"; }
  _hostinger_ensure_cni_ipam_sweep() { printf 'cni\n' >> "$calls"; }
  run _provider_k3s_hostinger_deploy_cluster --confirm
  [ "$status" -eq 0 ]
  local log first_nodes
  log="$(cat "$calls")"
  [[ "$log" == *$'merge\ntunnel_start\nnc -z 127.0.0.1 6443\nkubectl config set-cluster'* ]] || false
  first_nodes="$(printf '%s\n' "$log" | grep -nE 'kubectl --context ubuntu-hostinger get nodes$' | head -n1 | cut -d: -f1)"
  [ -n "$first_nodes" ]
  local set_line
  set_line="$(printf '%s\n' "$log" | grep -nE 'kubectl config set-cluster' | head -n1 | cut -d: -f1)"
  [ "$set_line" -lt "$first_nodes" ]
  [[ "$log" == *'kubectl --context ubuntu-hostinger get nodes'* ]] || false
  [[ "$log" == *'kubectl --context ubuntu-hostinger label node host-node'* ]] || false
  [ -s "$calls" ]
  run grep -E 'kubectl get nodes|kubectl label node' "$calls"
  [ "$status" -eq 1 ]
}

@test "refresh registration uses the real tunnel step with an existing context and no saved file" {
  local calls="$BATS_TEST_TMPDIR/refresh-existing.log"
  REAL_KUBECTL_BIN=""
  for candidate in /opt/homebrew/bin/kubectl /usr/local/bin/kubectl /usr/bin/kubectl; do
    if [ -x "$candidate" ]; then REAL_KUBECTL_BIN="$candidate"; break; fi
  done
  [ -n "$REAL_KUBECTL_BIN" ]
  export KUBECONFIG="$HOME/.kube/config"
  cat > "$KUBECONFIG" <<'EOF'
apiVersion: v1
kind: Config
current-context: ubuntu-hostinger
clusters:
- name: ubuntu-hostinger
  cluster:
    server: https://203.0.113.10:6443
    certificate-authority-data: Y2E=
contexts:
- name: ubuntu-hostinger
  context:
    cluster: ubuntu-hostinger
    user: host-user
users:
- name: host-user
  user:
    token: fixture
EOF
  [ ! -e "$_HOSTINGER_KUBECONFIG" ]
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in
      'config get-contexts ubuntu-hostinger') return 0 ;;
      *) "$REAL_KUBECTL_BIN" "$@" ;;
    esac
  }
  tunnel_start() { printf 'tunnel_start\n' >> "$calls"; }
  nc() { printf 'nc\n' >> "$calls"; return 0; }
  _hub_ensure_host_k3d_internal() { :; }
  _hostinger_register_cluster() { printf 'register\n' >> "$calls"; }
  run _provider_k3s_hostinger_refresh_registration
  [ "$status" -eq 0 ]
  [ ! -e "$_HOSTINGER_KUBECONFIG" ]
  [ "$("$REAL_KUBECTL_BIN" --kubeconfig "$KUBECONFIG" config view --raw -o jsonpath='{.clusters[?(@.name=="ubuntu-hostinger")].cluster.server}')" = "https://127.0.0.1:6443" ]
  [ "$(tail -n 1 "$calls")" = register ]
}

@test "refresh registration times out closed and waits exactly twice in the positive control" {
  local calls="$BATS_TEST_TMPDIR/refresh-timeout.log" nc_count="$BATS_TEST_TMPDIR/nc-count"
  REAL_KUBECTL_BIN=""
  for candidate in /opt/homebrew/bin/kubectl /usr/local/bin/kubectl /usr/bin/kubectl; do
    if [ -x "$candidate" ]; then REAL_KUBECTL_BIN="$candidate"; break; fi
  done
  [ -n "$REAL_KUBECTL_BIN" ]
  export KUBECONFIG="$HOME/.kube/config" HOSTINGER_TUNNEL_WAIT_SECONDS=2
  printf 'apiVersion: v1\nkind: Config\ncurrent-context: ubuntu-hostinger\nclusters:\n- name: ubuntu-hostinger\n  cluster:\n    server: https://203.0.113.10:6443\n    certificate-authority-data: Y2E=\ncontexts:\n- name: ubuntu-hostinger\n  context:\n    cluster: ubuntu-hostinger\n    user: host-user\nusers:\n- name: host-user\n  user:\n    token: fixture\n' > "$KUBECONFIG"
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in
      'config get-contexts ubuntu-hostinger') return 0 ;;
      *) "$REAL_KUBECTL_BIN" "$@" ;;
    esac
  }
  tunnel_start() { printf 'tunnel_start\n' >> "$calls"; }
  nc() {
    local attempt=0
    [ ! -f "$nc_count" ] || attempt="$(wc -l < "$nc_count" | tr -d ' ')"
    printf 'try\n' >> "$nc_count"
    attempt=$((attempt + 1))
    [[ "${NC_SUCCEED_ON:-0}" -gt 0 && "$attempt" -ge "${NC_SUCCEED_ON}" ]] && return 0
    return 1
  }
  _hub_ensure_host_k3d_internal() { :; }
  _hostinger_register_cluster() { printf 'register\n' >> "$calls"; }
  : > "$nc_count"
  run _provider_k3s_hostinger_refresh_registration
  [ "$status" -ne 0 ]
  [[ "$output" == *6443* ]] || false
  [ -s "$calls" ]
  run grep -E 'config set-cluster' "$calls"
  [ "$status" -eq 1 ]
  [ -s "$calls" ]
  run grep -E '^register$' "$calls"
  [ "$status" -eq 1 ]
  [ "$(wc -l < "$nc_count" | tr -d ' ')" -eq 2 ]
  : > "$nc_count"
  NC_SUCCEED_ON=2 run _hostinger_wait_tunnel_port
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$nc_count" | tr -d ' ')" -eq 2 ]
}

@test "refresh seeds CVE reader after registration and stops on seed failure" {
  local scratch_scripts="$BATS_TEST_TMPDIR/scratch-scripts" calls="$BATS_TEST_TMPDIR/refresh-seed.log"
  mkdir -p "$scratch_scripts/plugins"
  SCRIPT_DIR="$scratch_scripts"
  cat > "$SCRIPT_DIR/plugins/hub_recovery.sh" <<'EOF'
function _hub_recovery_seed_app_cluster_reader() {
  printf 'seed %s %s\n' "$1" "$2" >> "$HOSTINGER_REFRESH_TEST_LOG"
  [[ "${HOSTINGER_SEED_FAIL:-0}" == 0 ]] || false
}
EOF
  export HOSTINGER_REFRESH_TEST_LOG="$calls"
  : > "$_HOSTINGER_KUBECONFIG"
  _hostinger_merge_kubeconfig() { printf 'merge\n' >> "$calls"; }
  _hostinger_point_hub_at_tunnel() { printf 'tunnel\n' >> "$calls"; }
  _hostinger_register_cluster() { printf 'register\n' >> "$calls"; }
  deploy_observability_acg() { printf 'after-observability\n' >> "$calls"; }
  _hostinger_reapply_gitops_applicationsets() { printf 'after-gitops\n' >> "$calls"; }
  _hostinger_clear_stale_platform_tracking_ids() { :; }
  _hostinger_reconcile_vault_cluster_store() { :; }
  _hostinger_refresh_frontend_dns() { :; }
  _hostinger_refresh_access_layer() { :; }
  _hostinger_ensure_vault_unseal_watchdog() { :; }
  _hostinger_ensure_cni_ipam_sweep() { :; }
  kubectl() { [[ "$*" == *"--raw=/healthz"* ]] && return 0; return 1; }
  : > "$calls"
  run _provider_k3s_hostinger_refresh_cluster
  [ "$status" -eq 0 ]
  [ "$(grep -nE '^register$' "$calls" | cut -d: -f1)" -lt "$(grep -nE '^seed k3d-k3d-cluster ubuntu-hostinger$' "$calls" | cut -d: -f1)" ]
  export HOSTINGER_SEED_FAIL=1
  : > "$calls"
  run _provider_k3s_hostinger_refresh_cluster
  [ "$status" -ne 0 ]
  [[ "$(cat "$calls")" == *$'register\nseed k3d-k3d-cluster ubuntu-hostinger'* ]] || false
  [ -s "$calls" ]
  run grep -E '^after-' "$calls"
  [ "$status" -eq 1 ]
}
