# k3d-manager LaunchAgents Reference

All `com.k3d-manager.*` LaunchAgents live in `~/Library/LaunchAgents/`.
Templates (where they exist) are in `scripts/etc/launchd/`.
Install via `make <target>` or via the plugin function noted below.

---

## Daemons at a Glance

| Label | Port / Action | KeepAlive | Install Method | Log |
|-------|--------------|-----------|----------------|-----|
| `com.k3d-manager.webhook` | HTTP server 127.0.0.1:7443 | ✅ | `make setup-worker` (runs `bin/k3dm-webhook-setup`) | `~/Library/Logs/k3dm-webhook.log` |
| `com.k3d-manager.webhook-token-rotate` | Updates Cloudflare relay and Keychain token | ❌ (timer: 6h) | Not installed by machine setup | `~/Library/Logs/k3dm-webhook-token-rotate.log` |
| `com.k3d-manager.ssh-tunnel` | Hostinger SSH forward → `:6443` | ✅ | `tunnel_start` | `/tmp/k3d-manager-tunnel.out`, `.err` |
| `com.k3d-manager.ssh-tunnel-vault` | Hostinger Vault reverse tunnel | ✅ | `tunnel_start` | `/tmp/k3d-manager-tunnel-vault.out`, `.err` |
| `com.k3d-manager.sandbox.ssh-tunnel` | Sandbox SSH forward → `:16443` | ✅ | `TUNNEL_SCOPE=sandbox tunnel_start` | `/tmp/k3d-manager-sandbox-tunnel.out`, `.err` |
| `com.k3d-manager.sandbox.ssh-tunnel-vault` | Sandbox Vault reverse tunnel | ✅ | `TUNNEL_SCOPE=sandbox tunnel_start` | `/tmp/k3d-manager-sandbox-tunnel-vault.out`, `.err` |
| `com.k3d-manager.cloudflare-tunnel` | Cloudflare tunnel → `3ai-talk.org` | ✅ | `_ensure_cloudflare_tunnel_agent` (`scripts/lib/cloudflare_tunnel.sh`) | `~/.local/share/k3d-manager/logs/cloudflare-tunnel.log` |
| `com.k3d-manager.argocd-port-forward` | ArgoCD UI → `localhost:18080` (ubuntu-k3s) | ✅ | k3s-hostinger provider (`_hostinger_refresh_access_layer`) | `~/.local/share/k3d-manager/logs/argocd-pf.log` |
| `com.k3d-manager.frontend-port-forward` | Frontend → `frontend.shopping-cart.local:80` (ubuntu-k3s) | ✅ | manual | `~/.local/share/k3d-manager/logs/frontend-pf.log` |
| `com.k3d-manager.vault-port-forward` | Vault → `localhost:18200` (k3d-k3d-cluster) | ✅ | `make install-vault-port-forward` | `~/Library/Logs/k3dm-vault-port-forward.log` |
| `com.k3d-manager.keycloak-port-forward` | Keycloak → `localhost:8880` / `keycloak.shopping-cart.local` (k3d-k3d-cluster) | ✅ | k3s-hostinger provider (`_hostinger_refresh_access_layer`) | `~/.local/share/k3d-manager/logs/keycloak-pf.log` |
| `com.k3d-manager.prometheus-port-forward` | Prometheus → `localhost:19090` (k3d-k3d-cluster) | ✅ | `make install-prometheus-port-forward` | `~/Library/Logs/k3dm-prometheus-port-forward.log` |
| `com.k3d-manager.alertmanager-port-forward` | Alertmanager raw backend → `localhost:19093` (k3d-k3d-cluster) | ✅ | `make install-alertmanager-port-forward` | `~/Library/Logs/k3dm-alertmanager-port-forward.log` |
| `com.k3d-manager.alertmanager-auth-proxy` | Alertmanager login proxy → `localhost:9093` | ✅ | `make install-alertmanager-auth-proxy` | `~/Library/Logs/k3dm-alertmanager-auth-proxy.log` |
| `com.k3d-manager.cleanup` | Purges stale repo-owned temp files, Playwright artifacts, screenshots, Packer ISO/lock files (>30d), port markers (>7d), and placeholder `TemporaryDirectory.*` dirs | ❌ (timer: daily 03:00) | `make install-cleanup` | `~/Library/Logs/k3dm-cleanup.log` |
| `com.k3d-manager.acg-watch` | Watches ACG sandbox TTL; auto-extends or notifies | ❌ (on-demand) | `acg_watch_start` / `make acg-watch` | `~/.local/share/k3d-manager/run/k3d-manager-acg-watch.err` |
| com.k3d-manager.sandbox-reaper | Removes the hub registration + apps of an expired ACG sandbox; Slack notice | ❌ (timer: 10m) | make install-sandbox-reaper | ~/.local/share/k3d-manager/logs/sandbox-reaper.log |

