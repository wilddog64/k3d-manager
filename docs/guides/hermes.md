# Hermes — Phase-2 approval-gated operations (off-hub)

Hermes is the k3d-manager monitoring agent. Phase 1 observes, correlates, and reports; Phase 2
adds only a closed, approval-gated repair allowlist. The poll cycle never executes a repair: it
stores proposals and includes their exact commands and action IDs in the incident Slack summary.
A human must approve an action from their own laptop shell. Hermes never runs `kubectl
apply/patch/delete`, syncs ArgoCD, restarts pods, or performs cloud writes. Its one Git write is the bug-doc branch it pushes
(`HEAD:refs/heads/<branch>`, see `scripts/lib/hermes/e2e_bugs.py`); it never writes to `main`.

It runs **off-hub** — on the laptop, the same tier as [`bin/k3dm-webhook`](../../bin/k3dm-webhook) —
so it can still report when the hub cluster is degraded. That placement is what satisfies the
"don't monitor from inside the failure domain" requirement without waiting for dedicated hardware.

**Scope authorities:** [`docs/architecture/hermes-phase1-monitoring-scope.md`](../architecture/hermes-phase1-monitoring-scope.md)
and [`docs/architecture/hermes-phase2-repair-scope.md`](../architecture/hermes-phase2-repair-scope.md).
**Implementation plans:** [`docs/plans/v1.29.0-hermes-phase1-implementation.md`](../plans/v1.29.0-hermes-phase1-implementation.md),
[`docs/plans/v1.29.0-hermes-ws1-ws2-sensors-correlator.md`](../plans/v1.29.0-hermes-ws1-ws2-sensors-correlator.md),
[`docs/plans/v1.29.0-hermes-ws0-ws3-access-and-installer.md`](../plans/v1.29.0-hermes-ws0-ws3-access-and-installer.md).

The operating cycle is sensing, deterministic correlation, Slack reporting, and a
closed repair proposal. A human approves an exact action only after Hermes revalidates its
precondition; Hermes then samples again to report the result.

At the end of the normal cycle, Hermes also refreshes the component inventory every six hours
by default. Set `K3DM_HERMES_INVENTORY_ENABLED=0` to disable the push, or change
`K3DM_HERMES_INVENTORY_INTERVAL_MIN` (default `360`, minimum `60`). The hub's
`ComponentInventoryStale` alert fires after observations are absent or the newest observation
is over 12 hours old for 15 minutes; `outcome: ok` in Hermes state means collection exited 0,
not that Pushgateway delivery succeeded.

```mermaid
flowchart LR
    S[Sensors; Slack config rotation writes its token pair\nESO · ArgoCD · reachability · node pressure\nCI · app health · Vault seal · Kine · and more]
    C[Deterministic correlator\nsustained multi-signal incident]
    R[Slack report\nevidence + possible prior art]
    P[Allowlisted repair proposal\nexact command + action ID]
    A[Human approval\nprecondition re-validated]
    X[Scoped repair + post-repair sample]

    S --> C --> R --> P --> A --> X
    X -.-> S
```

---

## The pieces

| Component | File | Role |
|-----------|------|------|
| Agent entrypoint | [`bin/k3dm-hermes`](../../bin/k3dm-hermes) | One sense → correlate → report cycle per run; persists state |
| Records | [`scripts/lib/hermes/records.py`](../../scripts/lib/hermes/records.py) | Normalized `{sensor, status, evidence, sampled_at, data}` record; status enum |
| Sensors | [`scripts/lib/hermes/sensors.py`](../../scripts/lib/hermes/sensors.py) | Sensors are read-only except that the Slack config sensor writes its two Keychain items when rotating tokens |
| Correlator | [`scripts/lib/hermes/correlator.py`](../../scripts/lib/hermes/correlator.py) | Deterministic multi-signal fire (optional LLM enrichment hook, unused today) |
| Slack relay | [`scripts/lib/hermes/slack.py`](../../scripts/lib/hermes/slack.py) | Summary POST + optional Approve/Deny buttons (see Slack approvals) |
| Slack approvals | [`scripts/lib/hermes/approvals.py`](../../scripts/lib/hermes/approvals.py) | Drain approved action-ids from the relay worker (opt-in) |
| Installer | [`bin/k3dm-hermes-setup`](../../bin/k3dm-hermes-setup) → `_install_hermes_agent` (lib-foundation) | launchd LaunchAgent install/uninstall |
| LaunchAgent template | [`scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl`](../../scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl) | Bounded-poll launchd job |
| Tests | [`scripts/tests/hermes/test_hermes.py`](../../scripts/tests/hermes/test_hermes.py) | Sensors, correlator, budget, Slack |

The agent is Python 3 standard-library only — no third-party runtime dependency.

---

## Phase 2 repairs and approval

The allowlist is closed in [`repairs.py`](../../scripts/lib/hermes/repairs.py): no arbitrary
command path exists; the optional Slack approval path (below) only feeds action-ids into the same `approve()`. A proposal is valid only while its multi-signal precondition
holds, and `approve` takes a fresh sensor cycle before executing it.

| Key | Repair | Preconditions | Exact local / scoped lever |
|-----|--------|---------------|----------------------------|
| R1 | Restart webhook | both webhook-backed sensors unavailable for two cycles | `make restart-webhook` |
| R2 | Kick zombie port-forward | one mapped public host fails while the substrate is healthy | `launchctl kickstart -k <known PF label>` |
| R3 | Refresh Hostinger edge access | all public hosts fail for two cycles | `scripts/k3d-manager refresh_access_layer` (the public wrapper for `_hostinger_refresh_access_layer`; never `make refresh`) |
| R4 | Re-run transient CI | CI is `timed_out`, `cancelled`, or `stuck`, with a run ID | `gh api ... rerun-failed-jobs` using the `k3dm-hermes-gh-token` PAT in `GH_TOKEN` |
| R5 | Quarantine stale ACG reconciliation | sustained Kine pressure, `state.db` >= 8 GiB, and the known stale `host.k3d.internal` registration | pause hub ArgoCD application-controller (opt-in automatic circuit breaker only) |
| R9 | Reapply ApplicationSets pinned to deploy/hub | `values_branch` degraded with stale references | `./scripts/k3d-manager deploy_argocd_applicationsets --confirm` with `K3D_MANAGER_BRANCH=deploy/hub` |
| R10 | Delete failed Jobs superseded by a newer CronJob spec | A failed, inactive CronJob-owned Job in `identity`, `monitoring`, or `cicd` has a different runnable template (image/command/args); never automatic | `kubectl ... delete job --wait=false -- <pinned Job names>`; the allowlisted namespace and exact target set are rechecked and pinned at approval time |

