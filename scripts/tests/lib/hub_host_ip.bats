#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../../lib/hub_host_ip.sh"
}

@test "hub host resolver selects the IPv4 answer after Name" {
  run grep -F 'seen && /^Address/' "${BATS_TEST_DIRNAME}/../../lib/hub_host_ip.sh"
  [ "${status}" -eq 0 ]
  docker() {
    cat <<'EOF'
Server: 192.168.97.1
Address: 192.168.97.1:53

Non-authoritative answer:

Name: host.docker.internal
Address: 0.250.250.254
EOF
  }
  run _hub_docker_host_ip
  [ "${status}" -eq 0 ]
  [ "${output}" = "0.250.250.254" ]
}

@test "hub host resolver returns empty for NXDOMAIN" {
  docker() {
    cat <<'EOF'
Server: 192.168.97.1
Address: 192.168.97.1:53
** server can't find host.docker.internal: NXDOMAIN
EOF
  }
  run _hub_docker_host_ip
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "hub host resolver returns empty when docker fails" {
  docker() { return 1; }
  run _hub_docker_host_ip
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "hub host resolver skips IPv6 and selects IPv4" {
  docker() {
    cat <<'EOF'
Name: host.docker.internal
Address: fe80::1
Address: 0.250.250.254
EOF
  }
  run _hub_docker_host_ip
  [ "${status}" -eq 0 ]
  [ "${output}" = "0.250.250.254" ]
}

@test "hub host resolver source contains no getent" {
  run bash -c 'set +e; grep -c getent "${1}"; test $? -eq 1' _ "${BATS_TEST_DIRNAME}/../../lib/hub_host_ip.sh"
  [ "${status}" -eq 0 ]
  [ "${output}" -eq 0 ]
}

@test "host NodeHosts already contains exact address without restart" {
  NODEHOSTS='203.0.113.10 host.k3d.internal'
  local calls="$BATS_TEST_TMPDIR/nodehosts.log"
  docker() { printf 'Name: host.docker.internal\nAddress: 203.0.113.10\n'; }
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in *'get configmap coredns'*) printf '%s' "$NODEHOSTS" ;; esac
  }
  _warn() { printf '%s\n' "$*" >&2; }
  _hub_ensure_host_k3d_internal k3d-k3d-cluster
  [ -s "$calls" ]
  run grep -E 'patch configmap|rollout restart' "$calls"
  [ "$status" -eq 1 ]
}

@test "host NodeHosts adds missing entry once and preserves other entries" {
  NODEHOSTS='192.0.2.20 other.internal'
  local calls="$BATS_TEST_TMPDIR/nodehosts.log"
  : > "$calls"
  docker() { printf 'Name: host.docker.internal\nAddress: 203.0.113.10\n'; }
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in
      *'get configmap coredns'*) printf '%s' "$NODEHOSTS" ;;
      *'patch configmap coredns'*)
        while [[ $# -gt 0 ]]; do
          if [[ "$1" == "-p" ]]; then printf '%s' "$2" | jq -r '.data.NodeHosts' > "$BATS_TEST_TMPDIR/patched-nodes"; break; fi
          shift
        done
        return 0
        ;;
      *) return 0 ;;
    esac
  }
  _warn() { printf '%s\n' "$*" >&2; }
  _hub_ensure_host_k3d_internal k3d-k3d-cluster
  [ "$(grep -cE 'patch configmap coredns' "$calls")" -eq 1 ]
  [ "$(grep -cE 'rollout restart deployment/coredns' "$calls")" -eq 1 ]
  [[ "$(cat "$BATS_TEST_TMPDIR/patched-nodes")" == *'192.0.2.20 other.internal'* ]] || false
}

