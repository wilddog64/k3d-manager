# tw-stock-demo v0.0.21 — child A: demo host infrastructure (single-node k3s, private TAIEX dashboard, empty collector namespace)

**Status:** DRAFT — rev 1, 2026-12-09. Blind reviews (Fable, Neon) next, then intents to the operator.
**Filed:** 2026-12-09
**Operator request (2026-12-09):** "plan for build infra my kgi-vm first, but don't make it too complicate for demo time.
send me intent after review by fable and neono"
**Intent approved:** (pending)
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` (first demo: TAIEX daily K-line with today's
candle live). This child builds only the host; the KGI collector is a later child that starts after the market-hours
`SUBINDEX`/`LASTINDEX` proof.
**Repo / branch:** `wilddog64/tw-stock-demo` (public), branch `v0.0.21` from `main` (v0.0.20 merged `945593d`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`; live steps by the operator (sudo) and Claude (read-only
checks, deploy as the namespaced `deployer` identity).

## Goal

The demo host (`kgi-vm`, the friend's Ubuntu 26.04 x86_64 VM: 4 vCPU, 32 GB, 256 GB; already hardened 2026-12-09:
Tailscale `tag:kgi`, SSH key-only on `tailscale0`, ufw default-deny, public 22 closed, reboot-tested) runs:

1. **k3s, single node**, pinned and checksum-verified.
2. **The existing tw-stock-demo daily pipeline** (Postgres, daily CronJob, backfill Job) unchanged, so the TAIEX daily
   candles exist on the host.
3. **One private Grafana** with only the TAIEX dashboard (`dashboards/tw-stock-taiex.json`, which reads only the
   `tw-stock-pg` Postgres datasource — no Prometheus needed), reachable **only over the tailnet**, login required.
4. **An empty `kgi-collector` namespace** with default-deny networking, ready for the later collector child. The deploy
   identity has no rights there, so it can never read the KGI credentials that will live there.

"Simple for demo time": no ArgoCD, no Vault/ESO, no Prometheus, no ingress controller, no public URL, no backups (all data
is re-fetchable by the backfill Job). Each is a post-contract item.

## What NOT to do

- Do not change the public, delayed demo: no edit to any file the root `kustomization.yaml` builds (`deploy/*.yaml`,
  `dashboards/*`, `stockdemo/*`, `sql/*`) or to the hub wiring in k3d-manager. The demo host is an overlay on top.
- No public listener: no `LoadBalancer` Service, no `hostPort`, no `hostNetwork`, no NodePort other than Grafana's.
- No secret value in a file in git, a command-line argument, a log line, the terminal, or Claude's context. Values are
  generated on the VM or typed by their holder at a hidden prompt.
- No KGI credential, KGI DLL, Mono image or collector workload in this child.
- Do not install anything with an unpinned version or an unverified download (`curl | sh` from `get.k3s.io` is out).
- No IP address, domain name, tailnet name or the friend's name in any repo file (public repos).

## Design

### D1. k3s install (bootstrap, run once by the operator with sudo)

`deploy/demo-host/bootstrap.sh install`:

1. Preflight, refuse otherwise: Ubuntu, `x86_64`, run as root via sudo with `SUDO_USER` set, `tailscale status` shows
   this node, `ufw status` is active.
2. Download `k3s` and `sha256sum-amd64.txt` for **`v1.37.3+k3s1`** (the stable channel on 2026-12-09) from the GitHub
   release; verify the binary against the checksum line; refuse on mismatch before anything is installed. Fetch
   `install.sh` from the same tag (`raw.githubusercontent.com/k3s-io/k3s/v1.37.3%2Bk3s1/install.sh`) and run it with
   `INSTALL_K3S_SKIP_DOWNLOAD=true`, `INSTALL_K3S_VERSION=v1.37.3+k3s1`.
3. `/etc/rancher/k3s/config.yaml` (written before the install):
   ```yaml
   disable: [traefik, servicelb]
   secrets-encryption: true
   write-kubeconfig-mode: "0600"
   kube-proxy-arg: ["nodeport-addresses=100.64.0.0/10"]
   ```
   `nodeport-addresses` makes kube-proxy accept NodePort connections only on node IPs inside the Tailscale CGNAT range
   (proof P1), so a NodePort is never reachable on the public interface. ufw cannot do this: NodePort traffic is DNAT'd
   in `PREROUTING` before ufw's `INPUT` rules see it.
4. ufw rules k3s needs with ufw on (proof P2): `ufw allow from 10.42.0.0/16` (pods), `ufw allow from 10.43.0.0/16`
   (services). **Not** `ufw allow 6443`: there are no other nodes; local `kubectl` uses `127.0.0.1`.

