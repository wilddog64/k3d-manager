# Architecture: Cloudflare Tunnel + Slack Relay

Two related subsystems that together expose local k3d-manager services to the
internet and accept Slack slash commands that drive cluster lifecycle.

---

## 1 — Cloudflare Named Tunnel (ingress)

`cloudflared` runs as a macOS LaunchAgent (`com.k3d-manager.cloudflare-tunnel`)
installed by `bin/cluster-up` Step 10h. It dials outbound to the Cloudflare edge
(no inbound firewall holes required) and routes public hostnames to local
port-forwarded services on the Mac.

```mermaid
flowchart LR
    Browser["Browser / Client"]

    subgraph CF["Cloudflare Edge (3ai-talk.org)"]
        DNS["DNS"]
        Edge["Cloudflare Edge\n(TLS termination)"]
    end

    subgraph Mac["Mac (LaunchAgent)"]
        CFD["cloudflared\ncom.k3d-manager.cloudflare-tunnel\n~/.cloudflared/config.yml"]

        subgraph Locals["Local Listeners"]
            WH["k3dm-webhook\n127.0.0.1:7443"]
            ARGO["ArgoCD port-forward\nlocalhost:8080"]
            KC["Keycloak port-forward\nlocalhost:8880"]
            FE["Frontend HTTP listener\n127.0.0.2:80"]
            PROM["Prometheus port-forward\nlocalhost:19090"]
            AMPROXY["Alertmanager auth proxy\nlocalhost:9093"]
            AMRAW["Alertmanager backend\nlocalhost:19093"]
            GRAF["Grafana port-forward\nlocalhost:3001"]
            PGW["Pushgateway port-forward\nlocalhost:9092"]
        end
    end

    Browser -->|HTTPS| DNS
    DNS --> Edge
    Edge -->|"outbound tunnel\n(QUIC/HTTP2)"| CFD

    CFD -->|"webhook.3ai-talk.org"| WH
    CFD -->|"argocd.3ai-talk.org"| ARGO
    CFD -->|"keycloak.3ai-talk.org"| KC
    CFD -->|"frontend.3ai-talk.org"| FE
    CFD -->|"prometheus.3ai-talk.org"| PROM
    CFD -->|"grafana.3ai-talk.org"| GRAF
    CFD -->|"alertmanager.3ai-talk.org"| AMPROXY
    AMPROXY -->|"basic auth"| AMRAW
    WH -->|"POST /metrics/job/k3dm-webhook\n(deployment metrics)"| PGW
```

### Key files

| File | Purpose |
|------|---------|
| `scripts/etc/cloudflared/config.yml` | Static ingress rules (hostname → local service) |
| `com.k3d-manager.alertmanager-auth-proxy` | LaunchAgent that keeps the Alertmanager login proxy on `localhost:9093` available for Cloudflare |
| `com.k3d-manager.alertmanager-port-forward` | LaunchAgent that keeps raw Alertmanager on `localhost:19093` available for the proxy |
| `~/.cloudflared/<tunnel-id>.json` | Tunnel credentials (restored from Keychain by `cluster-up`) |
| `~/.cloudflared/cert.pem` | Cloudflare origin cert (restored from Keychain) |
| `bin/cluster-up` Step 10h | Installs/updates the Cloudflare tunnel LaunchAgent plist |
| `bin/cluster-up` Step 14c | Installs Pushgateway port-forward LaunchAgent (localhost:9092) |
| `bin/cluster-down` | Unloads and removes all LaunchAgent plists |

---

## 2 — Slack Relay → Webhook Server (command path)

There are two inbound paths from Slack to the webhook:

