# Hostinger: Prometheus, Alertmanager, anonymous Grafana and other NodePorts answer on the public IPv4 address

**Status:** OPEN — found by Claude 2026-12-10 ~19:40 PST (read-only probes from m4) while sweeping public endpoints
**Priority:** P0 (proposed; Neon classifies; security track) — unauthenticated read of all Hostinger metrics and an
unauthenticated Alertmanager API (silences can be created, so alerts can be muted), reachable from at least the
operator's home network; P0 stands unless a second vantage point shows a provider allowlist
**Introduced by:** unknown (NodePort services in `scripts/etc/helm/observability/kube-prometheus-stack-acg-values.yaml`,
`shopping-cart-infra/data-layer/minio/service.yaml`, the `shopping-cart-order` and `shopping-cart-product-catalog` apps)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-10 (operator: second vantage point, then provider firewall)
**Prior art:** not run (embeddings store unreachable); grep of docs/bugs, docs/security and docs/issues for the NodePort
numbers found no exposure finding; `docs/bugs/2026-08-29-loadtest-slice-f-generator.md:71` assumed NodePort 30081
"may be firewalled externally" (it is not)

## What happened

TCP connect from m4 to the Hostinger node's public IPv4 address, 2026-12-11 ~03:40Z (address never printed); IPv6
refused everything:

| Port | Service | Answer without credentials |
|---|---|---|
| 22 | sshd | open (expected) |
| 6443 | k3s API | open; `/version` 401 |
| 10250 | kubelet | open (HTTPS) |
| 9100 | node-exporter (hostNetwork) | 200 |
| 30030 | Grafana (`acg-kube-prometheus-stack-grafana`) | 200; anonymous Viewer lists dashboards |
| 30090, 31316 | Prometheus | `/api/v1/status/buildinfo` 200 (3.1.0); `/api/v1/query` 200 (`count(up)` = 15) |
| 30093, 30382 | Alertmanager | `/api/v2/silences` 200 (no write attempted) |
| 30081 | order-service NodePort | 404 on `/` |
| 30082 | product-catalog NodePort | open |
| 30900, 30901 | MinIO API and console | API 403 AccessDenied for anonymous (credentials surface) |

Nothing in this repository reaches these NodePorts: the hub reaches Hostinger only through its ssh tunnel to
`localhost:6443` and `kubectl port-forward` (`ps` on m5, 2026-12-10). The only references are the `nodePort:` values
themselves (`kube-prometheus-stack-acg-values.yaml:44,64,105`) and a MinIO doc that suggests the console NodePort.

## Impact

- Anyone who can reach the address reads every Hostinger metric and Grafana dashboard.
- Anyone can create Alertmanager silences, muting Hostinger's email/SMS alerts, including the planned off-host hub
  watch (`docs/plans/v1.50.0-hub-offsite-watch.md`).
- The API server, kubelet and MinIO are authentication-protected but exposed to brute force and to any future CVE.
- ACG sandboxes use the same values file, so a running sandbox with a public address has the same exposure.

## Fix direction

1. **Contain now (operator):** Hostinger VPS firewall in hPanel: allow inbound TCP 22 only (from anywhere, or from the
   operator's addresses), drop the rest. Stateful outbound traffic and the ssh tunnels keep working. Then a read-only
   recheck from outside (the check in the fix spec).
2. **Remove the exposure in code** (spec `docs/plans/v1.50.0-security-public-exposure.md`): ClusterIP for the ACG/Hostinger
   Grafana, Alertmanager and Prometheus services; anonymous Grafana off; remove the app and MinIO NodePort services in
   the shopping-cart repos; a repeatable outside exposure check.