### D2. Platform objects (applied by bootstrap as admin)

`deploy/demo-host/platform/` (plain manifests, applied with the admin kubeconfig by `bootstrap.sh install`):

- Namespaces `stock-demo` and `kgi-collector`.
- `kgi-collector`: NetworkPolicy `default-deny` (ingress and egress, all pods) plus `allow-dns` (egress UDP/TCP 53 to
  `kube-system` pods labelled `k8s-app: kube-dns`). The k3s embedded network policy controller enforces these by
  default (proof P3). The later collector child adds one egress rule to KGI's quote hosts, captured in the market-hours
  test.
- ServiceAccount `deployer` in `stock-demo`, Role `deployer` in `stock-demo` and a RoleBinding. Verbs `get list watch
  create update patch delete` on: `configmaps`, `services`, `persistentvolumeclaims`, `pods`, `pods/log`,
  `deployments`, `statefulsets`, `jobs`, `cronjobs`. **No `secrets`** (no verb), **no binding in `kgi-collector`**, no
  ClusterRole.

### D3. Secrets (created by bootstrap on the VM, never printed)

`bootstrap.sh install` creates, only if absent (rotating the Postgres password after the database is initialised would
lock the jobs out):

| Secret (namespace `stock-demo`) | Keys | Value source | Read by |
|---|---|---|---|
| `stock-demo-pg` | `password`, `grafana_password` | `openssl rand -hex 24`, each | `deploy/jobs.yaml:45-47,95-97`, `deploy/postgres.yaml:39` |
| `tw-stock-demo-grafana-datasource` | `tw-stock-demo-datasource.yaml` | rendered on the VM from `grafana_password`; same content as the hub template (`uid: tw-stock-pg`, user `grafana_ro`, url `stock-demo-pg.stock-demo.svc:5432`) | Grafana provisioning mount |
| `grafana-admin` | `admin-password` | typed by the operator at a hidden prompt (`read -rs`), asked twice, must match | Grafana env |

Values reach `kubectl` only on stdin (`--from-env-file=/dev/stdin` or `--from-file=<key>=/dev/stdin`) from shell
builtins (`printf`), never as arguments; the script runs with `set +x` around them and never echoes them.

### D4. Deploy identity for Claude

`bootstrap.sh install` writes `~SUDO_USER/.kube/config` (mode 0600, owned by that user) holding a `deployer` token
from `kubectl create token deployer -n stock-demo --duration=720h`, the cluster CA from the admin kubeconfig, and
server `https://127.0.0.1:6443`. `bootstrap.sh renew-token` (sudo) rewrites only the token. Claude deploys over
`ssh kgi-vm` with `KUBECONFIG=~/.kube/config`; the admin kubeconfig (`/etc/rancher/k3s/k3s.yaml`, 0600 root) is
used only by the operator through sudo.

### D5. App overlay (applied by `deployer`)

`deploy/demo-host/app/kustomization.yaml`: `resources: ["../../.."]` (the root kustomization, unchanged) plus:

- **Removed:** `Deployment/stock-demo-live` and `Service/stock-demo-live` (the MIS delayed poller: feeds the public
  dashboard through Prometheus, which this host does not run) and `ConfigMap/tw-stock-demo-dashboard-v2` (the stock
  dashboard, which reads Prometheus). `$patch: delete` patches.
- **Added** `grafana.yaml`:
  - Deployment `grafana`, 1 replica, image `grafana/grafana:12.4.15@sha256:2894082f6cf7081aefdc1389265c04000812309208c190d75e8c65f7a30e4b7e`
    (12.4.15 is the version the hub runs with the plugin, v0.0.11 child A P1/P5; digest resolved from Docker Hub
    2026-12-09).
  - env: `GF_PLUGINS_PREINSTALL=volkovlabs-echarts-panel@7.3.0` (async form, v0.0.11 child A D2/P6),
    `GF_SECURITY_ADMIN_USER=admin`, `GF_SECURITY_ADMIN_PASSWORD` from `grafana-admin`,
    `GF_AUTH_ANONYMOUS_ENABLED=false`, `GF_USERS_ALLOW_SIGN_UP=false`, `GF_ANALYTICS_REPORTING_ENABLED=false`,
    `GF_ANALYTICS_CHECK_FOR_UPDATES=false`, `GF_SNAPSHOTS_EXTERNAL_ENABLED=false`.
  - Mounts: PVC `grafana-data` (5Gi, local-path) at `/var/lib/grafana` (keeps the plugin across restarts); Secret
    `tw-stock-demo-grafana-datasource` at `/etc/grafana/provisioning/datasources`; ConfigMap `grafana-dashboard-provider`
    (one file provider, path `/var/lib/grafana-dashboards`) at `/etc/grafana/provisioning/dashboards`; ConfigMap
    `tw-stock-taiex-dashboard` (already generated by the root kustomization) at `/var/lib/grafana-dashboards`;
    `emptyDir` at `/tmp`.
  - securityContext: `runAsNonRoot: true`, `runAsUser: 472`, `fsGroup: 472`, `readOnlyRootFilesystem: true`,
    `allowPrivilegeEscalation: false`, `capabilities: {drop: [ALL]}`, `seccompProfile: RuntimeDefault`. Requests 100m /
    256Mi, limits 1 CPU / 1Gi. Readiness probe `GET /api/health`.
  - Service `grafana`, type `NodePort`, port 3000, **`nodePort: 30300`** — reachable only on the tailnet address (D1.3).