Hermes records an attempt and saves it before it runs the repair. If Hermes dies while running one, the next check says so once and the repair waits for a person; it is never rerun by itself.

Hermes takes one lock file next to its state file for a check or a command line approval. A check that finds it taken skips its round; an approval waits up to 30 seconds, then says it ran nothing.

## Slack approvals (opt-in)

The relay worker records approval intent in Cloudflare KV; Hermes drains it on its next normal poll,
up to ~5 minutes later. Every drained action still passes through `approve()`, which re-validates
the precondition and refuses a repair whose attempt is still outstanding (an attempt ends when its fault reports a clean healthy reading; the automatic Kine guard runs once per incident). Approvers are allowlisted by
Slack user ID, separately from slash-command roles. `/hermes-auth` grants a 10-minute re-auth for one
Approve or Deny decision. Enforce MFA at the Slack workspace or channel level. Deny dismisses only and writes no approval; the offer stays open, without a working button, until the readings, the Hermes revision or its age change. Each repair offer is a fixed snapshot with its own random nonce. It stays valid while every reading Hermes has still matches, the Hermes revision and (r9) the deploy ref are unchanged; any change, a cleared fault, or for r5, r6, r9 and r10 an age of 12 hours ends it and a fresh offer starts (a new card with a new 12 hours). A press is checked against the offer that was shown; an old button is answered with the reason and the current offer.

Operator setup (run in Terminal.app):

1. `make hermes-approvals-setup APPROVERS=<your Slack user ID>` creates and binds the KV namespace, creates or reuses the Keychain drain token and pushes it to the relay, and validates and pushes the approver allowlist.
   `ROTATE=1 make hermes-drain-token` rotates the drain token and syncs it to the relay.
2. Commit `workers/slack-relay/wrangler.toml` if it changed, then run `make deploy-worker`.
3. In the Slack app, enable Interactivity with Request URL `https://k3dm-slack-relay.k3dm.workers.dev/slack/interactivity`, and register `/hermes-auth` with Request URL `https://k3dm-slack-relay.k3dm.workers.dev/slack/commands`, the same as every other slash command. Not the interactivity URL: a command sent there has no `payload`, the relay answers 400, and Slack reports "/hermes-auth failed because the app did not respond" (2026-11-08).
   It must be the app whose signing secret the relay holds (`SLACK_SIGNING_SECRET`, the slash-command app), and the
   `k3dm-slack-webhook` Keychain item must be an incoming webhook of that same app. Slack sends a button click to the
   app that posted the message: a card posted through another app's webhook (for example `k3dm-notices`) shows
   "This app is not configured to handle interactive responses" (operator, 2026-11-08).
   Since 2026-11-08 the item holds a `k3d-manager` app webhook for `#grafana-notification`; a webhook URL carries
   its channel, so a rebuild that creates a new one must pick that channel.
4. The LaunchAgent template sets `K3DM_HERMES_APPROVAL_DRAIN_URL`. Approvals turn on once the drain token is in the Keychain (step 1). Run `bin/k3dm-hermes-setup` to re-render the agent after pulling this change.

The relay accepts three action ID prefixes:
- `r` for Hermes repairs
- `d` for dispatch recovery
- `c` for cloud requests (`bin/k3dm-cloud-bridge`)

Only `c` records Deny (with `decision: "deny"`) in KV; for `r` and `d`, Deny only dismisses the card and writes no approval record. For `c`, only the first decision is recorded (subsequent presses on the card report that the action was already decided). Each consumer drains and deletes only its own action IDs by matching prefix (`fetch_approvals` pattern filtering and `DELETE /hermes/approvals/<action_id>`), leaving other consumers' pending items intact. When listing pending approvals (`GET /hermes/approvals`), the relay lists at most 50 items.

Dispatch recovery uses `d` action IDs in the same relay. The M4 worker needs Keychain copies of `k3dm-hermes-approval-drain-token` and `k3dm-slack-webhook` (the `k3d-manager` app webhook for `#grafana-notification`) to post cards and drain approvals. If the drain token is rotated on the M5, copy the new value to the M4 as well.


`APPROVERS` takes Slack member IDs, not emails: comma-separated with no spaces, each beginning with `U` or `W`.
To find one in Slack, open a profile, click ⋮ (More), then **Copy member ID**.

| Error | Cause | Fix |
|---|---|---|
| `wrangler kv namespace create failed` and, above it, `A KV namespace with the title "APPROVALS_KV" already exists` | The namespace was created by hand | Run `wrangler kv namespace list` and copy the id of `APPROVALS_KV`. Uncomment the `[[kv_namespaces]]` block in `workers/slack-relay/wrangler.toml` with that id, commit it, then rerun. |
| `[hermes-drain-token] ERROR: the stored item is too short` | The Keychain token is shorter than the 32 characters the relay requires, typically because it was set by hand | Run `ROTATE=1 make hermes-approvals-setup APPROVERS=<ids>` once. |
| `k3dm-cloudflare-api-token missing from Keychain` | The Keychain is locked, or the session is not a GUI session | Run the command in Terminal.app with the login keychain unlocked. |
| `User interaction is not allowed` when writing the drain token | The session is not a GUI session (e.g. SSH or tmux started outside the GUI) | Run the command in Terminal.app. |

**Recovery.**
- **The KV binding** is versioned in git. The namespace id is not a secret.
- **The data in KV** holds only short-lived approval and re-auth records, so it needs no backup.
- **The drain token** lives in Keychain `k3dm-hermes-approval-drain-token`. `make hermes-drain-token` re-pushes it to the relay.
- **The allowlist** is re-pushed with `make hermes-approvers APPROVERS=<ids>`.
- **If the namespace is deleted**, remove the binding lines and rerun `make hermes-approvals-kv` to create and bind a new one. The target skips creation while a binding exists.

## Hub Kine circuit breaker

Hermes samples the local hub datastore read-only: `state.db` size, recent K3s
`Slow SQL`/`COMPACT` messages, the age of the last `COMPACT deleted` event, and ArgoCD cluster-registration metadata. Kine
history is Kubernetes control-plane state—not observability data—so Hermes
never deletes rows, runs `VACUUM`, or applies a five-day retention rule.

