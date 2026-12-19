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
