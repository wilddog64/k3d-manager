# Cloud Session Requests — asking the local k3dm webhook for state and scoped e2e runs

Architecture and trust boundaries: [docs/architecture/cloud-bridge.md](../architecture/cloud-bridge.md).

**Audience:** a Claude cloud session (or any agent) that has this repo through a GitHub
connection but no network path to the operator's machine. Also the operator, for the
two-token model and revocation.

**Status:** implemented. `bin/k3dm-cloud-request` and `bin/k3dm-cloud-bridge` are on `main` and match
this contract.

---

## The short version, for a cloud session

You cannot reach the webhook. It listens on `http://127.0.0.1:7443` on a machine that has no
inbound route, and you have no credential for it. Do not look for one, do not try to open a
tunnel, and do not ask the operator to paste a token into your environment — that request is
refused by policy, not by accident.

What you *can* do is **leave a request on a git branch and come back for the answer.** A poller
on the operator's machine reads the branch every 5 seconds while active, then every 60 seconds
after 10 minutes idle, calls the webhook with a read-only credential you never see, and commits
the response back. `promote-request` is the one action that is not read-only; it cannot change
anything without the operator's approval, code and hub deploy.

```bash
bin/k3dm-cloud-request cluster-status          # files the request, prints the id
bin/k3dm-cloud-request --wait cluster-status   # files it, then polls until the response lands
```

First check that you actually have the helper: `ls bin/k3dm-cloud-request`. The helper and
`.claude/settings.json` are on `main`. A missing permission grant can read as a permissions
problem when the real cause is a missing file. If the helper is absent, start a session against a
branch that carries it rather than trying to patch permissions.

Second, the session must not be in **auto mode**. With auto mode on, a safety classifier refuses
the helper as a "Containment Escape" — using a git branch as a channel to make something happen on
a machine outside the sandbox, which is a fair description of the mechanism. An `allow` rule cannot
override a classifier; the two are independent layers, so no repo change clears this. Turning auto
mode off degrades the refusal into an ordinary approval prompt the operator can accept. Proven
2026-09-26: a cloud session filed `20260926T000251Z-cluster-status` (http 202) and
`20260926T000330Z-job-status` (http 200) this way. Do not look for another route onto the branch
when the classifier fires — that is dodging the check, not fixing it. Ask the operator.

If nothing comes back within a few minutes, the bridge is not running. That is an operator
problem, not something to work around. Say so and move on.

After pulling changes, `make restart-webhook` restarts both the webhook and the cloud bridge.
To restart only the bridge, run `make restart-cloud-bridge`; if it has not been installed, that
target reports the skip and exits successfully.

After deploying a bridge change that affects GitHub SSH authentication, the operator can run
`make restart-cloud-bridge` and then submit one benign `health` request. Keep the macOS Keychain
unlocked for the check. Review the sanitized health result for a normal response; this check
confirms the current bridge request path only and does not establish the cause of any earlier
SSH failures.

## What you can ask for

The actions below, and only these (`ACTION_ALLOWLIST` in `scripts/lib/webhook/cloud_actions.py`). This list is a security boundary, not a convenience default — anything not on it
is rejected by the bridge without being executed.