---

## Persistent Port-Forwards

## Sandbox reaper (bin/k3dm-sandbox-reaper)

The reaper uses a two-signal gate: every matching ArgoCD Application must remain `Unknown`
for a 30-minute grace period, and AWS must confirm that the sandbox is gone (the CloudFormation
stack is deleted or the credentials are dead). Reachability alone never triggers cleanup. Each
successful or failed action is logged, and actions are notified to Slack.

Install with `make install-sandbox-reaper`; remove with `make uninstall-sandbox-reaper`. Slack
notices go through `bin/k3dm-slack-notify`, which reads the message on stdin and posts it with the
Hermes Slack webhook (Keychain `k3dm-slack-webhook`).

To preview a run by hand, use `K3DM_SANDBOX_REAPER_DRYRUN=1 bin/k3dm-sandbox-reaper` and then
`tail ~/.local/share/k3d-manager/logs/sandbox-reaper.log`. If a registration was removed
wrongfully, redo it with `make argocd-registration`.

These use `KeepAlive=true` — launchd auto-restarts them if the process exits.

### `com.k3d-manager.argocd-browser-https`
- **Lifetime:** exists only while an ACG sandbox is up on the hub; without a sandbox, use the public Argo CD name
- **Listener:** sandbox-owned HTTPS on port 18443, relayed to local port 443
- **Certificate:** Vault PKI; `cluster-up` and `cluster-refresh` renew it when fewer than 10 days remain and restart the listener

### `com.k3d-manager.argocd-port-forward`
- **Cluster:** `ubuntu-k3s` (ACG EC2)
- **Mapping:** `localhost:18080` → `svc/argocd-server:80` (namespace: `cicd`)
- **Browser access:** via `com.k3d-manager.argocd-browser-https` (loopback HTTPS listener at `argocd.shopping-cart.local:443`)
- **Template:** none (written by the k3s-hostinger provider, `_hostinger_refresh_access_layer`)

### `com.k3d-manager.frontend-port-forward`
- **Cluster:** `ubuntu-k3s` (ACG EC2)
- **Mapping:** `127.0.0.2:80` → `svc/frontend:80` (namespace: `shopping-cart-apps`) via port `3000:80`
- **Browser access:** `http://frontend.shopping-cart.local/`
- **Template:** none (installed manually)

### `com.k3d-manager.vault-port-forward`
- **Cluster:** `k3d-k3d-cluster` (local k3d)
- **Mapping:** `localhost:18200` → `vault-0:8200` (namespace: `secrets`)
- **Template:** `scripts/etc/launchd/com.k3d-manager.vault-port-forward.plist.tmpl`
- **Install:** `make install-vault-port-forward`

### `com.k3d-manager.keycloak-port-forward`
- **Cluster:** `k3d-k3d-cluster` (local k3d)
- **Mapping:** `localhost:8880` → `svc/keycloak:80` (namespace: `identity`)
- **Browser access:** `http://keycloak.shopping-cart.local/` (via `/etc/hosts` → 127.0.0.1:8880)
- **Health check:** `http://keycloak.shopping-cart.local/health/live`
- **Template:** none (written by the k3s-hostinger provider, `_hostinger_refresh_access_layer`, via a wrapper script)

### `com.k3d-manager.prometheus-port-forward`
- **Cluster:** `k3d-k3d-cluster` (local hub)
- **Mapping:** `localhost:19090` → `svc/prometheus-operated:9090` (namespace: `monitoring`)
- **Health check:** `http://localhost:19090/-/ready`
- **Template:** `scripts/etc/launchd/com.k3d-manager.prometheus-port-forward.plist.tmpl`
- **Install:** `make install-prometheus-port-forward`