The Kine row becomes degraded after two consecutive samples when the last
case-sensitive `msg="COMPACT deleted` event is more than 15 minutes old
(`900s`), even when the quiet log window has no Slow SQL. The timestamp is
persisted across polls and a fresh container uses its start time until the
first compaction. Hermes publishes the timestamp and `state.db` size to the
hub Pushgateway. Prometheus raises `HubKineCompactionStalled` after 30 minutes
stale and 15 minutes pending; it is a warning routed to `platform-warning`,
not SMS.

Set `K3DM_HERMES_AUTO_KINE_GUARD=1` only after reviewing
[`v1.33.0-hermes-kine-circuit-breaker.md`](../plans/v1.33.0-hermes-kine-circuit-breaker.md).
With that explicit opt-in, Hermes pauses the hub ArgoCD application controller
once per incident only when all three facts are true: sustained Kine pressure,
an 8 GiB-or-larger database, and the exact stale ACG registration. This
protects the API server without deleting state, but deliberately pauses GitOps;
an operator must remove stale generated applications before resuming it.

When an incident prints a pending action ID, inspect it and approve only that exact ID:

```bash
bin/k3dm-hermes list
bin/k3dm-hermes approve r2-<action-id-suffix>
```

Approval refuses unknown IDs, non-allowlisted keys, and stale preconditions. It records the
command, result, and exit code in Hermes state, then re-samples once to report whether the
precondition cleared. R4's `k3dm-hermes-gh-token` PAT must have `actions:write`. A 403
degrades safely to `skipped: token lacks actions:write`, without using ambient GitHub auth.

## R4 scope preflight

Before relying on R4, run the dependency-safe scope probe:

```bash
bin/k3dm-hermes preflight
```

It reports required-secret presence plus GitHub Actions read/write status, and exits non-zero if a
required secret or `actions:write` is unavailable. The write probe targets the most recent
succeeded run; GitHub's `cannot be retried` response confirms authorization without rerunning it.

---

## The webhook is authoritative

Hermes does **not** run a second cluster-health model. Cluster truth comes from the existing
k3d-manager webhook — `GET /api/v1/health?provider=<p>` (Bearer token, port 7443), served by
[`bin/k3dm-webhook`](../../bin/k3dm-webhook). When the webhook is unreachable it reports
`overall: "unknown"`, and Hermes then emits status `unknown` — **"status source unavailable"**,
never a fabricated verdict. This is a hard rule: an `unknown` sensor never counts toward an
incident.

Sensor status is a three-value enum defined in
[`records.py`](../../scripts/lib/hermes/records.py): `healthy`, `degraded`, `unknown`.

---

## The sensors

Each sensor emits one normalized record per cycle and debounces on a sustained signal (a single
flap does not trip it). Sensors are read-only except that the Slack config sensor writes its two Keychain items when rotating tokens.

1. **`eso`** — ExternalSecrets health, from every webhook `services[]` row whose name ends in
   `ESO ClusterSecretStore` or `ESO ExternalSecrets`, including the `Hub `-prefixed pair. Neutral
   (`ok: null`) rows are skipped rather than treated as `unknown`; not-synced sustained beyond the
   debounce → `degraded`, and `unknown` means no ESO row could be graded at all.
2. **`argocd`** — per-`Application` `Degraded` / `OutOfSync`, from `argocd app list -o json --grpc-web`
   using the read-only `hermes` API token (get-only). The webhook JSON does not expose per-app state,
   which is the one reason Hermes holds an ArgoCD token at all.
3. **`reachability`** — wraps the already-shipped [`bin/public-endpoint-probe --json`](../../bin/public-endpoint-probe)
   (v1.28.0), which discriminates edge-down from single-service failures. All hosts are asked at the
   same time, so a check in which nothing answers ends in about 23 seconds, inside the 60-second limit,
   and is seen as a failure and not as `unknown`. Probe "source unavailable" exit → `unknown`.
4. **`node_pressure`** — reads `Ready`, `MemoryPressure`, `DiskPressure` and `PIDPressure` directly
   from the hub and app-cluster nodes with read-only `kubectl`; unreadable contexts are reported
   separately and do not make a readable, clean context degraded.
5. **`data_layer`** — the webhook's `Data layer` check only; unrelated service failures do not affect
   it. A sustained `ok: false` degrades it, `ok: null` means not deployed and is healthy, and a
   missing entry or unavailable webhook is unknown.
6. **`ci`** — GitHub Actions / required-check health via the GitHub read API (failed, timed-out,
   cancelled, or stuck in-progress runs).
   The PR checks publisher also reads open pull-request check runs for 9 repos (k3d-manager, lib-foundation
   and the seven shopping-cart repos, from `REPOS` in `scripts/lib/hermes/pr_checks.py`) every poll and
   writes them to Pushgateway; override its endpoint with `K3DM_PR_CHECKS_PUSHGATEWAY_URL`.
7. **`app_health`** — compares each configured service's aggregate `/actuator/health` with its
   liveness and readiness groups through the API-server service proxy. It reports a delta only
   when the aggregate is not `UP` while both groups are `UP`; this is the application failure
   Kubernetes and ArgoCD cannot see because they poll only the probe groups. It is disabled by
   default and files debounced deltas into `docs/bugs/` through the same path as e2e and status
   triage.
8. **`vault_seal`** — reads only Vault pod labels to report whether Vault is sealed. It has no
   repair because unsealing belongs to the in-cluster watchdog, not Hermes.
9. **`values_branch`** — compares the `$values` branch ref of each k3d-manager ArgoCD Application with the hub
   deploy branch (`deploy/hub`). Uses the same read-only ArgoCD token as `argocd`.
10. **`hostnet_drift`** — runs `bin/k3dm-hostnet-drift --json` and reports host-network pods whose recorded IP
    differs from the node IP.
11. **`superseded_jobs`** — reports failed CronJob Jobs whose runnable template no longer matches the CronJob.
12. **`kine`** — runs `bin/k3dm-hub-datastore-status --json` and reports local hub Kine pressure (database size,
    slow SQL, compaction age).
13. **`vectordb`** — runs `bin/k3dm-vectordb-status --json` and reports vector-store health (secret synced, pod
    ready, rows, index age).
14. **`alert_delivery`** — reports clusters whose Alertmanager cannot deliver any alert: a missing `configSecret`,
    or a live route tree whose root is a null sink with no child routes.