- **Slash commands** — user types `/cluster-up` etc. in any channel; Slack sends a form POST to the Cloudflare Worker which verifies and forwards. The Worker itself refuses `/cluster-down hostinger`, `/cluster-down hub`, `/cluster-up hostinger` and any `/cluster-resume` that is not exactly one of `aws`, `gcp`, `az` (ephemeral reply with the console command, nothing relayed). Each refusal is also reported, best effort and without waiting, to the webhook route `/api/v1/slack-refusal`, which can only write one denied audit line (command, reason code, provider word, channel and the Slack account); the typed text is never sent. If the report fails, the refusal reply is unchanged and no line is written. An older webhook answers 404 to the report and runs nothing, so either side may deploy first.
- **Thread replies** — user types in an active job thread; Slack sends a `message` event via the Events API; the Worker forwards it to `/slack/events` on the webhook.

The Worker's `ALLOWED_COMMANDS` set is the outer gate — anything else never reaches the
tunnel:

```js
'/cluster-up' '/cluster-down' '/cluster-status' '/cluster-diagnose' '/cluster-refresh'
'/cluster-resume' '/cleanup-stale-sandbox' '/argocd-upgrade' '/ask-docs' '/papercut'
'/hermes-auth' '/k3dm' '/ask' '/claude' '/gemini' '/codex'
```

```mermaid
sequenceDiagram
    actor User as User (Slack)
    participant Slack as Slack API
    participant Worker as Cloudflare Worker<br/>workers/slack-relay/index.js
    participant Tunnel as Cloudflare Tunnel<br/>webhook.3ai-talk.org
    participant WH as k3dm-webhook<br/>bin/k3dm-webhook<br/>127.0.0.1:7443
    participant Job as Background Thread<br/>~/.local/share/k3d-manager/webhook-jobs/<id>/
    participant Bin as bin/cluster-up etc.

    note over User,Bin: Path A — Slash command
    User->>Slack: /cluster-up aws
    Slack->>Worker: POST /slack/commands<br/>(X-Slack-Signature, response_url)
    Note over Worker: HMAC-SHA256 verify<br/>timestamp ±300s replay guard
    Worker->>Slack: 200 ⏳ Bringing up ACG cluster…
    Worker->>Tunnel: POST /api/v1/cluster<br/>Authorization: Bearer <token><br/>X-K3DM-Role / Actor / Source-Command<br/>{action:"up", provider:"aws", response_url}
    Tunnel->>WH: HTTP POST 127.0.0.1:7443
    Note over WH: Bearer token auth<br/>role check + audit log<br/>409 if cluster job already running
    WH->>Job: spawn thread, write status=running
    WH->>Worker: 202 {job_id}
    Job->>Bin: subprocess (make up)
    Bin-->>Job: stdout/stderr → output file
    Job->>Slack: chat.postMessage to channel_id (starts bot thread; response_url fallback)
    Job->>Slack: thread replies ✅/❌ result

    note over User,Bin: Path B — Thread reply (Events API)
    User->>Slack: /claude why is basket crashing?
    Slack->>Worker: POST /slack/events<br/>(message event, thread_ts)
    Worker->>Tunnel: POST /slack/events<br/>Authorization: Bearer <token>
    Tunnel->>WH: HTTP POST 127.0.0.1:7443/slack/events
    Note over WH: dedupe event_id<br/>match thread_ts → job_id<br/>ignore non-command text silently
    WH->>Job: _handle_thread_command(job_id, "/claude ...")
    Job->>Bin: claude --allowedTools Bash -p "..."
    Bin-->>Job: agent output
    Job->>Slack: POST chat.postMessage (thread reply)
```

### Routes handled by k3dm-webhook

