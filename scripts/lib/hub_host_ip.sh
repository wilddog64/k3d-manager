#!/usr/bin/env bash
# scripts/lib/hub_host_ip.sh — the Mac's address as seen from the hub's k3d server container.

function _hub_docker_host_ip() {
  local _container="${1:-k3d-k3d-cluster-server-0}"
  local _out
  _out=$(docker exec "${_container}" sh -c 'nslookup host.docker.internal 2>/dev/null' 2>/dev/null || true)
  printf '%s\n' "${_out}" \
    | awk '/^Name:/{seen=1; next} seen && /^Address/ {sub(/^Address:[[:space:]]*/, ""); if ($0 ~ /^[0-9]+(\.[0-9]+)+$/) {print; exit}}'
}

function _hub_ensure_host_k3d_internal() {
  local hub_context="$1" host_ip existing new_nodes patch_json read_status
  host_ip="$(_hub_docker_host_ip)"
  if [[ -z "${host_ip}" ]]; then
    _warn "[hub-host-ip] Could not detect host IP from host.docker.internal — CoreDNS patch skipped"
    return 0
  fi
  if existing="$(kubectl get configmap coredns -n kube-system --context "${hub_context}" -o jsonpath='{.data.NodeHosts}' 2>/dev/null)"; then
    read_status=0
  else
    read_status=$?
  fi
  if [[ "${read_status}" -ne 0 ]]; then
    _warn "[hub-host-ip] Could not read CoreDNS NodeHosts — patch skipped"
    return 0
  fi
  if printf '%s\n' "${existing}" | grep -Fx "${host_ip} host.k3d.internal" >/dev/null; then
    return 0
  fi
  new_nodes="$(printf '%s\n' "${existing}" | grep -v 'host\.k3d\.internal' || true)"
  if [[ -n "${new_nodes}" ]]; then
    new_nodes="${host_ip} host.k3d.internal"$'\n'"${new_nodes}"
  else
    new_nodes="${host_ip} host.k3d.internal"
  fi
  patch_json="$(python3 -c "import json,sys; print(json.dumps({'data':{'NodeHosts':sys.argv[1]}}))" "${new_nodes}")"
  if kubectl patch configmap coredns -n kube-system --context "${hub_context}" --type merge -p "${patch_json}" >/dev/null 2>&1; then
    if kubectl rollout restart deployment/coredns -n kube-system --context "${hub_context}" >/dev/null 2>&1; then
      kubectl rollout status deployment/coredns -n kube-system --context "${hub_context}" --timeout=30s >/dev/null 2>&1 \
        || _warn "[hub-host-ip] CoreDNS rollout status timed out — DNS may still be recovering"
    else
      _warn "[hub-host-ip] CoreDNS restart failed — hub cluster may not be running"
    fi
  else
    _warn "[hub-host-ip] CoreDNS ConfigMap patch failed — DNS may not resolve"
  fi
  return 0
}