15. **`slack_app_config`** — checks the Slack app settings and rotates the config token pair when polling permits.
16. **`slack_relay_reachable`** — probes the relay's `/slack/interactivity` and `/slack/commands` paths; an
    unsigned POST must be answered `401`.

The scheduled status check (`status_checks`, from `bin/cluster-status --json`) adds one more record when enabled.

### `data_layer` unknown — evidence → cause

| Evidence | Cause |
|---|---|
| `credential unavailable: k3dm-webhook-token` | Webhook credential is unavailable |
| `data layer status source unavailable: webhook returned no service checks` | Webhook returned an empty `services` list |
| `data layer status source unavailable: all webhook checks ungraded` | Every webhook service check has `ok: null` |
| `data layer check absent from webhook payload` | No `Data layer` check was present |
| `data layer ungraded: {detail}` | The `Data layer` check was present but ungraded |
| `data layer status source unavailable: {ExceptionClassName}` | Fetch/parsing raised an exception; only its class name is retained |

The three `status source unavailable` rows keep that substring on purpose: R1 (`repairs._unknown_webhook`)
reads it as "the webhook is down". The other three are a reachable webhook with no usable data-layer check.

### App-health aggregate/probe deltas

Enable the sensor only after a read-only dry run confirms the app-cluster context, API-server
service proxy path, and actuator port. Set `K3DM_HERMES_APP_HEALTH_ENABLED=1` and provide
`K3DM_HERMES_APP_CONTEXT`; set `K3DM_HERMES_APP_KUBECONFIG` when the app cluster needs a
dedicated kubeconfig. The target table is
[`scripts/etc/hermes/app-health-targets.json`](../../scripts/etc/hermes/app-health-targets.json).
Adding a service is a one-line target-table edit, but the operator must confirm that service's
port from its own Deployment first. The LaunchAgent template enables the sensor against
`ubuntu-hostinger` (dry run 2026-10-04 passed); it uses no port-forward and files only a debounced delta
through the existing e2e-bugs path. Unsetting `K3DM_HERMES_APP_HEALTH_ENABLED` in the template (then
re-running `bin/k3dm-hermes-setup`) turns it off.

### Possible prior art

New Hermes bug documents may include a `## Possible prior art` section containing up to three
retrieved documents and their scores. This is advisory context for the human reviewer only. An
unavailable vector store or embeddings credential omits the section without failing the run, and
Hermes still decides new versus recurring strictly from the exact-slug glob; the prior-art list
does not gate, suppress, or redirect filing.

### `eso` says `unknown` — check the kube context before the credential.

An `unknown` ESO result means no ESO row could be graded. Reproduce the webhook payload without
using a credential or touching a cluster:

```bash
PYTHONPATH=scripts/lib python3 - <<'PY'
from webhook import smoke
from hermes.sensors import eso
res = smoke._eso_health_results("ubuntu-k3s")
for name, ok, detail in res:
    print(f"  {name!r}: ok={ok!r} detail={detail!r}")
payload = {"services": [{"name": n, "ok": ok, "detail": d} for n, ok, d in res]}
print("sensor:", eso(lambda *a, **k: payload, {}, token="x")["status"])
PY
```

---

## Correlation and reporting

The correlator ([`correlator.py`](../../scripts/lib/hermes/correlator.py)) is **deterministic and
in-code — not an LLM.** It keeps a rolling window of degraded sensors and fires only on **sustained
multi-signal** degradation: at least two *distinct* degraded sensors within the correlation window
(default 3 cycles). It emits:

- **one** incident summary on the transition into a correlated incident (de-duplicated — it will not
  re-fire while the same incident is active), and
- **one** resolved note when the incident clears.

Unknowns never count toward the two-signal threshold. Single-sensor flaps stay silent.

### What the Slack cards say

- **Root cause: Vault sealed** — when `vault_seal` is degraded, the incident text starts
  `Root cause: Vault sealed (sealed: <pods>).`, names the other contributing sensors whose failures follow from it
  (for example `ESO failures listed below follow from it.`), and says the unseal watchdog retries every 5 minutes, so
  there is nothing to approve unless Vault is still sealed after 15 minutes. No LLM is called for this incident (none is called for any incident today), and r7
  (signing restore) is never proposed while Vault is sealed or its seal state is unknown. A seal alone opens no incident:
  like any sensor, `vault_seal` needs a second degraded sensor (usually `eso`, which can take several minutes to degrade).
- **Recommended** — every repair card, with or without buttons, carries
  `Recommended: Approve — <when>. If you do nothing: <what>.` Read it before pressing anything.
- **Open offers** — when an incident resolves, the resolved note reads `Hermes incident resolved at HH:MMZ` followed by `after repair <ids>` (the repairs recorded since the incident opened) or `without a repair` (only when none ran and the opening time is known), lists the offers still open as `use its card or bin/k3dm-hermes approve <id>`, and says `Still running: ci` while a CI rerun is running. Nothing is posted when an old card ends; pressing it is answered with the reason and the current offer.

Hermes posts one card per repair offer (the eight standalone repairs at any time; r1 and r4 only during an incident). A failed post is composed again from the current readings on the next poll.

No LLM is called today: `bin/k3dm-hermes` calls `correlator.process` without an `llm` callable, so the summary is
always the deterministic template. The correlator keeps a hook to phrase the summary on an incident trip — never for
sensing. If a caller passes one, the default provider is **`gemini`** (a non-Claude agent); Claude is verify-only and
**never authors** a summary (`correlator.py` refuses to call the LLM when the provider is `claude`). A **per-day call
budget** (default 10) applies; when it is exhausted or the call fails, Hermes falls back to the template. The summary is delivered one-way to the existing
Slack relay by [`slack.py`](../../scripts/lib/hermes/slack.py) — there is no inbound command path.

---

## Access model (least privilege)

Hermes holds credentials off-hub in the laptop login Keychain (account
`k3dm`). It provisions **no** direct Kubernetes credential — no ServiceAccount, no kubeconfig — by
design: the webhook already is the authoritative read path, so a second cluster credential would add
risk for no signal. The Slack app config token pair is the exception: Hermes rotates and writes only
the two items listed below.