Min-role comes from `_ACTION_POLICY` in `scripts/lib/webhook/policy.py` (or, for `/api/v1/make`, from the
target's own `min_role`). A request below the floor is a 403 **and** an audit record.

| Method | Path | Min role | Action |
|--------|------|----------|--------|
| `POST` | `/api/v1/cluster` | `admin` (up/down), `operator` (kill) | `bin/cluster-up` or `bin/cluster-down` |
| `POST` | `/api/v1/cluster-status` | `reader` | cluster health check → Slack |
| `POST` | `/api/v1/diagnostics` | `reader` | read-only kubectl / ArgoCD diagnostics against approved contexts |
| `POST` | `/api/v1/hostinger-status` | `reader` | Hostinger edge + workload status → Slack |
| `POST` | `/api/v1/make` | per target | **allowlisted `make` target** (`/k3dm`) — see below |
| `POST` | `/api/v1/cluster-refresh` | `operator` | `bin/cluster-refresh` — restore tunnel + credentials |
| `POST` | `/api/v1/cve-remediate` | `operator` | trigger a CVE remediation scan (cooldown-guarded) |
| `POST` | `/api/v1/analyze` | `operator` | Alertmanager payload → failure analysis → Slack |
| `POST` | `/api/v1/cluster-resume` | `admin` | `bin/cluster-up` from last checkpoint |
| `POST` | `/api/v1/cleanup-stale-sandbox` | `admin` | reap a dead ACG sandbox (requires `confirm`) |
| `POST` | `/api/v1/argocd-upgrade` | `admin` | ArgoCD label-patch workflow (`chart_version`, stage: `acg` \| `infra`) |
| `POST` | `/api/v1/ask` | `reader` | AI agent question (claude / gemini / codex) → Slack |
| `POST` | `/api/v1/ask-docs` | `reader` | Bounded documentation Q&A → Slack |
| `POST` | `/api/v1/papercut` | `admin` | Store a cleaned phone note; generic confirmation |
| `POST` | `/slack/events` | (Slack-signed) | Slack Events API — thread replies, URL verification |
| `GET`  | `/api/v1/health` | `reader` | JSON smoke-test report (used by `bin/cluster-status`) — includes Pushgateway |
| `GET`  | `/api/v1/test-runs/latest` | `reader` | latest recorded test run |
| `GET`  | `/api/v1/status/<job_id>` | `reader` | Poll job status + last 2 KB of output |

Any `/api/…` path that is not `/api/v1/…` is rejected 400 before auth-sensitive work, and
every route is behind a per-bucket rate limiter (`429`).

### `/k3dm` — the Makefile as the operator interface

Rather than adding a route per operation, `/k3dm <target> [KEY=value …] [confirm]` runs one
of the **33 allowlisted Makefile targets** declared in `scripts/lib/webhook/make_targets.py`.
A new operator capability is now a Makefile target plus one table row — the route, the Slack
surface, the role check and the help text are already there.

The relay stamps `/k3dm` as `admin`; the webhook then **caps that at the caller's own**
`K3DM_SLACK_ROLE_MAP` role (unmapped → `reader`) before applying the target's `min_role`.
Arguments are regex-validated against `_ARG_PATTERNS` and passed positionally, never
interpolated into a shell string. Destructive targets (`e2e-sandbox-provision`, `e2e-runner-unlock`,
`fix-delete-pod`, `fix-force-sync`) additionally require `confirm`. One `/k3dm` job runs at a time (409).

Target table and usage: [`docs/howto/slack-slash-commands.md`](../howto/slack-slash-commands.md#k3dm-targets).
Gate design: [`docs/architecture/webhook-server.md`](webhook-server.md).

### Remote-operator metadata

The Worker now forwards three additional headers on brokered operator calls:

- `X-K3DM-Role`
- `X-K3DM-Actor`
- `X-K3DM-Source-Command`

The webhook uses them to:

- authorize actions against a minimum-role policy
- emit JSONL audit records under `~/.local/share/k3d-manager/audit/`
- keep Slack/Cloudflare-triggered operator access scoped to explicit
  `k3d-manager` workflows rather than arbitrary shell

The new diagnostics path remains read-only by construction. It only accepts:

- `get-pods`
- `get-pods-all`
- `describe-pod`
- `logs`
- `get-apps`
- `describe-app`
- `get-appsets`
- `vault-status` (provider `hub` or `hostinger` only)

and only for repo-owned contexts/namespaces.

### Auth chain

```
Slack → Worker    HMAC-SHA256(SLACK_SIGNING_SECRET)  timestamp replay guard
Worker → Webhook  Authorization: Bearer <token>       stored in CF Worker secrets
Webhook token     macOS Keychain (k3dm-webhook-token) read by bin/k3dm-webhook at startup
```

### Key files

| File | Purpose |
|------|---------|
| `workers/slack-relay/index.js` | Cloudflare Worker — signature verify + relay |
| `bin/k3dm-webhook` | Python HTTP server — auth, job dispatch, Slack reply |
| `bin/k3dm-webhook-setup` | One-time setup: generate token, install LaunchAgent plist |
| `~/Library/LaunchAgents/com.k3d-manager.webhook.plist` | LaunchAgent keeping webhook server alive |
| `~/.local/share/k3d-manager/webhook-jobs/<id>/` | Job state: `status`, `output`, `action`, `response_url`, `thread_ts` |

### Concurrent job guard

`POST /api/v1/cluster` returns `409` if a cluster job (`up` or `down`) is
already running. The Worker surfaces this to Slack as:

> ⚠️ cluster job already running: `<job_id>` (`<action>`)

---

## 3 — Deployment Metrics (Prometheus Pushgateway)

After every `cluster-up`, `cluster-down`, or `cluster-resume` job completes, `k3dm-webhook`
pushes metrics to the Prometheus Pushgateway running in the cluster.

```mermaid
flowchart TD
    WH["k3dm-webhook (Mac)"]
    PF["localhost:9092<br/>LaunchAgent port-forward<br/>(config.py default: 9091)"]
    PG["Pushgateway pod<br/>monitoring ns, ubuntu-k3s"]
    PROM["Prometheus<br/>scrapes /metrics"]
    GRAF["Grafana dashboard<br/>&quot;k3dm Deployment Metrics&quot;"]

    WH -->|POST| PF --> PG --> PROM --> GRAF
```

### Metrics pushed

| Metric | Type | Labels | Description |
|--------|------|--------|-------------|
| `k3dm_deployment_duration_seconds` | gauge | `action`, `provider`, `status`, `job_id` | Wall-clock seconds for the job |
| `k3dm_deployment_last_timestamp_seconds` | gauge | `action`, `provider`, `status` | Unix timestamp of last completion |
| `k3dm_deployment_success` | gauge | `action`, `provider`, `job_id` | `1` = success, `0` = failed |

Push group key: `/metrics/job/k3dm-webhook/instance/{action}-{provider}` — one entry per
action+provider pair; the latest completed job overwrites the previous.

### Environment override

`K3DM_PUSHGATEWAY_URL` (default in `scripts/lib/webhook/config.py:37`: `http://localhost:9091`)
— set to `""` to disable metric pushes without changing code. Note that `bin/cluster-up`
Step 14c installs the port-forward LaunchAgent on `localhost:9092` (`9092:9091`), and the
smoke check in `scripts/lib/webhook/smoke.py` probes 9092 (9091 for `k3s-hostinger`). The
default and the installed listener differ, so set `K3DM_PUSHGATEWAY_URL` to match the
listener you use.

### Key files

| File | Purpose |
|------|---------|
| `bin/k3dm-webhook` | `_push_metrics()` — pushes after each job `_finish()` |
| `bin/cluster-up` Step 14c | Installs Pushgateway port-forward LaunchAgent (localhost:9092) |
| `bin/cluster-down` | Unloads Pushgateway port-forward LaunchAgent |
| `scripts/plugins/observability.sh` | `_deploy_pushgateway_acg()` — Helm install + dashboard ConfigMap |
| `scripts/etc/helm/observability/kube-prometheus-stack-acg-values.yaml` | Adds `pushgateway` scrape job |
| `scripts/etc/grafana/dashboards/k3dm-deployments-configmap.yaml` | Grafana dashboard ConfigMap |
