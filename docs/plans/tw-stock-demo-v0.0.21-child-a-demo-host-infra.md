# tw-stock-demo v0.0.21 — child A: demo host infrastructure (single-node k3s, private TAIEX dashboard, empty collector namespace)

**Status:** LANDED — tw-stock-demo@99795c9f (auto: land 2026-12-09; verify pending); rev 2, 2026-12-09. Rev 1 reviewed blind by Fable and Neon (both NEEDS REWORK, findings overlap);
all findings folded in (see Review disposition). Intents approved; dispatch to Luna.
**Filed:** 2026-12-09
**Operator request (2026-12-09):** "plan for build infra my kgi-vm first, but don't make it too complicate for demo time.
send me intent after review by fable and neono"
**Intent approved:** operator, 2026-12-09
**Intents shown:** E1, E2a, E2b, E3 in full, after the Fable and Neon reviews
**Intent approval words:** "intents approved"
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md` (first demo: TAIEX daily K-line with today's
candle live). This child builds only the host; the KGI collector is a later child that starts after the market-hours
`SUBINDEX`/`LASTINDEX` proof.
**Repo / branch:** `wilddog64/tw-stock-demo` (public), branch `v0.0.21` from `main` (v0.0.20 merged `945593d`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`; live steps by the operator (sudo) and Claude (checks and
deploys as the namespaced `deployer` identity, never with sudo).

## Goal

The demo host (`kgi-vm`, the friend's Ubuntu 26.04 x86_64 VM: 4 vCPU, 32 GB, 256 GB; already hardened 2026-12-09:
Tailscale `tag:kgi`, SSH key-only on `tailscale0`, ufw default-deny, public 22 closed, reboot-tested) runs:

1. **k3s, single node**, pinned, with the binary and installer hashes pinned in the repo.
2. **The existing tw-stock-demo daily pipeline** (Postgres, daily CronJob, backfill Job) unchanged, so the TAIEX daily
   candles exist on the host.
3. **One private Grafana** with only the TAIEX dashboard (`dashboards/tw-stock-taiex.json` reads only the `tw-stock-pg`
   Postgres datasource and the ECharts panel — no Prometheus), reachable **only over the tailnet**, login required.
4. **An empty `kgi-collector` namespace**, default-deny networking and `restricted` Pod Security, ready for the later
   collector child. The deploy identity has no rights there and cannot escape to the node, so it cannot reach the KGI
   credentials that will live there.

"Simple for demo time": no ArgoCD, no Vault/ESO, no Prometheus, no ingress controller, no public URL, no backups (all data
is re-fetchable by the backfill Job). Each is a post-contract item.

## What NOT to do

- Do not change the public, delayed demo: no edit to any file the root `kustomization.yaml` builds (`deploy/*.yaml`,
  `dashboards/*`, `stockdemo/*`, `sql/*`), to `.github/workflows/ci.yml`, or to the hub wiring in k3d-manager. The demo
  host is an overlay on top.
- No public listener: no `LoadBalancer` Service, no `hostPort`, no `hostNetwork`, no `externalIPs`, no NodePort other
  than Grafana's.
- No secret value (password, token) in a repo file, a command-line argument, a log line or the terminal. Values are
  generated on the VM or typed by their holder at a hidden prompt.
- No KGI credential, KGI DLL, Mono image or collector workload in this child.
- Nothing installed with an unpinned version or an unverified download (`curl | sh` from `get.k3s.io` is out).
- No IP address, domain name, tailnet name or the friend's name in any repo file (public repo).

## Design

### D1. k3s install (`bootstrap.sh install`, run once by the operator with sudo)

1. **Preflight** — refuse, before any change, unless: Ubuntu; `x86_64`; running as root with `SUDO_USER` set and not
   root; `tailscale ip -4` returns one address inside `100.64.0.0/10` and no other interface holds an address in that
   range; `ufw status` is active; **`SUDO_USER` has no passwordless sudo** (`sudo -n -u "$SUDO_USER" sudo -n true` fails)
   — otherwise the deployer isolation (D4) is one command away.
2. **Re-run** — if `k3s --version` already reports `v1.37.3+k3s1`, skip D1.3–D1.5 and continue; if another version is
   installed, refuse.