### D6. Tailnet access (operator, Tailscale admin console)

Add grant `{"src": ["group:operator"], "dst": ["tag:kgi"], "ip": ["tcp:30300"]}` and tests: `group:operator` member
accepts `tag:kgi:30300`; `tag:kgi` still denied to `tag:k3dm-mac`. The friend's access is **Open decision 1**.

## Proofs (external behaviour, before dispatch)

| # | Question | Answer and source (Claude, 2026-12-09) |
|---|---|---|
| P1 | Does kube-proxy limit NodePorts to chosen CIDRs? | Yes: `cmd/kube-proxy/app/options.go` at `v1.36.0`, `--nodeport-addresses`: "If set to a list of CIDRs, connections to NodePort services will only be accepted on node IPs in one of the indicated ranges. … If unset, NodePort connections will be accepted on all local IPs." k3s passes it through `kube-proxy-arg` (`docs/cli/server.md`). Live confirmation: E2 public-port probe. |
| P2 | What does k3s need with ufw on? | k3s docs `installation/requirements.md` §UFW: recommends `ufw disable`; to keep ufw: `ufw allow 6443/tcp`, `ufw allow from 10.42.0.0/16`, `ufw allow from 10.43.0.0/16`. We keep ufw and omit 6443 (single node, loopback kubectl). |
| P3 | Is NetworkPolicy enforced by default? | Yes: `networking/networking-services.md` §Network Policy Controller: "K3s includes an embedded network policy controller" (kube-router netpol), off only with `--disable-network-policy`. Live confirmation: E2 egress probe. |
| P4 | Does ServiceLB open host ports? | Yes, it "leverage[s] hostPort using the service port" for each LoadBalancer Service (`networking-services.md` §How ServiceLB Works) — hence `disable: [servicelb]`. |
| P5 | Which k3s version? | `update.k3s.io/v1-release/channels`: `stable` = `latest` = `v1.37.3+k3s1` (2026-12-09). |
| P6 | Do Grafana 12.4.15 and the ECharts plugin 7.3.0 load? | Proven on the hub (v0.0.11 child A P1, P5, P6): version 7.3.0, signature valid; async preinstall keeps serving if grafana.com is unreachable. |

## Files

| File | Change |
|---|---|
| `deploy/demo-host/bootstrap.sh` | new: `install` and `renew-token` (D1-D4); `set -euo pipefail`; functions testable with stubbed commands |
| `deploy/demo-host/k3s-config.yaml` | new: the D1.3 config, copied by bootstrap |
| `deploy/demo-host/platform/namespaces.yaml`, `deploy/demo-host/platform/kgi-collector-netpol.yaml`, `deploy/demo-host/platform/deployer-rbac.yaml` | new (D2) |
| `deploy/demo-host/app/kustomization.yaml`, `deploy/demo-host/app/grafana.yaml`, `deploy/demo-host/app/dashboard-provider.yaml` | new (D5) |
| `deploy/demo-host/README.md` | new: run order (bootstrap → Tailscale grant → deploy → checks), renew-token, uninstall (`/usr/local/bin/k3s-uninstall.sh`, then delete the two ufw rules) |
| `tests/test_demo_host.py` | new (tests below) |
| `.github/workflows/ci.yml` | add `shellcheck -S warning deploy/demo-host/bootstrap.sh` if shellcheck is not already run on `deploy/` |
| `CHANGELOG.md` | v0.0.21 entry line |

Nothing else changes. `tests/test_assets.py` (root kustomization tests) must stay green unchanged.

## New tests (`tests/test_demo_host.py`)

