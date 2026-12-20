# Architecture: Cloud Session Request Bridge
<!-- covers: bin/k3dm-cloud-bridge scripts/lib/webhook/cloud_actions.py scripts/lib/webhook/policy.py -->


## Purpose

The bridge uses a pull model for cloud sessions: a cloud agent has GitHub access, but no
inbound route to the operator's laptop. The agent writes a bounded request to the orphan
`cloud-requests` branch, and the laptop-side poller fetches that branch every 5 seconds while
active, then every 60 seconds after 10 idle minutes.
The bridge calls the local webhook with a reader credential and commits the response back to
the same branch. Nothing inbound reaches the laptop, and the request branch is not a shell.

## Components

```mermaid
flowchart LR
    Agent["Cloud agent"] -->|"request commit"| Branch["GitHub cloud-requests branch"]

    subgraph Mac["Operator laptop"]
        Bridge["bin/k3dm-cloud-bridge<br/>launchd com.k3d-manager.cloud-bridge"]
        Bare["Bare clone<br/>~/.k3d-manager/cloud-bridge/repo.git"]
        Validate["Validation<br/>cloud_actions.py + policy.py"]
        Webhook["k3dm-webhook<br/>127.0.0.1:7443"]
        Reader["Keychain reader token<br/>k3dm-webhook-token-reader"]
        Runner["Keychain cloud-runner token<br/>k3dm-webhook-token-cloud-runner"]
    end

    Branch -->|"poll and fetch"| Bare
    Bare --> Bridge
    Bridge --> Validate
    Validate -->|"allowlisted request"| Webhook
    Reader -->|"Authorization: Bearer"| Webhook
    Runner -->|"Authorization: Bearer for e2e + cluster-up@aws/cluster-down@aws"| Webhook
    Webhook -->|"response and optional artifacts"| Bridge
    Bridge -->|"response commit"| Branch
```

`bin/k3dm-cloud-bridge` reads request JSON from the bare clone, validates the six required fields
(plus optional `notify_route`) and the action-specific argument patterns, then calls `http://127.0.0.1:7443`.
The bridge checks the `notify_route` alias by name before approval and at execute, and never forwards
Slack context fields (`channel_id`, `thread_ts`, or `response_url`). The
reader token is resolved from Keychain item `k3dm-webhook-token-reader`; the scoped cloud-runner
token is resolved from `k3dm-webhook-token-cloud-runner` and is used only for `make-e2e-remote`,
`make-e2e`, `make-e2e-sandbox`, `sandbox-up` and `sandbox-down`; the latter two are fixed to provider `aws`. The bridge
does not accept a token from the branch. Every response body has credentials and home paths
scrubbed before commit. Terminal `job-status` responses
may add `artifacts/` paths for the structured summary and scrubbed `junit.xml`; raw `output.log`
is not implemented.

The cloud bridge accepts `diagnose-vault-status` for `hub` or `hostinger`. It sends the webhook's fixed
`vault-status` action and returns structured, read-only Vault health through `job-status`.

## One request, end to end

```mermaid
sequenceDiagram
    actor Agent as Cloud agent
    participant GitHub as GitHub cloud-requests branch
    participant Bare as Bridge bare clone
    participant Bridge as k3dm-cloud-bridge
    participant Slack as Slack / Relay
    participant Hook as Webhook at 127.0.0.1:7443
    participant Keychain as macOS Keychain

    Agent->>GitHub: Commit requests/<id>.json
    Bridge->>GitHub: Fetch cloud-requests
    GitHub-->>Bare: Updated ref
    Bare->>Bridge: Read bounded request blob
    Bridge->>Bridge: Validate schema, fields, expiry, action and args
    alt Action is not allowlisted or validation fails
        Bridge->>Bridge: Build rejected response
    else Action is allowlisted
        alt Gated action (sandbox-up/down, make-e2e[-remote])
            Bridge->>Slack: Post interactive approval card
            Bridge->>GitHub: Commit responses/<id>.pending.json notice
            Slack-->>Bridge: Operator Approve / Deny drained from relay
        end
        alt Denied or expired
            Bridge->>Bridge: Build rejected response
        else Approved or non-gated action
            Bridge->>Keychain: Read k3dm-webhook-token-reader, or k3dm-webhook-token-cloud-runner for e2e and sandbox-up/down
            Keychain-->>Bridge: Credential for that action
            Bridge->>Hook: POST or GET allowlisted path over loopback
            Hook-->>Bridge: HTTP response and job status body
            Bridge->>Bridge: Add artifacts when terminal job-status permits
        end
    end
    Bridge->>GitHub: Commit responses/<id>.json and ledger update
    GitHub-->>Agent: Fetch response commit
```