3. **Pinned download** — constants in `bootstrap.sh`:
   - `K3S_VERSION=v1.37.3+k3s1` (stable channel, 2026-12-09)
   - `K3S_SHA256=08ff1663d3e1aa392785c3d8928a33b296ccb6753037e00b490ce35a9810ec3c` (amd64 binary; release
     `sha256sum-amd64.txt` and Claude's own download agree, 2026-12-09)
   - `K3S_INSTALL_COMMIT=77c474604bef328a4fd421fd5161c9ab3acedf32` (the tag's commit) and
     `K3S_INSTALL_SHA256=ed01f89fd977bf20ac1516bbebf8370bf3ddbaa55dac8aba610956a4c78cc00b` (`install.sh` at that commit)

   Download both into a `mktemp -d` work directory, verify each against its constant, refuse on any mismatch with nothing
   installed. Then `install -m 0755` the binary to `/usr/local/bin/k3s` and run the verified `install.sh` with
   `INSTALL_K3S_SKIP_DOWNLOAD=true` (the installer then uses the binary already in place).
4. **`/etc/rancher/k3s/config.yaml`** (mode 0600, written before the install; `TS_IP` from preflight):
   ```yaml
   disable: [traefik, servicelb]
   flannel-backend: host-gw
   secrets-encryption: true
   write-kubeconfig-mode: "0600"
   kube-proxy-arg: ["nodeport-addresses=<TS_IP>/32"]
   kube-apiserver-arg: ["enable-admission-plugins=NodeRestriction,DenyServiceExternalIPs"]
   ```
   - `nodeport-addresses`: kube-proxy accepts NodePort connections only on the node's own tailnet address (P1). ufw
     cannot do this: NodePort traffic is DNAT'd in `PREROUTING` before ufw's `INPUT` rules.
   - `host-gw`: single node, so no VXLAN socket (UDP 8472) is opened.
   - `DenyServiceExternalIPs`: a Service cannot claim the public address through `externalIPs`. `NodeRestriction` is
     listed because setting the flag replaces k3s's default list.
   - The repo file `deploy/demo-host/k3s-config.yaml` holds this with the placeholder `TS_IP`; bootstrap substitutes the
     preflight value after validating it as an IPv4 address in `100.64.0.0/10`.
5. **Boot order** — systemd drop-in `/etc/systemd/system/k3s.service.d/10-after-tailscale.conf`:
   `After=tailscaled.service` and `Wants=tailscaled.service`, so kube-proxy starts after the tailnet address exists.
6. **ufw** (P2) — `ufw allow in on cni0` (pod → node traffic: API, kubelet, DNS). Scoped to the bridge, so a packet
   spoofing a pod address on the public interface is still dropped. No `ufw allow 6443`: no other nodes, and local
   `kubectl` uses `127.0.0.1`.

### D2. Platform objects (applied by bootstrap with the admin kubeconfig)

`deploy/demo-host/platform/`:

- Namespace `stock-demo`, label `pod-security.kubernetes.io/enforce: baseline` (rejects privileged, `hostPath`,
  `hostNetwork`, `hostPort`; accepts the existing postgres and job pods). Namespace `kgi-collector`, label
  `pod-security.kubernetes.io/enforce: restricted`.
- `kgi-collector` NetworkPolicies: `default-deny` (`podSelector: {}`, `policyTypes: [Ingress, Egress]`, no rules) and
  `allow-dns` (egress UDP and TCP 53 to **one** `to` entry combining
  `namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}}` and
  `podSelector: {matchLabels: {k8s-app: kube-dns}}` — AND, not two entries, which would be OR). The k3s embedded policy
  controller enforces them (P3). The collector child adds one egress rule to KGI's quote hosts.
- ServiceAccount `deployer`, Role `deployer` and RoleBinding, all in `stock-demo`:
  - `get list watch create update patch delete` on `configmaps`, `services`, `persistentvolumeclaims`, `deployments`,
    `statefulsets`, `jobs`, `cronjobs`;
  - `get list watch` on `pods`, `get` on `pods/log`;
  - **no `secrets`**, no `pods` write, no `pods/exec`, no `*`; no ClusterRole or ClusterRoleBinding; nothing in
    `kgi-collector`.
- **Accepted residual (stated, not hidden):** `deployer` can create a Deployment or Job in `stock-demo` that mounts that
  namespace's secrets (`stock-demo-pg`, `tw-stock-demo-grafana-datasource`, `grafana-admin`) and print them to its log.
  These protect a re-creatable demo database and the Grafana admin login. The hard boundary is `kgi-collector`: no
  RBAC there, and `baseline` Pod Security stops a `stock-demo` pod from reaching the node (and so the admin kubeconfig,
  the datastore or other namespaces' secrets).

### D3. Secrets (bootstrap, on the VM, never printed)

| Secret (`stock-demo`) | Keys | Source | Read by |
|---|---|---|---|
| `stock-demo-pg` | `password`, `grafana_password` | `openssl rand -hex 24` each, only if the Secret is absent | `deploy/postgres.yaml:39`, `deploy/jobs.yaml:45,47,95,97` |
| `tw-stock-demo-grafana-datasource` | `tw-stock-demo-datasource.yaml` | rendered from the `grafana_password` **in `stock-demo-pg`** (read back as root if that Secret already exists, so a partial re-run never mismatches) | Grafana provisioning mount |
| `grafana-admin` | `admin-password` | operator at a hidden prompt (`read -rs`), asked twice; refuse empty or mismatched | Grafana env |

The datasource file is exactly (same fields as the hub template `externalsecret-grafana-datasource.yaml:24-32`, plus
`editable: false`):

```yaml
apiVersion: 1
datasources:
  - name: TW Stock (Postgres)
    uid: tw-stock-pg
    type: grafana-postgresql-datasource
    url: stock-demo-pg.stock-demo.svc:5432
    user: grafana_ro
    editable: false
    jsonData: {database: stockdemo, sslmode: disable, postgresVersion: 1700, maxOpenConns: 4, maxIdleConns: 2}
    secureJsonData: {password: "<grafana_password>"}
```

Values reach `kubectl` only on stdin, written by the `printf '%s'` builtin (no trailing newline):
`--from-file=<key>=/dev/stdin`, one key per call, then a merge into one Secret with
`kubectl create secret … --dry-run=client -o yaml | kubectl apply -f -` reading files from a `0700` `mktemp -d`
directory created under `umask 077` and removed on exit (`trap`). Tracing stays off (`set +x`) in these functions.

### D4. Deploy identity for Claude

`bootstrap.sh install` and `bootstrap.sh renew-token` (sudo) write the `deployer` kubeconfig for `SUDO_USER`:

- home from `getent passwd "$SUDO_USER"` (field 6), never `eval` or `~user` expansion;
- `~/.kube` created `0700`; the file written under `umask 077` to a temp file in `~/.kube` by shell builtins
  (`printf` here-doc), then `chown` to `SUDO_USER` and `mv` into place (atomic), mode `0600`;
- token from `kubectl create token deployer -n stock-demo --duration=720h` captured in a shell variable — never passed
  to `kubectl config set-credentials --token` or any other command's argv; CA from the admin kubeconfig; server
  `https://127.0.0.1:6443`;
- the token lasts 30 days: run `renew-token` before each demo (the README says so; E2 prints the expiry date).

Claude deploys over `ssh kgi-vm` with `KUBECONFIG=~/.kube/config`. The admin kubeconfig (`/etc/rancher/k3s/k3s.yaml`,
0600 root) is used only by the operator through sudo.

### D5. App overlay and deploy order

`deploy/demo-host/app/kustomization.yaml`: `namespace: stock-demo`, `resources: ["../../..", grafana.yaml,
dashboard-provider.yaml]`, and `$patch: delete` patches removing:

> **Amendment (Claude, verification 2026-12-09):** `resources: ["../../.."]` cannot work — kustomize refuses it
> (`cycle detected: candidate root '<repo>' contains visited root '<repo>/deploy/demo-host/app'`, kubectl 1.x on m4).
> As built, the overlay lists the root's resources (minus `deploy/namespace.yaml`) and repeats the root's two
> generators, and every build uses `--load-restrictor LoadRestrictionsNone`. Drift is guarded by
> `test_overlay_matches_root_inputs` (added in correction 1). The delete patches below still apply where the objects
> are rendered.


- `Namespace/stock-demo` (cluster-scoped; created by bootstrap, and `deployer` may not touch it);
- `Deployment/stock-demo-live`, `Service/stock-demo-live`, `ServiceMonitor/stock-demo-live` (the MIS delayed poller and
  its Prometheus scrape: no Prometheus or ServiceMonitor CRD here);
- `ConfigMap/tw-stock-demo-dashboard-v2` (the stock dashboard; it reads Prometheus).

It also adds the label `demo-host/phase: backfill` to `Job/stock-demo-backfill` (its ArgoCD hook annotations are inert
here; `backoffLimit: 0`, and its pod template is immutable).

`grafana.yaml`:

- Deployment `grafana`, 1 replica, `strategy: {type: Recreate}` (one RWO volume, SQLite), image
  `grafana/grafana:12.4.15@sha256:2894082f6cf7081aefdc1389265c04000812309208c190d75e8c65f7a30e4b7e` (multi-arch index
  with `linux/amd64`, P6).
- env: `GF_PLUGINS_PREINSTALL=volkovlabs-echarts-panel@7.3.0`, `GF_LOG_MODE=console`, `GF_SECURITY_ADMIN_USER=admin`,
  `GF_SECURITY_ADMIN_PASSWORD` from `grafana-admin` (applies only on first start with an empty volume; later changes go
  through the Grafana UI or `grafana cli admin reset-admin-password`), `GF_AUTH_ANONYMOUS_ENABLED=false`,
  `GF_USERS_ALLOW_SIGN_UP=false`, `GF_ANALYTICS_REPORTING_ENABLED=false`, `GF_ANALYTICS_CHECK_FOR_UPDATES=false`,
  `GF_SNAPSHOTS_EXTERNAL_ENABLED=false`.
- Mounts: PVC `grafana-data` (5Gi, `local-path`) at `/var/lib/grafana`; Secret `tw-stock-demo-grafana-datasource` at
  `/etc/grafana/provisioning/datasources`; ConfigMap `grafana-dashboard-provider` at
  `/etc/grafana/provisioning/dashboards`; ConfigMap `tw-stock-taiex-dashboard` (generated by the root kustomization,
  key `tw-stock-taiex.json`) at `/var/lib/grafana-dashboards`; `emptyDir` at `/tmp`.
- securityContext: `runAsNonRoot: true`, `runAsUser: 472`, `runAsGroup: 472`, `fsGroup: 472`,
  `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, `capabilities: {drop: [ALL]}`,
  `seccompProfile: {type: RuntimeDefault}` (P7). Requests 100m / 256Mi, limits 1 CPU / 1Gi. Readiness `GET /api/health`.
- Service `grafana`, `type: NodePort`, port 3000, `nodePort: 30300`.

`dashboard-provider.yaml`: one file provider, path `/var/lib/grafana-dashboards`, `allowUiUpdates: false`,
`disableDeletion: true` (the ECharts panel runs dashboard JavaScript; the dashboard stays as shipped, as on the hub).

`deploy/demo-host/deploy.sh` (run by Claude as `deployer`; no sudo):

1. `kubectl delete job stock-demo-backfill --ignore-not-found --wait=true`
2. `kubectl apply -k deploy/demo-host/app -l 'demo-host/phase!=backfill'`
3. `kubectl rollout status statefulset/stock-demo-pg --timeout=300s` and `deployment/grafana --timeout=300s`
4. `kubectl apply -k deploy/demo-host/app -l 'demo-host/phase=backfill'`, then
   `kubectl wait --for=condition=complete job/stock-demo-backfill --timeout=1800s`; on failure print the Job's log and
   exit non-zero.

### D6. Tailnet access (operator, Tailscale admin console)

Add grant `{"src": ["group:operator"], "dst": ["tag:kgi"], "ip": ["tcp:30300"]}` and tests: the operator accepts
`tag:kgi:30300`; `tag:kgi` stays denied to `tag:k3dm-mac`. The friend's access is Open decision 1.

## Proofs (external behaviour, before dispatch)

| # | Question | Answer and source (Claude, 2026-12-09) |
|---|---|---|
| P1 | Does kube-proxy limit NodePorts to chosen addresses? | Yes: `cmd/kube-proxy/app/options.go` at `v1.36.0`, `--nodeport-addresses`: "connections to NodePort services will only be accepted on node IPs in one of the indicated ranges … If unset, NodePort connections will be accepted on all local IPs." k3s passes it via `kube-proxy-arg` (`docs/cli/server.md`). Live: E2 public probe, also after a reboot. |
| P2 | What does k3s need with ufw on? | k3s docs `installation/requirements.md` §UFW: recommends `ufw disable`; to keep it, allow 6443 and from `10.42.0.0/16` and `10.43.0.0/16`. We scope the pod rule to `cni0` (anti-spoofing) and omit 6443 (single node). E2's positive controls (pods reach DNS and the API; backfill reaches the internet) prove the rule is enough. |
| P3 | Is NetworkPolicy enforced by default? | Yes: `networking/networking-services.md`: "K3s includes an embedded network policy controller" (kube-router), off only with `--disable-network-policy`. Live: E2 egress probe. |
| P4 | Does ServiceLB open host ports? | Yes, it "leverage[s] hostPort" per LoadBalancer Service (`networking-services.md`) — hence `disable: [servicelb]`. |
| P5 | Which k3s, and its hashes? | `update.k3s.io/v1-release/channels`: `stable` = `v1.37.3+k3s1`. Binary sha256 from the release file equals Claude's own download (`08ff1663…ec3c`); tag commit `77c47460…7edf32`; `install.sh` at that commit `ed01f89f…c00b`. |
| P6 | Grafana 12.4.15 + ECharts 7.3.0? | Proven on the hub (v0.0.11 child A P1/P5/P6). Digest `2894082f…4b7e` is an index with `linux/amd64`, `linux/arm64`, `linux/arm` (Docker Hub, 2026-12-09). |
| P7 | Does Grafana run read-only, non-root, no capabilities? | Yes (Claude, m4 OrbStack, 2026-12-09): the pinned digest with `--read-only --tmpfs /tmp`, a data volume, `--user 472 --cap-drop ALL --security-opt no-new-privileges`, `GF_PLUGINS_PREINSTALL=volkovlabs-echarts-panel@7.3.0`: health `ok` 12.4.15, plugin installed onto the volume, anonymous `/api/search` → 401, no permission errors, 0 restarts. `local-path` volume ownership on k3s is checked live (E2: Grafana Ready). |

## Files

| File | Change |
|---|---|
| `deploy/demo-host/bootstrap.sh` | new: `install`, `renew-token`, `check` (D1–D4, E2b); `set -euo pipefail`; each step a function, testable with stubbed commands via `PATH` |
| `deploy/demo-host/k3s-config.yaml` | new: D1.4 with placeholder `TS_IP` |
| `deploy/demo-host/k3s-after-tailscale.conf` | new: D1.5 drop-in |
| `deploy/demo-host/platform/namespaces.yaml`, `deploy/demo-host/platform/kgi-collector-netpol.yaml`, `deploy/demo-host/platform/deployer-rbac.yaml` | new (D2) |
| `deploy/demo-host/app/kustomization.yaml`, `deploy/demo-host/app/grafana.yaml`, `deploy/demo-host/app/dashboard-provider.yaml` | new (D5) |
| `deploy/demo-host/deploy.sh` | new (D5 deploy order) |
| `deploy/demo-host/README.md` | new: run order (bootstrap → Tailscale grant → deploy → check → operator creates the friend's Viewer account; no admin for him before a contract), renew-token before demos, admin-password rotation note, uninstall (`/usr/local/bin/k3s-uninstall.sh`; delete the systemd drop-in, `/etc/rancher/k3s/config.yaml`, the `cni0` ufw rule, `~/.kube/config`, the Tailscale `tcp:30300` grant) |
| `tests/test_demo_host.py` | new (tests below) |
| `Makefile` | `test-all`: add `REQUIRE_SHELLCHECK=1` beside `REQUIRE_PROMTOOL=1 REQUIRE_NODE=1` (CI runs `make test-all`; `ci.yml` and `tests/test_ci_workflow.py` stay unchanged) |
| `CHANGELOG.md` | v0.0.21 entry line |

Nothing else changes. `tests/test_assets.py`, `tests/test_ci_workflow.py` and every other existing test stay green
unchanged.

## New tests (`tests/test_demo_host.py`)

Overlay tests build `deploy/demo-host/app` with `kustomize build` or `kubectl kustomize` (skip like `test_assets.py`
when neither exists; CI requires one). Each test names its control (a passing case) and its mutant (the change it must
catch); the worker proves each mutant red.

1. `test_app_overlay_keeps_pipeline` — `StatefulSet/stock-demo-pg` and its Service, `CronJob/stock-demo-daily`,
   `Job/stock-demo-backfill` (labelled `demo-host/phase: backfill`), `ConfigMap/tw-stock-taiex-dashboard`. Mutant: drop
   the backfill label.
2. `test_app_overlay_drops_unwanted` — no `Namespace`, no `stock-demo-live` Deployment/Service/ServiceMonitor, no
   `tw-stock-demo-dashboard-v2`. Control: the root build still has all of them. Mutant: remove one delete patch.
3. `test_every_rendered_kind_is_deployable_by_deployer` — every object is namespaced, in `stock-demo`, of a kind and
   apiGroup the `deployer` Role grants write on; no CRD kinds. Mutant: add a `ServiceMonitor` or a `Namespace`.
4. `test_only_grafana_nodeport_and_no_host_exposure` — exactly one NodePort Service (`grafana`, 30300); no
   `LoadBalancer`, `externalIPs`, `hostPort`, `hostNetwork`, `hostPath` in the overlay or `platform/`. Mutant: a second
   NodePort; a `hostPort`.
5. `test_grafana_pinned_and_locked_down` — `@sha256:` digest; plugin `@7.3.0`; anonymous and sign-up false; admin
   password from Secret `grafana-admin`; `Recreate`; every D5 securityContext field. Mutant: image by tag only;
   `readOnlyRootFilesystem` false.
6. `test_grafana_provisioning` — mounts present; provider path equals the dashboard mount; provider
   `allowUiUpdates: false`, `disableDeletion: true`; datasource Secret name. Mutant: `allowUiUpdates: true`.
7. `test_deployer_role` — Role rules exactly as D2 (no `secrets`, no `pods` write, no `pods/exec`, no `*`); RoleBinding
   in `stock-demo`; no ClusterRole/ClusterRoleBinding; nothing binds `deployer` in `kgi-collector`. Mutant: add
   `secrets` get; add `pods` create.
8. `test_namespaces_pod_security` — `stock-demo` `enforce: baseline`, `kgi-collector` `enforce: restricted`. Mutant:
   drop a label.
9. `test_kgi_collector_netpol` — `default-deny` shape; `allow-dns` is one `to` entry with both selectors, ports 53
   UDP/TCP only. Mutant: split the selectors into two `to` entries (OR).
10. `test_k3s_config_and_version_pins` — config keys of D1.4 with `TS_IP` placeholder; drop-in has `After=` and
    `Wants=tailscaled.service`; bootstrap constants equal the D1.3 values. Mutant: remove `servicelb` from `disable`.
11. `test_bootstrap_refuses_hash_mismatch` — stubbed `curl` serves a binary or an `install.sh` whose sha256 differs:
    non-zero, nothing written to the install path, `install.sh` never executed. Control: both match → proceeds. Mutant:
    skip the installer check.
12. `test_bootstrap_secrets_never_in_argv_or_output` — stub `kubectl` records argv and stdin; stub `openssl` returns a
    canary; stub `read` input supplies an admin-password canary: canaries appear only in recorded stdin, never in argv,
    stdout or stderr. Control: the expected `create secret` calls happened. Mutant: pass a value with `--from-literal`.
13. `test_bootstrap_secret_rerun` — `stock-demo-pg` exists: no new password generated, and the datasource is rendered
    from the existing `grafana_password`. Control: absent → generated.
14. `test_bootstrap_admin_password_rules` — empty or mismatched entries refused; no trailing newline in the stored value.
15. `test_bootstrap_kubeconfig_write` — for `install` and `renew-token`: token never in argv/stdout/stderr; file mode
    0600 in a 0700 directory, owned by the stub user; home taken from stubbed `getent`. Mutant: use
    `kubectl config set-credentials --token`.
16. `test_bootstrap_preflight_refuses` — each of: not Ubuntu, not x86_64, not root / no `SUDO_USER`, no tailnet address,
    a second interface in `100.64.0.0/10`, ufw inactive, passwordless sudo: non-zero, nothing changed. Control: all
    healthy passes. Plus re-run: same version skips install; other version refuses.
17. `test_deploy_order` — stub `kubectl` records calls: delete Job → apply non-backfill → rollouts → apply backfill →
    wait. Mutant: apply everything in one call.
18. `test_demo_host_files_have_no_host_identifiers` — no IPv4 literal outside `10.42.0.0/16`, `10.43.0.0/16`,
    `100.64.0.0/10`, `127.0.0.1`; no hostname outside an allowlist (`github.com`, `raw.githubusercontent.com`,
    `*.svc`, `grafana.com`) in `deploy/demo-host/`.
19. `test_bootstrap_shellcheck` — `shellcheck -S warning` on `bootstrap.sh` and `deploy.sh`; skips locally if absent,
    fails when `REQUIRE_SHELLCHECK=1`.

## Acceptance

```yaml
must:
  - id: M1
    text: bootstrap installs k3s v1.37.3+k3s1 only after the binary and install.sh match hashes pinned in the repo, with traefik and servicelb off, host-gw networking, secrets encryption, kubeconfig 0600, NodePorts limited to the node's tailnet address, externalIPs denied, and k3s ordered after tailscaled
  - id: M2
    text: the app overlay renders the unchanged daily pipeline plus one pinned, locked-down Grafana with only the TAIEX dashboard, exposed only as NodePort 30300, and every object is deployable by deployer
  - id: M3
    text: kgi-collector exists with restricted Pod Security and default-deny traffic except DNS; stock-demo enforces baseline Pod Security; deployer has rights in stock-demo only, with no Secret access through the API
  - id: M4
    text: over the tailnet, Grafana answers and, after login, shows the TAIEX daily K-line with the backfilled candles
must_not:
  - id: N1
    text: any port of the demo host reachable from the public internet
    red_on_prefix: invariant (no pre-fix host config); guarded offline by tests 4 and 10 with named mutants; proven live by E2a (also after a reboot)
  - id: N2
    text: the deployer identity reads a Secret through the API, has any right in kgi-collector, or escapes to the node (privileged, hostPath, hostNetwork, hostPort pod)
    red_on_prefix: tests 7 and 8 mutants; live E2a can-i matrix and E2b Pod Security rejections
  - id: N3
    text: a pod in kgi-collector reaches anything but DNS
    red_on_prefix: test 9 mutant; live E2b egress probe
  - id: N4
    text: Grafana serves anything without login, allows sign-up or UI edits of the shipped dashboard, or runs an unpinned image or plugin
    red_on_prefix: tests 5 and 6 mutants; live E2a anonymous request
  - id: N5
    text: a secret value appears in argv, output or a repo file, or k3s or its installer runs without a pinned-hash match
    red_on_prefix: tests 11, 12, 15 mutants; test 18
  - id: N6
    text: the public delayed demo changes
    red_on_prefix: invariant; guarded by test 2's control, tests/test_assets.py and tests/test_ci_workflow.py unchanged and green, and the land scope check
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5, N6]
    command: make test-all
    intent: "Before anything touches the VM, the tests build the whole demo-host setup on a laptop and check it: only Grafana is exposed and only on the private network, Grafana needs a login and uses pinned versions, the collector's space is sealed off, the deploy account Claude uses cannot read passwords through Kubernetes or escape to the machine, and the install script refuses a tampered k3s download and never puts a password on a command line or screen."
  - id: E2a
    kind: live
    by: claude (as deployer over ssh kgi-vm, and from m4 off the tailnet), after the operator runs bootstrap and Claude runs deploy.sh
    proves: [M1, M3, N1, N2, N4]
    checks:
      - k3s --version; ss -tulnp listing reviewed (every listener on 0.0.0.0 or the public address is explained, e.g. sshd behind ufw; no 8472/udp)
      - from m4 to the public name, TCP 22 80 443 3000 5432 6443 10250 30300 and a 30000-32767 sample, UDP 8472 41641 -> all time out; via the tailnet address 30300 /api/health -> 200 (positive control)
      - kubectl auth can-i as deployer -> no for get/list secrets in stock-demo and kgi-collector, create pods anywhere, anything in kgi-collector; yes for create deployments in stock-demo (positive control)
      - server-side dry-run as deployer of a Service with externalIPs -> rejected; a plain ClusterIP Service dry-run -> accepted (positive control)
      - anonymous GET of the TAIEX dashboard API -> 401; Grafana log shows volkovlabs-echarts-panel 7.3.0 installed; backfill Job complete
      - deployer token expiry date printed
      - the public probe and /api/health repeated after the operator reboots the VM
    intent: "After the install, Claude checks from outside and inside: nothing on the VM answers from the internet, even after a reboot, while Grafana answers on the private network; the deploy account Claude uses cannot read passwords, cannot touch the collector's space and cannot start containers that reach the machine; and Grafana turns away anyone who has not logged in."
  - id: E2b
    kind: live
    by: operator (sudo bash deploy/demo-host/bootstrap.sh check — admin probes Claude's account is not allowed to run)
    proves: [M3, N2, N3]
    checks:
      - pod in kgi-collector (restricted-compliant spec): DNS lookup succeeds, HTTPS to a public site fails; the same pod in stock-demo reaches it (positive control); both deleted
      - server-side dry-run in stock-demo of privileged, hostPath, hostNetwork and hostPort pods -> each rejected by Pod Security; a plain pod -> accepted (positive control)
      - prints PASS/FAIL per check and no secret value
    intent: "You run one check command on the VM: it proves the collector's space can look up names but reach nothing else on the internet, and that the app's space refuses any container that tries to reach into the machine; it prints only PASS or FAIL lines, which you send to Claude."
  - id: E3
    kind: live
    by: operator
    proves: [M4]
    check: log in to Grafana over Tailscale (http://<tailnet address>:30300) and screenshot the TAIEX dashboard
    intent: "You open Grafana on your Mac over Tailscale, log in, and see the TAIEX daily K-line filled with about six months of candles; your screenshot proves the dashboard works end to end on the new host."
interface:
  install: sudo bash deploy/demo-host/bootstrap.sh install   # operator, on kgi-vm, checkout of tw-stock-demo at the v0.0.21 head
  check: sudo bash deploy/demo-host/bootstrap.sh check       # operator
  deploy: bash deploy/demo-host/deploy.sh                    # Claude over ssh kgi-vm, KUBECONFIG=~/.kube/config
  renew: sudo bash deploy/demo-host/bootstrap.sh renew-token # before each demo
```

## Contract readers

| Contract | Readers (grep, 2026-12-09) | Writers | Change |
|---|---|---|---|
| Secret `stock-demo-pg` keys `password`, `grafana_password` | `deploy/postgres.yaml:39`; `deploy/jobs.yaml:45,47,95,97` | hub: `k3d-manager/scripts/etc/argocd/tw-stock-demo/externalsecret-pg.yaml:4,22-35`; demo host: `bootstrap.sh` (new) | none on the hub; new writer on the demo host, same keys |
| Role `grafana_ro`, database `stockdemo`, Service `stock-demo-pg.stock-demo.svc:5432` | Grafana datasource (hub template `externalsecret-grafana-datasource.yaml:27-31`; demo host D3) | `sql/roles.sql:4-15` (via the load step), `deploy/postgres.yaml` | none |
| Datasource uid `tw-stock-pg` | `dashboards/tw-stock-taiex.json` (10 refs), `dashboards/tw-stock-demo.json` (17 refs) | hub `externalsecret-grafana-datasource.yaml:27`; demo host `bootstrap.sh` | none |
| Secret `tw-stock-demo-grafana-datasource`, key `tw-stock-demo-datasource.yaml` | `deploy/demo-host/app/grafana.yaml` (new) | hub ESO (monitoring ns, separate); demo host `bootstrap.sh` | new on the demo host |
| Secret `grafana-admin`, key `admin-password` | `deploy/demo-host/app/grafana.yaml` (new) | `bootstrap.sh` (new) | new |
| ConfigMap `tw-stock-taiex-dashboard`, key `tw-stock-taiex.json` | hub Grafana sidecar (label); `deploy/demo-host/app/grafana.yaml` mount (new) | root `kustomization.yaml` configMapGenerator | new reader: a rename at the root breaks the demo host (test 1 catches) |
| Root objects deleted by the overlay: `Namespace/stock-demo`, `stock-demo-live` Deployment/Service/ServiceMonitor, `ConfigMap/tw-stock-demo-dashboard-v2`; `Job/stock-demo-backfill` relabelled | `deploy/demo-host/app/kustomization.yaml` (new) | `deploy/namespace.yaml`, `deploy/live.yaml`, `deploy/jobs.yaml`, root `kustomization.yaml` | new dependency on these names (tests 1–3 catch a rename) |
| `kgi-collector` namespace and NetworkPolicies | the later collector child (adds one egress rule) | `deploy/demo-host/platform/` (new) | new |
| NodePort 30300 on the tailnet | Tailscale grant (D6), E2a, E3 | `deploy/demo-host/app/grafana.yaml` | new |

## Review disposition (rev 1 → rev 2)

Fable (blind subagent) and Neon (`tsd-v0021a-spec-neon`, `gemini-4-neon-high`) both NEEDS REWORK.
All findings accepted:

- Namespace and ServiceMonitor left in the build (both, BLOCKING) → D5 deletes; test 3 checks every kind is deployable.
- No Pod Security → node escape (both, BLOCKING) → D2 `baseline` / `restricted`; `DenyServiceExternalIPs` (Fable); test 8; E2a/E2b checks.
- Unverified `install.sh`, same-origin checksum (both) → D1.3 pinned hashes and commit; test 11 covers both files.
- "Cannot see any password" overclaim; `pods` write unused (both) → D2 accepted residual stated; `pods` read-only; N2 and intents reworded.
- Token in argv / unsafe kubeconfig write (Neon, BLOCKING) → D4; test 15.
- Grafana read-only root unproven; no `Recreate` (both) → P7 proven locally; `Recreate`; `GF_LOG_MODE=console`.
- `ci.yml` edit breaks `test_ci_workflow.py` (Neon, BLOCKING) → no `ci.yml` change; `REQUIRE_SHELLCHECK=1` in `make test-all`.
- Netpol pod probe needs admin, not Claude (Neon, BLOCKING) → E2b, operator-run `bootstrap.sh check`.
- Passwordless sudo would void isolation (Fable) → D1.1 preflight refuses it; test 16.
- `100.64.0.0/10` too broad; boot order (both) → node `/32`, second-interface refusal, systemd drop-in, reboot re-check.
- ufw pod rules spoofable; VXLAN socket (Neon) → `cni0`-scoped rule; `host-gw`.
- Backfill race and immutable Job (both) → `deploy.sh` phases; test 17.
- Secret partial re-run, empty/newline admin password, exact datasource YAML (Neon) → D3; tests 13, 14.
- Dashboard UI edits, async plugin (Neon, Fable) → provider locked; E2a checks the plugin installed.
- Contract readers incomplete (both) → table extended.
- Test controls and mutants, AND-shaped DNS peer, preflight coverage, host-identifier check (both) → tests 1–19 name controls and mutants; tests 9, 16, 18.
- NITs: re-run rule, uninstall steps, multi-arch digest, N1 invariant, token expiry, `namespace:` field, admin password first-start note, public UDP probe — all folded in.

## Open decisions (operator)

**Operator answers (2026-12-09):** 1 — "I will have a conversation with my friend for how he like to do that" (open; does not block this child: D6 grants only the operator, the friend's path is added after that talk). 2 — "we need a view account. for admin that should happen only contract is signed": the operator keeps `admin`; after deploy the operator creates a **Viewer** account for the friend in the Grafana UI (password handed to him directly, never through Claude); the friend gets no admin rights before a contract is signed.

1. **How the friend views the dashboard.** (a) Share `kgi-vm` with his Tailscale account (he installs the Tailscale app;
   grant `autogroup:shared` → `tag:kgi` `tcp:30300` only; nothing public) — **recommended for the demo**; (b) a public
   HTTPS URL on his domain (Caddy + Let's Encrypt + Grafana login) — more exposure; its own child later.
2. **Grafana accounts.** The operator holds `admin` and creates a Viewer account for the friend in the Grafana UI (password
   given to him directly, never through Claude); or admin only for the first demo.

## Out of scope

The KGI collector (Mono, DLLs, credentials, egress rule to KGI) — next child, after the market-hours proof; today's live
candle; ArgoCD, Vault/ESO, Prometheus/alerting, backups, a public URL; any change to the hub or the public demo.