| Purpose | Keychain service | Notes |
|---------|------------------|-------|
| Webhook status (ESO, node pressure, service health) | `k3dm-webhook-token` | Existing token, reused; GET-only in use |
| ArgoCD per-app status | `k3dm-hermes-argocd-token` | `hermes` local account, `apiKey` capability only, RBAC `get` only |
| CI / required-check status and R4 re-run | `k3dm-hermes-gh-token` | GitHub fine-grained PAT with `actions:write` for approved R4 POSTs |
| Slack summary delivery | `k3dm-slack-webhook` | Existing incoming-webhook relay |
| Monthly security audit (optional) | `k3dm-hermes-audit-token` | Read-only fine-grained PAT; see [Monthly security audit](#monthly-security-audit). Absent → the audit reports its checks "unavailable" and the poll continues |
| SMS pager sender (optional) | `k3dm-hermes-sms-from` | Gmail address; see [SMS pager](#sms-pager) |
| SMS pager password (optional) | `k3dm-alertmanager-gmail-app-password` | Existing Google App Password item shared with Alertmanager (login-user account); not duplicated |
| SMS pager recipient (optional) | `k3dm-hermes-sms-to` | Carrier SMS gateway address |
| Slack app manifest access token | `k3dm-slack-config-token` | Rotated by Hermes; read by the Slack app settings sensor |
| Slack app manifest refresh token | `k3dm-slack-config-refresh-token` | Rotated by Hermes; read by the Slack app settings sensor |

The Slack app settings sensor checks that Interactivity is enabled and points to the relay, and that
required slash commands are present and do not point at the relay's named non-command routes. It
also records the Event Subscriptions URL without judging it. A separate unsigned POST sensor checks
that both relay endpoints return 401, confirming the relay is deployed and verifies signatures.

### Replacing the Slack config token pair

If Hermes reports that the pair must be regenerated, open `api.slack.com/apps`, select `k3d-manager`,
delete all existing config-token rows, and generate one new token pair. Store the access and refresh
values with `security -i` so neither value appears in command arguments:

```text
add-generic-password -U -a k3dm -s k3dm-slack-config-token -X <hex-of-access-token>
add-generic-password -U -a k3dm -s k3dm-slack-config-refresh-token -X <hex-of-refresh-token>
```

The ArgoCD `hermes` account and its RBAC (`get` only, no `sync`/`update`/`delete`) live in
[`scripts/etc/argocd/values.yaml.tmpl`](../../scripts/etc/argocd/values.yaml.tmpl). The ArgoCD token
is minted out-of-band (`argocd account generate-token --account hermes`); the GitHub PAT is minted by
the repository owner. Neither is committed, and the installer never mints, reads, or modifies any
credential — it only checks that they are present.

To confirm the read-only posture: `argocd account can-i get applications '*/*'` → yes,
`argocd account can-i sync applications '*/*'` → no; the GitHub PAT succeeds on a read call and is
403/404 on any write.

`bin/k3dm-slack-config-capture` is the capture tool behind this procedure. With no argument it only checks the
stored pair; `bin/k3dm-slack-config-capture rotate` performs one rotation and writes the new pair to the Keychain only
if Slack accepts it. It prints key names, ok/error codes and header names, never token values.

### Re-minting the ArgoCD token

```bash
make argocd-hermes-token
```

> **A 403 is probably Cloudflare, not ArgoCD.** `argocd.3ai-talk.org` sits behind Cloudflare, which
> blocks `urllib`'s default `Python-urllib/<ver>` User-Agent with `HTTP 403` and a body of
> `error code: 1010`. On the session call that looks identical to a rejected admin password or a
> missing `accounts.hermes=apiKey`. Confirm which you have by reading the body:
>
> ```bash
> python3 -c 'import urllib.request as u; print(u.urlopen(u.Request("https://argocd.3ai-talk.org/api/version", headers={"User-Agent":"k3d-manager/diag"})).read())'
> ```
>
> A 200 here means the endpoint and the block are both understood — the target sets its own
> User-Agent, so a remaining 403 is a genuine ArgoCD authz failure.

> **A 400 is a request-shape problem, not a permission problem.** The token endpoint types
> `expiresIn` as `integer/int64`; a quoted `"0"` is rejected by grpc-gateway before ArgoCD sees it.
> The API's own schema is served unauthenticated and is the authority on any field's type:
>
> ```bash
> python3 -c 'import json,urllib.request as u; s=json.loads(u.urlopen(u.Request("https://argocd.3ai-talk.org/swagger.json", headers={"User-Agent":"k3d-manager/diag"})).read()); print(json.dumps(s["definitions"]["accountCreateTokenRequest"], indent=1))'
> ```

Run this from a real terminal. The target mints a fresh token for the `hermes` account, stores it in
the Keychain, proves it against `/api/v1/applications`, and restarts the Hermes agent. It never
prints the token.

**An ArgoCD rebuild invalidates the token even though it has no expiry.** Every API token and CLI
session is signed with `server.secretkey` from the `argocd-secret` Secret, and a rebuild regenerates
that key — so each previously issued credential becomes permanently unusable at once. The symptom is

```
rpc error: code = Unauthenticated desc = invalid session: token signature is invalid
```

which is neither an expiry nor a revocation: retrying, unlocking the Keychain, and re-checking the
account's RBAC all explain nothing, and the `argocd` sensor reports `unknown` with
"credential rejected". Date the cutoff from metadata alone, without reading any secret value — a
recent `creationTimestamp` on `argocd-secret` with a **low `resourceVersion`** means the Secret was
created with the datastore and never rotated since, so any credential older than it is dead:

```bash
kubectl -n cicd get secret argocd-secret --context k3d-k3d-cluster \
  -o jsonpath='{.metadata.creationTimestamp} {.metadata.resourceVersion}{"\n"}'
```

Re-minting every ArgoCD token therefore belongs in the post-rebuild checklist.

Three behaviours of the target are deliberate:

- **It refuses to run without a TTY.** Minting a credential must not happen unattended, and a
  Keychain write with no terminal can store an empty value at exit code 0 — a silent failure that
  reads as success.
- **It updates the Keychain item in place (`-U`) rather than deleting and recreating it.** A
  recreated item gets a default ACL, which can make a non-interactive launchd read prompt for
  authorization; Hermes would then fail silently.
- **It reads the stored value back and calls the endpoint before reporting success**, so a green
  result means the sensor will work, not merely that an item exists.

The admin password resolves from `ARGOCD_ADMIN_PASSWORD`, else the `argocd-initial-admin-secret`
Secret in `cicd`. `make show-service-passwords` checks the Vault and initial-secret candidates against
ArgoCD, preferring Vault; it prints a stale-Vault note when the initial secret is accepted instead.
Override the endpoint with `ARGOCD_HOST`.

Old tokens signed by a retired key remain listed on the account. `argocd account get --account
hermes` shows the token IDs and `argocd account delete-token --account hermes <id>` clears the
unusable ones.

---

## Install and uninstall

The Hermes LaunchAgent uses the pinned Homebrew interpreter
`/opt/homebrew/opt/python@3.14/bin/python3.14`. The `opt/` link survives patch upgrades,
while changing to a new Python minor version is an explicit template change. Render the plist
with that interpreter, then bootstrap it. On a reinstall, boot out the loaded agent first;
`bootstrap` fails with "service already loaded" otherwise:

```bash
launchctl bootout "gui/$(id -u)/com.k3d-manager.hermes" 2>/dev/null || true
sed -e "s|{{HERMES_BIN}}|$PWD/bin/k3dm-hermes|g" \
    -e "s|{{K3DM_REPO_ROOT}}|$PWD|g" \
    -e "s|{{HERMES_LOG}}|$HOME/Library/Logs/k3dm-hermes.log|g" \
    scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl \
    > "$HOME/Library/LaunchAgents/com.k3d-manager.hermes.plist"
launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.k3d-manager.hermes.plist"
```

`HermesNotRunning` alerts when no heartbeat has arrived for 15 minutes. Check
`launchctl print gui/$UID/com.k3d-manager.hermes` and `~/Library/Logs/k3dm-hermes.log`.
Exit 78 (`EX_CONFIG`) means launchd could not start the interpreter named in the plist. Recover
with `brew install python@3.14`, then kick Hermes back into service:

```bash
launchctl kickstart gui/$(id -u)/com.k3d-manager.hermes
```

The installer helper `_install_hermes_agent` lives in **lib-foundation** (`scripts/lib/system.sh`,
subtree-pulled into [`scripts/lib/foundation/`](../../scripts/lib/foundation)); never edit the subtree
copy directly. It is macOS-launchd only, and it **preflights** that the four Keychain entries above
exist, refusing to run if any is missing — it never creates a credential.

Provision the Hermes credentials first (see [Access model](#access-model-least-privilege)),
then:

```bash
# Install and start the LaunchAgent (com.k3d-manager.hermes)
bin/k3dm-hermes-setup

# Confirm the job is loaded and watch a cycle
launchctl print "gui/$(id -u)/com.k3d-manager.hermes"
tail -f ~/Library/Logs/k3dm-hermes.log

# Remove the agent (leaves the read-only Keychain credentials intact)
bin/k3dm-hermes-setup --uninstall
```

The LaunchAgent runs the agent on a **bounded `StartInterval`** (default 300s) with `RunAtLoad` and
**no `KeepAlive`** — one cycle per interval, not a tight loop. No secret is stored in the plist; the
agent reads credentials from the Keychain at runtime. Polling is jittered: with `K3DM_HERMES_JITTER`
set (the template sets it), `bin/k3dm-hermes` sleeps a random 0–30s before sensing so runs do not
align to a hard boundary.

On macOS, Hermes' tracked-branch fetch uses `/usr/bin/ssh` with `BatchMode=yes`, an 8-second
connection timeout, and `UseKeychain=yes` when `GIT_SSH_COMMAND` is not already set. An explicit
caller setting is preserved. This lets the LaunchAgent use the login Keychain without relying on
the interactive shell's `SSH_AUTH_SOCK`; Hermes does not place credentials in its plist or fetch
diagnostics. Other platforms do not receive macOS-specific SSH options. Fetch failures remain
advisory to the poll cycle and are reported as a concise diagnostic.

After installing or changing the agent, verify GitHub read access with the same noninteractive
Keychain SSH options while omitting only the interactive agent socket:

```bash
env -u SSH_AUTH_SOCK GIT_SSH_COMMAND='/usr/bin/ssh -o BatchMode=yes -o ConnectTimeout=8 -o UseKeychain=yes' \
    git ls-remote --heads origin refs/heads/k3d-manager-v1.43.9
```

Run this from the repository checkout with its normal LaunchAgent user account and unlocked login
Keychain. A successful result prints the branch ref and its commit; it never prints credential data.

---

## Configuration

`bin/k3dm-hermes` reads these environment variables (all optional; safe defaults shown):

| Variable | Default | Meaning |
|----------|---------|---------|
| `K3DM_HERMES_STATE` | `~/.k3dm/hermes/state.json` | State file (dir `0700`, file `0600`) |
| `K3DM_HERMES_WEBHOOK_HOST` | `127.0.0.1:7443` | Webhook host:port (plain HTTP on loopback) |
| `K3DM_HERMES_HTTP_TIMEOUT` | `90` | Per-request HTTP timeout, seconds (authenticated `/api/v1/health` runs the full smoke test and is slow on a degraded cluster) |
| `K3DM_HERMES_PROVIDER` | `k3s-hostinger` (set by the LaunchAgent template) | Cluster provider passed to the webhook query |
| `K3DM_HERMES_CORRELATION_WINDOW` | `3` | Cycles in the correlation window |
| `K3DM_HERMES_LLM_PROVIDER` | `gemini` | LLM provider if a caller passes an LLM (none does today; never `claude` as author) |
| `K3DM_HERMES_LLM_DAILY_BUDGET` | `10` | Max LLM calls per day before template fallback (no LLM is called today) |
| `K3DM_HERMES_JITTER` | (unset) | When set, sleep 0–30s before sensing |
| `K3DM_HERMES_AUDIT_RUN_BATS` | (unset) | When `1`, the monthly audit runs the webhook security-regression bats subset (Group B); otherwise reported "skipped" |
| `K3DM_HERMES_APPROVAL_DRAIN_URL` | `https://k3dm-slack-relay.k3dm.workers.dev/hermes/approvals` (template) | Relay drain URL. Approvals are active only when Keychain `k3dm-hermes-approval-drain-token` also exists. |
| `K3DM_HERMES_SMS_DAILY_BUDGET` | `10` | Max SMS pages per UTC day |
| `K3DM_HERMES_E2E_ENABLED` | (enabled) | Set to `0` to disable scheduled E2E dispatch |
| `K3DM_HERMES_E2E_SCHEDULE` | `wed,sat@02:00` | Strict local-time E2E schedule |
| `K3DM_HERMES_INVENTORY_ENABLED` | (enabled) | Set to `0` to disable the scheduled component inventory push |
| `K3DM_HERMES_INVENTORY_INTERVAL_MIN` | `360` | Inventory push interval in minutes (minimum 60) |
| `K3DM_HERMES_DOCS_DRIFT_ENABLED` | (enabled) | Set to `0` to disable the weekly docs drift digest |
| `K3DM_HERMES_URGENT_BUGS_ENABLED` | (enabled) | Set to `0` to disable the daily Slack reminder for open P0 and P1 bugs |
| `K3DM_HERMES_DOCS_DRIFT_THRESHOLD` | `10` | Minimum covered-path commits behind before a doc appears in the digest |
| `K3DM_HERMES_APP_HEALTH_ENABLED` | (disabled) | Set to `1` to enable aggregate/probe health-delta sampling |
| `K3DM_HERMES_APP_CONTEXT` | (unset) | Kubernetes context for the app-cluster service proxy |
| `K3DM_HERMES_APP_KUBECONFIG` | (unset) | Optional kubeconfig path used by app-health kubectl calls |
| `K3DM_HERMES_SLACK_CONFIG_INTERVAL` | `3600` | Seconds between `slack_app_config` sensor checks (floor 60), so the Slack config API is not called every cycle |
| `K3DM_PR_CHECKS_PUSHGATEWAY_URL` | `http://localhost:19094` | Pushgateway endpoint for the per-repo PR checks publisher |

An unset `K3DM_HERMES_PROVIDER` falls back to the shared active-provider marker, which a sandbox
that expired without `make down` leaves pointing at a dead cluster.

---

## Scheduled e2e

Hermes schedules an M2 E2E run on Wednesday and Saturday at 02:00 local time. The
existing five-minute poll catches up later that day if the laptop was asleep. Set
`K3DM_HERMES_E2E_ENABLED=0` to disable it, or set
`K3DM_HERMES_E2E_SCHEDULE=wed,sat@02:00` to a strict comma-separated weekday list
and 24-hour time. An invalid value disables the schedule and produces one Slack
notice per day.

Claims and final markers are kept separately from the poll state in
`~/.k3dm/hermes/e2e/`; the detached run log is
`~/Library/Logs/k3dm-hermes-e2e.log`. A failed preflight retries up to six times,
30 minutes apart. For an immediate operator check, run:

```bash
bin/k3dm-hermes e2e now
```

Hermes reads the M2 summary and failure sidecars, redacts secrets before output,
and rule-groups failures. New or recurring groups are filed only from the
Hermes-owned `~/.k3dm/hermes/bugs-worktree`, committed and pushed to the current
release branch; it never modifies the operator checkout or opens GitHub Issues.
Those bug documents are triage records only: they remain unverified until a human
confirms the root cause and writes the fix specification.

## Hermes Status dashboard

When the scheduled status sensor runs, Hermes publishes a redacted snapshot to
the hub `platform-ops` namespace. The vulnerability exporter turns it into
`hermes_sensor_status`, `hermes_status_check_info`, `hermes_incident_active`,
and `hermes_last_poll_timestamp_seconds`. The snapshot contains no tokens or raw
local log lines. Set `K3DM_HERMES_PUBLISH_STATUS=0` only when deliberately
disabling this publication.

The Grafana **Hermes Status** dashboard (uid `hermes-status`,
`scripts/etc/argocd/platform-ops/grafana-dashboard-hermes.yaml`, applied by
`make platform-ops`) has six panels:

| Panel | Query |
|-------|-------|
| Active incident | `sum(hermes_incident_active) or vector(0)` |
| Minutes since last poll | `max((time() - hermes_last_poll_timestamp_seconds) / 60)` |
| Degraded sensors | `count(hermes_sensor_status{status="degraded"}) or vector(0)` |
| Unknown sensors | `count(hermes_sensor_status{status="unknown"}) or vector(0)` |
| Current Hermes findings | `hermes_sensor_status` |
| Sensor status history | `hermes_sensor_status` over time |

**Read *Minutes since last poll* first** — sensor states are a snapshot, so a stale
poll age invalidates every other panel on the dashboard.

Two traps on the publication path:

- The ConfigMap label is `k3dm.k3.io/hermes-status=true` — note `k3.io`, **not**
  `k3dm.k3d.io` as used by the e2e and CVE-remediation selectors. `bin/k3dm-hermes`
  and `vulnerability-inventory-exporter.yaml` agree, so it works; normalising the
  domain in only one of the two silently empties the dashboard with no error.
- The exporter reports nothing when the selector matches no ConfigMap, so "no
  Hermes series" and "Hermes never published" look identical from Prometheus.

Full dashboard map and `No data` triage: [`docs/guides/grafana-dashboards.md`](grafana-dashboards.md).

---

## SMS pager

Hermes texts the operator's phone for a short allowlist of must-know events. It covers the gaps
Slack and Alertmanager cannot: Alertmanager runs inside the cluster, and Hermes sensors that read
"unknown" never trip the two-signal correlator. Paging bypasses the correlator on purpose.

| Event | Fires when | Recovery text |
|-------|------------|---------------|
| Webhook down | `eso` and `data_layer` both `unknown` for 2 consecutive polls (~10 min) | yes |
| Sensor stuck unknown | any other sensor `unknown` for 6 consecutive polls (~30 min); the text carries its evidence, e.g. `argocd ... credential rejected` | yes |
| Poll job failing | the Hermes poll raises on 2 consecutive runs | yes |
| Security | once per UTC hour, any **new** open critical/high CodeQL or Dependabot alert (read with `k3dm-hermes-audit-token`) | no |

Each page is sent once on the way down and once on recovery, mirrored to Slack, and capped at
`K3DM_HERMES_SMS_DAILY_BUDGET` texts per UTC day (default 10). The first security check after
install texts once for every critical/high alert already open. If the laptop sleeps or dies,
nothing pages.

Delivery is Gmail SMTP (`smtp.gmail.com:587`, STARTTLS) to the carrier SMS gateway, the same route
Alertmanager uses. Credentials come from the login Keychain (account `k3dm`) only, never Vault,
because Vault lives in the cluster Hermes must outlive. The app password is the existing
`k3dm-alertmanager-gmail-app-password` item (the backup behind `make restore-google-app-password`),
not a second copy. The pager is off until it and the two items below exist. Add each at the prompt
(never in argv):

```bash
security add-generic-password -a k3dm -s k3dm-hermes-sms-from -w          # Gmail address
security add-generic-password -a k3dm -s k3dm-hermes-sms-to -w            # 10digits@tmomail.net
```

No reload is needed: the next poll reads them.

---

## Monthly security audit

Hermes posts a **once-a-month, read-only security-posture digest** to Slack. It is a report, not an
actuator: it writes nothing, proposes nothing, and never touches the repair path. It closes the loop
the one-off webhook audit opened — posture drifts silently between manual reviews, so a monthly nudge
surfaces regressions (a re-opened alert, a weakened protection rule, a token nearing expiry) while
they are still cheap to fix.

**Cadence — no new timer.** The audit reuses the daily-advisory pattern at monthly granularity, inside
the existing poll. On each cycle Hermes compares `timestamp()[:7]` (`YYYY-MM`) against
`state["last_security_audit_month"]`; the first poll of a new calendar month runs the audit, posts the
digest, and stamps the state. Every later poll that month is a no-op — and makes **no** GitHub call.
State is persisted, so it survives restarts. No second LaunchAgent or plist.

**What it checks (all read-only):**

- **Group A — GitHub API.** Open code-scanning (CodeQL) alerts by severity; open Dependabot alerts by
  severity (with alert numbers); `main` branch-protection posture (`enforce_admins` on,
  `required_approving_review_count >= 1`); and a credential-expiry sweep (days-to-expiry for every
  Hermes credential that exposes one). Any check whose token lacks a scope **degrades gracefully** —
  it reports "unavailable: token lacks required scope (403)" rather than crashing the poll or
  fabricating a clean bill of health.
- **Group B — repo-local regression status (optional).** With `K3DM_HERMES_AUDIT_RUN_BATS=1`, runs the
  webhook security-regression bats subset (`bats --filter "role|fix mode|Slack host"
  scripts/tests/lib/webhook.bats` — the F1 role/fix-mode gating and F3 Slack-host allowlist tests) and
  reports pass/fail. Unset → reported "skipped". It couples Hermes to the repo layout and `bats`, so it
  is off by default.

**Run it on demand** (no dedup write, does not affect the monthly stamp):

```bash
bin/k3dm-hermes audit                          # Group A only
K3DM_HERMES_AUDIT_RUN_BATS=1 bin/k3dm-hermes audit   # + Group B bats subset
```

It prints the human digest followed by the full JSON report. Example digest:

```
🛡️ Hermes monthly security audit — 2026-09 (wilddog64/k3d-manager)
Code scanning: 0 critical, 0 high, 0 medium, 0 low open
Dependabot: 0 critical, 1 high, 0 medium, 0 low open (#9)
Branch protection: enforce_admins=on, reviews=1  ✅
Credentials: k3dm-hermes-audit-token in 90d; k3dm-hermes-gh-token in 87d; k3dm-webhook-token = no expiry; k3dm-hermes-argocd-token = no expiry
Security regressions (bats): 8 passed, 0 failed  ✅
Overall: 1 item(s) need attention → dependabot 1 open (#9)
```

**Provision the audit token (manual, one-time).** The audit uses a dedicated read-only fine-grained PAT
(`k3dm-hermes-audit-token`) — kept separate from the R4 `k3dm-hermes-gh-token` so the audit credential
carries no write scope anywhere. Create it in GitHub → Settings → Developer settings → **Fine-grained
tokens**, scoped to **`wilddog64/k3d-manager` only**, with these repository **Read-only** permissions:

| Check | Fine-grained PAT permission (Read-only) |
|-------|------------------------------------------|
| Code-scanning alerts | **Code scanning alerts: Read** |
| Dependabot alerts | **Dependabot alerts: Read** |
| Branch-protection posture | **Administration: Read** |
| (baseline, auto-included) | **Metadata: Read** |

Then store it in the login Keychain under account `k3dm` (never in argv/logs/git — pipe the value on
stdin):

```bash
security add-generic-password -a k3dm -s k3dm-hermes-audit-token -w
# (paste the token at the prompt, then press Return)
```

The token is **optional**: if it is absent the audit reports its Group-A checks "unavailable" and the
poll continues. `bin/k3dm-hermes-setup` prints a non-fatal note when it is missing (the lib-foundation
installer preflights only the four required credentials, never this one).

---

## Weekly docs drift digest

Hermes checks covered architecture docs once per ISO week and posts a digest when a doc is at least
`K3DM_HERMES_DOCS_DRIFT_THRESHOLD` non-merge commits behind its covered code. Rewrite the doc when it
appears; the count resets when the doc is next committed. See [Keep docs current](../howto/keep-docs-current.md)
for `covers:` rules and the on-demand `bin/k3dm-hermes docs-drift` report. Set
`K3DM_HERMES_DOCS_DRIFT_ENABLED=0` to disable the weekly check.

## Incident evidence capture

Hermes can save bounded, read-only evidence after a failing public reachability reading. Set
`K3DM_HERMES_INCIDENT_CAPTURE_ENABLED=0` to disable automatic capture. Set
`K3DM_HERMES_INCIDENT_DIR` to change the private capture directory. The tunnel log paths can be
overridden with `K3DM_HERMES_CAPTURE_TUNNEL_LOG`, `K3DM_HERMES_CAPTURE_SSH_LOG`, and
`K3DM_HERMES_CAPTURE_SSH_VAULT_LOG`.

## Running the tests

```bash
# Standard-library agent; tests need pytest in a venv (the repo interpreter has none)
python3 -m venv /tmp/k3dm-hermes-pytest
/tmp/k3dm-hermes-pytest/bin/pip install pytest
/tmp/k3dm-hermes-pytest/bin/pytest -q scripts/tests/hermes/
node --test workers/slack-relay/test/

# lib-foundation installer unit tests (bash)
env -i HOME="$HOME" PATH="$PATH" \
  bats scripts/lib/foundation/scripts/tests/lib/hermes_install.bats
```

---

## What is NOT implemented

Phase 3 is **not implemented** and requires its own scope document before any code is written:

- cooldowns, daily action budgets, durable audit records, and automatic post-repair verification;
- autonomous or scheduled remediation, ArgoCD sync, Kubernetes
  mutation, Git writes, or cloud writes.

If you are reading this to expand the repair surface: stop and write the Phase-3 scope document
first. The closed allowlist and approval-only execution property are grep-assertable release
requirements.