@test "host NodeHosts replaces old address without duplicate hostname" {
  NODEHOSTS=$'192.0.2.10 host.k3d.internal\n192.0.2.20 other.internal'
  local calls="$BATS_TEST_TMPDIR/nodehosts.log"
  : > "$calls"
  docker() { printf 'Name: host.docker.internal\nAddress: 203.0.113.10\n'; }
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in
      *'get configmap coredns'*) printf '%s' "$NODEHOSTS" ;;
      *'patch configmap coredns'*)
        while [[ $# -gt 0 ]]; do
          if [[ "$1" == "-p" ]]; then printf '%s' "$2" | jq -r '.data.NodeHosts' > "$BATS_TEST_TMPDIR/patched-nodes"; break; fi
          shift
        done
        return 0
        ;;
      *) return 0 ;;
    esac
  }
  _warn() { printf '%s\n' "$*" >&2; }
  _hub_ensure_host_k3d_internal k3d-k3d-cluster
  [[ "$(cat "$BATS_TEST_TMPDIR/patched-nodes")" == *'203.0.113.10 host.k3d.internal'* ]] || false
  [[ "$(cat "$BATS_TEST_TMPDIR/patched-nodes")" != *'192.0.2.10 host.k3d.internal'* ]] || false
  [ "$(grep -oE 'host\.k3d\.internal' "$BATS_TEST_TMPDIR/patched-nodes" | wc -l | tr -d ' ')" -eq 1 ]
}

@test "host NodeHosts is not patched when it cannot be read" {
  local calls="$BATS_TEST_TMPDIR/nodehosts.log"
  : > "$calls"
  docker() { printf 'Name: host.docker.internal\nAddress: 203.0.113.10\n'; }
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in *'get configmap coredns'*) return 1 ;; *) return 0 ;; esac
  }
  _warn() { printf '%s\n' "$*" >&2; }
  run_with_errexit() { set -e; _hub_ensure_host_k3d_internal k3d-k3d-cluster; printf continued; }
  run run_with_errexit
  [ "$status" -eq 0 ]
  [[ "$output" == *'Could not read CoreDNS NodeHosts — patch skipped'* ]] || false
  [[ "$output" == *continued ]] || false
  run grep -E 'patch configmap|rollout restart' "$calls"
  [ "$status" -eq 1 ]
}

@test "host NodeHosts that is empty is still patched" {
  NODEHOSTS=''
  local calls="$BATS_TEST_TMPDIR/nodehosts.log"
  : > "$calls"
  docker() { printf 'Name: host.docker.internal\nAddress: 203.0.113.10\n'; }
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in
      *'get configmap coredns'*) return 0 ;;
      *'patch configmap coredns'*)
        while [[ $# -gt 0 ]]; do
          if [[ "$1" == "-p" ]]; then printf '%s' "$2" | jq -r '.data.NodeHosts' > "$BATS_TEST_TMPDIR/patched-nodes"; break; fi
          shift
        done
        return 0
        ;;
      *) return 0 ;;
    esac
  }
  _warn() { printf '%s\n' "$*" >&2; }
  _hub_ensure_host_k3d_internal k3d-k3d-cluster
  [ "$(grep -cE 'patch configmap coredns' "$calls")" -eq 1 ]
  [ "$(cat "$BATS_TEST_TMPDIR/patched-nodes")" = '203.0.113.10 host.k3d.internal' ]
}

@test "host NodeHosts warns but succeeds without address or after patch failure" {
  local calls="$BATS_TEST_TMPDIR/nodehosts.log"
  : > "$calls"
  docker() { return 1; }
  kubectl() {
    printf '%s\n' "$*" >> "$calls"
    case "$*" in *'get configmap coredns'*) return 0 ;; *) return 1 ;; esac
  }
  _warn() { printf '%s\n' "$*" >&2; }
  run _hub_ensure_host_k3d_internal k3d-k3d-cluster
  [ "$status" -eq 0 ]
  [[ "$output" == *'CoreDNS patch skipped'* ]] || false
  docker() { printf 'Name: host.docker.internal\nAddress: 203.0.113.10\n'; }
  : > "$calls"
  run _hub_ensure_host_k3d_internal k3d-k3d-cluster
  [ "$status" -eq 0 ]
  [[ "$output" == *'ConfigMap patch failed'* ]] || false
}
