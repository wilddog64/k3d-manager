# Bug: HubVmMemoryLow fires on ACG sandbox nodes (rule does not filter out the `ubuntu-k3s` cluster)

**Status:** LANDED — `7d401bbd`, `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md`, checked offline by Claude 2026-12-26; live check after the next hub deploy; was: OPEN — captured 2026-11-30, not triaged
**Priority:** P2 (Neon 2026-12-05; was: P3 — false warning email; the hub VM had ~11.7 GiB available throughout; workaround: check the `cluster` label before ac)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Recurring false memory alerts fire whenever a sandbox runs; workaround is inspecting cluster labels."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** unknown (rule `scripts/etc/argocd/platform-ops/prometheusrule.yaml:12-21` predates or ignores the ACG series that carry `cluster="ubuntu-k3s"` in the hub Prometheus)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-26
**Severity:** low
**Filed:** 2026-11-30
**Detected by:** operator (Alertmanager email "1 alert for alertname=HubVmMemoryLow cluster=hub", Resolved), diagnosed by Claude read-only on m5 2026-11-30 ~09:00 PST
**Prior art:** `ls docs/bugs/*hub*memory*`, `*cluster-label*` — none; `make find-similar-docs` not run
**Affected:** `scripts/etc/argocd/platform-ops/prometheusrule.yaml:13`

## What happened

`min(node_memory_MemAvailable_bytes{job="node-exporter"})` (5-min steps, hub Prometheus):
10.2 GiB at 2026-11-29 20:20 → 1.12 at 20:30 → ~0.6 until 2026-11-30 04:15 → 11.53 at 04:20. Firing samples 02:54–04:14
in the last-6h window; resolved 04:20.

Every `node_memory_MemAvailable_bytes{job="node-exporter"}` series at 2026-11-30 03:00:

| Series | Available | Total |
|---|---|---|
| hub k3d nodes `192.168.97.2-5:9100` (no `cluster` label) | 11.70–11.84 GiB | 23.5 GiB |
| ACG `cluster="ubuntu-k3s"`, `prometheus="monitoring/acg-kube-prometheus-stack-prometheus"`, `10.0.1.136`, `10.0.1.55` | 2.12, 2.03 GiB | 3.75 GiB |
| ACG `10.0.1.205:9100` | **0.62 GiB** | 3.75 GiB |

At 08:00 only the four hub series exist (sandbox gone). Over the window `min(node_memory_AnonPages_bytes)` fell
11.3 → 1.0 GiB, the opposite of a filling hub VM; `node_vmstat_oom_kill` increase was 0. The alert labels
`cluster: hub` come from the rule itself, so the email said "hub" for an ACG node.

## Fix direction (for triage, not a spec)

Select hub series only: `min(node_memory_MemAvailable_bytes{job="node-exporter", cluster=""})` (hub series have no
`cluster` label), with an offline rule test (promtool test rules) holding one hub series above 3 GiB and one
`cluster="ubuntu-k3s"` series below: no alert; and a positive control with the hub series below. Audit other hub-scoped
rules in the same file for the same gap. Separately: ACG node `10.0.1.205` had 0.62 of 3.75 GiB available overnight;
whether the sandbox needs its own memory alert is a question for the ACG alert rules, not this one.

## Recurrence — 2026-12-01 ~20:00 PST

Operator email "1 alert for alertname=HubVmMemoryLow cluster=hub" (firing). Claude read-only on m5, hub Prometheus: the
four hub nodes (`192.168.97.2-5`) had 11.28-11.37 GiB available of 23.5 GiB; the three ACG sandbox nodes (`10.0.1.31`,
`10.0.1.63`, `10.0.1.171`, 3.75 GiB total each) had 1.79, 0.73 and 2.39 GiB. `min(node_memory_MemAvailable_bytes{job="node-exporter"})`
picks a sandbox node, so the alert fires whenever a sandbox is up. Not related to the 102-tab Chrome (that runs on the
macOS host, outside the VM).