Overlay tests build `deploy/demo-host/app` with `kustomize build` or `kubectl kustomize` (skip like `test_assets.py` if
neither exists; CI requires one):

1. `test_app_overlay_builds_and_keeps_pipeline` — renders; contains `StatefulSet/stock-demo-pg` and its Service as in the
   root build, `CronJob/stock-demo-daily`, `Job/stock-demo-backfill`, `ConfigMap/tw-stock-taiex-dashboard`.
2. `test_app_overlay_drops_live_poller_and_stock_dashboard` — no `stock-demo-live` objects, no
   `tw-stock-demo-dashboard-v2`; positive control: the root build still has them.
3. `test_only_grafana_nodeport_and_no_host_exposure` — exactly one NodePort Service (`grafana`, 30300); no
   `LoadBalancer`; no `hostPort`/`hostNetwork` anywhere in the overlay or `platform/`.
4. `test_grafana_pinned_and_locked_down` — image has `@sha256:`; plugin pinned `@7.3.0`; anonymous and sign-up false;
   admin password from Secret `grafana-admin`; securityContext fields of D5.
5. `test_grafana_mounts_datasource_and_dashboard` — provisioning mounts present; dashboard provider path matches the
   dashboard ConfigMap mount; datasource secret name `tw-stock-demo-grafana-datasource`.
6. `test_deployer_role_has_no_secret_access` — Role rules list no `secrets` (and no `*`); RoleBinding namespace is
   `stock-demo`; no object binds `deployer` in `kgi-collector`; no ClusterRole/ClusterRoleBinding.
7. `test_kgi_collector_default_deny_and_dns_only` — `default-deny` selects all pods with `policyTypes` Ingress and
   Egress and no rules; the only egress allow is port 53 to kube-dns.
8. `test_k3s_config_pins_and_closes` — `k3s-config.yaml` disables traefik and servicelb, enables secrets encryption,
   mode 0600, `nodeport-addresses=100.64.0.0/10`; bootstrap's version constant is `v1.37.3+k3s1`.
9. `test_bootstrap_refuses_checksum_mismatch` — run the download/verify function with stubbed `curl` serving a binary
   whose sha differs from the checksum file: non-zero exit, nothing written to the install path; positive control: a
   matching checksum passes.
10. `test_bootstrap_secrets_only_on_stdin` — run the secret-creation function with a stub `kubectl` that records its
    argv and stdin and a stub `openssl` returning a canary: the canary appears in recorded stdin, never in argv, and
    never in the script's stdout/stderr; positive control: the stub received the expected `create secret` calls.
11. `test_bootstrap_skips_existing_secrets` — stub `kubectl get secret` succeeds: no `create` call is made.
12. `test_bootstrap_preflight_refuses` — not root / no `SUDO_USER` / `ufw` inactive (stubbed): non-zero, nothing
    installed; positive control: all stubs healthy passes preflight.
13. `test_bootstrap_shellcheck` — `shellcheck -S warning deploy/demo-host/bootstrap.sh` clean (skip if absent locally;
    CI runs it).

## Acceptance