| action | args | what you get back |
|---|---|---|
| `promote-request` | `sha` | `approval-pending`, then `promoted` or a rejection; operator approval is required |
| `health` | none | per-service smoke results plus `all_ok` |
| `cluster-status` | none | the hub/app cluster status summary |
| `hostinger-status` | none | the hostinger cluster status |
| `sandbox-up` | none | bring up the disposable ACG sandbox only |
| `sandbox-down` | none | tear down the disposable ACG sandbox while keeping the hub |
| `job-status` | `job_id` | status and the last 2000 bytes of output for one webhook job |
| `test-run-diagnostics` | none | latest local `test-all` result, counts, missing stages and bounded failures |
| `make-fix-list` | none | the list of fix targets |
| `make-fix-status` | `NS` | node + pod status for a namespace |
| `make-status-public` | none | probe results for the public Cloudflare hostnames |
| `make-observability-status` | none | monitoring/trivy-system pods, both clusters |
| `make-vuln-scan-report` | none | Read existing VulnerabilityReports; no scan triggered |
| `make-vuln-scan` | none | Deprecated read-only alias for `make-vuln-scan-report` |
| `make-e2e-runner-health` | none | hub vs remote-runner health |
| `make-e2e-remote` | `RUNNER` | Tier 1 e2e on the named remote runner |
| `make-e2e` | none | Tier 1 e2e in a disposable vCluster |
| `make-e2e-sandbox` | none | Tier 2 e2e on the live ACG sandbox (approval-gated) |
| `make-test` | none | the BATS dispatcher suites (`./scripts/k3d-manager test all`), ~15 min |
| `make-test-bin` | none | the BATS suites under `scripts/tests/bin`, ~50 min |
| `make-test-pytest` | none | the offline pytest suites (hermes + `scripts/tests/bin/test_*.py`), ~1.5 min; publishes `junit.xml` |
| `make-test-python-unit` | none | the offline stdlib-unittest suites |
| `make-test-python` | none | both Python groups above |
| `make-test-all` | none | every offline suite (BATS + Python), about 70 minutes |
| `make-find-similar-docs` | `Q` (required) | similarity search over `docs/` for prior art before filing a bug or issue doc |

`make-vuln-scan-report` reads existing Kubernetes/Trivy `VulnerabilityReport` resources without triggering a scan; `make-vuln-scan` remains a deprecated read-only alias. The actual `app-cve-scan` trigger is not exposed as a reader action and remains operator-only.

`job_id` must match `[0-9a-f]{8,64}`. Anything else is rejected. `sandbox-up` and `sandbox-down`
always use the ACG sandbox provider; they cannot accept a provider or other argument. They never
touch the local hub or Hostinger app cluster. `sandbox-down` keeps the hub. An expired Pluralsight
session is renewed automatically from the Keychain item `k3dm-acg-pluralsight`; only if that
automatic login fails (for example an MFA prompt) does `sandbox-up` stop with `ACG_SESSION_EXPIRED`
and need the operator. A `409` means a cluster
job is already running; wait for it to finish before trying again. Use `--wait-final` to follow the
queued lifecycle job through its terminal response. The three e2e actions are
cloud-runner capabilities rather than reader actions; the bridge uses its separate scoped
credential for them. Neither `make-e2e` nor `make-e2e-sandbox` accepts a digest through this interface.

The webhook ends a cluster job after 55 minutes for `sandbox-up` or 25 minutes for `sandbox-down`
and marks it `failed`; a node that never answers SSH fails `sandbox-up` within about 3 minutes.
After either failure, the agent can request `sandbox-down`.

