# Webhook Server Architecture
<!-- covers: bin/k3dm-webhook scripts/lib/webhook/** -->


**Component:** `bin/k3dm-webhook` + `scripts/lib/webhook/`
**Status:** The entrypoint still owns provider resolution, request validation, job
coordination, Slack thread commands, diagnostics, failure analysis, alert-to-bug-draft intake, metrics, HTTP routing,
and server bootstrap. Extracted modules now cover configuration, rendering, subprocesses,
logging, job output, authentication, policy, Make target validation, AI-agent support,
documentation Q&A, lifecycle orchestration, status collection, smoke checks, redaction,
failure notes, cloud-session action definitions and approval state, the command ledger, notification
routes, untrusted-text fencing, bug-count routing, and Vault status probes.
**Related specs:** [`docs/plans/v1.13.0-webhook-modularization.md`](../plans/v1.13.0-webhook-modularization.md),
[`docs/plans/v1.34.0-slack-k3dm-make-command.md`](../plans/v1.34.0-slack-k3dm-make-command.md)

## Untrusted input

Log, pod, alert, and cluster text sent to AI analysis is fenced as untrusted data so its
contents are treated as evidence rather than instructions. Failure-analysis replies must
match the expected format; links and commands outside the read-only allow-list are withheld.
The reply is advice only, and nothing acts on the model's verdict.

This document describes the webhook server as it exists in the tree measured on 2026-12-08:
what has been extracted into the package, what still lives in the monolith, and the seams the
remaining phases may cut along. Function names are used for the monolith inventory so that
the inventory does not depend on source layout.

---

## What it is

`bin/k3dm-webhook` is a single-process Python HTTP server (stdlib
`http.server.ThreadingHTTPServer`, no framework) bound to `127.0.0.1:7443`. It runs under
launchd (`scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl`) and is fronted by the
Cloudflare `k3dm-slack-relay` Worker, which verifies Slack requests and proxies them here
(see [`docs/architecture/cloudflare-slack-relay.md`](cloudflare-slack-relay.md)).

It is the execution backend for Slack slash commands and thread commands: cluster lifecycle,
diagnostics, failure analysis, CVE remediation, the multi-agent `/ask` `/claude` `/gemini`
`/codex` handlers, and `/k3dm`, which runs an allowlisted Makefile target. The Makefile is
the operator interface exposed by the webhook rather than each operation growing its own
route.

> **Operational note:** launchd runs whatever `bin/k3dm-webhook` was on disk when it last
> started; it does not auto-reload after a `git pull`/merge. Run `make restart-webhook` after
> any change. See [`docs/howto/slack-slash-commands.md`](../howto/slack-slash-commands.md).

---

## Module layout after the current extraction

The entrypoint remains the process host and imports the package from `scripts/lib/`:

```python
# bin/k3dm-webhook:22
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts" / "lib"))
from webhook.config import (...)
from webhook.render import (...)
from webhook.proc import _spawn_capture_text
from webhook.log import get_logger
from webhook.job_output import read_job_output
from webhook.agent import (...)
from webhook.untrusted import fence, filter_suggestion, validate_failure_reply
from webhook import ask_docs
from webhook import commands
from webhook import notify_routes
from webhook.lifecycle import (...)
from webhook.status import (...)
import webhook.status as _status
from webhook.smoke import (...)
from webhook.auth import (...)
from webhook.make_targets import (...)
from webhook.policy import (...)
import webhook.policy as _policy
```

Line counts below are generated from the code. Responsibilities
follow each module's docstring and its functions; dependencies list only intra-package
imports.

<!-- generated:webhook-modules -->
| Module | Lines | Responsibility | Intra-package imports |
|--------|------:|----------------|-----------------------|
| `webhook/agent.py` | 1380 | AI agent invocation and question policy for k3dm-webhook. | `auth`, `bug_count`, `codex_egress`, `commands`, `config`, `log`, `policy`, `proc`, `redact`, `render`, `status`, `untrusted` |
| `webhook/alert_intake.py` | 221 | Alert-to-bug-draft intake for the analyze job. | - |
| `webhook/ask_docs.py` | 350 | Read-only Slack Q&A over a bounded, redacted documentation corpus. | `agent`, `bug_count`, `redact` |
| `webhook/audit_vocab.py` | 67 | Fixed vocabularies for audit lines: free text never reaches the audit file. | - |
| `webhook/auth.py` | 160 | Authentication helpers for k3dm-webhook. | `config`, `log`, `proc` |
| `webhook/bug_count.py` | 641 | Deterministic routing and formatting for bug-count questions. | `ask_docs`, `log`, `proc` |
| `webhook/cloud_actions.py` | 59 | Shared cloud-session action definitions. | - |
| `webhook/cloud_approval.py` | 216 | Pure state and Slack-card helpers for cloud request approval. | - |
| `webhook/codex_egress.py` | 270 | Per-job CONNECT proxy for sandboxed Codex runs. | `log` |
| `webhook/commands.py` | 182 | Status transitions and the privacy-preserving webhook command ledger. | `config`, `log` |
| `webhook/config.py` | 71 | Configuration constants and filesystem-path helpers for k3dm-webhook. | - |
| `webhook/console_only.py` | 163 | Slack lifecycle policy: which clusters Slack may bring up or tear down, and what it says otherwise. | - |
| `webhook/failure_notes.py` | 33 | Create small, redacted prior-art notes for failed local jobs. | `redact` |
| `webhook/job_output.py` | 56 | Read bounded, redacted output from webhook job directories. | `redact` |
| `webhook/lifecycle.py` | 665 | Long-running cluster orchestration for k3dm-webhook. | `commands`, `config`, `console_only`, `failure_notes`, `log`, `notify_routes`, `proc`, `redact` |
| `webhook/log.py` | 35 | Small, redaction-safe logging facade for the webhook processes. | - |
| `webhook/make_targets.py` | 127 | Allowlisted Makefile targets reachable from the Slack ``/k3dm`` command. | - |
| `webhook/notify_routes.py` | 75 | Parse and load the operator's Slack notification route allowlist. | `auth`, `cloud_actions` |
| `webhook/policy.py` | 285 | Authorization, audit, and request-rate policy for k3dm-webhook. | `audit_vocab`, `config`, `log`, `make_targets` |
| `webhook/proc.py` | 139 | Fork-safe subprocess primitive for k3dm-webhook. | - |
| `webhook/promote_watch.py` | 83 | Private durable state for cloud promote requests. | - |
| `webhook/redact.py` | 132 | Scrub credential-shaped values from untrusted command output. | - |
| `webhook/render.py` | 161 | Slack response/rendering helpers for k3dm-webhook. | `config`, `log`, `redact` |
| `webhook/smoke.py` | 760 | Browser-emulating SSO and service smoke client for k3dm-webhook. | `log`, `proc` |
| `webhook/status.py` | 568 | Read-only cluster status collection and Slack formatting for k3dm-webhook. | `agent`, `commands`, `config`, `proc`, `redact`, `render`, `untrusted`, `vault_status` |
| `webhook/untrusted.py` | 96 | Fencing and conservative filtering for model-visible untrusted diagnostics. | - |
| `webhook/vault_status.py` | 203 | Bounded, read-only Vault health probes for the cloud diagnostics job. | - |
<!-- /generated:webhook-modules -->

### Dependency direction

The diagram below omits `bug_count`, `cloud_approval`, `commands`, `notify_routes`, `untrusted`, and `vault_status`; the module table lists their imports.

```mermaid
flowchart LR
    ENTRY["bin/k3dm-webhook<br/><i>entrypoint</i>"]
    CONFIG["config<br/><i>leaf</i>"]
    RENDER["render"]
    PROC["proc<br/><i>leaf</i>"]
    LOG["log<br/><i>leaf</i>"]
    JOB["job_output"]
    AGENT["agent"]
    ASK["ask_docs"]
    LIFE["lifecycle"]
    STATUS["status"]
    SMOKE["smoke"]
    AUTH["auth"]
    MAKE["make_targets<br/><i>leaf</i>"]
    POLICY["policy"]
    REDACT["redact<br/><i>leaf</i>"]
    FAILURE["failure_notes"]
    CLOUD["cloud_actions<br/><i>leaf</i>"]

    RENDER --> CONFIG
    RENDER --> REDACT
    AUTH --> CONFIG
    AUTH --> LOG
    AUTH --> PROC
    JOB --> REDACT
    AGENT --> CONFIG
    AGENT --> POLICY
    AGENT --> PROC
    AGENT --> RENDER
    ASK --> REDACT
    LIFE --> CONFIG
    LIFE --> FAILURE
    LIFE --> LOG
    LIFE --> PROC
    LIFE --> RENDER
    STATUS --> AGENT
    STATUS --> CONFIG
    STATUS --> PROC
    STATUS --> REDACT
    STATUS --> RENDER
    SMOKE --> PROC
    POLICY --> CONFIG
    POLICY --> MAKE
    FAILURE --> REDACT

    ENTRY -.-> CONFIG
    ENTRY -.-> RENDER
    ENTRY -.-> PROC
    ENTRY -.-> LOG
    ENTRY -.-> JOB
    ENTRY -.-> AGENT
    ENTRY -.-> ASK
    ENTRY -.-> LIFE
    ENTRY -.-> STATUS
    ENTRY -.-> SMOKE
    ENTRY -.-> AUTH
    ENTRY -.-> MAKE
    ENTRY -.-> POLICY
```

The entrypoint injects runtime hooks into lifecycle, status, smoke, policy, and agent code;
those modules do not import the entrypoint. The package contains both pure leaves and
behavioral helpers, while HTTP routing and server bootstrap remain in the entrypoint.

### API route table

The dispatcher declares exactly these keys in `_POST_ROUTES` and `_GET_ROUTES` inside
`bin/k3dm-webhook`. Each entry carries a handler, a minimum role, and an action name.
`/api/v1/cluster` resolves its effective role by action; `/api/v1/make` resolves it from
the selected `MAKE_TARGETS` entry. The effective requirement is the strictest table floor
and dynamic policy. `/slack/events` has its own full-body signature-verification flow and is
outside these route tables.

<!-- generated:webhook-routes -->
| Method | Route key | Minimum role |
|--------|-----------|--------------|
| POST | `/api/v1/analyze` | operator |
| POST | `/api/v1/argocd-upgrade` | admin |
| POST | `/api/v1/ask` | reader |
| POST | `/api/v1/ask-docs` | reader |
| POST | `/api/v1/cleanup-stale-sandbox` | admin |
| POST | `/api/v1/cluster` | reader; _action_policy resolves per action: up/down=admin, kill=operator |
| POST | `/api/v1/cluster-refresh` | operator |
| POST | `/api/v1/cluster-resume` | admin |
| POST | `/api/v1/cluster-status` | reader |
| POST | `/api/v1/cve-remediate` | operator |
| POST | `/api/v1/diagnostics` | reader |
| POST | `/api/v1/hostinger-status` | reader |
| POST | `/api/v1/make` | reader; _action_policy resolves from MAKE_TARGETS[target]['min_role'] |
| POST | `/api/v1/papercut` | admin |
| POST | `/api/v1/slack-refusal` | reader |
| GET | `/api/v1/health` | reader |
| GET | `/api/v1/status/` | reader |
| GET | `/api/v1/test-runs/latest` | reader |
<!-- /generated:webhook-routes -->

---

## What still lives in the monolith

<!-- generated:webhook-monolith-size -->
`bin/k3dm-webhook` is 3673 lines.
<!-- /generated:webhook-monolith-size -->

The extracted package owns the concerns described above; the entrypoint still contains these definitions:

| Area | Functions/classes still defined in `bin/k3dm-webhook` |
|------|--------------------------------------------------------|
| Provider and access-layer resolution | `_normalize_provider`, `_context_reachable`, `_resolve_live_provider`, `_resolve_provider`, `_provider_context`, `_acg_stack_probe` |
| Request and diagnostics validation | `_request_source_command`, `_content_length`, `_resolve_diagnostics_context`, `_validate_namespace`, `_validate_resource_name`, `_cve_cooldown_key`, `_cve_cooldown_file`, `_cve_cooldown_active`, `_cve_touch_cooldown`, `_active_cve_scan_job`, `_create_cve_scan_job`, `_validate_diagnostics_request` |
| Provider metadata and stale cleanup | `_current_label`, `_cluster_name`, `_patch_label`, `_run_stale_sandbox_cleanup`, `_record_acg_state` |
| Jobs and thread coordination | `_posix_spawn_job`, `_read_job_tail`, `_running_cluster_job`, `_find_job_by_thread_ts`, `_thread_ts_for_job`, `_parse_thread_diagnose`, `_run_upgrade_thread_job`, `_handle_thread_command`, `_clear_stale_jobs` |
| Screenshot, redaction, and notification glue | `_archive_acg_screenshot`, `_redact_skip_reason`, `_register_secret`, `_redact_secrets`, `_notify_job` |
| Failure analysis and diagnostics | `_analyze_stall`, `_collect_cluster_state`, `_analyze_failure`, `_init_k8s_ctx`, `_run_post_provision_check` |
| Metrics | `_push_metrics`, `_publish_test_metrics` |
| Command handlers | `_run_analyze`, `_run_ask_docs` |
| HTTP server | `_Handler` |

The monolith also contains the `__main__` server bootstrap. The package modules own the
functions that moved there; they are not repeated in this inventory. There is no `server.py`
or `routes.py` in the current package, so the remaining HTTP and dispatch seams are still
entrypoint-internal.

---

## Request flow (current)

```mermaid
flowchart TD
    SLACK["Slack"]
    CF["Cloudflare Worker<br/>k3dm-slack-relay<br/><i>verify signature, stamp role/actor/source command</i>"]
    HANDLER["127.0.0.1:7443 — _Handler.do_POST<br/><code>bin/k3dm-webhook</code>"]
    AUTH["bearer auth + Slack signature<br/><code>webhook.auth</code>"]
    RATE["rate limit per bucket<br/><code>_rate_limited</code>"]
    ROLE["resolve effective role<br/><code>_request_role / _effective_make_role</code>"]
    POLICY["role policy + JSONL audit<br/><code>_action_policy / _audit_remote_action</code>"]
    ROUTE["route by path, validate body<br/><code>monolith</code>"]
    MAKEP["<b>/api/v1/make</b>: allowlist parse<br/><code>webhook.make_targets.parse_make_request</code>"]
    ACK["ack Slack, spawn background job<br/><code>_posix_spawn_job</code>"]
    JOBDIR["job directory<br/><code>webhook.config._safe_job_dir</code>"]
    CMD["command handler<br/><code>monolith + extracted modules</code>"]
    RESULT["result to Slack<br/><code>webhook.render</code>"]

    SLACK --> CF --> HANDLER --> AUTH --> RATE --> ROLE --> POLICY --> ROUTE
    POLICY -->|"role denied"| DENY["403 + audit record"]
    ROUTE --> MAKEP
    ROUTE --> CMD
    MAKEP -->|"invalid target/arg"| BAD["400, nothing runs"]
    MAKEP --> ACK
    ACK --> JOBDIR --> CMD
    CMD --> RESULT --> SLACK
```

Auth, Slack I/O, policy, and the `/k3dm` allowlist sit at the package boundary; routing,
job coordination, and some command handling remain monolith-internal.

---

## The Makefile as the operator interface

The capability contract lives in `scripts/lib/webhook/make_targets.py` and is exposed through
`/api/v1/make` and `/k3dm help`. A new allowlisted capability is a `MAKE_TARGETS` entry plus
the corresponding Makefile target; the route and target-role check are already shared.

The targets with `confirm: True` are:

<!-- generated:webhook-confirm-targets -->
| Target | Minimum role |
|--------|--------------|
| `e2e-runner-unlock` | `admin` |
| `e2e-sandbox-provision` | `admin` |
| `fix-delete-pod` | `admin` |
| `fix-force-sync` | `admin` |
<!-- /generated:webhook-confirm-targets -->

Every relayed slash command is capped at the Slack caller's mapped role. The relay's stamped
role cannot elevate the caller: `_effective_make_role` applies the caller mapping before the
selected target's role floor, and the corresponding thread-command and route policies remain
in force. The unranked `cloud-runner` role is capability-bound to `e2e-remote`, `e2e`, `e2e-sandbox`,
and provider-bound cluster lifecycle actions; it is not a general lower tier.

Validated arguments reach Make as an argv list, not an interpolated shell command. The
authoritative target list is `MAKE_TARGETS`; `/k3dm help` renders the role-filtered list.

---

## Slack threading, cloud-runner, and job concurrency

Top-level jobs, cleanup, status, diagnostics, and agent replies preserve the source Slack
thread and channel when one is supplied. The renderer records thread timestamps in the job
directory, fetches bounded thread context for agent questions, and falls back to the
response URL when a bot thread cannot be used. A job that has a channel but no thread starts
one: its first update is a bot post to the channel, and the returned `ts` becomes the job's
`thread_ts`. Relayed slash commands are still subject to
the mapped caller role, including commands stamped by the Worker.

The `cloud-runner` credential is a capability set for remote and sandbox e2e (`e2e-remote`, `e2e`,
`e2e-sandbox`) and the AWS-bound cluster lifecycle actions, rather than a ranked role. The surrounding request, credential, and
allowlist boundary is documented in [`docs/architecture/cloud-bridge.md`](cloud-bridge.md).

Conflicting operations are prevented by `_JOB_OVERLAP_LOCK` and `_MAKE_JOB_LOCK`. A `cloud-runner`
request for `e2e-sandbox` is answered with an immediate HTTP 409 if a cluster lifecycle job
(`up`, `down`, `resume`) is active. Conversely, cluster lifecycle requests receive an immediate
HTTP 409 if a Tier 2 job is active or if the sandbox lock directory exists. Furthermore, concurrent
`/k3dm` make requests receive an immediate HTTP 409 while another make job holds `_MAKE_JOB_LOCK`.

---

## Testing & operational surfaces

Focused webhook test files present in the requested inventory are:

- `scripts/tests/bin/makefile_webhook_slack.bats`
- `scripts/tests/bin/smoke_test_webhook.bats`
- `scripts/tests/bin/test_webhook_ai_fallback.py`
- `scripts/tests/bin/test_webhook_ask_claude_argv.py`
- `scripts/tests/bin/test_webhook_ask_delivery.py`
- `scripts/tests/bin/test_webhook_ask_docs_thread.py`
- `scripts/tests/bin/test_webhook_cluster_status_thread.py`
- `scripts/tests/bin/test_webhook_live_provider.py`
- `scripts/tests/bin/test_webhook_log.py`
- `scripts/tests/bin/test_webhook_pushgateway_provider.py`
- `scripts/tests/bin/test_webhook_stale_cleanup.py`
- `scripts/tests/bin/test_webhook_thread_dispatch.py`
- `scripts/tests/bin/webhook_agent.py`
- `scripts/tests/bin/webhook_lifecycle.py`
- `scripts/tests/bin/webhook_make_targets.py`
- `scripts/tests/bin/webhook_policy.py`
- `scripts/tests/bin/webhook_redaction.py`
- `scripts/tests/bin/webhook_request_hardening.py`
- `scripts/tests/bin/webhook_status.py`
- `scripts/tests/lib/webhook.bats`
- `scripts/tests/lib/webhook_hub_eso.bats`

The smoke gate is `bin/smoke-test-webhook`; it boots an isolated instance and checks
`/api/v1/health`. It must override `K3DM_JOB_DIR` and `K3DM_RUN_DIR` so it does not touch
live job directories. launchd uses `com.k3d-manager.webhook.plist.tmpl`; token rotation uses
`com.k3d-manager.webhook-token-rotate.plist.tmpl` and `bin/rotate-webhook-token`.

---

## Roadmap (remaining phases)

The phase table now reflects the files in the tree:

| Phase | Planned modules | Status | Evidence |
|-------|-----------------|--------|----------|
| **1** — thin entrypoint + config/auth/render split | `config.py`, `render.py`, `proc.py`, `auth.py` | **done** | all four are present |
| *(unplanned)* `/k3dm` allowlist | `make_targets.py` | **done** | present and used by `/api/v1/make` |
| **2** — command registry + dispatch split | `commands.py`, `dispatch.py` | **not started** | `dispatch.py` does not exist; `commands.py` exists but is the job status/command ledger, not the planned registry |
| **3** — jobs/state management split | `jobs.py` | **not started** | file does not exist |
| **4** — diagnostics/failure analysis split | `diagnostics.py` | **not started** | file does not exist |
| **5** — evaluate `lib-foundation` extraction candidates | — | **not started** | gated on phases 2–4 |

There is no `server.py` or `routes.py`; the entrypoint remains both process host and router.
The current extraction has expanded beyond the original Phase 1 set, but the remaining
behavioral splits are still pending.

### The measurement that matters

Historical rows remain useful context; the current row is the measured 2026-12-08 value:

| Point | `bin/k3dm-webhook` |
|-------|--------------------:|
| before Phase 1 (`28f38058~1`) | 3,142 lines |
| after Phase 1 (`28f38058`, 2026-07-05) | 2,953 lines |
| today (2026-12-08) | **3,476 lines** |

The entrypoint is smaller than before Phase 1 because lifecycle, status,
agent, smoke, and supporting concerns moved into package modules, but it has grown since 2026-10-09 as new routes and handlers landed. Future progress should
be checked against both the entrypoint count and the module table above.

### What the pattern actually is now

The extractions include pure leaves such as `make_targets.py`, `proc.py`, `redact.py`, and
`config.py`, plus behavioral helpers for lifecycle, status, AI-agent, smoke, and policy work.
The package boundary is therefore real, but HTTP routing and server bootstrap remain in the
entrypoint. If phases 2–4 are picked up, the low-risk path is still to lift each area's
tables and validation before moving tightly coupled handlers.

No change to the external Slack/Worker contract is planned across any phase.
