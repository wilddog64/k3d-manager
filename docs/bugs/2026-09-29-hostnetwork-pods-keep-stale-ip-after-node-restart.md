# Bug: after a hub node restart, host-network pods keep stale node IPs, and nothing detects or fixes it

**Branch:** `k3d-manager-v1.40.0`
**Filed:** 2026-09-29 by Claude (cloud session), from a `PrometheusDuplicateTimestamps` alert on the hub
**Status:** FIXED — Codex `72b402ea`, verified by Claude 2026-09-30 with one defect fixed in `07c61ff9`. Recovered live by the operator; the automatic path is unexercised live until the next node restart.
**Related:** `docs/bugs/2026-09-13-hub-orbstack-restart-serverlb-empty-config.md` Defect 4 (first
occurrence, `istio-cni-node`, fixed by hand, never given a durable fix)

## Evidence (2026-09-29)

- Alert `PrometheusDuplicateTimestamps` (hub, `warning`), ongoing for at least 24 h. The Prometheus log:
  `Error on ingesting samples with different value but same timestamp`
  `scrape_pool=serviceMonitor/monitoring/kube-prometheus-stack-kube-state-metrics/0 num_dropped=1`, every minute.
- The duplicate series was
  `kube_endpoint_address{endpoint="kube-prometheus-stack-prometheus-node-exporter",ip="192.168.97.5",port_number="9100"}`.
- The node-exporter pods, all `RESTARTS 1 (2d4h ago)`:

  | Node | Node InternalIP | Pod IP (hostNetwork) |
  |---|---|---|
  | server-0 | .5 | .5 |
  | agent-0 | .4 | .3 |
  | agent-1 | .3 | .5 |
  | agent-2 | .2 | .4 |

- Consequences: the Service listed `.5` twice (the duplicate) and `.2` not at all, so **agent-2 was
  not scraped**. Every other per-node series carried the wrong node's data.
