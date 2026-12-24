# Hostinger: Prometheus, Alertmanager, anonymous Grafana and other NodePorts answer on the public IPv4 address

**Status:** OPEN — contained 2026-12-11 (hPanel firewall); code fix children a, b1-b3, c1, c2 LIVE-VERIFIED (c2 2026-12-20: 6443 closed, only 22 answers from outside); remaining: MinIO credential rotation (child d1, being rewritten). Found by Claude 2026-12-10 ~19:40 PST
**Priority:** P2 — lowered from P0 by the operator, 2026-12-20 ("Lower to P2", tapped on a question card): the ports are closed and checked; only the MinIO password rotation is left. Until then P0 because of: unauthenticated read of all Hostinger metrics and an
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Public ports are closed and verified live; only follow-up MinIO credential rotation remains."
unauthenticated Alertmanager API (silences can be created, so alerts can be muted), reachable from at least the
operator's home network; P0 stands unless a second vantage point shows a provider allowlist
**Introduced by:** unknown (NodePort services in `scripts/etc/helm/observability/kube-prometheus-stack-acg-values.yaml`,
`shopping-cart-infra/data-layer/minio/service.yaml`, the `shopping-cart-order` and `shopping-cart-product-catalog` apps)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** review — since 2026-12-20
**Live, child c2 (2026-12-19):** scan Secret server `https://host.k3d.internal:6443` (refreshed 15:38:26Z), exporter errors 0, all Hostinger apps Synced/Healthy. 2026-12-20: CVE scan reached Hostinger, 6443 rule removed, `make exposure-check` OK, hub reads Hostinger through the tunnel.
**Blockers:** MinIO credential rotation (child d1). Done: children a, b1-b3, c1, c2.
**Prior art:** not run (embeddings store unreachable); grep of docs/bugs, docs/security and docs/issues for the NodePort
numbers found no exposure finding; `docs/bugs/2026-08-29-loadtest-slice-f-generator.md:71` assumed NodePort 30081
"may be firewalled externally" (it is not)

## What happened

TCP connect from m4 to the Hostinger node's public IPv4 address, 2026-12-11 ~03:40Z (address never printed); IPv6
refused everything:

Open without credentials: Grafana with anonymous Viewer, the Prometheus query API, the Alertmanager API, and
node-exporter. Open but authentication-protected: the k3s API server, kubelet, MinIO. Also open: two shopping-cart app
NodePorts. Only SSH is meant to be reachable. Exact ports and answers are in the read-only probe output kept outside the
repository (session 2026-12-10/11).

Nothing in this repository reaches these NodePorts: the hub uses `kubectl port-forward` for UIs (`ps` on m5,
2026-12-10); its kubeconfig and ArgoCD reach the API on the public address :6443 (found 2026-12-11). The only references are the `nodePort:` values
themselves (`kube-prometheus-stack-acg-values.yaml:44,64,105`) and a MinIO doc that suggests the console NodePort.

## Containment (2026-12-11)

Operator set the Hostinger hPanel VPS firewall: accept TCP 22 and TCP 6443 from the operator's home address only, drop
everything else. Outside probe from m4 at 03:34Z: every NodePort, 9100, 10250, 80 and 443 dropped; 22 and 6443 answer
only because m4 is on the allowed address. The hub kept its access (node Ready, `vault-backend` Ready, 14/14 Hostinger
ArgoCD apps Synced/Healthy). 6443 has to stay allowed because the hub's `ubuntu-hostinger` kubeconfig and ArgoCD reach
the API on the public address, not through the ssh tunnel (follow-up below). Compromise check through the API: no
Alertmanager silences; Prometheus admin API off (read-only exposure); anonymous Grafana was Viewer. Risk: if the home
address changes, the hub loses Hostinger until the two rules are updated (hPanel Web Console).

## Impact

- Anyone who can reach the address reads every Hostinger metric and Grafana dashboard.
- Anyone can create Alertmanager silences, muting Hostinger's email/SMS alerts, including the planned off-host hub
  watch (`docs/plans/v1.50.0-hub-offsite-watch.md`).
- The API server, kubelet and MinIO are authentication-protected but exposed to brute force and to any future CVE.
- ACG sandboxes use the same values file, so a running sandbox with a public address has the same exposure.

## Fix direction

1. **Contain (operator) — done 2026-12-11:** hPanel firewall allows TCP 22 and 6443 from the operator's home address
   only; see Containment.
2. **Remove the exposure in code** (spec `docs/plans/v1.50.0-security-public-exposure.md`): ClusterIP for the ACG/Hostinger
   Grafana, Alertmanager and Prometheus services; anonymous Grafana off; remove the app and MinIO NodePort services in
   the shopping-cart repos; a repeatable outside exposure check.
