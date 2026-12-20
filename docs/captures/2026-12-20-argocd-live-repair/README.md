# Argo CD live repair on the hub, 2026-12-20

Run by the operator on m5 (`k3d-k3d-cluster`), read by Claude from the terminal and the operator's screenshots. Times are PST.

| Time | Step | Result |
|---|---|---|
| 09:43 | apply `argocd-secret.yaml` from shopping-cart-infra `origin/main` (`d2a7740`) | after 20 s the Secret has component `server`, instance `argocd` |
| 09:45 | `kubectl diff` of `argocd-rbac-cm` as the chart renders it | only added: one empty line, one comment, the two `hermes-readonly` lines; nothing removed |
| 09:45 | apply the same file, `diff` again | `no difference left` |
| 09:46 | `make argocd-upgrade DRY_RUN=1` | no conflict; printed the planned command; no unhealthy app listed |
| 09:47 | `make argocd-upgrade` | `STATUS: deployed`, `REVISION: 6`; `completed` after 9 s (five parts on v3.5.13, no app worse than before) |
| 09:48 | login at the public address as a developer | 31 of 31 apps Synced and Healthy, version v3.5.13 |
| 09:46:14 | Hermes log, sensor `argocd` | `healthy: 31 applications healthy`; written before the upgrade |
| 10:11:15 | Hermes log again (read 10:13) | `healthy: 31 applications healthy`, written after the upgrade |

Before this run the release record said `failed` (revision 5) although all parts already ran v3.5.13.