```yaml
must:
  - id: M1
    text: bootstrap installs k3s v1.37.3+k3s1 only after the binary matches the release checksum, with traefik and servicelb disabled, secrets encryption on, kubeconfig 0600, and NodePorts limited to 100.64.0.0/10
  - id: M2
    text: the app overlay renders the unchanged daily pipeline plus one locked-down, pinned Grafana with only the TAIEX dashboard, exposed only as NodePort 30300
  - id: M3
    text: kgi-collector exists with default-deny ingress and egress except DNS; deployer has namespaced rights in stock-demo only
  - id: M4
    text: over the tailnet, Grafana answers and, after login, shows the TAIEX daily K-line with the backfilled candles
must_not:
  - id: N1
    text: any port of the demo host reachable from the public internet (beyond none today)
    red_on_prefix: offline tests 3 and 8 fail (overlay and config absent); live E2 public probe
  - id: N2
    text: the deployer identity can read secrets in any namespace or create anything in kgi-collector
    red_on_prefix: test 6 fails (RBAC absent); live E2 auth can-i matrix
  - id: N3
    text: a pod in kgi-collector reaches anything but DNS
    red_on_prefix: test 7 fails; live E2 egress probe
  - id: N4
    text: Grafana serves anything without login, allows sign-up, or runs an unpinned image or plugin
    red_on_prefix: test 4 fails; live E2 anonymous request
  - id: N5
    text: a secret value appears in argv, output, a repo file, or Claude's context; or k3s installs without a checksum match
    red_on_prefix: tests 9, 10 fail (bootstrap absent)
  - id: N6
    text: the public delayed demo changes (root kustomization output or its files)
    red_on_prefix: invariant (no pre-fix code to break); guarded by test 2's positive control, tests/test_assets.py unchanged and green, and the land scope check
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5, N6]
    command: python3 -m pytest tests -q && shellcheck -S warning deploy/demo-host/bootstrap.sh
    intent: "Before anything touches the VM, the tests build the demo-host setup on a laptop and check it: only Grafana is exposed and only on the private network, Grafana needs a login and uses pinned versions, the collector's space is sealed off, the deploy account cannot see any password, and the install script refuses a tampered k3s download and never puts a password on the command line."
  - id: E2
    kind: live
    by: claude (read-only checks over ssh kgi-vm and from m4), after the operator runs bootstrap and Claude deploys the overlay as deployer
    proves: [M1, M3, N1, N2, N3, N4]
    checks:
      - k3s version and config effective (k3s --version; kube-proxy args; no traefik/svclb pods)
      - public probe from m4 to the public name, ports 22 80 443 5432 6443 10250 30300 -> all time out; tailnet probe to 30300 /api/health -> 200 (positive control)
      - kubectl auth can-i as deployer: get/list secrets in stock-demo and kgi-collector -> no; create pods in kgi-collector -> no; create deployments in stock-demo -> yes (positive control)
      - throwaway pod in kgi-collector: DNS lookup succeeds, HTTPS to a public site fails; the same pod spec in stock-demo reaches it (positive control); both pods deleted
      - anonymous GET of the TAIEX dashboard API -> 401; /api/health -> 200
    intent: "After the install, Claude checks from outside and inside: nothing on the VM answers from the internet while Grafana answers on the private network, the deploy account Claude uses cannot read any password or touch the collector's space, a test container in that space can look up names but reach nothing else, and Grafana refuses visitors who have not logged in."
  - id: E3
    kind: live
    by: operator
    proves: [M4]
    check: log in to Grafana over Tailscale (http://<tailnet address>:30300) and screenshot the TAIEX dashboard
    intent: "You open Grafana on your Mac over Tailscale, log in, and see the TAIEX daily K-line filled with about six months of candles; your screenshot is the proof that the dashboard works end to end on the new host."
interface:
  run: sudo bash deploy/demo-host/bootstrap.sh install   # operator, on kgi-vm, from a checkout of tw-stock-demo at the v0.0.21 head
  deploy: KUBECONFIG=~/.kube/config kubectl apply -k deploy/demo-host/app   # Claude over ssh kgi-vm
  renew: sudo bash deploy/demo-host/bootstrap.sh renew-token   # monthly
```

## Contract readers

| Contract | Readers (grep, 2026-12-09) | Writers | Change |
|---|---|---|---|
| Secret `stock-demo-pg` keys `password`, `grafana_password` | `tw-stock-demo/deploy/jobs.yaml:45,47,95,97`; `deploy/postgres.yaml:39` (StatefulSet `stock-demo-pg`) | hub: `k3d-manager/scripts/etc/argocd/tw-stock-demo/externalsecret-pg.yaml:4,22-35` (ESO from Vault); demo host: `bootstrap.sh` (new) | none on the hub; new writer on the demo host only, same keys |
| Datasource uid `tw-stock-pg` | `dashboards/tw-stock-taiex.json` (10 refs), `dashboards/tw-stock-demo.json` (17 refs) | hub: `externalsecret-grafana-datasource.yaml:27-30`; demo host: `bootstrap.sh` (new) | none; same uid, user and URL |
| NodePort 30300 on the tailnet | Tailscale grant (D6), E2/E3 | `deploy/demo-host/app/grafana.yaml` | new |

## Open decisions (operator)

1. **How the friend views the dashboard.** (a) Share `kgi-vm` with his Tailscale account (he installs the Tailscale app;
   grant `autogroup:shared` → `tag:kgi` `tcp:30300` only; zero public exposure) — **recommended for the demo**; (b) a
   public HTTPS URL on his domain (Caddy + Let's Encrypt + Grafana login) — more exposure, later, with the post-contract
   web app. The infra here works for (a) as is; (b) would be its own child.
2. **Grafana accounts.** Operator holds `admin`; the operator creates a Viewer account for the friend in the Grafana UI
   (password given to him directly, never through Claude). Or admin only for the first demo.

## Out of scope

The KGI collector (Mono, DLLs, credentials, egress rule to KGI) — next child, after the market-hours proof; today's live
candle; ArgoCD, Vault/ESO, Prometheus/alerting, backups, a public URL; any change to the hub or the public demo.
