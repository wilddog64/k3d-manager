# Argo CD v3.5.5 to v3.5.13 on a throwaway cluster (2026-12-19)

Claude, m4, 16:21Z to 16:28Z. k3d v5.8.3, k3s v1.31.5, one node, chart 10.10.5 with our `values.yaml.tmpl` (placeholder hosts), single replicas, one Application.
Plain `helm`, not `argocd_upgrade`: that command needs the fix of `docs/bugs/2026-12-19-hub-argocd-lacks-security-fixes-since-v3-5-5.md` first. Script: `trial.sh`. Cluster deleted afterwards.

| Step | Helm took | Probes in the cluster (1/s) | Probes through `kubectl port-forward` (1/s) | After |
|---|---|---|---|---|
| Upgrade to v3.5.13 | 98 s (mostly image download) | 1 of 115 failed | 2 of 117 failed, within 2 s | all five parts v3.5.13, app Synced/Healthy |
| `helm rollback argocd 1` | 22 s | 1 of 36 failed | 2 of 37 failed, within 2 s | v3.5.5, app Synced/Healthy |

- The port-forward did end with its pod ("lost connection to pod"), as A5 of `docs/plans/argocd-ha-zero-downtime-upgrade.md` says; a loop restarted it after 1 s.
- Even inside the cluster one probe failed at the switch, so the default strategy with one replica is not gap-free.
- **Not shown here:** the hub has many more Applications, Istio, the Cloudflare tunnel, and launchd restarts its port-forward, so its gap may be longer.

## Again with the built command (AU-E2)

Claude, m4, Helm v4.3.3, jq 1.8.2, `trial-command.sh` (the real `argocd_upgrade`, ServiceMonitor CRD present). Cluster deleted after each run.

| Run | Code | Upgrade took | Page gone, port-forward | Second run | Rollback |
|---|---|---|---|---|---|
| 22:06Z | correction round 2 | 706 s | 2 of 677 probes, within 2 s | upgraded again | 22 s |
| 22:53Z | round 3 | 131 s | 2 of 129 | `already at`, revision unchanged | 22 s |
| 23:13Z | as landed (`0f52537f`, `ba5b195d`) | 122 s | 2 of 118 | `already at`, revision unchanged | 22 s, 2 of 24 probes failed |

- Run 1 found two faults of v1.43.7: the chart version was read from a field that `helm status` does not have, and a jq syntax error made every upgrade wait 600 s.
- In every run: all five parts and the 4 ServiceMonitors on the new version, the Application Synced/Healthy, v3.5.12 refused, no values file left behind.
- **Not shown:** the refusal of an older chart (10.10.4 is not in the chart repository, so the command stopped for that reason; the unit test covers it). Luna ran on m4 during runs 2 and 3.
