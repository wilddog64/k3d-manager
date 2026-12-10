# Blind review brief — tw-stock-demo v0.0.21 child A: demo host infrastructure

**Status:** review brief, 2026-12-09
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "plan for build infra my kgi-vm first, but don't make it too complicate for demo time. send me intent after review by fable and neono"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md` — single-node k3s on a friend-owned VM (already
Tailscale-only, key-only SSH, ufw default-deny), the existing tw-stock-demo daily pipeline, one private Grafana, and an
empty locked-down namespace for a later broker-quote collector. Risk: medium (a host on the internet that will later
hold broker credentials). The operator asked for it to stay simple for a demo in about a month.

Background (read only): the parent plan
`docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` (Goal, Hard boundary, QuoteCom harness sections);
`docs/plans/tw-stock-demo-v0.0.11-child-a-grafana-echarts-plugin.md` (Grafana plugin proofs). The tw-stock-demo repo
is public: `deploy/`, `kustomization.yaml`, `dashboards/tw-stock-taiex.json`, `tests/test_assets.py` are the
objects the spec builds on (read them on GitHub `wilddog64/tw-stock-demo` `main` if you can, otherwise judge from the spec).

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md` | read only (review this) |
| `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`, `docs/plans/tw-stock-demo-v0.0.11-child-a-grafana-echarts-plugin.md` | read only (background) |

## Questions

1. **Exposure:** is there any path by which something on the host becomes reachable from the public internet (k3s
   API, kubelet, NodePort, ServiceLB, hostPort, Grafana)? Is `nodeport-addresses=100.64.0.0/10` plus ufw enough, and
   is anything in D1 wrong about how kube-proxy, ufw and k3s interact?
2. **Credential isolation:** can the `deployer` identity (or anything Claude runs) read, or later reach, secrets in
   `kgi-collector`? Is the Role too broad (e.g. `pods` create in `stock-demo` lets it mount `stock-demo` secrets —
   acceptable?)? Any secret-handling gap in D3/D4 (argv, logs, token lifetime, kubeconfig file)?
3. **Simplicity:** anything here not needed for a first demo, or anything missing that will bite during the demo
   (Grafana plugin download, backfill on first start, time zone, disk, CronJob schedule, upgrades)?
4. **Acceptance:** is every `must_not` red on the pre-fix code or marked invariant, with a test that would catch it? Is
   each evidence `intent` true to what the check shows? Missing tests? Is the Files table complete?
5. **Contracts:** are the Contract readers complete (secret keys, datasource uid, NodePort)?

## Output

A list of findings, each `BLOCKING | SHOULD FIX | NIT`, with spec section and a one-line fix. End with a verdict:
`READY`, `READY WITH FIXES`, or `NEEDS REWORK`.