### `com.k3d-manager.alertmanager-port-forward`
- **Cluster:** `k3d-k3d-cluster` (local hub)
- **Mapping:** `localhost:19093` → `svc/kube-prometheus-stack-alertmanager:9093` (namespace: `monitoring`)
- **Browser access:** raw backend only; the login proxy fronts it
- **Health check:** raw backend check only
- **Template:** `scripts/etc/launchd/com.k3d-manager.alertmanager-port-forward.plist.tmpl`
- **Install:** `make install-alertmanager-port-forward`

### `com.k3d-manager.alertmanager-auth-proxy`
- **Cluster:** local macOS login gate
- **Mapping:** `localhost:9093` → `localhost:19093`
- **Browser access:** `https://alertmanager.3ai-talk.org/` or `http://localhost:9093/`
- **Health check:** `https://alertmanager.3ai-talk.org/api/v2/status`
- **Credential behavior:** rereads `~/.local/share/k3d-manager/alertmanager-basic-auth.env` on each request so password rotation and file regeneration stay in sync without a manual restart
- **Self-heal behavior:** `bin/cluster-status` now best-effort reinstalls the Alertmanager port-forward and auth-proxy LaunchAgents if the local plists or listeners (`19093`, `9093`) are missing, which covers the common post-reboot / unloaded-agent case before service health is checked
- **Template:** `scripts/etc/launchd/com.k3d-manager.alertmanager-auth-proxy.plist.tmpl`
- **Install:** `make install-alertmanager-auth-proxy`

---

## Network Daemons

### `com.k3d-manager.ssh-tunnel`
- **Tool:** `autossh` (auto-reconnecting SSH)
- **Tunnels:**
  - `-L 127.0.0.1:6443:localhost:6443` — forward local 6443 → Hostinger k3s API
- **Install:** `tunnel_start` (writes and bootstraps the forward and vault agents)
- **Logs:** `/tmp/k3d-manager-tunnel.out` and `.err`; `.err` lines are UTC timestamped and logs over 5 MB rotate to `.1`.

### `com.k3d-manager.ssh-tunnel-vault`
- **Tool:** `ssh` (auto-reconnecting SSH)
- **Tunnel:** reverse-forward Hostinger:8200 → local Vault at `127.0.0.1:18200` (for ESO)
- **Install:** `tunnel_start`
- **Logs:** `/tmp/k3d-manager-tunnel-vault.out` and `.err`; `.err` lines are UTC timestamped and logs over 5 MB rotate to `.1`.
- **Target host:** `ubuntu` user on the Hostinger server

### `com.k3d-manager.sandbox.ssh-tunnel` and `com.k3d-manager.sandbox.ssh-tunnel-vault`
- **Tool:** `autossh` and `ssh` (auto-reconnecting SSH)
- **Tunnels:** local `127.0.0.1:16443 → ubuntu:6443` and reverse `ubuntu:8200 → 127.0.0.1:18200`
- **Install:** `TUNNEL_SCOPE=sandbox tunnel_start`
- **Logs:** `/tmp/k3d-manager-sandbox-tunnel.out`, `.err`, `-vault.out`, and `-vault.err`; error logs are UTC timestamped and rotate above 5 MB to `.1`.

### `com.k3d-manager.cloudflare-tunnel`
- **Tool:** `cloudflared`
- **Config:** `~/.cloudflared/config.yml`
- **Exposes:** `grafana.3ai-talk.org`, `prometheus.3ai-talk.org` → services on ubuntu-k3s; `alertmanager.3ai-talk.org` → the local Alertmanager login proxy
- **Install:** `_ensure_cloudflare_tunnel_agent` writes and bootstraps `~/Library/LaunchAgents/com.k3d-manager.cloudflare-tunnel.plist`.

#### Regenerating the tunnel config

The repo-managed template and provider origins render to `~/.cloudflared/config.yml` with the
permanent app cluster selected by default:

```bash
make cloudflared-config
```

This checks for drift without changing the live file. Review the unified diff, then install it
with `make cloudflared-config APPLY=1`; the previous file is saved as `config.yml.bak.<UTC timestamp>`.
Restart the tunnel separately if needed using the launchd hint printed by the target.

---

## Periodic Daemons

### `com.k3d-manager.webhook`
- **Trigger:** `KeepAlive=true` (persistent HTTP server)
- **Port:** 7443 on 127.0.0.1 (`K3DM_WEBHOOK_PORT`); Slack slash commands reach it through the relay Worker
- **Binary:** `bin/k3dm-webhook` (Python)
- **Install:** `make setup-worker` (runs `bin/k3dm-webhook-setup`, then `bin/k3dm-worker-setup`); safe to re-run
- **Restart after code changes:** `make restart-webhook`