- Live fix: `kubectl -n monitoring delete pod -l app.kubernetes.io/name=prometheus-node-exporter`. The
  DaemonSet recreated each pod with the correct IP. A cluster-wide check (host-network pods with
  `status.hostIP` ≠ the node's InternalIP) then came back empty.

## Root cause

When OrbStack or `k3dm-node-health-watch` restarts the k3d node containers, OrbStack can assign the
nodes different IPs. Pods restart in place, and for `hostNetwork` pods the recorded
`status.podIP`/`status.hostIP` keep the pre-restart address, so Services and EndpointSlices route by
the old addresses. Nothing in the repo compares a host-network pod's IP to its node's current IP.
The first occurrence (2026-09-13) hit `istio-cni-node`, whose readiness probe then failed. This one
hit node-exporter, which failed silently except for the duplicate-sample warning.

## Codex brief

**Goal:** detect host-network pods whose recorded IP no longer matches their node, fix them after a
node restart without a human, and let Hermes propose the same fix at any other time.

**Runs where:** Codex web is fine. Offline only: stub `kubectl`; never touch a live cluster.

**Decisions already made:** one shared script used in three places. The fix deletes **only**
DaemonSet-owned pods (their controller recreates them immediately), never bare pods and never
Deployment/StatefulSet pods. The Hermes repair is approval-gated (Phase 2), like R1–R4 and R7.

**Files to touch (only these):**
- `bin/k3dm-hostnet-drift` (new, `set -euo pipefail`): `--context CTX` (default `k3d-k3d-cluster`),
  `--json` (report), `--fix`. Reads `kubectl get nodes -o json` and `get pods -A -o json` once each.
  A pod has drifted when `spec.hostNetwork == true`, it is `Running`, and `status.hostIP` differs from
  its node's `InternalIP`. `--json` prints `{"drifted": [{"namespace","pod","node","pod_ip","node_ip","owner_kind"}]}`
  and exits 0. `--fix` deletes drifted pods whose `ownerReferences[0].kind == "DaemonSet"`, logs each
  one, logs and skips others, and exits 0 unless a delete fails.
- `scripts/plugins/hub_recovery.sh`: new step `"Host-network IP drift"` in `hub_recovery_reconcile`,
  run after `k3d serverlb upstreams`; it calls `bin/k3dm-hostnet-drift --context "$hub_context" --fix`.
  Warn on failure and continue.
- `bin/k3dm-node-health-watch`: after it restarts an agent container **and** the node is `Ready`
  again, run `bin/k3dm-hostnet-drift --context <ctx> --fix` once. Advisory paths (no restart) do not call it.
- `scripts/lib/hermes/sensors.py`: new sensor `hostnet_drift(run, state, threshold=2)` that runs
  `bin/k3dm-hostnet-drift --json` through the injected runner (as `kine` does). Healthy when
  `drifted` is empty; degraded (debounced) with evidence `"N host-network pods on stale IPs: ns/pod, …"`
  (first 3) and `data.drifted`; unknown when the probe fails. Register it in `bin/k3dm-hermes`, and
  add `"hostnet_drift": "node"` to the exporter's `target_scopes`.
- `scripts/lib/hermes/repairs.py`: `r8` "Recycle drifted host-network DaemonSet pods". Precondition:
  `hostnet_drift` degraded and at least one drifted pod has `owner_kind == "DaemonSet"`. Command
  `["bin/k3dm-hostnet-drift", "--fix"]`, `cwd: ROOT`. Blast radius: "DaemonSet pods on stale node IPs
  are recreated". `reversible: True`. `needs_scope: "local hub kubeconfig"`. Add `"r8": ("hostnet_drift",)` to `_evidence`.
- `docs/architecture/hermes-phase2-repair-scope.md` (R8 row); tests (below); `CHANGELOG.md`;
  `memory-bank/activeContext.md`, `memory-bank/progress.md`; this doc (Status → FIXED with the SHA).

**Tests (offline, stubbed `kubectl` JSON based on the 2026-09-29 table above):**
1. `bin/k3dm-hostnet-drift --json` reports exactly the three mismatched node-exporter pods, and not
   server-0's pod.
2. `--fix` deletes those three and nothing else. A drifted Deployment-owned hostNetwork pod and a bare
   pod are reported but not deleted.
3. No drift → `--fix` makes no delete calls.
4. `hub_recovery_reconcile --confirm` calls the script with `--fix` after the serverlb step, and a
   failure there does not stop recovery.
5. `node-health-watch`: a restart path calls the script once after Ready; the advisory path does not.
6. `hostnet_drift` sensor: healthy, degraded after 2 cycles, unknown on probe failure.
7. R8 is proposed only when a DaemonSet-owned pod has drifted, and its command is exactly as specified.

**Mutations:** compare `podIP` from the wrong side (or skip the comparison) → test 1 red; drop the
DaemonSet-owner check → test 2 red; make a drift-fix failure fatal in recovery → test 4 red.

**Gates (paste output):** `shellcheck -S warning bin/k3dm-hostnet-drift bin/k3dm-node-health-watch scripts/plugins/hub_recovery.sh`;
the new and touched BATS suites; `make test-pytest`; `git diff --stat` lists only the files above.

**Lessons from the previous brief (2026-09-29 review of `2dfa00ef`):** do not use `trap … RETURN`
with nested quoting; clean up temp files explicitly on every return path. Every early-return path
needs its own test. Cover each numbered test above; say explicitly if you skip one.

**Do not change:** R1–R7, `approve()`, `scripts/lib/foundation/`, `scripts/lib/acg/`. No live cluster commands.

**Commit and hand back:** one commit on `k3d-manager-v1.40.0`, message
`fix(hub): detect and recycle host-network pods stranded on stale node IPs`.
No PR, no merge, no force-push, no `--no-verify`.

## Verification (Claude, 2026-09-30)

Verified independently rather than from the report. `72b402ea` is on `origin/k3d-manager-v1.40.0` and
touches only the brief's files plus their tests. Results: `hostnet_drift.bats` + `node_health_watch.bats`
+ `hub_recovery.bats` 46/46; Hermes `test_repairs.py` + `test_hermes.py` 55/55; `make test-pytest`
401/401; shellcheck clean. The brief's three mutations (skip the IP comparison, drop the DaemonSet-owner
check, make the recovery step fatal) each went red. Design points checked: the node-health-watch hook runs
only inside `_recover` after a real `docker restart`; `max(0, threshold - 1)` in the sensor makes "degraded
after 2 cycles" literal under `_debounced`'s `count > threshold` rule; `_probe_run` runs from the repo root
with a 60 s timeout.