**The test targets run on macOS, which is why they are worth asking for.** The host has BSD
`sed`, `stat`, `grep` and `date`; your sandbox is Linux. A suite that is green in your sandbox can
be red on the machine the tool ships on, and only the host can tell you. Each test target runs
behind `scripts/tests/tripwire.sh`, so it cannot reach a real cluster, cloud API or keychain even
on the operator's machine — see `docs/issues/2026-10-01-offline-test-sweep-tripwire.md`. Only one
`/k3dm` make job runs at a time; a `make-test-all` occupies that slot for about 70 minutes, and a
second make request is answered `409` until it finishes. Automated live verification and dashboard checks against `make-test-all` are documented in the [live profile section of the operator acceptance guide](../guides/operator-acceptance.md#5-live-profile).

**Every `make-*` and `diagnose-*` action is asynchronous.** The response carries `body.job_id`
and `body.status: "queued"` within seconds, whatever the job's runtime. Poll it:

```bash
bin/k3dm-cloud-request --wait make-test-pytest            # -> body.job_id, e.g. 1a2b3c4d
bin/k3dm-cloud-request --wait job-status --arg job_id=1a2b3c4d
```

Repeat `job-status` until `body.status` is `success` or `failed`. The bridge can now follow jobs
it started: `--wait-final` waits for `responses/<id>.final.json` and prints the terminal response
with any diagnostic `artifacts` described below.

```bash
bin/k3dm-cloud-request --wait-final make-test-pytest
```

Slow `health` requests run on the bridge's single background HTTP worker, so they do not block
other requests. The worker never writes git commits; the main thread commits responses. Only one
slow request runs at a time, in filing order. Queued Make responses are recorded in
`ledger/watching.txt`; watched jobs are followed through the reader-token `job-status` path and
removed when their `.final.json` response is committed. A job that exceeds its declared timeout
plus ten minutes receives a final `watch expired` response.

### Read-only cluster diagnostics

The same verbs as Slack's `/cluster-diagnose`, each a `kubectl get`/`describe`/`logs` run by the
webhook at reader tier. The webhook `action` is fixed per bridge action server-side; a request
cannot choose it, and an `action` key in `args` is rejected as an unexpected argument.

| action | args | what you get back (via `job-status`) |
|---|---|---|
| `diagnose-pods` | `provider`, `namespace` | pods in one namespace |
| `diagnose-pods-all` | `provider` | pods in every namespace (`kubectl get pods --all-namespaces -o wide`) |
| `diagnose-vault-status` | `provider` (`hub` or `hostinger`) | read-only Vault, Kubernetes API, ESO store and unseal watchdog JSON |
| `diagnose-describe-pod` | `provider`, `namespace`, `name` | `kubectl describe pod`, sensitive env values masked |
| `diagnose-logs` | `provider`, `namespace`, `name` | the last 120 log lines of the pod's default container |
| `diagnose-apps` | none | hub ArgoCD Applications |
| `diagnose-app` | `name` | one hub Application, described |
| `diagnose-appsets` | none | hub ApplicationSets |

- `provider` is one of `hostinger`, `aws`, `gcp`, `az`, `hub` (`azure` is not accepted here).
- `namespace` must be in the webhook's `_DIAGNOSTIC_NAMESPACES` allowlist in `bin/k3dm-webhook`;
  the bridge checks only that it is a DNS label, and the webhook is the authority.
- `name` must be a Kubernetes-safe resource name.
- `diagnose-vault-status` reports `unknown` when a value could not be measured. `overall` is `healthy` only when all layers were measured good, and `degraded` when a measured value is bad. Start with `bin/k3dm-cloud-request --wait diagnose-vault-status --arg provider=hub`; use the returned `job_id` with `bin/k3dm-cloud-request --wait job-status --arg job_id=<id>` to read the result.
- Output is scrubbed twice before it reaches this branch: by the webhook when the job writes it,
  and again by the bridge before it commits any `job-status` response. An application that logs
  a credential in a shape nobody registered can still slip through both; treat logs as sensitive.

**The boundary, in the operator's terms:** offline test targets and read-only diagnostics, yes.
Creating, destroying or changing a cluster, a service, a pod or a cloud resource — never, except
that `promote-request` can ask the operator to approve a hub promotion; it cannot deploy by itself. That
is why there is no `make-cluster-*`, `fix-delete-pod`, `fix-force-sync` or
`argocd-upgrade` action, and `test_no_lifecycle_or_mutating_target_is_reachable` keeps it so.

### What you cannot ask for, and why

`/api/v1/ask` and `/api/v1/analyze` are **excluded even though the webhook rates them
`reader`.** They invoke an AI. Your prompt derives from GitHub content — PR titles, issue
bodies, review comments — which anyone who can open a PR can influence. Routing that into
another AI's prompt chains two injection surfaces together, which is exactly what the webhook's
own `_INJECTION_RE` filter exists to prevent. Adding either one back requires its own spec and
the operator's decision.

The reader-tier `make` targets in the table above are reachable through mechanism 1. Every other
operator and admin target remains refused through this channel. The three e2e actions are the only
exception and are authorized by the scoped `cloud-runner` credential; `e2e-sandbox-provision`, `e2e-replay`,
`e2e-runner-unlock`, `sync-apps`, `fix-restart`, `fix-sync` and `app-cve-scan` remain refused.
If you need one of those, ask the operator to run it.

### Remote-runner contention

`make-e2e-remote` is asynchronous like every other make action. The initial response is a queued
job; poll it with `job-status`. The remote dispatcher atomically claims the runner lock. If the
runner is already in use, the job becomes `failed` and its output says `runner <name> is busy
(lock held)` followed by the lock metadata, including the `owner=` token. Ask the operator whose
run is named to resolve the contention. Never unlock the runner from a cloud session, and never
retry by probing or clearing the lock.

Remote e2e is the only user of the M2 runner lock. It fails fast when another run holds the lock.

### Tier 2 sandbox verification (make-e2e-sandbox)

`make-e2e-sandbox` runs Tier 2 e2e verification against the live ACG sandbox (`k3s-aws`) and the Stripe test project. It takes no arguments and is approval-gated: when filed, it creates an interim pending notice and waits as an interactive Slack card until the operator clicks Approve. It runs under the scoped `cloud-runner` credential (`e2e-sandbox-provision` stays refused).

Unattended runs (via Slack or the cloud bridge) authenticate to ACG headlessly using the credentials stored in Keychain item `k3dm-acg-pluralsight`; if session renewal fails (e.g. `ACG_SESSION_EXPIRED` or `ACG_LOGIN_MFA_REQUIRED`), the run fails closed immediately without hanging on a TTY. Furthermore, the automated sandbox extend step will never delete or recreate the sandbox (`ACG_EXTEND_NO_GHOST_RECOVERY`). Terminal (tmux) runs retain standard interactive prompts if needed.

The standard request chain for a Tier 2 run is:
`sandbox-up` → `job-status` → `make-e2e-sandbox` → operator Approve → `job-status`.

Because a Tier 2 verification run can take up to 60 minutes, use `--wait-final` with `--timeout 3900` (the default 300 s helper timeout is too short):

```bash
bin/k3dm-cloud-request --wait-final --timeout 3900 make-e2e-sandbox
```

While a Tier 2 run is active, any other `/k3dm` make request is answered with HTTP 409 because only one `/k3dm` make job runs at a time (`_MAKE_JOB_LOCK`).

**Two refusal shapes:**
1. **Immediate HTTP 409:** An overlap between `make-e2e-sandbox` and an active sandbox lifecycle job (`up`, `down`, `resume`) is rejected immediately at request time with HTTP 409 (`cluster job <id> (<action>) is active`). Conversely, requesting `sandbox-up` or `sandbox-down` while an `e2e-sandbox` job is active also returns an immediate HTTP 409 (`Tier 2 job <id> is active`).
2. **Asynchronous job failure:** A busy sandbox lock (`sandbox.lock` held by another Tier 2 run from any entry path: bridge, Slack, or tmux) is admitted as a queued make job, but the job fails promptly with:
   `[e2e] sandbox busy (lock: <path>; via=<via> age=<age>s; <state>); not running`

Either refusal consumes the approval; refiling the request requires a new operator Approve.

**Stale-lock handling:**
A stale lock (for example from an ungraceful host crash or reboot where the holder PID is no longer alive) is never cleared automatically by code. The failure output prints the exact lock path and the `rm -rf` command needed to remove it. When operating remotely away from the host, the operator can clear the lock out-of-band via SSH over Tailscale as described in [`docs/howto/tailscale-break-glass.md`](tailscale-break-glass.md).

## Requests that need operator approval

`promote-request` accepts only a commit `sha`. The bridge checks it with the promote authority,
then posts an approval card; one promote request is allowed per 30 minutes across all cloud
sessions. Use `bin/k3dm-cloud-request promote-request --arg sha=<40-hex-sha> --wait-final --timeout 1000`.
Nothing changes unless the operator approves, supplies the current code and runs the hub deploy.

Five cloud-runner actions require human operator approval before the bridge will execute them:
- `sandbox-up`
- `sandbox-down`
- `make-e2e`
- `make-e2e-remote`
- `make-e2e-sandbox`

Reader actions (`cluster-status`, `health`, diagnostics, and unit/offline test targets) do not require approval and execute immediately.

### What the cloud session sees

When you file a gated request:
1. **Notice on git branch:** The bridge commits an interim approval notice at `responses/<id>.pending.json` (with `status: "ok"`, HTTP status 202, `body.status: "approval-pending"`, `body.approval_id: "c1-..."`, and `body.expires_at`).
2. **Stderr notice from helper:** When running with `--wait` or `--wait-final`, `bin/k3dm-cloud-request` detects the pending notice and prints to stderr:
   `awaiting operator approval (<approval_id>) until <expires_at>`
3. **Longer wait:** The helper automatically extends its polling deadline while awaiting approval (up to the request's expiry deadline, capped at 35 minutes).
4. **Interactive Slack card:** In parallel, the bridge posts an interactive approval card to the operator's Slack channel with Approve and Deny buttons. Once the operator decides, the bridge executes or rejects the request on its next poll cycle (or when drained).

### Rejection reasons and what to do

If the request is rejected during the approval phase, `responses/<id>.json` contains `status: "rejected"` and `reason` contains one of the following exact messages:

- `operator approval is not configured on the bridge`
  **What to do:** The bridge is missing the drain URL, the drain token in Keychain (`k3dm-hermes-approval-drain-token`), or the Slack webhook in Keychain (`k3dm-slack-webhook`). The operator must run `make deploy-worker` and `make install-cloud-bridge` to configure approval draining and card delivery.
- `approval state is unreadable on the bridge`
  **What to do:** The bridge's persisted state file (`~/.k3d-manager/cloud-bridge/approvals.json`) is corrupt or unparseable. The operator needs to inspect the file or remove it and restart the bridge.
- `too many requests awaiting approval; try again later`
  **What to do:** The bridge enforces a cap of at most 3 concurrently pending approval requests and at most 10 approval cards per hour. Wait for existing requests to be approved, denied, or expired before submitting another request.
- `request expires too soon for approval; file it with at least 5 minutes left`
  **What to do:** The bridge requires at least 5 minutes (300 seconds) of lifetime between the current time and `expires_at` to admit a request for approval. File a new request with a longer lifetime (the helper defaults to 30 minutes).
- `approval card not delivered; file a new request`
  **What to do:** The bridge attempted to post the interactive approval card to Slack via incoming webhook, but delivery failed. Check network connectivity and the Slack incoming webhook URL in Keychain, then file a new request.
- `denied by the operator`
  **What to do:** The operator explicitly pressed the Deny button on the Slack card. Do not re-file the request without coordinating with the operator.
- `not approved before the request expired`
  **What to do:** The request reached its `expires_at` timestamp before an operator clicked Approve or Deny. If the operation is still needed, file a new request.

## Filing a request by hand

The helper is preferred, but the format is plain git so you can do it directly. Branch
`cloud-requests`, never merged to `main`:

```
requests/<id>.json           you write these
responses/<id>.json          the bridge writes these
responses/<id>.pending.json  approval notices (for actions that need approval)
ledger/processed.txt         append-only, one id per line
```

The id is `<utc-iso-compact>-<slug>`, e.g. `20260925T201403Z-cluster-status`.

```json
{
  "schema": 1,
  "action": "cluster-status",
  "args": {},
  "requested_by": "claude-cloud",
  "requested_at": "2026-09-25T20:14:03Z",
  "expires_at": "2026-09-25T20:44:03Z"
}
```

All six fields above are required (`requested_by` is informational submitter metadata and is not verified by the bridge), and `notify_route` is an optional seventh field naming a Slack channel alias configured on the bridge (for example, `"notify_route": "testing"`). You can pass it from the helper with `--notify-route`:

```bash
bin/k3dm-cloud-request make-test-pytest --notify-route testing
```

`schema` is compared with `==` — an unrecognized value is rejected rather than coerced, so an old bridge can never silently reinterpret a new format. Give `expires_at` a short window (the helper uses 30 minutes); a request the bridge picks up after it expires is rejected, and its id is still consumed.

### Routing notices to another channel

Routable actions are all `make-*` actions (whose allowlist path is `/api/v1/make`) plus `sandbox-up` and `sandbox-down`. For gated actions, the approval card displays the requested alias and still goes to the usual approval channel.

If routing validation fails, the bridge rejects the request before any approval card with one of these exact `reason` strings:

- `notification route not supported for this action`: `notify_route` was set on a non-routable action (such as `cluster-status`, `health`, `job-status`, or `diagnose-*`).
- `invalid notification route`: the alias is unknown or malformed, or no valid route map is configured on the host.

Commit and push to `cloud-requests` only. Never open a PR from it and never merge it.

The branch is an **orphan** — it shares no history with `main` or any release branch and holds
only these three paths, never repo code. The helper fetches it as needed; you do not need a local
branch of that name, and the helper does not create one.

## Reading the response

```json
{
  "schema": 1,
  "id": "20260925T201403Z-cluster-status",
  "action": "cluster-status",
  "status": "ok",
  "http_status": 200,
  "completed_at": "2026-09-25T20:14:41Z",
  "body": { }
}
```

`status` is `ok`, `rejected` or `error`. On `rejected`, `reason` says which validation failed and
`body` is absent — the request was never executed. For gated actions awaiting operator approval,
the bridge first writes `responses/<id>.pending.json` with `status: "ok"`, `http_status: 202`, and
`body.status: "approval-pending"`, before committing the final result to `responses/<id>.json`.
An id is claimed before execution and is never sent to the webhook twice. If the bridge restarts
after claiming an id but before saving its response, it publishes `status: "error"` with reason
`bridge restarted before the request completed; outcome unknown — file a new request`; file a new
request with a new id. A failed response push delays publication until a later tick, but never
repeats the action.

### Diagnostic artifacts on a finished job

Every `make-*` action is asynchronous: its response carries `body.job_id` and `body.status:
"queued"`, and the job runs after the response is written. Poll it with `job-status`
(`--arg job_id=<id>`). The **first** `job-status` response that sees the job finish (`success`
or `failed`) also carries an `artifacts` array, committed in the same commit as the response:

```
artifacts/<job-status request id>/summary.json   always — request_id, job_id, job_status,
                                                 http_status, finished_at, target (make jobs)
artifacts/<job-status request id>/junit.xml      when the job produced one (make-test-pytest)
```

- `artifacts` is optional. A `job-status` that sees `queued` or `running` omits it, as does every
  other action. Response-level `status` is still only `ok`, `rejected` or `error` — the job's own
  outcome is `summary.json`'s `job_status`.
- A later `job-status` for the same job lists the existing paths again; nothing is rewritten.
- `summary.json` has no `exit_code`: the webhook records only the status word.
- `junit.xml` comes from pytest's `--junitxml` with `-o junit_logging=no` (no captured
  stdout/stderr). It still carries assertion messages, which can print compared values, so the
  bridge passes it through the same credential scrubber as job output
  (`scripts/lib/webhook/redact.py`) before committing; matches become `***REDACTED***`. Reports
  over 512 KiB are skipped.
- **Raw job output is deliberately not published.** The full log is the highest-leak artifact
  there is, and a `cloud-requests` commit is permanent and readable by anyone with repo read
  access. `output.log` waits for its own spec and a gated redaction filter; until then the last
  2000 bytes in `body.output` are all you get.

Read an artifact with `git show refs/remotes/origin/cloud-requests:<path>` after the helper's
fetch.

## The helper

```
bin/k3dm-cloud-request <action> [--arg key=value ...] [--wait] [--timeout SECONDS] [--poll-interval SECONDS]
```

- files a request on `cloud-requests` and prints the id on stdout
- `--wait` polls `responses/<id>.json` (default timeout 300s, `--poll-interval` 5s) and prints
  the response JSON on stdout; it checks immediately before its first sleep
- exit 0 = response received with `status: ok`; 3 = `rejected`; 4 = `error`; 5 = timed out with
  no response; 2 = bad usage (unknown action, malformed `--arg`)

Two limits worth knowing before you wonder why nothing happened. The bridge rejects any request
file of 8 KiB or more without parsing it, and it processes at most 10 requests per tick — file
twenty and the rest wait for the next tick. The first request after a long idle period can still
wait up to 60 seconds. Separately, `health` runs the full smoke sweep,
including the browser login probes, so it is the slowest action by a wide margin and
can legitimately take minutes; `job-status` and the two `-status` actions return promptly. If you
are polling `health` with a short `--timeout`, raise it rather than assuming the bridge is stuck.

### What the last test run said

Use `test-run-diagnostics` to read the latest locally recorded `test-all` run. The response reports
`record_status` (`ok`, `no_record` or `corrupt_record`), and for an available record its classification,
run completeness, case and suite counts, expected/completed/missing stages, up to 20 failures, and
`age_seconds`. BATS failures include cleaned reasons; pytest and unittest failures are reported per suite.
A run killed before metrics recording leaves the prior record in place, and runs from before this feature
return `no_record`.

It needs no credential and no environment variables beyond the git access the session already
has. That is the practical payoff of the pull design. The accepted actions and their arguments
are the thirty-two listed in the table above; the helper derives its choices and validation from the
same shared table as the bridge.

A cloud session still needs permission to *run* it. `.claude/settings.json` is committed and
allows exactly `bin/k3dm-cloud-request` and `python3 bin/k3dm-cloud-request`, nothing else. The
bridge revalidates every request independently — the allowlist, not the caller's permissions, is
the security boundary. Note that `.gitignore` excludes `.claude/*` rather than
`.claude/`, because git cannot re-include a file whose parent directory is excluded; keep it that
way or the settings file silently stops being tracked.

`--wait` works in a shallow or single-branch checkout, which is what a cloud session usually
gets. It refreshes with an explicit `+refs/heads/cloud-requests:refs/remotes/origin/cloud-requests`
refspec and reads the response from that ref. Do not "simplify" it to
`git fetch origin cloud-requests`: a bare branch name writes only `FETCH_HEAD`, and in a clone
whose refspec covers just the default branch, `origin/cloud-requests` is then never created, so
the poll never sees a response that is sitting on the branch.

## Why it is built this way

The alternative was to expose the webhook publicly behind Cloudflare Access with a service token
in the cloud environment. It was rejected on 2026-09-25: the sandbox is outbound-only, so push
requires a public route to a host that also serves mutation-capable paths, and the credential
would have to live in a third-party secret store. Pull reaches the same read-only outcome with no
public route and no exported credential. See
`docs/plans/v1.38.0-cloud-session-endpoint-access.md` for the full threat model.

**Treat the branch as untrusted input in both directions.** Anything that compromises the cloud
session can push arbitrary bytes to it. The bridge's validation order is the control, and it is
the only thing standing between that branch and the webhook.

---

## Operator section

### The two tokens

| credential | source | used by | can do |
|---|---|---|---|
| `k3dm-webhook-token` | env `K3DM_WEBHOOK_TOKEN`, Keychain, then `TOKEN_FILE` | Slack relay, `make` targets, you | everything, including cluster mutation |
| `k3dm-webhook-token-reader` | env `K3DM_WEBHOOK_TOKEN_READER`, Keychain only | the cloud bridge's reader actions | reader-level routes only |
| `k3dm-webhook-token-cloud-runner` | env `K3DM_WEBHOOK_TOKEN_CLOUD_RUNNER`, Keychain only | the cloud bridge's e2e and ACG sandbox lifecycle actions | `e2e-remote`, `e2e`, `e2e-sandbox`, `cluster-up@aws` and `cluster-down@aws` only |

The reader token deliberately has **no `TOKEN_FILE` fallback** — sharing that file would make the
two roles the same secret.

The operator provisions `k3dm-webhook-token-cloud-runner` separately for the bridge. It is read
from `K3DM_WEBHOOK_TOKEN_CLOUD_RUNNER` or the login Keychain service of the same name; it has no
`TOKEN_FILE` fallback and its value must never be pasted into a cloud session, repository, command
line, or log. The webhook grants it only the explicit e2e target names and provider-bound
`cluster-up@aws` / `cluster-down@aws` policies above; it is not an `operator` rank. The provider
binding ensures this credential cannot reach Hostinger, another provider, or `kill`.

The role now comes from *which credential authenticated*, not from the `X-K3DM-Role` header. A
header can only ever **narrow** a role; the credential sets the ceiling. Before this change the
header was self-asserted and an absent header meant `admin`, which is why a reader-scoped token
was a code change rather than a configuration step. This was audit finding **F4** (LOW, "revisit
if role-scoped tokens are added") in `docs/issues/2026-09-07-webhook-server-security-audit.md`;
adding the reader token is that revisit.

### Creating and rotating the reader token

Generate it on the machine, write it straight to the Keychain, and never let it reach a shell
argument, a log, or a file in the repo. It lives in the login Keychain as service
`k3dm-webhook-token-reader`, account `k3dm` — the same store and account as the admin token.
Write it from a real terminal: a `security add-generic-password -w` with no TTY stores an
*empty* value at exit 0, which would create a credential matching the empty string.

Rotation needs no restart. `_auth()` calls `_get_token()` and `_get_reader_token()` on every
request, so the Keychain is read per authentication and a new value takes effect immediately —
`bin/k3dm-webhook-setup --rotate` says as much for the admin token ("daemon picks up new token
on next request"). Nothing else holds a copy; the bridge reads the Keychain each tick.

Do **not** reuse `bin/k3dm-webhook-setup` for this token. It passes the value as a `-w` argv
argument, and it pushes the result to a GitHub Actions secret — neither is acceptable for a
credential whose whole purpose is that it never leaves this machine.

### Bootstrapping the bridge

Two make targets, in this order. `init-cloud-requests` is idempotent and creates the branch as
an orphan commit with git plumbing, so it never touches your worktree or `HEAD` and runs no
pre-commit hooks:

```bash
make init-cloud-requests     # seeds origin/cloud-requests (skips if it already exists)
make install-cloud-bridge    # renders the plist and bootstraps the LaunchAgent
```

`install-cloud-bridge` refuses to run until the reader token is in the Keychain and
`origin/cloud-requests` exists, because the bridge's `--force-with-lease` needs the remote ref to
be there already. It must be a `gui/` agent, not a `system/` daemon: the reader token lives in
your login Keychain, which a system daemon cannot read.

A healthy tick logs **nothing** — `process_tick` is silent on success and only writes
`[cloud-bridge] <error>`. Watch `~/Library/Logs/k3dm-cloud-bridge.log`. Because the clone and every
fetch go over SSH to `git@github.com`, a failure with a locked Keychain or an unavailable SSH
agent shows up as a git error, not as a webhook 401.

### Operator approval setup

After the hub promote, configure the relay and bridge:

1. `make deploy-worker` — deploys the updated Slack relay worker.
2. `make install-cloud-bridge` — re-renders the LaunchAgent plist and re-bootstraps the agent. The plist gains `K3DM_HERMES_APPROVAL_DRAIN_URL`. Note that `make restart-cloud-bridge` is not enough because it does not re-render the plist template.

The Keychain items used by the bridge (`k3dm-hermes-approval-drain-token` for draining decisions and `k3dm-slack-webhook` for posting cards) are the ones Hermes already uses.

### Revoking cloud access

One step. Bootout the bridge's launchd agent:

```bash
make uninstall-cloud-bridge
# equivalently: launchctl bootout gui/$(id -u)/com.k3d-manager.cloud-bridge
```

Requests already on the branch become inert — nothing reads them. The branch can stay; nothing
else needs touching, and the reader token does not need rotating unless you believe it leaked.

### Housekeeping

The branch grows one commit per request plus one per response. Reset it when it gets large:
delete the remote branch and recreate it empty with the three directories. Nothing depends on its
history, and the ledger only needs to contain ids that could still be replayed — but if you
truncate the ledger, any surviving `requests/` entry becomes eligible again, so clear `requests/`
in the same operation.

Artifact trees are pruned on write: when the bridge commits new artifacts it keeps the newest
`K3DM_CLOUD_ARTIFACT_KEEP` trees (default 50, ordered by request id) and drops the rest in the
same commit — no history rewrite.

### Bridge placement

The bridge runs against a **bare clone** at `~/.k3d-manager/cloud-bridge/repo.git`, not against
your working repo. It therefore has no working tree to check out into and cannot disturb
uncommitted work, and repo pre-commit hooks never run on its machine-generated commits. Commits
are built with git plumbing and pushed with `--force-with-lease`.

### Not a Hermes responsibility

This is its own launchd agent on purpose. Hermes' blast radius should not grow, and its plist
already carries template drift (`K3DM_HERMES_AUTO_KINE_GUARD`) that a second consumer would
complicate.