### `com.k3d-manager.webhook-token-rotate`
- **Trigger:** `StartInterval=21600` (every 6 hours)
- **Action:** The timer is not installed. Manual rotation with `make rotate-webhook-token` updates the Cloudflare Worker, local Keychain, `cicd/k3dm-webhook-token` cluster Secret, and `K3DM_WEBHOOK_TOKEN` GitHub secret, then checks the public webhook and the cluster copy. Use `make rotate-webhook-token RESYNC=1` to repair all readers from the Keychain token after a partial failure. Machine setup does not install this agent.
- **Template:** `scripts/etc/launchd/com.k3d-manager.webhook-token-rotate.plist.tmpl`
- **Install:** `make install-token-rotator` (manual only; leave uninstalled)

### `com.k3d-manager.cleanup`
- **Trigger:** `StartCalendarInterval` (daily at 03:00)
- **Action:** Prunes stale repo-owned temp files from `/tmp`, trims archived screenshots, clears old Playwright/BATS temp dirs, and removes stale placeholder `TemporaryDirectory.*` directories when they contain only `.keep-directory`
- **Binary:** `bin/k3dm-cleanup`
- **Template:** `scripts/etc/launchd/com.k3d-manager.cleanup.plist.tmpl`
- **Install:** `make install-cleanup`

### `com.k3d-manager.acg-watch`
- **Trigger:** `StartInterval=1800` (runs every 30 minutes, not KeepAlive)
- **Action:** Monitors ACG sandbox TTL; sends Slack DM before expiry; optionally auto-extends session
- **Script:** `~/.local/share/k3d-manager/acg-watch-run.sh` (generated by `acg_watch_start`)
- **Logs:** `~/.local/share/k3d-manager/run/k3d-manager-acg-watch.out` and `~/.local/share/k3d-manager/run/k3d-manager-acg-watch.err`
- **Install:** `acg_watch_start` plugin function or `make acg-watch`

---

## Node health watchdog (`bin/k3dm-node-health-watch`)

The watchdog restarts a node that stays NotReady past the failure threshold. A Ready node with a slow `/healthz` is advisory only and is never restarted. A Ready node whose kubelet tunnel fails fast with `proxy error ... :10250, code 502` for `K3DM_NODE_TUNNEL_THRESHOLD` ticks (default 6, or 3 minutes at the 30-second tick) is restarted through the same cooldown. An unreachable API server is advisory only.

The recovery environment knobs are `K3DM_NODE_RECOVERY_CONTEXT`, `K3DM_NODE_RECOVERY_NODE`, `K3DM_NODE_RECOVERY_INTERVAL`, `K3DM_NODE_RECOVERY_FAILURE_THRESHOLD`, `K3DM_NODE_RECOVERY_COOLDOWN`, `K3DM_NODE_RECOVERY_HEALTHZ_TIMEOUT`, `K3DM_NODE_RECOVERY_ENABLED`, `K3DM_NODE_RECOVERY_LOG`, `K3DM_NODE_RECOVERY_STATE`, and `K3DM_NODE_TUNNEL_THRESHOLD`. The log is `~/.local/share/k3d-manager/logs/node-health-watch.log` by default. See [the dead kubelet tunnel bug](../bugs/2026-10-09-node-health-watch-ignores-ready-node-with-dead-kubelet-tunnel.md).

## PATH under launchd

launchd does not read the operator's shell profile; the plist's `EnvironmentVariables` `PATH` is
the complete `PATH` for every child process.

`~/.local/bin` holds `k3d`, `istioctl`, `k3d-manager`, `agy` and `secret-cli`. It is now the
first entry in the webhook plist's `PATH`, set in
`scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl` — fix the **template**, never only the
generated file, or the next `k3dm-webhook-setup` reinstalls the defect.

`cloud-bridge` and `prometheus-credential-rotator` now lead with it too. Both are rendered by
code in this repo, so `{{HOME}}` resolves: `prometheus-credential-rotator` already substituted it
in `_observability_install_prometheus_rotator`, and `install-cloud-bridge` gained the
`s|{{HOME}}|$(HOME)|g` expression it was missing — without that the placeholder would have landed
in the plist verbatim and broken `PATH` outright.

