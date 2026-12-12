# Fable blind review — Hostinger child c rev 2 (2026-12-11)

Verdict NOT READY. Design (tunnel + serverName) judged sound; six blocking misses, each checked by Claude in code:

1. CVE jobs build a kubeconfig from the secret's `server` + `caData` with no `tls-server-name`
   (`scripts/etc/argocd/platform-ops/app-cve-scan.sh:106-133`, `cve-remediation-verify.sh:16-31`): x509 fails on
   `host.k3d.internal`. Need `serverName` support and `make hub-deploy` before the hPanel removal.
2. `scripts/plugins/hub_recovery.sh:113` copies the kubeconfig server into Vault for the vulnerability inventory
   exporter (ExternalSecret → hub pod); `127.0.0.1` would mean the pod itself; no `serverName`.
3. Vault app auth writes the kubeconfig server as `kubernetes_host` (`scripts/plugins/vault.sh:1941-1943`, read at
   `:2021`); the comment claims local JWT validation with no TokenReview — unproven; if TokenReview is called, Hostinger
   ESO auth breaks when 6443 closes. Needs a live proof.
4. Hermes `stale_acg_registration` (`scripts/lib/hermes/sensors.py:742`) treats any cluster secret containing
   `host.k3d.internal` as stale ACG; repair R5 can scale the ArgoCD controller to 0.
5. `tunnel_start` returns "already running" before rewriting the plist (`scripts/plugins/tunnel.sh:224-227`); the
   Hostinger stop/start (`k3s-hostinger.sh:1004-1010`) is followed by kubectl with no port wait; sandbox tunnel keeps
   `0.0.0.0:16443` until refreshed.
6. The refresh path merges only when the context is absent (`k3s-hostinger.sh:1196-1202`), so m5 would keep a public
   kubeconfig beside a tunnel ArgoCD secret.

Should-fix: repair the `host.k3d.internal` alias on the Hostinger path; tunnel monitoring and a rollback section;
validate or reuse the port variable; test 5 and 7 feasibility; more readers (`bin/k3dm-ask-kubeconfig:70`,
`hub_data.sh:936`, `bin/dr-drill:126`, `argocd.sh:1865`, `k3s-hostinger.sh:477`); retire the insecure override; m4 note.