Slow `health` calls run on one background worker so the main loop can serve other requests. The
worker performs only the webhook HTTP call; the main thread performs all git/index writes. When a
queued Make response includes a `job_id`, the main thread records it in `ledger/watching.txt`.
Each tick follows up to `MAX_PER_TICK` watched jobs through the reader-token `job-status` path and
writes `responses/<request_id>.final.json` with terminal status and artifacts, or an expiry response
after the declared timeout plus ten minutes.

## Trust boundaries

| Boundary | What crosses it | What enforces it | Source file |
|---|---|---|---|
| Local promote action | One commit sha from a cloud session | The bridge limit, `evaluate`, promote authority and operator approval; only the operator deploys | `bin/k3dm-cloud-bridge` |
| Untrusted branch content | Request JSON, including action and args | Exact required fields, size cap, schema, expiry, regex validation, and consumed request ids | `bin/k3dm-cloud-bridge` |
| Action allowlist | A request becomes one fixed webhook route and, where applicable, fixed action or Make target | `ACTION_ALLOWLIST`; unknown actions and extra or missing args are rejected | `scripts/lib/webhook/cloud_actions.py`, `bin/k3dm-cloud-bridge` |
| Operator approval | Gated actions (`sandbox-up`, `sandbox-down`, `make-e2e`, `make-e2e-remote`, `make-e2e-sandbox`) | Interactive Slack card, first decision wins, drain by prefix (`c`), executed only from stored request, request/card expiry, single bridge instance lock (`bridge.lock`) | `scripts/lib/webhook/cloud_approval.py`, `bin/k3dm-cloud-bridge`, `workers/slack-relay/index.js` |
| Watch ledger | Ledger entries (`ledger/watching.txt`) from the public branch | Entries from the public branch are validated (`request_id` format, `job_id` format, finite positive `created_at` and `timeout` up to 86400; malformed lines skipped) | `bin/k3dm-cloud-bridge` |
| Credential-bound role | Reader bearer credential and an optional role header | Reader token sets the ceiling; `X-K3DM-Role` can only narrow it; route and target policy still applies. Cloud-runner lifecycle capabilities bind the provider (`cluster-up@aws`, `cluster-down@aws`). | `bin/k3dm-cloud-bridge`, `scripts/lib/webhook/auth.py`, `scripts/lib/webhook/policy.py` |
| Loopback-only webhook | The bridge's HTTP call to port 7443 | The bridge connects to `127.0.0.1`; the webhook's authentication and route policy remain in force | `bin/k3dm-cloud-bridge`, `bin/k3dm-webhook` |
| Agent capability boundary | Read-only health, status, diagnostics and allowlisted test/query requests, plus the cloud-runner set: `make-e2e`, `make-e2e-remote`, `make-e2e-sandbox`, and `sandbox-up`/`sandbox-down` fixed to provider `aws` | No hub lifecycle, fix, or other mutating action is in the allowlist; the reader credential cannot satisfy higher role floors, and the cloud-runner credential is bound to its named targets and `cluster-up@aws`/`cluster-down@aws` | `scripts/lib/webhook/cloud_actions.py`, `scripts/lib/webhook/make_targets.py`, `scripts/lib/webhook/policy.py` |

The agent can never choose an arbitrary URL, shell command, Make target outside the allowlist,
provider, destructive target, or administrator/operator-only target through this channel. The only
lifecycle actions are fixed `sandbox-up` and `sandbox-down` calls to the disposable ACG sandbox;
`sandbox-down` keeps the hub. A response commit is data returned to the branch; it is not permission
to execute a second action.

An optional operator-only break-glass tailnet provides emergency SSH (port 22) and Screen Sharing (port 5900) directly from the operator's devices to the Macs. This path is completely independent of the GitHub request bridge and cloudflared, and is closed to agents and cloud sessions: no agent receives a Tailscale identity, credentials or access. For operational procedures, see the [Tailscale break-glass runbook](../howto/tailscale-break-glass.md).

- **Operator break-glass tailnet:** Out-of-band point-to-point tunnel (SSH and Screen Sharing) strictly between operator personal devices and tagged Macs, independent of the GitHub bridge and cloudflared, and never exposed to agents or cloud sessions.

## Operations

Bootstrap the orphan branch, then install the user LaunchAgent:

```bash
make init-cloud-requests
make install-cloud-bridge
```

Use `make restart-cloud-bridge` after code or template changes. `make uninstall-cloud-bridge`
boots out the agent and removes its plist; requests already on the branch become inert. The
LaunchAgent writes both stdout and stderr to `~/Library/Logs/k3dm-cloud-bridge.log`. The bridge
polls and pushes through the bare clone at `~/.k3d-manager/cloud-bridge/repo.git`, leaving the
working tree untouched.

For the request schema, action table, token setup and operator procedures, see
[`docs/howto/cloud-session-requests.md`](../howto/cloud-session-requests.md).