**`hermes` is the exception, and not by oversight.** Its plist is rendered by
`_install_hermes_agent` in the lib-foundation subtree, which substitutes only `{{HERMES_BIN}}`,
`{{K3DM_REPO_ROOT}}` and `{{HERMES_LOG}}`. There is no `{{HOME}}` expansion to hook, launchd does
not expand `$HOME` inside a plist string, and `scripts/lib/foundation/` must never be edited here —
that change belongs upstream in lib-foundation. So `bin/k3dm-hermes` prepends `~/.local/bin` to its
own `os.environ["PATH"]` at import time instead. Fixing the template without the upstream change
would write a literal `{{HOME}}/.local/bin` into the plist.

Defence in depth: any `bin/` script a LaunchAgent may invoke should also normalize `PATH` itself,
so it stays correct under a plist nobody has fixed yet. The scripts that do are `bin/cluster-up`,
`bin/cluster-down`, `bin/k3dm-node-health-watch`, `bin/k3dm-vault-failover` and `bin/k3dm-hermes`.

`scripts/tests/bin/launchd_plist_path.bats` asserts all of this: the three templates lead with
`{{HOME}}/.local/bin`, keep the homebrew and system entries, the Makefile substitutes `{{HOME}}`,
and `bin/k3dm-hermes` normalizes `PATH`. That suite exists because the original defect survived
precisely because no test read those strings.

A command that works in a terminal and fails under launchd is this bug, not a logic bug — check
`PATH` first.

### Applying a plist change requires bootout, not restart

`make restart-webhook` runs `launchctl kickstart -k`. That restarts the *process* but reuses
launchd's cached service definition, so a changed `EnvironmentVariables` block is **not** picked
up: the restart succeeds, exits 0, and changes nothing. Use bootout/bootstrap instead, and verify
by reading the value back rather than trusting the exit code:

```bash
launchctl bootout "gui/$(id -u)/com.k3d-manager.webhook"
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.k3d-manager.webhook.plist
launchctl print "gui/$(id -u)/com.k3d-manager.webhook" | grep -E '^[[:space:]]+PATH =>'
```

`bootout` drops any in-flight job, so check `~/.local/share/k3d-manager/webhook-jobs/*/status`
first. Filter that `launchctl print` output to the key you care about — the unfiltered
environment block contains Slack credentials.

## Common Operations

```bash
# Reload webhook after code changes
make restart-webhook

# Install/reinstall port-forwards (run once or after kubeconfig changes)
make install-vault-port-forward
make install-prometheus-port-forward

# Check LaunchAgent status
launchctl print "gui/$(id -u)/com.k3d-manager.webhook"
launchctl print "gui/$(id -u)/com.k3d-manager.prometheus-port-forward"

# View logs
tail -f ~/Library/Logs/k3dm-webhook.log
tail -f ~/Library/Logs/k3dm-prometheus-port-forward.log
tail -f ~/Library/Logs/k3dm-alertmanager-port-forward.log

# Manually unload/reload a specific agent
launchctl bootout "gui/$(id -u)/com.k3d-manager.<label>"
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.k3d-manager.<label>.plist
```

---

## /etc/hosts Entries (required for browser access)

```
127.0.0.1   keycloak.shopping-cart.local
127.0.0.1   argocd.shopping-cart.local
127.0.0.3   frontend.shopping-cart.local
127.0.0.1   prometheus.shopping-cart.local
127.0.0.1   grafana.shopping-cart.local
127.0.0.1   prometheus.3ai-talk.org
127.0.0.1   grafana.3ai-talk.org
```

`127.0.0.3` (sandbox frontend) uses the loopback alias managed by `com.k3d-manager.sandbox.loopback-alias.plist`.
`127.0.0.2` is Hostinger's frontend address, the target of the Cloudflare route `frontend.3ai-talk.org`, and
keeps its alias in `com.k3d-manager.loopback-alias.plist`. A sandbox never binds or removes it.

## Pausing the Vault failover watchdog

On the hub only (every other Mac is refused, also one that was the hub before):

    make vault-watchdog-status   # on or off, and the last result
    make vault-watchdog-off      # pause; stays off after a login or restart
    make vault-watchdog-on       # resume

While it is off, nothing points Hostinger to its own secrets if the hub's Vault goes down.