**Defect found and fixed in `07c61ff9`:** the script passed the whole `kubectl get pods -A -o json` output to
`jq --argjson`. A real hub's pod list is hundreds of KB to several MB (`managedFields`), over the
per-argument limit (128 KiB on Linux; about 1 MiB total on macOS). Reproduced with a 950 KB list:
`jq: Argument list too long`, exit 126. The sensor would have stayed `unknown`, and the node-health-watch
hook, hub recovery and R8 would never have acted. Codex's fixtures were a few hundred bytes, so no test
could see it. Fix: both documents go through temp files (`--slurpfile nodes`, and the pods file as jq's
input), removed by a single-quoted `EXIT` trap. Added a regression test with a pod list over 256 KiB;
Codex's original script fails it, and the fixed one passes (4/4).

## Recurrence (2026-10-12)

The OrbStack 2.2.4 upgrade (about 11:35Z, operator clicked **Upgrade** in the app) restarted every
hub container. Two nodes came back on new IPs, and two node-exporter pods kept the old ones:

| Pod | Node | Pod IP | Node IP |
|---|---|---|---|
| `kube-prometheus-stack-prometheus-node-exporter-74b5v` | `agent-0` | 192.168.97.4 | 192.168.97.5 |
| `kube-prometheus-stack-prometheus-node-exporter-p4fxm` | `agent-1` | 192.168.97.5 | 192.168.97.6 |

The Hermes `hostnet_drift` sensor reported it (`degraded: 2 host-network pods on stale IPs`), so
detection worked. The automatic fix did not run, and by design it could not:

- the node-health-watch hook runs only after its own `docker restart`, and OrbStack did the restart;
- `hub_recovery_reconcile` was not run;
- R8 is approval-gated.

**Gap:** a restart that comes from outside k3d-manager (an OrbStack update or restart, or a host
reboot) is fixed only when someone approves R8 or deletes the pods by hand. Whether to auto-approve
R8 for a restart from outside is part of the OrbStack phase 2 (scheduled install) decision in
`docs/bugs/2026-10-12-orbstack-update-is-invisible-to-monitoring.md`. Phase 2 should run the drift
fix after `orbctl update`.

Live fix (operator): approve R8, or
`kubectl --context k3d-k3d-cluster -n monitoring delete pod -l app.kubernetes.io/name=prometheus-node-exporter`.

## Recurrence (2026-12-12)

Hermes incident 2026-12-12T05:01Z `hostnet_drift`: after hub nodes restarted ~39 h earlier, two node-exporter pods kept
old IPs. Claude, read-only on m5 (`bin/k3dm-hostnet-drift --json`, 2026-12-12): `node-exporter-bwlhw` on agent-0 reports
192.168.97.3 (node now .2, and .3 is agent-1's), `node-exporter-xzdts` on agent-2 reports .2 (node now .6). Detection
and the allowlisted repair `r8` (`bin/k3dm-hostnet-drift --fix`) worked as designed; the repair waits for operator approval.
Operator approved r8 in Slack 2026-12-12 ~03:53 PT; Hermes applied it on its next poll. Claude, read-only ~04:03 PT:
`bin/k3dm-hostnet-drift --json` → `{"drifted":[]}`; new pods `node-exporter-kbf8n` (agent-0, .2) and `-dm5lv` (agent-2, .6) match
their nodes. The automatic path (detect → approve → fix) is now exercised live.

## Recurrence (2026-12-19)

One node-exporter pod on an old IP, reported since at least 2026-12-18 12:52 PST. Operator approved r8 in Slack; Hermes posted
"executed" at 18:32 PST. Operator on m5, 19:30 PST: `bin/k3dm-hostnet-drift --json` → `{"drifted":[]}`. Hermes itself does not
report that the fault is gone; planned in `docs/plans/v1.56.0-hermes-says-when-a-repair-worked.md`.
