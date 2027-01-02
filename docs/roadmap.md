# k3d-manager Roadmap

> Canonical roadmap. Supersedes `docs/plans/archive/roadmap-v1.md` (archived) and the
> version numbering in the `project_roadmap` memory, whose `v1.0–v1.4` labels were an early
> vision plan that the actual release cadence outran by ~10 minor versions.
>
> **Release ledger:** `docs/releases.md` holds the full per-version history. This file holds
> the vision, the current milestone scope, and forward themes — not a per-release changelog.

> **How we plan (operator, 2026-11-08).** Work is picked weekly, Sunday afternoon (`/sprint-plan`), 1–3 items from
> `docs/ideas.md` and the bug queue. Only the open release and the next one have committed version numbers. Version
> numbers further down this file are an ordering and a theme, not a commitment: they are reassigned when the work is
> picked. v2.0.0 (retire shopping-cart, only if the app needs the room: 2026-11-08) and v3.0.0 (multi-agent product team) stay as milestones.

---

## Vision — kops-for-k3s

k3d-manager owns **k3s/k3d clusters end-to-end**: lightweight Kubernetes at zero managed-service
cost, with an opinionated plugin stack (Vault, ESO, Istio, ArgoCD, observability) that runs
identically on a laptop, on ACG/cloud ephemeral EC2, on a permanent Hostinger VPS, and (planned) on a home-lab Mac Mini.

**Explicitly out of scope:** EKS / GKE / AKS. Those have dedicated tooling; k3d-manager's lane is
the self-managed k3s tier those products don't serve.

---

## Where we actually are

The project ships fast, small releases (see `docs/releases.md`). Condensed arc:

| Band | Theme delivered |
|------|-----------------|
| **v0.6–v0.9** | Core dispatcher, lib-foundation extraction, agent-rigor, vCluster, ACG sandbox plugin |
| **v1.0.x** | `k3s-aws` multi-node + CloudFormation, full-stack `make up`, ACG credential automation |
| **v1.1–v1.3** | Unified ACG (AWS + GCP), lib-acg extraction, GHCR hardening, Copilot CLI plugin |
| **v1.4.x** | Identity/SSO (Keycloak), Istio ingress, imagePullSecrets, ESO saturation fixes, tunnels |
| **v1.5.x** | **OCI Always Free ARM64 provider**, observability stack (Prometheus/Grafana/Trivy/Alertmanager), OCI object-storage backup |
| **v1.6.x** | k3dm-webhook server, Slack thread commands, AI failure analysis, CVE-scan CronJob |
| **v1.7–v1.8** | **`k3s-hostinger` permanent VPS provider**, ESO on app clusters via ApplicationSet, lib-acg absorbed into lib-foundation |
| **v1.10–v1.11** | **Provider-agnostic app-cluster Vault auth** (kube-context keyed), hub-Vault profile seam, in-cluster auto-unseal, assisted-failover watchdog |
| **v1.12** | App-image CVE auto-update pipeline (Image Updater + Trivy-gated promotion), remote operator access over Slack with RBAC + audit trail |
| **v1.13** | Webhook modularization Phase 1 (`scripts/lib/webhook/`), isolated smoke gate |
| **v1.14** | Observability fidelity/persistence + ACG lifecycle robustness + Vault per-context auth mount Phase 1 (21 bug specs; reactive hardening sprint) |
| **v1.15–v1.23** | Ongoing hardening + feature releases — see `docs/releases.md` for the per-version ledger |
| **v1.24.1** | Cluster status output contract: concise/JSON `make status`, `SERVICE=` focus, Slack emoji summary, CVE-dashboard polish |
| **v1.25.0** | Tier 1 vCluster E2E verification harness + lifecycle dry-run standardization (`DRY_RUN`, sandbox+hub deregister on `make down`) |
| **v1.26.0** | Count-agnostic k3s-aws fleet node lifecycle + E2E promotion gate (durable artifacts, Grafana/alerts) + safe reclamation of dead sandbox registrations |
| **v1.27.0** | Image signing + attestation (cosign sign/attest, three-latch BUILD/PROMOTE/ADMIT via Kyverno, Audit→Enforce) + adaptive checkout load testing |
| **v1.28.0** | Parallel multi-cloud provisioning (Phase 1–3b) + public-endpoint probe (Hermes Phase-1 first deliverable); zero-downtime rollouts deferred (hardware-gated) |
| **v1.29–v1.34** | Hermes: read-only monitoring, then guarded repairs, credential watch, monthly security digest, Slack approvals and scheduled autonomy; self-healing Vault seeders; Kine circuit breaker |
| **v1.35–v1.39** | CI visibility, Tier 2 E2E, webhook modularization, gates that prove what they claim, a cloud agent's read-only window on the cluster, dedup with prior-art memory |
| **v1.40–v1.42** | Slack `/ask-docs`, cloud agent drives the disposable sandbox, rebuild-durable logs and caches, Slack hardening |
| **v1.43.0–v1.43.2** | Hub data export, verified restore drill, hub recovery and dashboard truthfulness fixes |
| **v1.43.3–v1.43.8** | Bug Tracking and Agent Dispatch dashboards: live-verification evidence, release planning, per-agent dispatch data, release duration, plan waves, weekly hub snapshots, status-channel Slack routing |
| **v1.43.9** | Diagnostics and visibility: `make webhook-doctor`, webhook at interactive priority, operator-approved OrbStack upgrade command |
| **v1.43.12–v1.43.13** | M5 hub: `make hub-new` and `make hub-cutover`, machine setup and checks for the hub and workers |
| **v1.43.14–v1.43.15** | Agent gates and machine safety; hub runs only promoted code (`make hub-promote` / `hub-rollback`, `deploy/hub`) |
| **v1.44.0–v1.44.2** | Dev hub vCluster and faster feedback (`make hub-deploy REF=`); two bug-fix releases, the second for Vault-sealed handling |
| **v1.45.0–v1.45.1** | Remote promote from a cloud session or Slack, browser SSH console behind Cloudflare Access, age-encrypted password bundle; security and DR bug fixes |
| **v1.46.0** | Cloud-request safety: Approve/Deny cards for cloud-runner requests, offline operator acceptance runner, hub reliability |
| **v1.47.0** | Cloud-bridge Tier 2 (`make-e2e-sandbox` behind an Approve card) and multi-agent dispatch (agy as worker or blind reviewer) |
| **v1.48.0** | Diagnostics and operator queue: `test-run-diagnostics`, webhook job ledger, `bin/k3dm-waiting`, commit-email allowlist guard |

---

## Current milestone — v1.49.0 (in progress)

In progress on branch `k3d-manager-v1.49.0`; the latest shipped release is v1.48.0. Five plans, scope in
[Candidate milestone — v1.49.0](#candidate-milestone--v1490):

1. Cloud-bridge Vault health (`vault-status`): LIVE-VERIFIED.
2. Feature flags first slice: children A to D landed (C and D on 2026-12-07; see the plan files).
3. Dispatch prior-art usage: children A0a, A0b, A0b1, A0c LIVE-VERIFIED; D1a and D1 landed; D2 carries to v1.50.0.
4. Host control-plane lifecycle: child A (read-only host status) landed and its probe-timeout fix LIVE-VERIFIED.
5. Platform component inventory: child A, its host-rows fix and A2 (scheduled push) LIVE-VERIFIED; A3 (dashboard) is a draft.

Also in the release: the `/ask` sandbox fixes, the Neon default for webhook analysis, skill usage metrics and the
CVE promoter cosign gate. Next: v1.50.0 (Kubernetes break-fix, at its cap).

---

## Queued milestones (scoped)

Renumbered 2026-11-07 (operator): each feature release is now its own minor; patches are bug-fix only.

| Old | New |
|---|---|
| v1.43.16 | v1.44.0 |
| v1.43.17 | v1.45.0 |
| v1.44.0 | v1.46.0 |
| v1.44.1 | v1.47.0 |
| v1.44.2 | v1.48.0 |
| v1.44.3 | v1.49.0 |
| v1.45.0 | v1.50.0 |
| v1.45.1 | v1.51.0 |
| v1.45.2 | v1.52.0 |
| v1.45.3 | v1.53.0 |
| v1.45.4 | v1.54.0 |
| v1.46.0 | v1.55.0 |
| v1.46.1 | v1.56.0 |
| v1.47.0 | v1.57.0 |
| v1.48.0 | v1.58.0 |
| v1.48.1 | v1.59.0 |
| v1.49.0 | v1.60.0 |
| v1.50.0 | v1.61.0 |
| v1.50.1 | v1.61.1 (bug-fix-only patch of the renamed v1.61.0) |
| v1.51.0 | v1.62.0 |

Candidate sections for releases already tagged (v1.42.0 through v1.43.7) have shipped; they stay
below as the record of each release's scope. `docs/releases.md` is the ledger.

Queued with committed version numbers: v1.50.0 (at its five-plan cap), then the later milestones below.
v1.43.9 through v1.48.0 have shipped; v1.49.0 is in progress. Unversioned work stays under Forward themes until it gets a scope doc.

### Candidate milestone — v1.42.0: k3d-manager Dot

Turn Hermes into a focused, always-on project agent that keeps operational work moving while
preserving human control. The first slice is deliberately narrow: once per day, launch the
offline `k3dm-test` suite and Tier 1 vCluster E2E independently; retain separate result,
freshness, and triage channels; investigate failures; and pause for approval before any repair
or bug-writing mutation. The two runs must never depend on each other or mask each other's
status. Accurate duration and resumable run state are part of the foundation.

Scope: [`v1.42.0-daily-offline-and-e2e-verification.md`](plans/v1.42.0-daily-offline-and-e2e-verification.md).
Tier 2 ACG/Stripe remains opt-in and is not made an unattended daily job.

Also in v1.42.0 — **Hermes alert-driven triage.** Hermes reads firing alerts from Alertmanager (read-only, through the apiserver proxy), runs a per-alert read-only
evidence recipe, links prior art, posts one Slack thread per alert, and either proposes an allowlisted repair through
the existing approval path or drafts a bug doc in its own worktree. Alerts go to a dedicated `#k3dm-alerts` channel:
`critical` and `warning` get a thread each, `info` a daily digest. No automatic code changes, PRs or silences. v1.42.0 is then at its five-plan cap;
the R10 repair (delete a failed Job superseded by a newer CronJob spec) overflows to **v1.43.0**.

Scope: [`v1.42.0-hermes-alert-driven-triage.md`](plans/v1.42.0-hermes-alert-driven-triage.md).

### Candidate milestone — v1.43.0

**Bug priority tracking.** Every bug doc gets a `**Priority:** P0`–`P3` field, which records
urgency and is separate from Severity. The vector store keeps priority and open/closed state as
non-embedded metadata, so `/ask-docs` and `find-similar-docs` label bug sources (for example
`[P1 · open]`). A `k3dm_bug_docs{priority,state}` gauge feeds a new Grafana "Bugs" dashboard (open
P0/P1, untriaged, open by priority over time), and a pre-commit check rejects new bug docs that
have no Priority. Once it lands, Claude backfills priorities on the open bugs.

Scope: [`v1.43.0-bug-priority-tracking.md`](plans/v1.43.0-bug-priority-tracking.md). Also queued
for v1.43.0: [`v1.43.0-hub-data-export-schedule.md`](plans/v1.43.0-hub-data-export-schedule.md)
(daily unattended export, 5-day retention; P1 2026-10-10, took the slot of the e2e failure-artifacts
spec, now v1.58.0),
[`v1.43.0-hub-dr-drill.md`](plans/v1.43.0-hub-dr-drill.md),
[`v1.43.0-worktree-isolated-codex-dispatch.md`](plans/v1.43.0-worktree-isolated-codex-dispatch.md)
(dispatched first: Codex work stays sequential until each spec can run in its own git worktree), and the
R10 overflow from v1.42.0, [`v1.43.0-hermes-r10-delete-superseded-failed-job.md`](plans/v1.43.0-hermes-r10-delete-superseded-failed-job.md)
(an approval-gated deletion of a failed Job whose CronJob spec has since changed, in `identity`/`monitoring`/`cicd` only).
v1.43.0 is at its five-plan cap and closed; all five plans are DONE.

### Candidate milestone — v1.43.1

**One-command hub restore and DR clean-room checks** (P1, split from v1.43.0 on 2026-10-10 so
v1.43.0 stops growing). `make hub-recover-all` rebuilds the hub, restores the data and proves it
(typed approval, resumable checkpoints that never repeat a destructive step, export compatibility,
Vault key versions and identity digests, auditable report), sharing one restore and verify engine
with the drill. The drill gains a Keychain credential allowlist (audit, then enforce) and a guard
that every destructive call targets the drill cluster. Scope:
[`v1.43.1-hub-data-recover.md`](plans/v1.43.1-hub-data-recover.md),
[`v1.43.1-dr-clean-room-checks.md`](plans/v1.43.1-dr-clean-room-checks.md). v1.43.1 is at 2 of 5
plans. Full-hub recovery on the M2 moves into the v1.57.0 candidate-hub engine.

### Candidate milestone — v1.43.2

**Bug-fix-only release, worked by parallel agents** (operator, 2026-10-10). Branch
`k3d-manager-v1.43.2`, cut from `main` after v1.43.1 merges. Each fix runs in its own dispatcher
worktree, and `land` merges them one at a time behind its lock. A batch never puts two fixes on the
same file.

- **Batch 1:** three agents in parallel, code and stubbed tests only.
  - [`offline-suite-count-floor-stale-and-partial-runs`](bugs/2026-10-10-offline-suite-count-floor-stale-and-partial-runs.md):
    `Makefile`, `bin/k3dm-test-metrics`, `rules-acg/k3dm-tests.yaml`.
  - [`e2e-stale-alert-fires-for-an-idle-runner`](bugs/2026-10-11-e2e-stale-alert-fires-for-an-idle-runner.md):
    `prometheusrule.yaml` (`E2EVerificationStale` only), `e2e_observability.bats`.
  - [`hermes-kine-sensor-misses-dead-compaction`](bugs/2026-10-11-hermes-kine-sensor-misses-dead-compaction.md)
    (operator, 2026-10-11, **P2, dispatch first**): `bin/k3dm-hermes`, `scripts/lib/hermes/sensors.py`,
    `prometheusrule.yaml` (new `HubKineCompactionStalled`), `test_hermes.py`,
    `hermes_alert_rules.bats`, plus the operator's end-to-end regression test
    (`test_kine_compaction_stalled.py`: a stale timestamp with a healthy API and no slow queries
    fires the rule in promtool, routes to `platform-warning` and reaches the fake receiver). It lands after the e2e-stale fix because both edit
    `prometheusrule.yaml`.
  - [`hermes-kine-evidence-not-human-readable`](bugs/2026-10-11-hermes-kine-evidence-not-human-readable.md)
    (operator, 2026-10-11, P3): `scripts/lib/hermes/sensors.py` `kine` evidence only. Stall age
    first, `1.9 GiB` / `8d 9h`, so the finding survives table truncation and stops minting a
    `hermes_sensor_status` series every poll. Dispatched after the kine stall fix landed.
  - [`bug-dashboard-cannot-list-open-bugs`](bugs/2026-10-11-bug-dashboard-cannot-list-open-bugs.md)
    (operator, 2026-10-11): `bin/k3dm-vectordb-metrics`, `grafana-dashboard-bugs.yaml` and their
    tests. An "Open bugs" table under "All open bugs": Priority, Bug (title, linked), Filed, Open for.
  - [`dispatch-dashboard-landing-success-no-data`](bugs/2026-10-11-dispatch-dashboard-landing-success-no-data.md)
    (operator, 2026-10-11): `grafana-dashboard-agent-dispatch.yaml` (panel 2 only),
    `agent_dispatch_dashboard.bats`. The numerator needs `sum()` like the denominator.
  - [`checkout-loadtest-dashboard-deployed-to-hub`](bugs/2026-10-11-checkout-loadtest-dashboard-deployed-to-hub.md)
    (operator, 2026-10-11): `grafana-dashboards-acg.yaml` (in-cluster exclude),
    `grafana_dashboard_appsets.bats`, `docs/guides/grafana-dashboards.md`.
- **Batch 2:** one agent, after v1.43.1 lands, because both edit `bin/dr-drill`.
  - [`dr-drill-keep-deletes-kubeconfig`](bugs/2026-10-10-dr-drill-keep-deletes-kubeconfig.md)
  - [`dr-drill-set-u-wrappers`](bugs/2026-10-10-dr-drill-set-u-wrappers.md)
- **Not dispatched:**
  - the hub-recovery node map is deferred (superseded by `hub_data_recover`);
  - the e2e payments assertion needs only the operator's live Tier 1 rerun;
  - hub CPU overcommit (August) and data-layer `RespectIgnoreDifferences` (June) need re-triage
    against today's hub first.
- **Added at the 2026-10-15 triage** (operator-approved). Only bugs that make the release tests give
  false results:
  - [`test-all-hub-data-prune-aging-fixtures`](bugs/2026-10-15-test-all-hub-data-prune-aging-fixtures.md)
    (P2, **fix first**): `hub_data.bats` test 5 uses fixed October dates against the real clock and
    5-day retention, so it has failed since about 2026-10-13. `make test` and `land --test` cannot
    pass until the test's clock is fixed.
  - [`make-test-acg-optional-context-failure`](bugs/2026-10-14-make-test-acg-optional-context-failure.md)
    (P2): probably the same test 5 failure. Rerun `make test` after the fix above and close it as a
    duplicate if it passes.
  - [`smoke-obsolete-app-prefix-fallback-m4`](bugs/2026-10-13-smoke-obsolete-app-prefix-fallback-m4.md)
    (P2): `make smoke` looks for `ubuntu-k3s-` apps and falls back to the hub, so the release gate
    fails 0/9.
- **Hub kine:** compaction resumed by itself on 2026-10-12 (288/day since). The planned hub rebuild
  is no longer needed. `hub-recover-all-rebuild` still lands, because the target itself is broken.

### Candidate milestone — v1.43.3

**Bug-fix-only patch release for the fixes that live in other repos** (operator, 2026-10-12: moved
out of v1.43.2). The k3d-manager dispatcher only works in this repo, so each fix is worked in its own
repo first. Branch `k3d-manager-v1.43.3`, cut from `main` after v1.43.2 merges.

- [`secret-store-data-puts-value-in-security-argv`](bugs/2026-10-09-secret-store-data-puts-value-in-security-argv.md)
  and [`…-reports-success-on-failed-keychain-write`](bugs/2026-10-10-secret-store-data-reports-success-on-failed-keychain-write.md):
  one agent in lib-foundation, release, then a subtree-pull on `k3d-manager-v1.43.3`.
- [`frontend-index-html-no-cache-control`](bugs/2026-10-10-frontend-index-html-no-cache-control.md):
  `shopping-cart-frontend`, branch `fix/index-html-no-cache`.
- Added 2026-10-15 (triage):
  - [`shopping-cart-frontend-keycloak-invalid-redirect-uri`](bugs/2026-10-13-shopping-cart-frontend-keycloak-invalid-redirect-uri.md)
    (P2, lowered from P1 2026-10-15): the **logout** request is rejected with "Invalid redirect uri"
    because the realm's `frontend` client has no exact post-logout URI. Login works. The fix is one
    attribute in `shopping-cart-infra`, applied by its PostSync reconcile hook.
  - [`shopping-cart-cart-lost-after-logout-login`](bugs/2026-10-13-shopping-cart-cart-lost-after-logout-login.md)
    (P2, not yet confirmed): reproduce first. It needs a working login, so it follows the P1.
- Moved from v1.43.2 (operator, 2026-10-16): never dispatched there.
  - [`dispatch-dashboard-no-per-spec-cost-or-time`](bugs/2026-10-11-dispatch-dashboard-no-per-spec-cost-or-time.md)
    (P3): `grafana-dashboard-agent-dispatch.yaml`, `bin/k3dm-dispatch-metrics` and its pytest. Readable
    token stat, a Per spec table (tokens, Codex time, time to land, runs) and two time-per-spec stats.
    This one is in k3d-manager, so it can go through the dispatcher.
- Added 2026-10-16 (operator):
  - [`cluster-up-shell-acg-watcher-writes-to-terminal`](bugs/2026-10-16-cluster-up-shell-acg-watcher-writes-to-terminal.md)
    (P3): `deploy_cluster` starts a disowned in-shell TTL watcher that keeps the operator's terminal
    as its output, and `cluster-up` then installs the launchd watcher too, so two watchers run.
    `k3s-aws.sh` and `bin/cluster-up` only; dispatcher-able.
  - [`vectordb-index-failed-by-slow-metrics-publish`](bugs/2026-10-16-vectordb-index-failed-by-slow-metrics-publish.md)
    (P3): an unguarded 120s metrics publish at the end of `index-docs.py` marks a finished index run
    failed; Hermes has the same unguarded call per poll; the bug metrics fork ~2,300 `git` processes
    per run. Guard both calls and read the bug docs with one `git cat-file --batch`. Dispatcher-able.
- Feature, added 2026-10-16 by operator call (this release is otherwise bug-fix-only; plan 1 of 5):
  - [`v1.43.3-bug-fixed-in-release`](plans/v1.43.3-bug-fixed-in-release.md): count each bug under the
    release that fixed it, derived from git (the commit that turned its Status fixed → first tag that
    contains it). Adds `k3dm_bug_fixed_in_release_docs`, a Bugs-fixed-per-release chart, a Fixed in
    column, and moves the Fixed this release tile to it. Dispatch **after** the vectordb P3 above: both
    edit `bug-tally.py` and `k3dm-vectordb-metrics`.
  - [`v1.43.3-pr-checks-dashboard`](plans/v1.43.3-pr-checks-dashboard.md) (plan 2 of 5, operator
    2026-10-16): Hermes publishes the check runs of every open k3d-manager PR each poll
    (Pushgateway job `k3dm-pr-checks`), shown on a new **k3dm PR Checks** dashboard. k3d-manager
    and lib-foundation (widened 2026-10-16, operator; shopping-cart retires after v1.61.x); Copilot
    reviews are not checks. Independent of the two above.
  - [`v1.43.3-lib-foundation-bug-tracking`](plans/v1.43.3-lib-foundation-bug-tracking.md) (plan 3
    of 5, operator 2026-10-16): lib-foundation's own `docs/bugs/` on the Bug Tracking dashboard, read
    from the lib-foundation clone at `origin/main`, a `repo` label and Repo selector, lib-foundation
    releases on its own `v0.x` tags. Claude first normalizes the 26 docs' Priority/Status headers
    in a lib-foundation PR. Dispatch **after** the PR-checks spec (both touch Hermes-side producers).

### Candidate milestone — v1.43.4 (patch)

**Bug-fix-only: AWS/ACG lifecycle reports success it has not verified** (operator, 2026-10-15). Branch
`k3d-manager-v1.43.4`, cut from `main` after v1.43.3 merges. One agent in sequence, because the fixes
share `bin/cluster-down`, `bin/cluster-up` and the e2e-sandbox path. Every fix uses mocked AWS calls,
and no test deletes a real resource.

1. [`aws-cluster-down-unverified-teardown-success`](bugs/2026-10-15-aws-cluster-down-unverified-teardown-success.md)
   (P2, first): a failed or skipped CloudFormation delete still reports green, which can leave billable
   resources behind.
2. [`acg-up-prometheus-forward-missing-after-success`](bugs/2026-10-15-acg-up-prometheus-forward-missing-after-success.md)
   (P2): cluster-up reports success while the sandbox Prometheus port-forward is down.
3. [`e2e-sandbox-argocd-crd-helm-ownership-conflict`](bugs/2026-10-15-e2e-sandbox-argocd-crd-helm-ownership-conflict.md)
   (P2): e2e-sandbox fails when the Argo CD CRDs already exist.
4. [`e2e-sandbox-does-not-provision-missing-acg-cluster`](bugs/2026-10-13-e2e-sandbox-does-not-provision-missing-acg-cluster.md)
   (P2): e2e-sandbox stops at a missing kubecontext instead of provisioning the sandbox.

### Candidate milestone — v1.43.5 (patch)

**Slack/ChatOps reliability, plus release-plan tracking** (operator, 2026-10-15; plan added
2026-10-17). Branch `k3d-manager-v1.43.5`, cut from `main` after v1.43.4 merges. No longer
bug-fix-only: plan 1 of 5 is
[`release-plan-tracking`](plans/v1.43.5-release-plan-tracking.md). It adds per-release plan rows to
the Bug Tracking dashboard, with execution, verification and dispatch kept as separate columns. It
touches the metrics producers and the dashboard, not `bin/k3dm-webhook`, so it can run in parallel
with the Slack fixes. Plan 2 of 5 is
[`release-forecast`](plans/v1.43.5-release-forecast.md). It forecasts the remaining releases to
v1.61.0 as date ranges, read from a new `docs/release-milestones.json`. A blocked release, and every
release after it, shows no date. Plan 3 of 5 is
[`dispatch-release-scope`](plans/v1.43.5-dispatch-release-scope.md). It lets the dispatch dashboard's
Window selector also pick a release, from v1.43.0 (the first ledger release) onward. Plan 4 of 5 is
[`dispatch-api-cost`](plans/v1.43.5-dispatch-api-cost.md). It prices Codex's tokens at API rates by
spec, model and landed spec, alongside the flat subscriptions. Plan 5 of 5 is
[`dispatch-claude-cost`](plans/v1.43.5-dispatch-claude-cost.md). It prices Claude's own sessions at
API-equivalent rates on the same dashboard, reusing plan 4's price file, so it dispatches after plan 4.
The release is now at the 5-plan cap; any further plan goes to v1.43.6. Most fixes edit
`bin/k3dm-webhook`, so one agent in sequence, P2s first:

- P2: [`slack-k3dm-help-no-response-during-cluster-up`](bugs/2026-10-15-slack-k3dm-help-no-response-during-cluster-up.md),
  [`slack-thread-e2e-replay-no-ack`](bugs/2026-10-14-slack-thread-e2e-replay-no-ack.md),
  [`slack-logs-explicit-job-id-mismatch`](bugs/2026-10-13-slack-logs-explicit-job-id-mismatch.md),
  [`slack-smoke-cluster-health-failure-hides-diagnostics`](bugs/2026-10-13-slack-smoke-cluster-health-failure-hides-diagnostics.md).
- P3: [`cluster-up-progress-slack-thread-missing`](bugs/2026-10-15-cluster-up-progress-slack-thread-missing.md),
  [`cluster-down-short-job-no-slack-output`](bugs/2026-10-15-cluster-down-short-job-no-slack-output.md),
  [`e2e-slack-runner-interface-inconsistent`](bugs/2026-10-15-e2e-slack-runner-interface-inconsistent.md),
  [`slack-find-similar-docs-free-text-q-parsing`](bugs/2026-10-15-slack-find-similar-docs-free-text-q-parsing.md).
- Moved from v1.43.4 (operator, 2026-10-17): P2 [`hostinger-node-unresponsive-then-rebooted`](bugs/2026-10-17-hostinger-node-unresponsive-then-rebooted.md)
  (no code fix; needs the hPanel activity log to say who powered the VM off) and P3
  [`frontend-cart-badge-stale-across-logout`](bugs/2026-10-17-frontend-cart-badge-stale-across-logout.md)
  (shopping-cart-frontend; approval pending).
- The 2026-10-06 Slack bugs with no Priority line go to the v1.61.1 status cleanup unless one of these
  fixes covers them.

### Candidate milestone — v1.43.6 (patch)

**Per-agent dispatch data** (operator, 2026-10-18; re-themed 2026-10-24). Branch `k3d-manager-v1.43.6`, cut from
`main` after v1.43.5 merges. Plan 1 of 5 is [`dispatch-agy-agent-ledger`](plans/v1.43.6-dispatch-agy-agent-ledger.md)
(operator, 2026-10-24): the dispatcher runs specs on agy (Gemini 4 Argon) as well as Codex, and the ledger records agent and
model for both, so per-vendor data accrues before Claude's weekly quota runs out. Split from v1.47.0's agy plan, which keeps
the dashboard. The Pod IP pool cleanup plan that was plan 1 moved to v1.43.9 to make room (Claude's call, operator-approved).

Plan 2 of 5 is [`dispatch-verified-delivery-cost`](plans/v1.43.6-dispatch-verified-delivery-cost.md)
(operator, 2026-10-18). It records the independent verifier's verdict in the dispatch ledger and
counts Codex tokens through verification, including live evidence when the spec's Acceptance block
requires it. It also adds a `review` cause to the v1.43.4 rework rate.

Plan 3 of 5 is [`dispatch-codex-solo-activity`](plans/v1.43.6-dispatch-codex-solo-activity.md)
(operator, 2026-10-18). The dispatch dashboard sees only dispatcher-launched Codex runs; this adds a row for
every Codex session (headless or interactive, by repo), and Codex's own 5-hour and weekly quota, read
from the session files. Depends on v1.43.5 plan 4's session scan. Widened 2026-10-24 (operator) to agy:
a pass-through `bin/k3dm-agy` wrapper records every agy run, dispatched or not, without reading `~/.gemini`.

Plan 4 of 5 is [`claude-context-compaction-metrics`](plans/v1.43.6-claude-context-compaction-metrics.md)
(operator, 2026-10-18). It measures what context compaction costs: compactions, files re-read after a
compaction, and Claude cost per verified spec, plus a hand tally of resumption failures and
missing-context corrections. It sets up a two-week 200K versus larger-window experiment. Depends on
v1.43.5 plan 5's Claude scan.

Plan 5, `hub-argocd-pinned-upgrade`, moved to v1.43.7 on 2026-10-24 (Claude, operator-approved). Its live
evidence is the upgrade itself, which waits for the 2026-11-03 window, and v1.43.6 should ship before then.
Plan 5 is now `agent-dashboards-split` (`docs/plans/v1.43.6-agent-dashboards-split.md`, added 2026-10-24 at the
operator's request). It splits Agent Dispatch into three linked dashboards: Dispatch, Cost and Activity.
It costs no delay, because the release waits for plan 3's E6 until ~10-26, and it lands before v1.43.7's
dashboard plans add more panels. **v1.43.6 has five plans: the cap.**

### Candidate milestone — v1.43.7 (patch)

**Cross-repo Codex dispatch** (operator, 2026-10-18). Branch `k3d-manager-v1.43.7`, cut from `main`
after v1.43.6 merges. Opened because v1.43.6 is at its five-plan cap.

First to dispatch is [`hub-argocd-pinned-upgrade`](plans/v1.43.7-hub-argocd-pinned-upgrade.md) (operator,
2026-10-18; moved from v1.43.6 on 2026-10-24). The hub ArgoCD chart floats to latest (`ARGOCD_HELM_CHART_VERSION=""`)
and has never had a planned in-place upgrade. This pins it at 10.10.5 and adds `make argocd-upgrade`, with a dry
run, before/after Application snapshots and a rollback hint. The first patch window is 2026-11-03, with 2026-11-10
as fallback. The operator runs it from the release branch. Critical (hub): needs a dispatch go.

Plan 1 of 5 is
[`codex-dispatch-cross-repo`](plans/v1.43.7-codex-dispatch-cross-repo.md). Fixes in `shopping-cart-*`,
`lib-foundation` and other repos currently go through a bare `codex exec` and never reach the dispatch
ledger. This adds `--repo`/`--branch` to `bin/k3dm-codex-dispatch`, a `repo` field on every ledger event,
and a `repo` label on the per-task series. The operator needs that data for research.

Plan 2 of 5 is [`dispatch-vendor-coordinator-model-telemetry`](plans/v1.43.7-dispatch-vendor-coordinator-model-telemetry.md) (operator, 2026-10-21): record the actual agent and coordinator models on dispatch events, never inferred from a default.

Plan 3 of 5 is [`dispatch-landing-latency-human-interventions`](plans/v1.43.7-dispatch-landing-latency-human-interventions.md) (operator, 2026-10-22). It distinguishes dispatch-to-land wall-clock elapsed from the final Codex exit-to-land gap and explicitly recorded human continuation prompts, with coverage and no inferred historical zeros. It complements the cross-repo dispatch plan and helps compare coordinator autonomy without confusing waiting time with coding time.

Plan 4 of 5 is [`bug-dashboard-auto-release-selection`](plans/v1.43.7-bug-dashboard-auto-release-selection.md)
(operator, 2026-10-19). It keeps the Bug Tracking release filter on the current release automatically, without a
hard-coded version. Moved to v1.43.9 on 2026-10-24, and back on 2026-10-25 (Claude) when the operator asked for it
now; it swapped places with `dispatch-spec-and-change-complexity`, which had not started. v1.43.7 is full.

**Cut 2026-10-25, ahead of the 11-03 window** (operator, via `/create-pr`). All five plans are implemented and every
bug is fixed; the live evidence still pending carries forward without holding the release: the Vault unseal-cache
E3 and the Argo CD pin at the 10-29 rebuild, the `make argocd-upgrade` E-items in the 11-03 window (11-10
fallback), which now run from `main` or the open release branch, the cross-repo dispatch E3 at the next
shopping-cart fix, the worker/coordinator model E2 at the next `COORDINATOR=` dispatch, and the rollup-race E2
through 11-01. The `not_before` floor was removed from `docs/release-milestones.json`.

### Candidate milestone — v1.43.8 (patch)

**Release duration on Agent Dispatch** (operator, 2026-10-24). Branch `k3d-manager-v1.43.8`, cut from
`main` after v1.43.7 merges. Opened by Claude because v1.43.5, v1.43.6 and v1.43.7 are each at the
five-plan cap. Plan 1 of 5 is [`dispatch-release-duration`](plans/v1.43.8-dispatch-release-duration.md):
per release, the span from first dispatch to PR merge (recorded once in the ledger by `/post-merge`,
so the exporter stays offline) and the active time with overlapping specs counted once.
Plan 2 of 5 is [`slack-route-system-notices-to-status-channel`](plans/v1.43.8-slack-route-system-notices-to-status-channel.md)
(operator, 2026-10-24): Slack posts are routed by who started them. Alert analyses go to the status
channel (#grafana-notification), and operator- and agent-started posts stay in #acg-automation. The
operator swaps the CronJob incoming webhook so ACG expiry and rotator notices follow.

Plan 3 of 5 is [`plans-table-dispatch-waves-and-file-overlaps`](plans/v1.43.8-plans-table-dispatch-waves-and-file-overlaps.md)
(operator, 2026-10-25; moved from v1.43.10 the same day, swapping with Claude cost-by-reference): the Plans
table gains a Wave column derived from `Depends on`, an optional `**Wave:**` header for timing constraints,
an Overlaps column for same-release plans whose `**Component:**` files overlap with no dependency, Spec
approval and Dispatch columns (a new `**Dispatch:**` header) in place of Approval, Depends on links and a
Blocked by column.

Plan 4 of 5 is [`hub-snapshot-weekly-schedule-and-age-retention`](plans/v1.43.8-hub-snapshot-weekly-schedule-and-age-retention.md)
(operator, 2026-10-24): a LaunchAgent runs the hub snapshot every Sunday at 02:30, and retention changes from
"newest three" to "purge verified snapshots older than 30 days, never the newest three". Dispatch go recorded 2026-10-24.

Hostinger public path (was plan 5) moved to v1.43.10 on 2026-10-25 (Claude): it waits for the 10-29 hub
rebuild, and v1.43.8 ships with plans 1–4.

### Candidate milestone — v1.43.9 (patch)

**Pod IP pool cleanup visibility** (operator, 2026-10-18). Branch `k3d-manager-v1.43.9`, cut from `main` after v1.43.8
merges. Plan 1 of 5 is [`cni-ipam-reclaim-visibility`](plans/v1.43.9-cni-ipam-reclaim-visibility.md), moved from v1.43.6
on 2026-10-24. It publishes the sweep's per-outcome counts and the age of the oldest IP still held with no pod sandbox,
adds an alert when such an IP is held for over an hour, plus a dashboard row. Going live needs
`make refresh CLUSTER_PROVIDER=k3s-hostinger` and `make platform-ops`.

Plan 2 of 5 is [`dispatch-spec-and-change-complexity`](plans/v1.43.9-dispatch-spec-and-change-complexity.md)
(operator, 2026-10-23). It records spec size at dispatch and change size at land, and shows both per spec and
per release on Agent Dispatch, as separate columns with no combined score. Moved from v1.43.7 on 2026-10-25
(Claude), swapping with `bug-dashboard-auto-release-selection`.

Plan 3 of 5 is [`vectordb-drift-kinds-and-age`](plans/v1.43.9-vectordb-drift-kinds-and-age.md) (operator,
2026-10-24). It splits VectorDB drift into missing, stale-hash and deleted docs (the net count can read 0 while docs
are wrong) and publishes how long the oldest drift has lasted.

Plan 4 of 5 is [`vectordb-retrieval-quality-probe`](plans/v1.43.9-vectordb-retrieval-quality-probe.md) (operator,
2026-10-24). Hermes runs the v1.40.0 retrieval eval once a day against the live store and reports recall,
intrusion and outdated results; the VectorDB dashboard is reorganised into health, consistency and retrieval rows.

Plan 5 of 5 is [`orbstack-upgrade-coordinated`](plans/v1.43.9-orbstack-upgrade-coordinated.md) (operator,
2026-10-25, after an OrbStack update stopped the hub). Hermes announces an available update;
`make orbstack-upgrade` refuses while the hub is busy, updates OrbStack on a typed yes, then unseals Vault,
fixes host-network drift, refills the Pushgateway and verifies against preflight counts. Its prerequisite,
the 2026-10-12 OrbStack monitoring bug, moved from v1.46.0 to v1.43.9. v1.43.9 is now full.

### Candidate milestone — v1.43.10 (patch)

**Context threshold comparison** (operator, 2026-10-25). Branch `k3d-manager-v1.43.10`, cut from `main` after v1.43.9
merges. Plan 1 of 5 is [`context-threshold-release-comparison`](plans/v1.43.10-context-threshold-release-comparison.md):
per release, API-equivalent cost per live-verified spec (Claude, Codex and total), post-compaction re-read share with
shell reads counted, compactions, first-pass verification and continuation prompts, in one Agent Cost table. It also
fixes the verified-spec count (FIXED no longer counts; author time, not committer time). The operator asked for
v1.43.9; v1.43.9 was full, so Claude split it here (2026-10-25). Read it before changing the compaction threshold.

Plan 2 of 5 is [`claude-quota-exhaustion-availability-telemetry`](plans/v1.43.10-claude-quota-exhaustion-availability-telemetry.md)
(operator, 2026-10-25): P3 enhancement recording Claude five-hour/seven-day quota-exhaustion,
scheduled reset versus observed resumption, confirmed quota-induced wait and coordinator availability.
A provider-neutral schema permits later Codex/Gemini adapters, but this plan does not add automatic
failover. Filed after the first observed five-hour quota cap; v1.43.8 and v1.43.9 are both full.
Implementation waits for v1.43.10 and operator dispatch approval.

Plan 3 of 5 is [`spec-and-fix-quality`](plans/v1.43.10-spec-and-fix-quality.md) (operator, 2026-10-25):
P3 enhancement measuring spec quality (rework causes, review and independent-verifier results, spec
edits after dispatch, per spec) and fix quality (escaped defects linked by a `**Caused by:**` bug-doc
header, per spec and per release), as separate columns with no combined score. Depends on v1.43.9's
complexity plan.

Plan 4 of 5 is [`dispatch-claude-cost-by-reference`](plans/v1.43.10-dispatch-claude-cost-by-reference.md)
(operator, 2026-10-24; moved from v1.43.8 on 2026-10-25): each spec is charged with the Claude turns whose
tool calls name it (spec file, worktree, `SLUG=`), including spec writing, instead of all Claude usage
while it was dispatched.

Plan 5 of 5 is [`hostinger-public-path-on-node`](plans/v1.43.10-hostinger-public-path-on-node.md)
(operator, 2026-10-24; moved from v1.43.8 on 2026-10-25 by Claude, so v1.43.8 could ship): cloudflared
runs on the Hostinger node and serves `frontend.3ai-talk.org` directly, so an M4 → Hostinger path drop is
no longer a public outage (six drops 2026-10-12 to 10-22). Wave: after the 2026-10-29 hub rebuild.
Critical: needs a dispatch go. v1.43.10 is now full.

### Candidate milestone — v1.43.11 (patch)

**One-command machine setup** moved to v1.43.12 on 2026-10-29 (Claude), because the M5 hub build depends on it and v1.43.12 ships first. v1.43.11 now has 4 plans. Branch `k3d-manager-v1.43.11`, cut from `main` after v1.43.10 merges.

Plan 2 of 5 is [`two-machine-work-distribution`](plans/v1.43.11-two-machine-work-distribution.md), which follows plan 1:
jobs go through a git queue branch, so they keep flowing when either laptop is away from home. Machines claim jobs
with leases, landing and the ACG sandbox stay one-at-a-time, and ledger data is stored and forwarded. Claiming
takes resources into account (battery, a memory reserve for the hub, the M4 preferred for heavy work), and the M2 can opt in to light jobs.

Plan 3 of 5 is [`web-console-ssh-behind-cloudflare-access`](plans/v1.45.0-web-console-ssh-behind-cloudflare-access.md):
a browser SSH console to the M5 and M4 for the operator only. Each machine has its own outbound `cloudflared` connector,
and a Cloudflare Access app accepts only the operator's GitHub identity, with 2FA by authenticator app or GitHub Mobile.
A dedicated `sshd` on a loopback-only, uncommon port (default 42722; the console sshd runs beside Remote Login, which D1 leaves as it is) accepts only Access short-lived certificates. It includes a `revoke` emergency stop. Critical: dispatch needs the operator's go.

Plan 4 of 5 is [`dev-staging-prod-promotion-path`](plans/v1.43.11-dev-staging-prod-promotion-path.md) (operator,
2026-10-25, "so we don't work on hostiger directly"). Phase 1: a persistent k3s staging cluster built like Hostinger, plus `env`
labels, a read-only prod kubeconfig for agents and `make env-status`. Hostinger is unchanged. Phases 2 and 3 (`deploy/staging`
and `deploy/prod` refs, pinned locks, gated `make promote`, rollback, CVE fixes through staging, prod self-heal) go to
patch v1.43.13 (moved from v1.43.12 on 2026-10-29, when v1.43.12 became the M5 hub release). Decisions D1–D3 pending.

Plan 5 of 5 is [`ask-docs-count-performance`](plans/v1.43.11-ask-docs-count-performance.md)
(operator, 2026-10-29): evaluate a validated snapshot or another safe approach
to avoid interactive Git-history timeouts while retaining authoritative counts.
Proposed for later review, not dispatched; the existing P2 remains open.

### Candidate milestone — v1.43.12 (special release: M5 hub)

**M5 Air becomes the hub** (operator, 2026-10-29). Branch `k3d-manager-v1.43.12`, cut from `main` after v1.43.9
merges. It ships **before** v1.43.11, so its tag lands out of numeric order. The operator chose that over
renumbering. On 2026-10-29 the operator moved v1.43.10 ahead of it: v1.43.10 merges first, and v1.43.12 carries a merge of
the v1.43.10 branch (`2ceb59f2`). Plan 1 of 3 is [`one-command-machine-setup`](plans/v1.43.12-one-command-machine-setup.md) (moved from
v1.43.11). Plan 2 of 3 is [`m5-new-hub-one-command`](plans/v1.43.12-m5-new-hub-one-command.md): `make hub-new` builds and
verifies a fresh hub on the M5 while the M4 keeps serving, and `make hub-cutover` moves the agents and the tunnels in one
gated step, with rollback. Its live run is the recovery for the Kine compaction bug and the proof for the three
2026-10-15 hub-rebuild bugs. Prerequisite: the platform-ops Slack URL bug. Approval pending. Plan 3 of 3 is [`whole-system-api-cost-panels`](plans/v1.43.12-whole-system-api-cost-panels.md): Claude + Codex cost at API prices per live-verified spec, and the API run rate against the plans it would replace (operator, 2026-10-29). Plan 5 of 5 is [`hub-cutover-hostinger-handoff`](plans/v1.43.12-hub-cutover-hostinger-handoff.md) (2026-10-31, operator approved): the cutover hands the Hostinger app cluster to the M5's ArgoCD (old controller to 0 first, rollback by scaling, never by deleting a registration), and hub-new catches the missing `argocd-oidc-secret`. The release is now at its 5-plan cap; further work goes to v1.43.13.

**Follow-on, not scheduled: a local LLM (Ollama) on the M5.** It runs on the macOS host (Metal; containers have no GPU),
as a LaunchAgent with a model memory cap. Size it only after the M5 has run as the hub for a week and its free memory is
measured. First uses: local embeddings for ask-docs and `find-similar-docs`, and Hermes digest summaries. Gets a spec when
scheduled.

### Patch release — v1.43.13 (machine-setup and bug-fix release)

On 2026-11-01 Claude split the release (operator: "we can split the plans out"): v1.43.13's five plans had not started, while the branch already carried the machine-setup follow-ups and the 2026-10-31 and 2026-11-01 bug fixes. The five plans move to v1.43.14 and v1.43.14's four plans move to v1.43.15, keeping the order, because two of them depend on v1.43.14 plans (`control-node-linux` on `control-node-role`, `intent-verification` on `agent-instruction-files-refresh`). v1.43.13 ships bug fixes only.

### Patch release — v1.43.14

Plans moved from v1.43.13 on 2026-11-01. Branch `k3d-manager-v1.43.14`, cut from `main` after v1.43.13 merges.

Bug work carried from v1.43.13 (Claude, 2026-11-01, to ship v1.43.13 the same day; bugs do not count toward the plan cap): the P2 [resume reason](bugs/2026-11-01-dispatch-resume-reason-unrecorded-runs-never-rework-or-progress.md), the P3 [machine-setup ACG node deps](bugs/2026-11-01-machine-setup-skips-acg-node-deps-and-chromium.md), and the lib-foundation half of the [new-hub EC2 key and extend profile](bugs/2026-11-01-acg-new-hub-ec2-key-import-and-extend-profile.md) fix (`6706f64`, lib-foundation PR #73: merge, tag v0.5.5, subtree pull; v0.5.5 also carries `_install_macmon`, lib-foundation `docs/plans/v0.5.5-install-macmon.md`).
Also carried: the P1 [verify records a pass with no evidence](bugs/2026-11-01-dispatch-verify-records-pass-with-no-evidence.md); the P2 [acg-up on the dev node restarts the retired local hub](bugs/2026-11-01-acg-up-on-dev-node-restarts-retired-local-hub.md); evidence-backed re-verification of three v1.43.13 fixes whose verifier output was never stored (P1 pre-push gate, P2 hub-migration Slack config, P2 TTY hang); and the `brace-expansion` 1.1.18 → 1.1.21 bump, upstream in lib-foundation first, then the subtree pull. Dependabot PR #154 against the subtree copy was closed on 2026-11-01. Also: turn on Dependabot alerts in lib-foundation, and exclude `scripts/lib/foundation/**` in a k3d-manager `dependabot.yml`.

**v1.43.14 plan 1:** [`control-node-role`](plans/v1.43.14-control-node-role.md) (operator, 2026-10-30): a `control`
machine role for a Mac that develops k3d-manager and runs hub work over ssh, with no OrbStack or hub agents. The M2 moves
to it so the operator can travel with it. Open decisions D1 (reaching the hub away from home) and D2 (the M2 e2e runner while away).

**v1.43.14 plan 2:** [`claude-context-cost-per-turn`](plans/v1.43.14-claude-context-cost-per-turn.md) (operator, 2026-10-30).
It adds per-turn context size, the post-compaction floor, the observed ceiling, and cache rebuilds by cause to the
Agent Cost dashboard. Its findings: the 400K auto-compact trial was inert (the observed ceiling was 168K both before and after),
and the roughly 95–100K floor is the main cost lever.

**v1.43.14 plan 3:** [`bug-open-history-from-git`](plans/v1.43.14-bug-open-history-from-git.md) (operator, 2026-10-30): a 30-day open-bugs-by-priority trend computed from git (last commit of each UTC day), published as one Pushgateway group so Prometheus's 3-day retention no longer limits it. The transition ledger stays deferred. 

**v1.43.14 plan 4:** moved to v1.44.0 on 2026-11-07 by Claude (`fleet-host-cpu-memory-alerts`, not started, fixture precondition unmet). v1.43.14 is back to five plans.

**v1.43.14 plan 5:** [`agent-instruction-files-refresh`](plans/v1.43.14-agent-instruction-files-refresh.md) (operator, 2026-10-31; dispatch go given, first after the branch is cut): rewrite `AGENTS.md` and `GEMINI.md` to match the dispatch prompt (no git writes, no memory-bank), drop the stale M2/ubuntu-k3s cluster facts and the SDET persona, carry the Acceptance and test-control rules, and guard a shared rules block with `make check-agent-docs`. v1.43.14 is now at its 5-plan cap; the rest of the operator-adopted sequence (2026-10-31) follows in a later release, in order: blind calibration on 3–4 PRs with instructions unchanged, unspoken-rule mining kept only where calibration showed a miss, a thinking-budget benchmark on the calibration set, and extra adversarial reviewers only where measured.

**P0 exception plan 6 of 5 — Autonomous Dispatch Stall Detection and Escalation Gates** (operator explicitly approved a one-time five-plan-cap exception on 2026-11-03): [`v1.43.14-dispatch-stall-detection-and-escalation-gates.md`](plans/v1.43.14-dispatch-stall-detection-and-escalation-gates.md). The Keychain CA trust bug exposed repeated unsuccessful agent dispatches requiring human phase decomposition, scope control and evidence standards. Implement deterministic gates for: (G0) measurable acceptance contract before implementation; (G1) two unsuccessful attempts without independently checkable new evidence require a revised diagnosis/plan before a third; (G2) changes outside approved file or privilege scope trigger an explicit scope review; (G3) offline passing tests cannot mark an incident LIVE_VERIFIED without live evidence; and (G4) repeated unsuccessful replans or risky redesign trigger independent architectural review. Reuse existing dispatch ledger, human-intervention and verification-evidence contracts and dashboards; preserve task/worktree/commit history and failure-safe enforcement. **v1.43.14 has six plans against a normal cap of five, by explicit P0 exception only.** The P0 plan also includes quota-aware checkpoint/handoff semantics and independently defined metrics for coordinator quota downtime, human interventions, rework tokens, verified throughput and stall-recovery latency. Observe the implemented system for 2–4 weeks before deciding whether Claude Max 5x is necessary; do not automatically purchase capacity or treat promotional Codex resets as guaranteed. Other releases retain the five-plan rule; this does not authorize dispatch, live changes, or bypass of release/approval gates. P0 implementation priority is not a claim that the feature is already implemented.

**Bug scope trimmed (Claude, 2026-11-07; operator: "can we focus on complete 5 plans and P1/P2 bugs fixes?", then "go ahead to move that four bugs to v1.43.15").** v1.43.14 ships the plans and the P1/P2 bugs that have a landed fix waiting for a live check. Four P2s with no fix to verify moved to v1.43.15. Also in v1.43.14: the P3 [forecast milestones drift and folded releases](bugs/2026-11-07-forecast-milestones-drift-and-folded-releases.md) (dispatched to Luna 2026-11-07); v1.43.10 and v1.43.11 are marked `folded` in `docs/release-milestones.json` (operator: "mark them fold").

**P0 delivery split (Claude, 2026-11-05; operator: "go with your suggestion").** The P0 plan is built in five slices, read-only first:
- **S1 (v1.43.14):** record and read only. Ledger state ladder (implemented → offline-tested → independently verified → landed → deployed → live-verified, with live pending), typed gate events, read-only `gate-status`, and the 2026-11-02 CA-trust stall as a replay fixture. It is a scoped section of the existing P0 plan doc, not a new plan file. Two agents in parallel against a fixed event schema with fixture ledgers: Codex (Luna) builds the `bin/k3dm-codex-dispatch` half; agy (Flash 3.8) builds the `bin/k3dm-dispatch-metrics` and dashboard half. Claude lands Luna's half first, then agy's, and runs a combined end-to-end check. S1 starts after D3 Part B and the two alert P2s are verified. S1 also records split work (operator, 2026-11-05: "sounds good"): `dispatch start --parent <task> --role build|review|verify`, a `combine` event (parts merged, conflicts, end-to-end result with evidence), and a "Split work" panel on Agent Dispatch with one row per parent task. S1 is its first row. The `claude-context-cost-per-turn` plan waits for S1, because both edit `bin/k3dm-dispatch-metrics`. **Update 2026-11-06:** the operator lifted the wait on D3 Part B and the alert P2s ("go ahead to work on S1 spec then dispatch to Luna"); it was ordering, not a code dependency. The second review (2026-11-06) moved prompts by model out of S1 into `prompts-by-model` (v1.44.0), which starts after S1 lands because both edit the same files.
- **S2–S5 (v1.44.0):** S2 G0 + G1 (acceptance contract, stall gate), S3 G2 (scope gate), S4 G3 + G4 (verification truth, escalation), S5 G5 + metrics addendum + evaluation baseline. S2–S4 are serial, Luna only, because they all edit the dispatcher's start, resume and land paths. agy reviews each slice spec before dispatch and writes the independent black-box tests from the Acceptance block; live checks stay with the operator or Claude. They join `lead-model-activity-dashboard` there; v1.43.15 is already at five plans.

### Patch release — v1.43.15

Split from v1.43.13 on 2026-10-31 by Claude; moved to v1.43.15 on 2026-11-01 (below). Branch `k3d-manager-v1.43.15`, cut from `main` after v1.43.14 merges.

Bugs moved from v1.43.14 on 2026-11-07 (bugs do not count toward the plan cap): the P2s [hub data export never ran](bugs/2026-11-02-hub-data-export-never-ran.md) (operator decision), [e2e results never reach the M5 hub](bugs/2026-11-07-e2e-results-never-reach-m5-hub.md) (operator decision), [host-disk labels the new hub as M4](bugs/2026-10-30-host-disk-labels-the-new-hub-as-m4-and-cannot-reach-m2.md) (recurrence under investigation), and the k3d-manager half of [new-hub EC2 key import and extend profile](bugs/2026-11-01-acg-new-hub-ec2-key-import-and-extend-profile.md). Carried on 2026-11-07, live check only, fix already landed and verified offline (operator: "carry over"): the P1s [D3 Part B user listeners](bugs/2026-11-05-launchdaemon-d3-part-b-user-listeners.md) E5 (M5 reboot), [browser agent exits 78 on a root-owned log](bugs/2026-11-06-browser-agent-exits-78-on-root-owned-log-after-relay-install.md) E2 (next rebuild), and [hub-cutover old-hub agents return on reboot](bugs/2026-11-06-hub-cutover-old-hub-agents-return-on-reboot.md) E3 (next drill).

**v1.43.15 plan 1:** [`intent-verification`](plans/v1.43.15-intent-verification.md) (operator, 2026-10-31, after blind calibration 1): every Acceptance evidence item gets a plain-language intent ("you will see… / it failed if…"), the operator approves the intents before dispatch (`**Intent approved:**`), `bin/k3dm-codex-dispatch` refuses newer specs without them, and every verification report answers the intent first, then gives proof and an "Errors seen" list. Answers calibration findings O2 and O4 (`docs/calibration/v1.43.12.md`).

**v1.43.15 plan 2:** [`control-node-linux`](plans/v1.43.15-control-node-linux.md) (operator, 2026-10-31): the `control` role from v1.43.14 runs on Linux, to test the one-command setup on another OS. It needs no secrets, never runs sudo and refuses root. It installs tools with Homebrew on Linux, for the same versions as the Macs. It is proven first in a Vagrant (VirtualBox) Ubuntu 24.04 VM on the M4, then on Hostinger as a dedicated non-sudo user, with k3s left untouched. Starts after v1.43.14's `control` role lands.

**v1.43.15 plan 3:** [`checkout-auto-sync`](plans/v1.43.15-checkout-auto-sync.md) (operator, 2026-10-31): each machine fast-forwards its own checkouts on a 300 s launchd timer (`bin/k3dm-repo-sync`, ff-only, never touches local commits or edits), the hub pushes lag metrics and alerts on `K3dmRepoSyncStale`, and `make hub-sync` nudges the hub after a push. A webhook restart stays manual; the sync only flags it. Amended 2026-11-01: on the hub, the sync also reports pending deploy steps (`platform-ops`, `appsets-reapply`, webhook restart) and alerts on `K3dmDeployPending`; `make hub-sync` prints the hub's branch, HEAD and pending steps.

**v1.43.15 plan 4:** [`cost-attribution-coverage`](plans/v1.43.15-cost-attribution-coverage.md) (operator, 2026-11-01): the agent-cost dashboard's "Ledger coverage 36.3%" counts sessions, so 200 guardian approval reviews drag it down, and "Outside ledger $76.77" lumps the operator's own interactive Codex (60% of 30d cost) with real ledger gaps ($0.48). Every Codex session gets one category from `session_meta`, guardian reviews are charged to their parent via `parent_thread_id`, unpriced `codex-auto-review` tokens are shown instead of $0, and coverage becomes dispatch cost / agent-run cost (~65% 30d, ~99.8% 7d).

**v1.43.15 plan 5:** [`hub-deploy-ref-and-live-write-guard`](plans/v1.43.15-hub-deploy-ref-and-live-write-guard.md) (operator, 2026-11-07: "how we prevent working on live system directly"; chose "a separate ref so we are at least to make hub stable"). The hub's ApplicationSets read only `deploy/hub`. It moves only through `make hub-promote` (commit on origin, CI green, typed confirmation, `hub-promote/<UTC>` tag) or `make hub-rollback`. `make platform-ops` applies a `git archive` of `deploy/hub`, never the working tree. **Supersedes the 2026-07-24 decision** that ApplicationSets track the release branch; CLAUDE.md's reapply and platform-ops release rules change once it lands. Hub spec: dispatch waits for the operator's go. Follow-up candidate (v1.45.0): preview Grafana in `platform-ops-preview` for branch live checks, and read-only hub credentials for agents. Moved from v1.44.0 by Claude on 2026-11-07 after the operator's dispatch go, so the P1 goes out first.

### Patch release — v1.43.16 (not cut)

**Not cut (operator, grooming 2026-11-12: "Skip, carry to v1.44.0").** The three Hermes P3s ride in the v1.44.0 Hermes relay batch; the other seven were passed over without counting as a pass-over, since they had been picked. See `docs/grooming/2026-11-12.md`.

Bug-fix only (operator, 2026-11-09). Cut from `main` after v1.43.15 merges. This is not the old v1.43.16, which became v1.44.0 in the 2026-11-07 renumbering. Holds 10 P3s, the limit:

- [`2026-11-01-machine-setup-skips-acg-node-deps-and-chromium`](bugs/2026-11-01-machine-setup-skips-acg-node-deps-and-chromium.md)
- [`2026-11-07-precommit-does-not-require-escape-origin-lines`](bugs/2026-11-07-precommit-does-not-require-escape-origin-lines.md)
- [`2026-11-08-dispatch-dashboard-acting-coordinator-not-recorded-without-handoff`](bugs/2026-11-08-dispatch-dashboard-acting-coordinator-not-recorded-without-handoff.md)
- [`2026-11-08-dispatch-dashboard-agent-column-blank-for-non-plan-specs`](bugs/2026-11-08-dispatch-dashboard-agent-column-blank-for-non-plan-specs.md)
- [`2026-11-08-github-actions-major-bumps-held-by-dependabot`](bugs/2026-11-08-github-actions-major-bumps-held-by-dependabot.md)
- [`2026-11-08-grafana-keeps-old-dashboard-after-configmap-sync`](bugs/2026-11-08-grafana-keeps-old-dashboard-after-configmap-sync.md)
- [`2026-11-08-hermes-card-replaced-by-reauth-reply`](bugs/2026-11-08-hermes-card-replaced-by-reauth-reply.md)
- [`2026-11-08-hermes-resolved-message-names-no-sensors`](bugs/2026-11-08-hermes-resolved-message-names-no-sensors.md)
- [`2026-11-08-slack-hostinger-status-duplicates-cluster-status`](bugs/2026-11-08-slack-hostinger-status-duplicates-cluster-status.md)
- [`2026-11-08-split-work-panel-shows-pending-with-nothing-to-merge-and-hides-agents`](bugs/2026-11-08-split-work-panel-shows-pending-with-nothing-to-merge-and-hides-agents.md)

### Candidate milestone — v1.44.0

**v1.44.1 patch (planned):** dispatch stall detection, `docs/bugs/2026-11-14-dispatch-stall-a-detector.md` (operator, 2026-11-14): a launchd watcher on the M4 pages Slack when a dispatch hangs. Detect and page only; recovery is v1.45.0 plan 5. Triage 2026-11-14 (operator) adds two P2 bug fixes: `docs/bugs/2026-11-13-stray-m4-air-repo-sync-group-on-hub-pushgateway.md` and `docs/bugs/2026-11-13-hermes-ci-unknown-page-names-no-repo-or-cause.md`. Operator 2026-11-15 adds a third P2: `docs/bugs/2026-11-15-hub-alpine-k8s-1-31-4-image-critical-cves.md` (one image pin, six hub CronJobs, 27 critical CVEs each); grooming 2026-11-15 (operator) adds six: `docs/bugs/2026-11-12-hub-promote-containment-check-blind-to-squash-merges.md`, `docs/bugs/2026-11-15-vault-unseal-watchdog-secret-shard-rejected-errors-suppressed.md`, `docs/bugs/2026-11-15-spec-intent-check-skips-flow-style-evidence-items.md`, `docs/bugs/2026-11-15-root-token-and-sa-jwt-in-kubectl-exec-argv-test-eso-get-ldap-password.md`, `docs/bugs/2026-11-14-vectordb-pgvector-image-floating-tag.md` and `docs/bugs/2026-11-14-codex-dispatch-silent-running-raises-no-alert.md` (8 P2, 2 P3 in all); v1.45.0 carries 10 P3s from the same triage (see each doc's `**Triage:**` line).

**v1.44.0 plan 5:** [`hermes-slack-config-sensors`](plans/v1.44.0-hermes-slack-config-sensors.md) (operator, 2026-11-08 sprint pick; design "Manifest + unsigned probe"): a Hermes sensor reads the relay Slack app's manifest and degrades when Interactivity is off or a Request URL is wrong, the two Slack-setting failures that passed every offline test on 2026-11-08; a second sensor checks the relay answers 401 to an unsigned POST. Needs the operator's Slack config token in Keychain and live captures of `apps.manifest.export` before dispatch. Replaces `claude-cost-task-attribution`, unnumbered by Claude on 2026-11-08 (see the ordered backlog under Forward themes).

**v1.44.0 plan 4:** [`dev-hub-vcluster`](plans/v1.44.0-dev-hub-vcluster.md) (operator, 2026-11-07: "can we have vCluster running on m5 side by side as hub for the development purpose and verify there?"). A `dev-hub` vCluster in its own namespace reads the release branch, runs ArgoCD and the branch's dashboards against the hub Prometheus read-only, holds no hub credentials, and is capped by a 3 GiB quota at a preemptible PriorityClass. Live checks happen there; the hub changes only by `hub-promote`. Moved from v1.45.0 by Claude on 2026-11-07.

**v1.44.0 plan 3:** [`deploy-hub-behind-alert`](plans/v1.44.0-deploy-hub-behind-alert.md) (operator, 2026-11-11: "go ahead with your recommendation"; part 2 of the 2026-11-08 promote-smoothing idea): the hub sync finds the newest CI-green release-branch commit that `deploy/hub` lacks, using `hub-promote`'s own green rule, and `K3dmPromoteWaiting` names that SHA and the exact `make hub-promote REF=` command; a "deploy/hub behind" stat on Release Tracking. No auto-promote. Depends on the 2026-11-11 hub-sync promote-backlog P2. Displaced `fleet-host-cpu-memory-alerts` (fixture preconditions unmet) to the ordered backlog.

**v1.44.0 plan 2:** [`hub-deploy-one-command`](plans/v1.44.0-hub-deploy-one-command.md) (operator, 2026-11-08 sprint pick): `make hub-deploy REF=<sha>` runs promote (typed confirmation kept), the ApplicationSet reapply only when `scripts/etc/argocd/applicationsets/` changed, `appsets-check`, `platform-ops` and the exporter rollout check, stopping at the first failure. Replaces `prompts-by-model`, unnumbered by Claude on 2026-11-08.

**v1.44.0 plan 1:** [`parallel-offline-tests`](plans/v1.44.0-parallel-offline-tests.md) (operator, 2026-11-09: "best to handle it in a special case … performance tuning. I'd like it happen sooner than later"): `make test-all PARALLEL=1` through a lib-foundation `_run_parallel` (xargs -P, slowest first, flaky named, never a blanket retry), and a `codex_dispatch.bats` split; M4 measured 1238 s serial vs 338 s. Groomed in as an operator exception; the lib-foundation part may dispatch before the branch is cut, Part B after v1.43.16 C3 and C4 land. Displaced `lead-model-activity-dashboard` (not started, blocked on three bugs) to the ordered backlog, Claude 2026-11-09.

**Candidate plan:** `claude-quota-grace-window` (operator, 2026-11-01: "usually we may still be able to run 10 ~ 30 mins even reach 100% weekly quota base on the last couple releases. if you can capture that metrics in grafana dashboard that would be very helpful"). Record when the weekly Claude quota reached 100% and when the session was actually cut off, and show the grace window per release on a Grafana dashboard, so release-day planning can count on a measured margin rather than a guess. Placed here because v1.43.14 and v1.43.15 are both at the 5-plan cap. The spec still needs a source for the quota-reached and cut-off timestamps.

**Unscheduled candidate plan:** `merge-to-deploy-promotion-pr` (operator, 2026-11-06: "open a PR then approve it makes more sense. we can do this in a later release"). Today an app merge to `main` pushes a signed `sha-*` image to GHCR, but the pin in `services/<app>/kustomization.yaml` changes only by hand, or by `app-cve-scan` when the deployed image has HIGH/CRITICAL findings. Add a second rule to that promoter, triggered by the app's main CI through the existing scan trigger: when the new `main` build is signed, attested, and has no CRITICAL/HIGH the deployed image lacks, **open a k3d-manager PR** bumping the pin, for the operator to approve; never commit directly. Reuse the CVE path's git-write and remediation-verify events, so each deploy shows on the dashboard. Not Image Updater: following `:latest` was removed on 2026-06-30 (`docs/bugs/2026-06-30-image-updater-always-follows-latest-instead-of-vuln-gated-promotion.md`). The "not worse" gate is required: the payment build of 2026-11-05 (`docs/bugs/2026-11-05-payment-runtime-base-on-eol-temurin-24.md`) would have replaced 1 CRITICAL with 5. Release to be chosen when v1.44.0 is scoped.

### Candidate milestone — v1.45.0

Branch `k3d-manager-v1.45.0`, cut from `main` after v1.44.0 merges (it depends on the v1.44.0 dev hub). Operator dispatch go 2026-11-07.

**Operator prerequisite (before the v1.44.0 dev hub):** raise OrbStack `memory_mib` on the M5 from 16384 to 24576 (the 16 GB cap dates from the 24 GB M4 Air, 2026-09-13); it restarts the hub, so it is a planned step with the 2026-09-13 restart checklist. **Done 2026-11-07 06:38 PST** (Docker 23.5 GiB; hub recovered by 06:51, details in the dev-hub spec P0).

**Close-out scope (operator, 2026-11-20: "let's do with your recomendation for fast line"):** v1.45.0 closes when plan 1 (2c, 2b, 2e; 2d E11 live), plan 2 (the show-service-passwords temp-file P2 fix, then live E2/E3) and plan 4 (A verify and E11–E14, C) are done. Part B (captures, then its spec) is carried out to the next `/release-groom` (operator, 2026-11-22: "I am fine with carry part B out of v1.45.0"); part C E10–E11 stay live-owed until B exists. Plan 3 is trimmed to M1 (shipped v1.44.2) and M2 (`467e1de0`, live check). Plan 5 is trimmed to detector A, dashboard D, child B (LIVE-VERIFIED) and child C (running). The rest moves out: multi-project M3, M4 and stall-recovery parts 1, 3, 5 become carried items for the next `/release-groom`. They go to v1.46.0 only by displacing a not-started plan, because v1.46.0 is already over its 5-plan cap. **Red-team gate (operator, 2026-11-21: "yes"):** after 2c, 2b and web-console C land, Fable plus a blind Astra pass red-team the release's new trust boundaries offline ([`v1.45.0-red-team-gate`](plans/v1.45.0-red-team-gate.md)); no P0/P1 finding may be open when the release PR opens. It is a gate item, not a plan.

**v1.45.0 plan 1:** [`remote-promote-approval`](plans/v1.45.0-remote-promote-approval.md) (back from the backlog 2026-11-18, operator picked it with multi-project records, the SSH console, the travel bundle and stall recovery; displaced `argocd-ha-zero-downtime-upgrade`): approve a CI-green, not-yet-deployed commit from a Claude cloud session or a Slack button and the hub runs `make hub-deploy REF=<sha>` itself. DRAFT; spec review and intent pending.

**v1.45.0 plan 2:** [`service-password-travel-bundle`](plans/v1.45.0-service-password-travel-bundle.md) (operator, 2026-11-07: "is there a secure way to send make show-service-passwords to me if I travel"; "yes, write a spec for option 2"). The hub age-encrypts the `show-service-passwords` output for each enrolled laptop's key into iCloud Drive whenever it changes; the laptop decrypts it with a Keychain-held identity. Never plaintext on disk or in a message. Tailscale (pull over ssh) is plan 3.

**v1.45.0 plan 3:** [`multi-project-records`](plans/v1.45.0-multi-project-records.md) (operator, 2026-11-16: "should OOB repos managed the same way as k3d-manager project? also there no easy way to see the work for dirused or anything OOB project"; "yes, you can turn the multi-project idea to v1.45.0"). Each out-of-band repo (first: dirused) keeps its own bugs, plans, ideas, progress and release tags under the same process; k3d-manager keeps the tooling and one roll-up view: a project registry, `codex-dispatch start --project`, a `repo` field on ledger rows with WIP per project, `bug-tally` and the vectordb exporter scanning each registered repo, and a project dropdown plus a Projects overview on the dashboards. DRAFT: spec review and intent pending. Displaced `service-password-tailnet-read` to the ordered backlog, position 1.

**v1.45.0 plan 4:** [`web-console-ssh-behind-cloudflare-access`](plans/v1.45.0-web-console-ssh-behind-cloudflare-access.md) (operator, 2026-11-17: Remote Control must be re-enabled after every Claude restart and "may not be totally safe"; "go as you suggested"). A browser SSH console to the M5 and M4 for the operator only: Cloudflare Access with one GitHub identity and 2FA (GitHub Mobile or an authenticator app), an outbound `cloudflared` connector per machine, a loopback-only `sshd` that accepts only Access short-lived certificates, login lands in `tmux new -A -s work` so Claude Code survives restarts, and a `revoke` emergency stop. Was v1.43.11 plan 3, never dispatched. Critical: refresh, blind spec review, intent approval and a dispatch go. Displaced `remote-promote-approval` to the ordered backlog, position 1 (a shell on the M5 from anywhere covers promoting while away).

**v1.45.0 plan 5:** [`dispatch-stall-recovery`](plans/v1.45.0-dispatch-stall-recovery.md) (operator, 2026-11-14: "go with your recommendation"). When a dispatch hangs, stop it safely, have headless Claude diagnose it and write a correction paid from the API key, ask the operator Approve/Deny in Slack with the correction shown, then resume; a Stall recovery row on the Agent Dispatch dashboard. The detection half ships in the v1.44.1 patch (`docs/bugs/2026-11-14-dispatch-stall-a-detector.md`).

**v1.45.0 plan 6, carried out (operator, 2026-11-22: "go ahead for that"; not dispatched, placed at the next `/release-groom`; was a cap exception, operator 2026-11-20):** [`make-up-app-none`](plans/v1.45.0-make-up-app-none.md): `make up APP=none` launches bare ACG nodes (no k3s, hub, Vault, ArgoCD or apps), the first step of decoupling apps from `make up`. Follow-on plan (not v1.45.0): `OS=linux|win` and `NODE_COUNT` 2-5. SPEC rev 3; blind review and intent pending.

### Candidate milestone — v1.46.0

**Cloud-request trust and operator acceptance.** The cloud bridge treats write access to the
`cloud-requests` branch as enough to submit a request, and `requested_by` is unsigned. v1.46.0
authenticates the submitter, lets one request route its Slack notices to an approved channel, and
turns the operator's manual acceptance checks into repeatable scenarios with evidence. Branch
`k3d-manager-v1.46.0`, cut from `main` after v1.43.2 merges.

Bug fixes carried into v1.46.0 (operator, 2026-10-12; found when the OrbStack upgrade restarted the hub):
- `docs/bugs/2026-10-12-vault-unseal-watchdog-gives-up-while-vault-boots.md` (P2): the watchdog retries for up to a minute while Vault boots.
- `docs/bugs/2026-10-12-hermes-has-no-vault-sealed-sensor.md` (P3): a read-only `vault_seal` Hermes sensor; no repair.
- `docs/bugs/2026-10-12-orbstack-update-is-invisible-to-monitoring.md` (P3; **moved to v1.43.7 on 2026-10-25**, prerequisite of v1.43.9 plan 5): Hermes publishes OrbStack's version and `orbctl update --check` hourly; email-only `OrbStackUpdateAvailable` alert and an "OrbStack upgraded" dashboard annotation. Phase 2 (scheduled unattended `orbctl update`) waits for both Vault fixes and an operator-approved restart window.
- Added 2026-10-15 (triage):
  - `docs/bugs/2026-10-13-hermes-alert-delivery-probe-unknown-hides-error.md` (P2): `alert_delivery`
    shows `unknown` with no reason. Two later docs about the same symptom were merged into it.
  - `docs/bugs/2026-10-15-offline-suite-failing-no-email-after-40m.md` (P2): start with read-only checks
    of the rule, ALERTS and Alertmanager state.
  - `docs/bugs/2026-10-15-bug-tracking-stacked-chart-cross-comparison-readability.md` (P3): the same
    dashboard as the lifecycle row.

| Spec | What it adds |
|---|---|
| [`v1.46.0-cloud-request-submitter-authentication.md`](plans/v1.46.0-cloud-request-submitter-authentication.md) | Verify which agent submitted a request before the action and argument allowlists run. |
| [`v1.46.0-cloud-request-slack-notification-routing.md`](plans/v1.46.0-cloud-request-slack-notification-routing.md) | A request may name an approved channel alias; nothing else changes the global `SLACK_CHANNEL_ID`. |
| [`v1.46.0-operator-acceptance-automation.md`](plans/v1.46.0-operator-acceptance-automation.md) | An acceptance harness with explicit oracles; pilot on the k3dm Tests dashboard. |

Also in v1.46.0, as a how-to rather than a spec: an inventory of every request channel (Slack,
cloud bridge, Hermes, CLI, local agents) and how each is authorized today (see
[Engineering-contract gaps](#engineering-contract-gaps-assessed-2026-10-10)).
[`v1.46.0-bug-lifecycle-dashboard.md`](plans/v1.46.0-bug-lifecycle-dashboard.md) was folded into
v1.43.0 and is superseded. On 2026-11-22 (grooming, operator chose Claude's and Fable's pick) `bounded-index-metrics-diagnostics`
and `bug-lifecycle-metrics` moved to the ordered backlog, so v1.46.0 holds five plans: the three above plus travel-bundle
iPad SSH and tailscale (plans 6 and 7 below). Remote-promote 3a/3b went to the ordered backlog, positions 1 and 2 (grooming 2026-11-22, operator: no swap).

**v1.46.0 plan 6 — moving out (operator, 2026-11-26: "plan 6 as you recommended"):** to be placed at the next `/release-groom` (2026-11-29) as a v1.47.0 candidate together with v1.45.0 plan 4 part B (Cloudflare Access captures, operator-attended at home, then spec, Fable + Astra review, go). Reason: it is blocked on part B, and plan 7 (Tailscale) already gives the iPad a path into the Macs that does not depend on cloudflared. Original entry:

**v1.46.0 plan 6 (cap exception, operator 2026-11-21: "can we add iPad air ssh plan into v1.46.0 as an extra one. I consider it as part of travel bundle"):** [`v1.46.0-travel-bundle-ipad-ssh.md`](plans/v1.46.0-travel-bundle-ipad-ssh.md) (SPEC v1.1 2026-11-21; intent approved, D1-D3 = (a); proof P1-P4 then blind review pending; implemented in v1.46.0). The iPad Air reaches service passwords as a travel-bundle client without holding a decryption key: Safari (browser-rendered SSH, no app or key on the iPad) logs in to the M4's web-console sshd (v1.45.0 plan 4: part A console sshd, part B Cloudflare Access, part C TOTP gate) and runs `make console-show-passwords` there (pager, timeout, tmux scrollback cleared). Depends on v1.45.0 plan 4 parts B and C landing and live-verifying; critical (internet-facing interactive path), so dispatch needs the operator's go. Source: `docs/ideas.md` row 2026-11-21 (service-password access from non-macOS devices).

**v1.46.0 plan 7 (cap exception, operator 2026-11-22: "put tailscale in v1.46.0 side by side with iPad SSH plan"):** [`v1.46.0-tailscale-break-glass-access.md`](plans/v1.46.0-tailscale-break-glass-access.md) (moved from v1.48.0 plan 5; spec only, scope revision owed before intent approval). An operator-only tailnet gives the iPad Air a second way into the Macs that does not depend on cloudflared, plus macOS Screen Sharing so a TCC or Keychain dialog on a clamshelled Mac can be answered while travelling (2026-11-22 password-bundle hang). Enrollment, system-extension approvals and live rollout need the operator at home and a separate go. Source: `docs/ideas.md` row 2026-11-22 (iPad-only travel GUI path).

### Candidate milestone — v1.46.1 (patch)

**Folded into v1.47.1 (groom 2026-11-29, operator: "Retarget to v1.47.1"):** v1.46.1 was never cut. Its 18 bugs now read
`**Triage:** patch → v1.47.1` and `**Branch:** k3d-manager-v1.47.1`; v1.47.1 is cut from `main` after v1.47.0 merges, with the
batches below unchanged.

**Bug-fix release from the 2026-11-25 triage** (operator, 2026-11-25: "go with patch release v1.46.1"). Branch
`k3d-manager-v1.46.1`, cut from `main` after v1.46.0 merges. Bug fixes only; batched by file, one dispatch per batch
(Luna implements, Flash takes docs-only parts). Argon classified each doc blind; Claude verified.

| Batch | Bugs | Priority |
|---|---|---|
| A1 `bin/k3dm-codex-dispatch` | `docs/bugs/2026-11-17-open-count-ignores-linked-review-role.md`, `docs/bugs/2026-11-18-codex-dispatch-status-project-task-state-unknown.md`, `docs/bugs/2026-11-18-dispatch-stall-scan-skips-project-version-dirs.md`, `docs/bugs/2026-11-20-agy-resume-violation-false-positive-after-coordinator-commit.md`; added by the 2026-11-25 evening triage: `docs/bugs/2026-11-18-codex-dispatch-project-version-above-release-hides-k3d-manager-tasks.md`, `docs/bugs/2026-11-18-codex-dispatch-branch-scheme-project-version-is-branch-name.md`, `docs/bugs/2026-11-18-codex-dispatch-non-semver-highest-tag-resets-project-version.md`, `docs/bugs/2026-11-18-codex-dispatch-multi-project-low-findings.md`, `docs/bugs/2026-11-18-codex-dispatch-resolve-version-slug-reused-across-projects.md` | P2, P3 (5) |
| A2 rule violations | `docs/bugs/2026-11-25-ci-copilot-cli-installed-unpinned-latest.md` (A08), `docs/bugs/2026-11-18-hub-recovery-root-token-in-jq-argv.md` (A02) | P3 |
| A3 ops tooling | `docs/bugs/2026-11-23-dr-drill-teardown-ignores-failed-cluster-delete.md`, `docs/bugs/2026-11-20-machine-setup-antigravity-cli-refuses-unowned-agy.md`, `docs/bugs/2026-11-19-prometheus-auth-proxy-has-no-standalone-installer.md`, `docs/bugs/2026-11-25-dr-drill-preflight-snapshots-clone-takes-15-minutes.md` (evening triage; Argon P2, costs ~15 min per drill) | P2 |
| A4 Hermes | `docs/bugs/2026-11-18-hermes-approve-repropose-voids-digest-and-expiry-checks.md` (fix before v1.46.0 plan 1's approval gate depends on the Hermes approval path) | P3 |
| B small | `docs/bugs/2026-11-21-host-disk-free-panel-always-red.md`, `docs/bugs/2026-11-21-hub-deploy-bats-catch-up-test-races-git-index-lock.md` | P3 |

The same triage sent 6 bugs to the next `/release-groom` as v1.47.0 candidates, 42 to the backlog (each pulled into a release that
already touches its file) and `docs/bugs/2026-11-18-lib-foundation-file-locks-no-signal-cleanup-or-stale-recovery.md` (P2) upstream to
lib-foundation.

The evening triage (operator, 2026-11-25: "go with your recommendation";
[proposal](grooming/2026-11-25-triage-proposal.md)) added the 6 bugs above, which brings v1.46.1 to the 10-P3 cap, carried 14 bugs to v1.47.0 and
closed 6 P3s passed over at two groomings. The 27 backlog bugs keep their backlog lines.

### Candidate milestone — v1.47.0

**Cut 2026-12-02** (operator: "move plan 2 and 5 to Sunday gromming. cut the v1.47.0 release") with plans 1 (cloud-bridge Tier 2), 3 (agy dispatch agent) and 4 (five-hour window usage) plus the carried bugs that landed. Plan 2 (Slack agent dispatch, first slice; P3 and P5 proven) and plan 5 (coordinator rotation trial) are carried to the 2026-12-06 groom.

**Bugs carried here (2026-11-25 evening triage, not counted toward the 5-plan cap):** 14 docs with
`**Triage:** carry → v1.47.0`, including `docs/bugs/2026-11-23-promote-mover-trusts-any-pushed-ref.md` (Argon P2:
all-skipped check runs count as green, a gate bypass; first in line at the v1.47.0 groom).

**Cloud-bridge Tier 2 dispatch** (operator, 2026-10-17). Branch `k3d-manager-v1.47.0`, cut from
`main` after v1.46.0 merges. Split out because v1.43.4 is bug-fix-only, v1.43.5 and v1.46.0 are at
their five-plan caps, and this plan depends on v1.46.0's submitter authentication. Plan 1 of 5 is
[`cloud-bridge-e2e-sandbox`](plans/v1.47.0-cloud-bridge-e2e-sandbox.md): a cloud session may run
`make-e2e-sandbox` (Tier 2 against an existing sandbox; `e2e-sandbox-provision` stays refused)
under the `cloud-runner` token, with a sandbox lock on every Tier 2 entry path, no lifecycle
overlap, pattern redaction of job output, and a Slack notice per run. It reverses v1.41.0's
explicit exclusion of `e2e-sandbox`.

Plan 2 (operator, 2026-10-23: "let's do v1.46.0"; placed in v1.47.0 because v1.46.0 is at its cap and
this depends on its submitter authentication): **agents in Slack threads, first slice.**
`@codex dispatch <spec>` and `@gemini review <task>` from the operator's Slack identity run through
the relay, the webhook allowlist and `make codex-dispatch`, and each agent replies in the thread when
its step finishes. Design and limits: [agents working together in Slack
threads](#candidate-theme--v2x-agents-working-together-in-slack-threads). Spec: [`slack-agent-dispatch-first-slice`](plans/v1.47.0-slack-agent-dispatch-first-slice.md) (rev 1, 2026-11-28; blind review, then intents).

Plan 3 (operator, 2026-10-24: "we should also track each agent's 5-hour session comsuption in agent
dispatch dashboard in a proper rlease"): [`dispatch-agent-five-hour-window-usage`](plans/v1.47.0-dispatch-agent-five-hour-window-usage.md).
A **Session windows** row on the agent dispatch dashboard shows each agent's 5-hour and 7-day used
percent, from Codex rollout files and the statusline's usage cache (no API call, no credential),
and how much of the 5-hour window each Codex dispatch used. agy shows "no source" until it has
one. Depends on v1.43.8's Claude cost-by-reference plan.

Plan 4 (operator, 2026-10-24: add Gemini 4 Argon "into current workflow"): [`dispatch-agy-agent`](plans/v1.47.0-dispatch-agy-agent.md).
`make codex-dispatch AGENT=agy` runs a spec on `agy` (default `gemini-4-argon-medium`, validated
against `agy models`) through the same worktree, ledger and land flow as Codex. A commit by the agent
makes the task unlandable, and side-by-side runs of one spec land only one. `gemini.sh` reads its
models from `agy models` instead of a stale hardcoded list.

Plan 5 (operator, 2026-11-29 `/release-groom`: "Go as you suggested"): **web console part B**,
[`v1.51.0-web-console-b-captures`](plans/v1.51.0-web-console-b-captures.md) — Cloudflare Access and the per-machine tunnel,
capture plan then outline (6 captures done, 5 partial, 6 not started; the rest need the Cloudflare Access dashboard, walked
through with `/wizard`). It displaces the coordinator rotation trial, which moved to v1.48.0 plan 5.

**Groom 2026-11-29 (Fable blind reviews of plans 3-5, all NEEDS FIXES):** plan 3 is mostly built by v1.45.0 plan-quotas and
is rewritten as a delta; plan 4 is about 80% landed by v1.43.6 and is rewritten as two children (a: `gemini.sh` reads
`agy models`, fixing the recurrence in `docs/bugs/v1.23.0-bugfix-gemini-sh-agy-model-drift.md`, P2; b: dashboard `agent`
filter). Their "Depends on" lines become one-dispatch-per-file serialisation (shared exporter and dashboard files).
**v1.47.0 is now at its five-plan cap.**

**Carried enabling work, outside the cap ([rule](process/rules.md#enabling-work), operator 2026-11-28):** the [web console part B capture kit](plans/web-console-b-capture-kit.md), a child of carried v1.45.0 plan 4 part B: children a1 (Terra) + b (Flash), then a3, then a2 (Luna); delivers `bin/k3dm-wcb-capture`. Briefly slotted as plan 2 on 2026-11-28 and reclassified the same day; it never blocks the v1.47.0 release.

**Codex role-attribution telemetry (2026-10-27):** Extend v1.47.0's existing
[session-window plan](plans/v1.47.0-dispatch-agent-five-hour-window-usage.md)
with Coordinator / Worker / Unattributed views for independently linked Codex
sessions and measured tokens; show shared Codex quota at pool level only (not a
fabricated per-model split). Keep stale/missing readings, legacy sessions and
unpriced sessions visible, with coverage denominators. No new plan slot or
implementation approval.

**Quota-aware coordinator rotation amendment (2026-10-27):** The same v1.47.0
[coordinator trial](plans/v1.47.0-coordinator-rotation-trial.md) and
[session-window telemetry](plans/v1.47.0-dispatch-agent-five-hour-window-usage.md)
now specify independent Claude/Codex quota pools, explicit shared Sol+Luna Codex
capacity, advisory worker reserve, source-freshness-aware admission, and durable,
idempotent operator-controlled Opus ↔ Sol handoffs with worker/worktree, approval,
verification and run-state reconciliation. Missing reset/source data stays unknown;
no automatic failover or vendor-side quota reservation is claimed. No additional
v1.47.0 slot is consumed; implementation requires separate dispatch approval.

**Multi-vendor Agent Dispatch telemetry amendment (2026-10-27):** The existing
[session-window usage](plans/v1.47.0-dispatch-agent-five-hour-window-usage.md)
and [coordinator-rotation](plans/v1.47.0-coordinator-rotation-trial.md) plans
now explicitly handle any vendor/runtime/model, distinguish coordinator from
worker, preserve missing or stale usage as unknown, and enable evidence-grounded
Sol → Luna versus Opus → Sonnet/Haiku comparisons. No new plan slot; no CLI
credentials, provider APIs or live changes authorized. Retain backwards-compatible
legacy metrics and avoid treating subscription quota as API token cost.


### Candidate milestone — v1.48.0

**Cloud-bridge offline test diagnostics** (operator, 2026-10-23: "update docs/roadmap to include
their specs"). Branch `k3d-manager-v1.48.0`, cut from `main` after v1.47.0 merges. Plan 1 of 5 is
[`cloud-bridge-offline-test-run-diagnostics`](plans/v1.48.0-cloud-bridge-offline-test-run-diagnostics.md):
a reader-scoped cloud action returns the most recent recorded offline test run, with its failing
suites, missing stages and bounded, redacted failure reasons. No test runs remotely, and no raw log
leaves the laptop. It follows the 2026-10-20 `test-all` alerts the operator could not triage while away.

Plan 2 (operator, 2026-10-23: "go ahead") is
[`command-ledger-and-cluster-reconciliation`](plans/v1.48.0-command-ledger-and-cluster-reconciliation.md):
every webhook job gets a command id, an explicit target and a lease (retries return the first job;
a lost job is `lost`, not `failed`), and a read-only per-cluster desired/observed record reports
stale signals and drift. No auto-repair in this slice. It follows the 2026-10-23 tunnel, shared
`observability-acg` and snapshot-age bugs. Design review pending before dispatch.

Plans 3 and 4 (operator, 2026-10-24: "plan those two caveats with proper release"):
- **Coordinator activity analysis.** [`coordinator-activity-analysis`](plans/v1.48.0-coordinator-activity-analysis.md)
  reads Claude Code transcripts to test the 2026-10-24 impression that a Claude bug sweep uses the
  weekly quota slowly. Plan 3 no longer depends on the coordinator rotation trial.
- ~~**Codex as coordinator.**~~ Swapped out at the 2026-11-29 groom (operator: "Accept, swap into v1.48.0"): no spec
  and it depends on trial data that does not exist yet; now ordered backlog item 19.

Plan 4 (swapped in at the 2026-11-29 groom, operator "Accept, swap into v1.48.0"; Fable rank 1): **operator "waiting on
you" queue**, with the 2026-11-17 "needs you" idea merged in. One read-only list of everything waiting on the operator
(pending intents, `**Waiting on:** live check` / `operator decision`, PRs awaiting merge, exited-not-landed dispatches,
a red CI head), shown in tmux and as a push notification; first slice is the CI-red hook. Additive and opt-in only: it
never edits the operator's tmux configuration. Spec to write (`docs/plans/v1.48.0-operator-waiting-queue.md`).

Plan 5 (`tailscale-break-glass-access`) moved to v1.46.0 as plan 7 (operator, 2026-11-22); [`v1.46.0-tailscale-break-glass-access`](plans/v1.46.0-tailscale-break-glass-access.md).

Plan 5 (moved from v1.47.0 at the 2026-11-29 groom, operator "Go as you suggested"): [`coordinator-rotation-trial`](plans/v1.47.0-coordinator-rotation-trial.md).
Fable's 2026-11-29 review: coordinator handoff and attribution already landed; the remainder is the activity ledger
(`bin/k3dm-coord`, F1–F4); F5–F7 (pool reservations, fencing, ownership epochs) move to an ideas row. Rewrite before
intents; plan 3 above no longer depends on it: it reads Claude Code transcripts. Plan 4's dependency is unchanged.

Plan 6 (cap exception, operator 2026-12-02: "if possible I think we should get plan 2 into v1.48.0 for completion"; chose
the exception over displacing plan 3): [`slack-agent-dispatch-first-slice`](plans/v1.47.0-slack-agent-dispatch-first-slice.md),
carried from v1.47.0 plan 2. A Slack message `codex dispatch <slug>` in the hub channel becomes an Approve card; on approval
the m4 runner starts the dispatch. P1 (threaded card) and P3 (event routing) proven live 2026-12-02; P2/P4 open; child specs
A/B/C to write after the rev 3 Neon findings are checked. **v1.48.0 holds six plans (cap exception).**

**Release scope (operator, 2026-12-04: "yes"):** v1.48.0 ships plans 1–4, plan 6 child A1 (`17ee02e6`, hub dispatch records and route policy) and the unplanned commit-email allowlist guard. Plan 5 (coordinator rotation trial) and plan 6 children A2, A3, B and C are carried out; v1.49.0 already holds five plans, so the 2026-12-06 groom places them by displacing a not-started plan or parks them in the backlog.

### Candidate milestone — v1.49.0

**Shopping-cart's last feature release (operator, 2026-12-07):** plan 2 (feature flags, children A-D) is completed here;
after v1.49.0 merges, shopping-cart repos take security fixes only.

**Release scope (operator, 2026-12-06: "That's fine"):** v1.49.0 ships the specced work: plans 1, 4 and 5 children already landed or live, plan 2 children A and B, plan 3 A0a/A0b/A0b1/A0c, D1a and D1, the four P2 bugs triaged at the 2026-12-06 groom, and lane items L235 and L232. Plan 2 children C (dashboard) and D (`k3dm-flag`), plan 3 D2 (agent-reported reads) and plan 5 A3 (dashboard) carry to v1.50.0.

**Scope update (Claude, 2026-12-09, operator "The other follow your suggestions"):** plan 2 children C (`feature-flags-c-rollout-health-dashboard`, `8694353e`) and D (`feature-flags-d-k3dm-flag`, `969c1cbf`) landed on this branch and **ship in v1.49.0**. Carried to v1.50.0 (not started or draft): `component-inventory-a3-dashboard` (plan 5 A3), `dispatch-prior-art-a0-hub-lookup-transport`, `dispatch-prior-art-usage`; `feature-flags-first-slice` is superseded by its landed children A–D. Release blockers before the release PR: the /ask codex sandbox egress P1 (fix spec 2026-12-09), the /ask docker-socket P1 proof decision, and the readonly-kubeconfig P1 live E3; lane L232 dispatched 2026-12-09.

**Cloud-bridge Vault health** (operator, 2026-10-23, same request). Branch `k3d-manager-v1.49.0`, cut
from `main` after v1.48.0 merges. Plan 1 of 5 is
[`cloud-bridge-vault-health`](plans/v1.49.0-cloud-bridge-vault-health.md): one fixed reader-scoped
action, `vault-status`, for `hub` or `hostinger` only. It separates sealed, unreachable, Kubernetes
API down and ESO failing, with no token and no unseal. It follows the 2026-10-20 Hostinger 502 incident.

Plan 2 is [`feature-flags-first-slice`](plans/v1.49.0-feature-flags-first-slice.md) (operator,
2026-10-23: "go for it"): flagd on the ACG sandbox only (stage 1; Hostinger is a later, gated one-line stage), one `basket-cart-summary` flag in
`shopping-cart-basket`, per-variant metrics and a rollout-health dashboard, and `make flag-set` recording
each flip on the v1.48.0 command ledger. Depends on v1.48.0 and on v1.43.7's cross-repo dispatch.

Plan 3 of 5 is [`dispatch-prior-art-usage`](plans/v1.49.0-dispatch-prior-art-usage.md) (operator, 2026-10-26). It records advisory lookup results in the task ledger, distinguishes agent-reported reads from retrieved candidates, validates citations in landed commit trailers, and adds release-scoped usage and outcome-correlation measures to Agent Dispatch. It depends on the v1.43.7 dispatch contract and v1.43.9 retrieval quality probe. Read reports are self-reported; agent session files are out of scope and require separate approval. Low-volume outcome comparisons are correlation only and show denominators, with no conclusions below n=30.

**Plan 4 of 5 — Host control-plane lifecycle management** (operator, 2026-10-26: "go ahead to do that"). [`host-control-plane-lifecycle-management`](plans/v1.49.0-host-control-plane-lifecycle-management.md) defines a deterministic launchd-supervised host controller independent of Hermes, webhook, cloud-bridge and OrbStack. Phase 1 collects functional evidence and permits only bounded local recovery; Phase 2 detects cloudflared security advisories, distinguishes installed/running versions, stages approved immutable Hermes/webhook/bridge revisions and package-manager cloudflared updates, requires operator approval for disruption, verifies routes and supports bounded rollback. Coordinates with the v1.43.9 heartbeat P2, v1.48.0 Tailscale break-glass and v1.55.0 HermesNotRunning plan, avoiding competing restart authorities. Documentation approval does not authorize deployment or unattended updates. **v1.49.0 has four planned slots assigned.**

**Plan 5 of 5 — Platform component inventory and lifecycle intelligence** (operator, 2026-10-26). [`platform-component-inventory-lifecycle-intelligence`](plans/v1.49.0-platform-component-inventory-lifecycle-intelligence.md) inventories desired/installed/running versions and provenance across Mac hosts, hub, Hostinger, ACG and applications; correlates security advisories, support status and compatibility constraints; publishes source-freshness-aware read-only reports and Platform Lifecycle observability. All upgrades remain observe/recommend only in this initial slice; host-controller and GitOps executors require separately authorized deployment policies. **v1.49.0 is now at its five-plan cap.**

### Candidate milestone — v1.50.0

**Direction (operator, 2026-12-07: "go for it"):** after v1.49.0 ships, shopping-cart is **frozen** (security fixes
only; no new features) and kept as the realistic workload for **Kubernetes break-fix practice**, which becomes the
v1.50.0 theme, private first. First slice: [`k8s-break-fix-first-slice`](plans/k8s-break-fix-first-slice.md) — three
scenarios from real bug-doc faults (inject + check scripts) on a disposable local k3d cluster. v1.50.0 is at its cap,
so the next `/release-groom` picks the plan it displaces (candidate: merge with the node-tunnel fault drill). Travel
planning is dropped.

**Groom 2026-12-06 (operator):** all five plans are 5–8 weeks old with no spec review, so each is marked **refresh before the branch opens**. Four P3 bugs carry here: the agent-skills dashboard layout, frontend CI that signs but never attests, and the two bash 3.2 test-only failures (webhook and dev-hub, one batch).

**Docs drift detection.** Facts that can be derived from code (module tables, route tables,
make targets, line counts) move into generated blocks that `make docs-regen` rewrites and
`make docs-check` gates in CI and pre-commit. Standing docs declare the code they describe with a
`covers:` line, and a weekly Hermes digest posts to Slack each doc whose covered code has changed
substantially since the doc was last edited; far-behind docs get a drafted bug doc. Hermes never
edits a doc. Hermes also publishes per-doc drift to the hub Pushgateway for a new Grafana
"Docs Health" dashboard, with one `info` rule that fires if the check stops running. Prompted by the 2026-10-09 audit that found all four sampled docs stale.

Scope: [`v1.50.0-docs-drift-detection.md`](plans/v1.50.0-docs-drift-detection.md). Also queued for
v1.50.0: [`v1.50.0-cve-remediation-terminal-notifications.md`](plans/v1.50.0-cve-remediation-terminal-notifications.md),
the automatic paper-cut loop (spec to come: `docs/plans/v1.50.0-paper-cut-loop.md`; replaces the node-tunnel drill, see below),
[`v1.50.0-alert-intake-draft-bugs.md`](plans/v1.50.0-alert-intake-draft-bugs.md) (a long-firing or recurring alert drafts a bug doc outside the repo for the operator to promote), and
[`v1.50.0-autonomous-incident-investigation.md`](plans/v1.50.0-autonomous-incident-investigation.md) (advanced from v2.0.x). v1.50.0 is at its five-plan cap; test-metrics log retention moved to v1.54.0 on 2026-10-29.

**Scope change (operator, 2026-12-12: "ok, go with your suggestion"):** the automatic paper-cut loop (ideas row 2026-12-12) takes plan 3's slot, because session friction that is not captured when it happens is lost; the node-tunnel fault drill moves to v1.51.0 (rev 2 redesign of the fault in progress, after the k3s source at v1.32.0+k3s1 showed the rev 1 fault cannot hit the incident's dial path).

**Confirmed (operator, 2026-12-14):** the paper-cut loop stays in v1.50.0: "we should complete this in v1.50.0. if we move to v1.51.0 then 5 plans there will be affect. we can slow on v1.50.0 release as right now we have multiple projects going on". No release date pressure.

**Confirmed (operator, 2026-12-14):** incident investigation children B and C also stay in v1.50.0, not a later release: "We don't want to keep delaying plans. Finishing at this release so we don't have any burden".

**Scope closed (operator, 2026-12-14: "Yes for all"):** no new work enters v1.50.0 from this date, except urgent (P0, P1) and security bugs and fixes that an in-flight plan needs.

### Candidate milestone — v1.51.0

**Plans v1.51.0 (5 of 5):** [`v1.51.0-console-mac-test-runner`](plans/v1.51.0-console-mac-test-runner.md); [`v1.51.0-remote-promote-3a-cloud-request-card`](plans/v1.51.0-remote-promote-3a-cloud-request-card.md); [`v1.51.0-cve-post-remediation-rescan-verification`](plans/v1.51.0-cve-post-remediation-rescan-verification.md); [`v1.51.0-agent-page-stays-current`](plans/v1.51.0-agent-page-stays-current.md); [`v1.51.0-web-console-b-captures`](plans/v1.51.0-web-console-b-captures.md)

Moved to v1.53.0 (operator, groom 2026-12-13): the node-tunnel fault drill; it had come in on 2026-12-12 while this release was full.

**Status 2026-12-15 (Claude):** no plan dispatched yet; every spec has had its blind reviews folded in ([spec review loop](process/verification-and-review.md#spec-review-loop-from-draft-to-dispatch)). Web console B: the c8 capture fix already shipped in v1.47.0 (`bca42756`); waits on an operator capture sitting. Promote 3a: rev 3, Q3a/Q3b/Q6r answered 2026-12-15; one Neon re-review, then intents. Agent page: rev 3, intents approved 2026-12-15, ready to dispatch. M2 runner: rev 2, Q3/Q4 answered 2026-12-15; captures C1-C8, then intents. CVE re-scan: rev 2 rebuilt on the daily full Trivy scan, Q6-Q8 answered 2026-12-15; CAP-4 (operator) and CAP-5, one Neon re-review, then intents.

**Lead item (operator, 2026-12-10: "yes, that's a good to do", choosing option (a) "web console part B first in
v1.51.0"): finish the browser SSH console.** Part B of
[`v1.45.0-web-console-ssh-behind-cloudflare-access`](plans/v1.45.0-web-console-ssh-behind-cloudflare-access.md)
(Cloudflare Access + GitHub 2FA + per-machine tunnel; remaining captures in
[`v1.51.0-web-console-b-captures`](plans/v1.51.0-web-console-b-captures.md), then its spec) and part C's live checks.
Parts A (live-verified 2026-11-21) and C (verified offline 2026-11-22) are done. Why: the operator's iPad SSH app trial
ended; promotes and demo-host steps need a terminal away from home. The iPad SSH plan
[`v1.46.0-travel-bundle-ipad-ssh`](plans/v1.46.0-travel-bundle-ipad-ssh.md) follows once B and C are live-verified.
Displaced to keep the cap (Claude, 2026-12-10): `codex-model-routing-and-efficiency` moves to v1.52.0
(optional, not started); the next groom confirms.

**Second item (operator, 2026-12-10: "yes" to adding it next to the web console): the Slack promote path.** Finish
parts 3a and 3b of [`v1.45.0-remote-promote-approval`](plans/v1.45.0-remote-promote-approval.md): the Slack request card
([`v1.51.0-remote-promote-3a-cloud-request-card`](plans/v1.51.0-remote-promote-3a-cloud-request-card.md)) and the TOTP-signed relay
approval ([`remote-promote-3b-relay-totp-signed-approval`](plans/remote-promote-3b-relay-totp-signed-approval.md)),
3a rev 3 (2026-12-15, reviews folded), 3b DRAFT v1 since 2026-11-22, unreviewed; then the operator installs and enrols the promote-authority daemon at the hub
console ([`promote-authority`](howto/promote-authority.md)) and one live trial promote. Parts 2a-2e are verified offline
(2b live). Found 2026-12-10: the Slack card path assumed to exist did not. Displaced to keep the cap (Claude,
2026-12-10): `v1.54.0-per-suite-test-metrics` moves to v1.52.0 (not started); the next groom confirms.

**The public agent page stays current** (operator, 2026-12-13: "yes" to moving the bug-count plan and giving this its slot). A check fails the release PR when
the page no longer matches the repository, in either language; the operator approves the text before it is published. Scope:
[`v1.51.0-agent-page-stays-current.md`](plans/v1.51.0-agent-page-stays-current.md).

Moved to v1.52.0 (2026-12-13, displaced by the agent page check): the bug-count questions plan.

**One test job at a time on the M2** (operator, 2026-12-14: "I think we should plan dispatch task to mult-node earlier (m2, m4, and m5) so we can lower the burndon of m4", then "yes" to this slot). Test
runs and planted-fault runs go to the M2 in a sealed container, and back to the M4 when the M2 is away. First step of running work on several Macs; the M5 and whole worker tasks follow once this is proven. Scope:
[`v1.51.0-console-mac-test-runner`](plans/v1.51.0-console-mac-test-runner.md) (was ordered backlog position 25).
Moved to v1.52.0 (operator, 2026-12-14, displaced by the M2 test runner): the Engineering Decision Digest.
Moved to the ordered backlog, position 23 (operator, groom 2026-12-13; via v1.52.0): [`codex-model-routing-and-efficiency`](plans/codex-model-routing-and-efficiency.md).

Also queued: [`v1.51.0-cve-post-remediation-rescan-verification.md`](plans/v1.51.0-cve-post-remediation-rescan-verification.md) — correlate each deployed immutable digest and targeted CVE list with a fresh post-deployment scan; distinguish “applied and healthy” from “CVE eliminated” in Grafana. Coordinate with v1.50.0 terminal notifications.

Moved to v1.54.0 (operator, groom 2026-12-13; via v1.52.0): per-suite test metrics.

Bug carried here (triage 2026-10-15): [`repeated-cve-remediation-needs-research`](bugs/2026-10-13-repeated-cve-remediation-needs-research.md) (P2 research), alongside the rescan spec.

**Order (operator, 2026-12-14: "yes"):** until Thu 2026-12-17 14:00 PST only tw-stock (quota). From Thursday: the two P0s (c2 port 6443, then MinIO rotation d1 → d1a) and the M2 test runner spec; week of 2026-12-21: Vault a2 and part b (renewal and alert, live well before 2027-01-14) and Slack admin child 2 (P1), with the agent page rev 2 and the web console part B captures while a laptop session is available (before 2026-12-31); January: Slack promote path, CVE rescan, web console part B build. Security and P0/P1 work takes no plan slot; at most one heavy and one medium piece at a time.

**Release pull request (operator, 2026-12-20: "go ahead to open v1.51.0 PR").** In it: Slack promote path part 3a, agent page check, CVE rescan children A and B, and the security track. Not in it: the M2 test runner (not built), the rest of web console part B, and CVE rescan C and D. Where these go is the operator's decision at the groom of 2026-12-20.

v1.51.0 is **full at 5 of 5 plans**: web console part B, Slack promote path, agent page check, M2 test runner (replaced the Decision Digest, operator 2026-12-14), CVE rescan. Branch `k3d-manager-v1.51.0` cut from `main` at `decd29f0` on 2026-12-14.

### Candidate milestone — v1.51.1

**Bug-fix release (operator, 2026-12-23: "I forgot one rule I made for us: bug batch to be in a patch version, which is v1.51.1 instead of v1.52.0", then "go with your recommendation"):** the P2 bug batches ship here. Branch `k3d-manager-v1.51.1` was cut on 2026-12-23 from `k3d-manager-v1.52.0` at `393745e6`. One-time exception: small additions that were already on that branch ship with it (monthly process-size report, test-run lock, dispatch from a project repository, model price rows). No plan slot.

**Bug batches before the M2 runner (operator, 2026-12-21: "v1.52.0 - go ahead to start those"):** while capture C7 waits for the operator, the P2 bug batches start first; plan [`v1.52.0-p2-bug-batches`](plans/v1.52.0-p2-bug-batches.md) (34 bugs, 10 batches, security first). The M2 runner follows when C7 is captured.

**Exception plan, outside the 5-plan count (operator, 2026-12-20: "I want to make an exception on this as th will affect how PR or review to be effective. I'd like to see it being implmented rather than wait for next Sunday grooming"):** process-size and PR-efficiency check (ideas row 2026-12-20 "Monthly process-size check"): approval cards, `rules.md` size, Luna resumes per landed plan, and per PR the time to merge, pushes after opening and review rounds. Child A spec: `docs/plans/process-size-check.md`. Child B (operator, 2026-12-20: "can we combine this with the previous request?", after the video's tragedy-of-the-commons chapter): enforced limits on shared budgets, narrowed (operator cards, 2026-12-20: "Wait, max 30 min (Recommended)"; "Smaller B (Recommended)", after Claude's counter that the evidence is thin and a whole-session lock would block too much): an m4 lock on test runs only (push test gate, `cargo test`, `bats`, land tests), waiting at most 30 minutes; a GitHub API floor in the 2 bulk readers (process-size, adversary-checks agent-files) through one small helper per repo (corrected 2026-12-20: Claude's first list also named dispatch-metrics, which makes no GitHub calls; operator card: "Two plus a shared helper"); the monthly report shows m4 contention, and the lock is dropped if two months show none. Spec: `docs/plans/shared-budget-limits.md` (written).

### Candidate milestone — v1.51.2

**Bug-fix release (operator, 2026-12-24, "yes"):** the rest of the P2 bug batches, 4b (`dispatch-prune`) and 5 to 10; plan [`v1.52.0-p2-bug-batches`](plans/v1.52.0-p2-bug-batches.md). v1.51.1 ships batches 1, 2, 4a and 3.

**All of them before the release (operator, 2026-12-26):** "I don't want to keep pushing to next patch release. let's get those 26 bugs fixed then release v1.51.2". Nothing of batches 4b to 10 moves to v1.51.3.

### Candidate milestone — v1.52.0

**Started 2026-12-24 (operator: "you cn start with plan 2 - M2 test runner"):** branch `k3d-manager-v1.52.0`, cut from `k3d-manager-v1.51.2` and kept beside it in its own folder; it takes `main` in after v1.51.2 merges. First work: the M2 test runner, child A.

**Content since 2026-12-23 (operator):** the five plans, and the unfinished rest of three v1.51.0 plans (M2 test runner, CVE rescan C and D, web console part B). The bug batches moved to v1.51.1. The branch is cut again from `main` after v1.51.1 merges.

**Moved to v1.51.1 as an exception (operator, 2026-12-23: "yes"), with [`claude-sessions-on-the-dashboard`](plans/claude-sessions-on-the-dashboard.md):** a throwaway vCluster target ([`throwaway-vcluster-target`](plans/throwaway-vcluster-target.md)), `make vcluster-up` and `make vcluster-down`: own k3d cluster, own kubeconfig, no contact with the hub. Spec by the other Claude session, reviewed here before dispatch.

**Order (operator, groom 2026-12-20: "let's do cleanup first then we work on our 5 plans"):** first the open P2 bugs (48 on 2026-12-20, many triaged to v1.50.1, which was never cut), in batches by file; then the five plans below.

**Exception release (operator, groom 2026-12-20: "that's interesting! I thought we already finish everthing in v1.51.0. we don't want to have this plans delay at all. I'd like this is an exception release. cleanup all our debt than move on to next"):** v1.52.0 pays the debt before anything new: (1) the open P2 bugs; (2) the unfinished rest of three v1.51.0 plans, without a new slot: [`v1.51.0-console-mac-test-runner`](plans/v1.51.0-console-mac-test-runner.md) (children A and B; child C, bats files and planted faults, added by the operator 2026-12-27: "yes"), [`v1.51.0-cve-post-remediation-rescan-verification`](plans/v1.51.0-cve-post-remediation-rescan-verification.md) (children C and D), [`v1.51.0-web-console-b-captures`](plans/v1.51.0-web-console-b-captures.md) (part B spec and build); (3) then the five plans.

**M2 test runner first (operator, 2026-12-20: "we should prioritize distribute tasks across aviable laptop: m2, m4, and m5", then "yes"):** the two children of [`v1.51.0-console-mac-test-runner`](plans/v1.51.0-console-mac-test-runner.md) go ahead of the bug batches. Next step: capture C7 (operator at the m2: lid closed, then Wi-Fi off, during a job), then dispatch child A. Real worker tasks on the m5 come after it, with their own spec (separate clone, CPU limit, no access to the hub's credentials; ideas row 2026-12-12 "Multi-machine dispatch").

**Groom of 2026-12-27 (operator: "yes"):** [`v1.52.0-fable-review-on-api-credit`](plans/v1.52.0-fable-review-on-api-credit.md) joins as the first plan, since the API credit ends on 2027-01-05; `memory-bank-selective-vector-indexing`, not started, moves to position 1 of the ordered backlog. Nine open P2 bugs come in, grouped by file; six security bugs go to the security track, with the security agent.

**Release before the last bug repairs (operator, 2026-12-29: "yes"):** all five plans are built, so v1.52.0 is released now. The seven open P2 bugs of the groom of 2026-12-27 move to the bug-fix release v1.52.1, which comes before v1.53.0. Web console part B is not in v1.52.0; its new place is decided at the groom of 2027-01-03.

**Plans v1.52.0 (5 of 5):** [`v1.52.0-fable-review-on-api-credit`](plans/v1.52.0-fable-review-on-api-credit.md); [`v1.52.0-engineering-decision-digest`](plans/v1.52.0-engineering-decision-digest.md); [`v1.52.0-bug-count-query-translation`](plans/v1.52.0-bug-count-query-translation.md); [`v1.52.0-gemini-embedding-usage-quota-visibility`](plans/v1.52.0-gemini-embedding-usage-quota-visibility.md); [`v1.52.0-scheduled-dr-drill`](plans/v1.52.0-scheduled-dr-drill.md)

**Full at 5 of 5 plans** (operator, groom 2026-12-13): bug-count questions, index provenance dashboard (moved to v1.55.0 on 2026-12-26 for the automatic recovery drill), Engineering Decision Digest (since 2026-12-14, operator "yes"; engineering work tracking moved to v1.53.0), Gemini embedding usage, selective memory-bank indexing. Moved out at that groom: per-suite test metrics (to v1.54.0) and Codex model routing (to the ordered backlog). The counts inside the paragraphs below are from 2026-10-15.

**Bug-count questions in plain English.** Slack count questions that miss the regex router are
translated by the model into a small query object (releases, priority, state, Filed date range),
validated against a closed schema, and answered by `bug-tally`. The model never sees a bug doc or
produces a number, and every reply states what was counted. Amended 2026-10-12 (operator): a follow-up in the same
Slack thread (`ask-docs how about v1.43.2`) reuses the thread's query with the named field changed,
and count replies list the docs they counted instead of `Sources: none`. Split into a patch release because
v1.50.0 is at its five-plan cap (Claude, 2026-10-10); it also needs the v1.46.0 Filed date. Scope:
[`v1.52.0-bug-count-query-translation.md`](plans/v1.52.0-bug-count-query-translation.md).

**Weekly DR drill, unattended** (operator, 2026-10-11). A GUI LaunchAgent on the M2 runs the drill
on Sunday 05:00 in an explicit unattended mode. That mode requires the `enforce` Keychain guard,
refuses on a locked keychain, never widens an ACL, and writes a failed result on refusal so
`DRDrillFailed` fires the same day. The M4 pulls and publishes daily, so the M2 never holds the data
repo key. Scope: [`v1.52.0-scheduled-dr-drill.md`](plans/v1.52.0-scheduled-dr-drill.md).
Moved here from v1.55.0 on 2026-12-26 (operator: "yes"), in exchange for the vector database dashboard: the request is from 2026-10-11, and the published drills are 25, 24, 10 and 18 days apart instead of 7. Two bugs come along: [`teardown`](bugs/2026-11-23-dr-drill-teardown-ignores-failed-cluster-delete.md) and [`publish cannot be repeated`](bugs/2026-12-08-dr-drill-publish-cannot-retry-metrics-push-after-commit.md).


(Moved from v1.51.0, operator, 2026-12-14; Work Tracking needs it, so it comes first.) **Engineering Decision Digest** (operator, 2026-10-11). One digest answers: what did I request,
which requests became specs, what did Claude and Codex complete, what changed without my explicit
approval, and which decisions wait on me. Approval is recorded **in the spec** (`**Approval:**
explicit|standing|pending` header) and on agent commits (`Approval:` trailer, or `spec <path>` to
inherit an approved spec), enforced by a new `commit-msg` hook and derived from git by
`scripts/decision-digest.py`. Surfaces: `make decision-digest`, a "k3dm Decision Digest" Grafana
dashboard (incl. spec approval by release) and an `/ask-docs` fast path. Scope:
[`v1.52.0-engineering-decision-digest.md`](plans/v1.52.0-engineering-decision-digest.md).
**Gemini embedding API usage and quota visibility** (operator, 2026-10-15): instrument actual embedding HTTP attempts including retries and 429s, cache reuse, durable Pacific-day totals, and optional operator-configured daily cap; show trends and unknown quota explicitly in existing VectorDB dashboard. Scope: [`v1.52.0-gemini-embedding-usage-quota-visibility.md`](plans/v1.52.0-gemini-embedding-usage-quota-visibility.md). v1.52.0 is now **3 of 5 plans**.

(In the ordered backlog since the groom of 2026-12-27.) **Selective memory-bank RAG indexing** (operator, 2026-10-15): index allowlisted current `memory-bank/` context as stable, content-hashed chunks with source provenance, safety exclusions, advisory retrieval semantics, and correct file-vs-chunk metrics. Complements the same-release index provenance and Gemini quota specs. Scope: [`memory-bank-selective-vector-indexing.md`](plans/memory-bank-selective-vector-indexing.md). v1.52.0 is now **4 of 5 plans**; scheduling remains subject to operator triage.

Bug carried here (triage 2026-10-15): [`vectordb-corpus-axis-fractional-ticks`](bugs/2026-10-15-vectordb-corpus-axis-fractional-ticks.md) (P3), the same dashboard as the provenance spec.

PR lifecycle history moved to v1.54.0 on 2026-10-29 (over the five-plan cap).

### Patch release — v1.52.1 (released 2027-01-01, PR #180)

Bug-fix only (operator, 2026-12-29: "sounds good. let's get v1.52.1 started"). Branch `k3d-manager-v1.52.1`, comes before v1.53.0. Eight P2 bugs:

- Specified 2026-12-29: [webhook called down although it answers](bugs/2026-12-21-webhook-down-five-hours-overnight.md); [vCluster plugin works on the active cluster](bugs/2026-12-23-vcluster-host-context-is-checked-but-not-used.md); [OrbStack alert text and roadmap test](plans/v1.52.1-orbstack-text-and-roadmap-test.md) (two bugs)
- To specify: [board line and waiter after /clear](bugs/2026-12-25-board-line-and-waiter-are-gone-after-clear.md); [nothing outside notices a dead hub](bugs/2026-12-10-hub-no-off-host-liveness-or-power-alert.md); [Tailscale policy file](bugs/2026-12-15-tailscale-policy-file-missing-live-tag-kgi-rules.md) (security track); [platform-ops applies not every rotator](bugs/2026-12-29-platform-ops-does-not-apply-every-rotator.md) (security track, operator decision)

### Patch release — v1.52.2 (released 2027-01-02, PR #185)

Bug-fix only, after v1.52.1. Four bugs (operator, 2027-01-01: "ok"). First item (operator, 2026-12-31: "then we can leave for the next bug fix"): [shop services lose the mesh after a server restart](bugs/2026-12-31-shop-services-lose-the-mesh-after-a-server-restart.md). Then: [the CVE scan of Argo CD cannot send its alerts](bugs/2026-12-27-argocd-cve-scan-alerts-need-curl-missing-in-image.md); [the end of a critical alert is told up to two hours late](bugs/2027-01-01-the-end-of-a-critical-alert-is-told-up-to-two-hours-late.md); [the embedding counter stops after one busy database](bugs/2026-12-31-embedding-counter-stops-for-five-minutes-after-one-busy-database.md).

### Candidate milestone — v1.53.0

**Plans v1.53.0 (5 of 5):** [`v1.53.0-slack-commands-and-messages-through-one-interface`](plans/v1.53.0-slack-commands-and-messages-through-one-interface.md); [`v1.53.0-node-tunnel-fault-drill`](plans/v1.53.0-node-tunnel-fault-drill.md); [`v1.53.0-engineering-work-tracking`](plans/v1.53.0-engineering-work-tracking.md); [`v1.53.0-claude-usage-one-place`](plans/v1.53.0-claude-usage-one-place.md); [`v1.53.0-model-quota-planning-four-pools`](plans/v1.53.0-model-quota-planning-four-pools.md)

**Weekly model quota planning across four pools** (operator, 2026-12-17: "Do A"; landed by 2027-01-17): one `make quota-status` table and pace alert for Claude, Codex, agy Gemini and agy Claude/GPT-OSS, building on the Claude usage plan; a manual four-pool table runs at each Sunday groom until then. Scope: [`v1.53.0-model-quota-planning-four-pools.md`](plans/v1.53.0-model-quota-planning-four-pools.md).

**Slack commands and messages through one interface** (operator, groom 2026-12-20; landed by 2027-01-20): [`v1.53.0-slack-commands-and-messages-through-one-interface.md`](plans/v1.53.0-slack-commands-and-messages-through-one-interface.md).

**Moved out of v1.53.0 (operator, groom 2026-12-20: "Move Mac protection out (Recommended)"):** carried by [`adversary-checks-v0.2.0-macs-and-prompt-attacks`](plans/adversary-checks-v0.2.0-macs-and-prompt-attacks.md) on the security track, landed by 2027-01-20; what it does not cover stays a backlog row.

**Mac workstation protection for the three operator MacBooks** (operator, 2026-10-23; three Macs since the M5 arrived, operator 2026-11-10). Everything
security-related so far watches the cluster: Trivy, cosign and Kyverno at admission, and Falco
(v1.62.0) on Linux nodes only. The laptops get nothing beyond Apple's built-ins. Yet they hold the
login Keychain, the SSH keys and the GitHub tokens, and they run agents that execute code. Malware
that rewrites itself defeats signature checks such as XProtect, so this release relies on allowlists
and watching behaviour instead. It needs no cluster changes and nothing from the v1.46–v1.54 releases.

The three Macs differ in what they hold, so allowlists and alert baselines are per machine: the **M5** is the hub
(k3d cluster, cloudflared, the webhook and Hermes LaunchAgents, Keychain tokens; the highest-value target), the **M4**
is the worker (Claude Code, Codex and agy dispatches, lands and pushes; agents run code here), and the **M2** is the
console (browser, Grafana, SSH terminal; where the web console would be opened). Roll out on the M2 first, then the
M4, then the M5.

| Piece | What it does | Rollout |
|---|---|---|
| Santa allowlist | Blocks any program that is not allowed. A changed binary gets a new fingerprint, so code that rewrites itself is blocked, not missed. | Monitor-only for two weeks on each Mac, then review what it logged. Switch to blocking only after the operator approves. |
| BlockBlock | Alerts when anything installs itself to run at startup, the step almost every info-stealer needs. | Alert only. |
| LuLu | Outbound firewall that asks before a new program connects out, to catch data being sent away. | Allow the agents, Homebrew, git and kubectl first; alert on anything else. |
| osquery | Reports startup items, Keychain access and newly allowed binaries to the hub, so the v2.6.4 triage loop also covers the laptops. | Read-only queries on a schedule, small volume. |
| Keychain hygiene | The login Keychain locks when the laptop is idle; no "Always Allow" on token items. | Checklist in the guide. |

Constraints:
- Installing and configuring the tools is the operator's job. Claude writes the spec, the
  configuration and the guide, and runs no privileged or system-extension change on any of the three Macs.
- Santa stays monitor-only until the operator approves blocking.
- The osquery output must never carry secret values, Keychain item contents or full command lines.
  It sends only names, paths and counts, under the same label rules as the Falco plan.
- Agent sandboxes (the Codex seatbelt and the ssh-config guard) are kept, not replaced.

Deliverables: a `docs/guides/` page for Mac workstation protection, and one plan doc. v1.53.0
holds **4 of 5 plans** (this one, spec not yet written, the fault drill, Engineering Work Tracking below, and Claude usage in one place — `docs/plans/v1.53.0-claude-usage-one-place.md`, operator 2026-12-16, **deadline landed by 2027-01-16**). Branch `k3d-manager-v1.53.0` is cut from `main`
after v1.52.0 merges.

**Node-tunnel fault drill** (moved from v1.51.0, operator, groom 2026-12-13; DRAFT rev 2, intents pending): [`v1.53.0-node-tunnel-fault-drill.md`](plans/v1.53.0-node-tunnel-fault-drill.md) and its two children. File names keep the v1.50.0 prefix until the spec is final.

(Moved from v1.52.0, operator, 2026-12-14: it is built on the Decision Digest.) **Engineering Work Tracking / spec lifecycle** (operator, 2026-10-14). v1.51.0 already has a full five-spec load and ships the Decision Digest approval metrics. Extend that existing collector and dashboard with an **independent implementation status**, verified completion, and per-release five-spec capacity, without mixing bug counts with feature specs. Link from Bug Tracking to the spec view. Specification authored on the current v1.43.2 branch; implementation after v1.51.0 lands. Scope: [`v1.53.0-engineering-work-tracking.md`](plans/v1.53.0-engineering-work-tracking.md). v1.52.0 currently has **1 of 5 plans**.

### Candidate milestone — v1.54.0

**Plans v1.54.0 (5 of 5):** [`v1.54.0-pr-lifecycle-history-and-merge-visibility`](plans/v1.54.0-pr-lifecycle-history-and-merge-visibility.md); [`v1.54.0-unified-knowledge-query-and-plan-cache`](plans/v1.54.0-unified-knowledge-query-and-plan-cache.md); [`v1.54.0-remote-test-for-more-projects`](plans/v1.54.0-remote-test-for-more-projects.md); [`v1.54.0-per-suite-test-metrics`](plans/v1.54.0-per-suite-test-metrics.md); [`v1.54.0-test-metrics-log-retention`](plans/v1.54.0-test-metrics-log-retention.md)

Split 2026-10-29 by Claude: v1.50.0 and v1.52.0 each held six active plans. Overflow from both, with no dependency on v1.53.0.

- [`v1.54.0-test-metrics-log-retention.md`](plans/v1.54.0-test-metrics-log-retention.md): from v1.50.0. That release keeps the operator-advanced incident investigation instead.
- **PR lifecycle history and merge visibility** (operator, 2026-10-27): extend the existing Hermes PR Checks dashboard with bounded 30-day Recently Merged and Closed Without Merge views. Retain current Open PR counts; track authoritative GitHub merge/close timestamps and final observed CI evidence with freshness, not CVE deployment `applied` state or guessed Copilot attribution. Scope: [`v1.54.0-pr-lifecycle-history-and-merge-visibility.md`](plans/v1.54.0-pr-lifecycle-history-and-merge-visibility.md). **v1.52.0 is now full at 5 of 5 plans.** Documentation only; implementation remains operator-gated.

**Unified Engineering Knowledge Query + validated semantic plan cache** (operator, 2026-11-02): one LLM-first, read-only /ask-docs query layer over the entire indexed engineering corpus (bugs, issues, plans, retros, job failures, and selectively indexed context), with Git-revision-scoped complete enumeration for exact lists/counts, bounded semantic retrieval for exploratory questions, provenance, thread follow-ups, and parameterized plan-template caching in existing SQLite/pgvector. No natural-language regex gate; validated typed operations, RBAC and current-source execution remain deterministic. Depends on v1.51.0 bug-query groundwork and v1.52.0 index provenance; no replacement of those specs or automatic fixes. Scope: [`v1.54.0-unified-knowledge-query-and-plan-cache.md`](plans/v1.54.0-unified-knowledge-query-and-plan-cache.md). **v1.54.0 is now at 3 of 5 plans.** Specification only; implementation requires separate approval.

**AI-assisted attack-surface and trust-boundary hardening** (operator request, 2026-11-03): inventory public ingress, cloud-bridge/webhook/Slack authorization, CI and credential boundaries; specify deterministic read-only versus privileged tool checks, untrusted-log/RAG/Slack regression fixtures, network reachability and independent alerting requirements. This is a P1 **documentation-only** hardening scope, not permission to deploy, mutate security policy or automate containment. Reuse v1.59.0 SHA-bound approvals, v1.62.0 Falco runtime detection, v2.2 identity/provenance enforcement, v1.53.0 Mac protection and v1.55.0 offsite watchdog; avoid parallel implementations. Scope: [`security-ai-attack-surface-and-trust-boundaries.md`](plans/security-ai-attack-surface-and-trust-boundaries.md). **On the security track since 2027-01-02** (operator: "yes"): it holds no place in a release and can start at any time.

**Planted faults of security-checks on the M2** (operator, 2027-01-02: "yes"; landed by 2027-02-02): the remote test runner takes a second project and gives back only the verdict. It has the place of the plan above. Scope: [`v1.54.0-remote-test-for-more-projects.md`](plans/v1.54.0-remote-test-for-more-projects.md).

**Per-suite test metrics** (moved from v1.52.0, operator, groom 2026-12-13): [`v1.54.0-per-suite-test-metrics.md`](plans/v1.54.0-per-suite-test-metrics.md) — publish independent BATS/Python suite results with parent-child run correlation, prevent double-counting in Grafana, and preserve existing test exit-code semantics. **v1.54.0 is now full at 5 of 5 plans.**

### Candidate milestone — v1.55.0

**Plans v1.55.0 (5 of 5):** [`v1.55.0-hermes-not-running-recovery`](plans/v1.55.0-hermes-not-running-recovery.md); [`v1.55.0-hostinger-offsite-hub-watch`](plans/v1.55.0-hostinger-offsite-hub-watch.md); [`v1.55.0-vectordb-index-provenance-dashboard`](plans/v1.55.0-vectordb-index-provenance-dashboard.md); [`v1.55.0-hub-data-backup-integrity`](plans/v1.55.0-hub-data-backup-integrity.md); [`v1.55.0-dr-drill-dashboard`](plans/v1.55.0-dr-drill-dashboard.md)

**Hermes self-recovery via the webhook.** When `HermesNotRunning` fires, Alertmanager routes it to a
new webhook route that diagnoses the Hermes LaunchAgent with a fixed routine (no model): not loaded,
interpreter missing (reports the `brew install`), mid-cycle, or on cooldown are reported only;
otherwise it runs `launchctl kickstart` at most once an hour. Every outcome posts to Slack. Prompted
by the 2026-10-09 exit-78 outage.

Scope: [`v1.55.0-hermes-not-running-recovery.md`](plans/v1.55.0-hermes-not-running-recovery.md).

**Offsite hub watch from Hostinger.** Hostinger runs two independent checks of the hub: a blackbox
probe of a public endpoint (`argocd.3ai-talk.org/healthz`) and a one-series `/federate` read of the
hub Prometheus. When both fail, `HubExternallyUnreachable` sends email at 10 minutes and SMS at 30.
When only the Prometheus read fails, `HubPrometheusUnreachable` sends email. A stale Hermes
heartbeat alerts only while the hub is reachable. Planned downtime takes a `make hub-watch-silence`
maintenance silence. Scope:
[`v1.55.0-hostinger-offsite-hub-watch.md`](plans/v1.55.0-hostinger-offsite-hub-watch.md).

**VectorDB indexing provenance and freshness dashboard** (operator, 2026-10-15): distinguish last attempt, last successful indexing, runtime duration, tracked/fetched Git SHA and last fully indexed SHA; do not infer successful indexing from `noop` or zero backlog. Scope: [`v1.55.0-vectordb-index-provenance-dashboard.md`](plans/v1.55.0-vectordb-index-provenance-dashboard.md). Complements v1.46.0 bounded read-only index diagnostics. Moved here from v1.52.0 on 2026-12-26 (operator: "yes"), in exchange for the automatic recovery drill.

v1.55.0 is **full at 5 of 5 plans** (also `v1.55.0-dr-drill-dashboard.md`, `v1.55.0-hub-data-backup-integrity.md`); the next v1.55.0 item goes to v1.56.0.

### Candidate milestone — v1.56.0

**Plans v1.56.0 (5 of 5):** (unwritten) Monthly in-place hub rebuild; (unwritten) Maintenance page instead of the Cloudflare error page; [`v1.56.0-e2e-unified-runner-command`](plans/v1.56.0-e2e-unified-runner-command.md); [`v1.56.0-code-map-for-agents`](plans/v1.56.0-code-map-for-agents.md); [`v1.56.0-hermes-says-when-a-repair-worked`](plans/v1.56.0-hermes-says-when-a-repair-worked.md)

**A small code map for agents** (operator, 2026-12-19: "our scale is small so we can borrow the idea to build our own one"; landed by 2027-01-19): one command answers "who calls this?" in a few lines instead of a text search and whole files; a trial with ten questions decides whether it stays. Scope: [`v1.56.0-code-map-for-agents.md`](plans/v1.56.0-code-map-for-agents.md).

**Hermes says when a repair worked** (operator, 2026-12-19: "will it report back to slack for the issue fixed?"; landed by 2027-01-19): after a repair the operator approved, one Slack message once Hermes sees that the fault is gone. Today only "executed" and, after 15 minutes, "the fault still holds" are posted. Scope: [`v1.56.0-hermes-says-when-a-repair-worked.md`](plans/v1.56.0-hermes-says-when-a-repair-worked.md).

Both items are from the operator, 2026-10-17. No specs have been written yet. Branch
`k3d-manager-v1.56.0`, cut from `main` after v1.55.0 merges.

**Monthly in-place hub rebuild.** The weekly drill restores into a separate drill cluster, so it
never exercises the in-place path. That path is the restarts of hub dependents after the restore
(Keycloak, Grafana, argocd-server, OpenLDAP) and the `make up` steps that read restored data. It is
where the 2026-10-16 LDAP admin-bind bug lived
(`docs/bugs/2026-10-16-cluster-up-ldap-seed-admin-bind-invalid-credentials.md`).

The first rebuild is the 2026-10-29 drill. After that, the hub is rebuilt in place once a month,
attended, from the operator's tmux shell (the Keychain must be readable). The scope:

- A runbook, with a fresh export taken immediately before the rebuild.
- An ArgoCD API token reissue step, because a rebuild invalidates every token.
- The result is published to the Pushgateway: a success flag, the step that failed, and the RTO
  from `_hub_data_record_rto`.
- A "Last in-place rebuild" row on the v1.55.0 DR drill dashboard.
- A `HubRebuildStale` alert after 35 days with no successful rebuild (email, `platform-warning`).

Tests stub the publisher; they never push to the live hub's Pushgateway.

**Maintenance page instead of the Cloudflare error page.** While the hub is down, the public hub
hostnames show Cloudflare's tunnel error (530 / 1033). This applies to a planned rebuild and to an
outage. Instead, a Worker on those routes passes requests to the origin. When the origin is
unreachable, the Worker returns a small static maintenance page.

- The page must carry HTTP **503 with `Retry-After`**, never 200. The v1.55.0 offsite hub watch
  probes `argocd.3ai-talk.org/healthz`; a 200 from the Worker would hide a real outage from it.
- A planned window is switched on explicitly, and pairs with `make hub-watch-silence`.
- The page shows the window's expected end time.
- The Worker is deployed with `make`, like the slack-relay Worker.

Check whether Cloudflare's own custom error pages are available on this plan before choosing the
Worker.

**One E2E command with runner selection** (operator, 2026-10-23). Plan 1 of 5 is
[`e2e-unified-runner-command`](plans/v1.56.0-e2e-unified-runner-command.md): `k3dm e2e-remote
RUNNER=m2|m4|aws` with a validated runner per execution environment, replacing the three separate
E2E commands, with a deprecation path for `e2e-sandbox`. Split out of a v1.43.5 P3 bug, which keeps
only the error-message fix. Design spec; Files and Acceptance are written when v1.56.0 starts.

### Candidate milestone — v1.57.0

**Plans v1.57.0 (1 of 5):** [`v1.57.0-hub-e2e-promotion-gate`](plans/v1.57.0-hub-e2e-promotion-gate.md)

**Infra e2e and promotion gate — the only item in this release** (operator, 2026-10-10). `make
hub-e2e REF=<release branch>` builds a full candidate hub on the M2 from that commit (the M2's
other clusters are stopped for the run), proves it cannot act on the outside world, checks every
required Application, Vault/ESO, Keycloak/LDAP logins, Prometheus rules, Alertmanager, dashboards
and `make smoke`, and records the platform RTO (absorbs the former v1.55.0 full-recovery spec,
option A). `make appsets-reapply` and `make hub-up` then refuse without a passing run for the exact
commit, unless a recorded override is given. Scope:
[`v1.57.0-hub-e2e-promotion-gate.md`](plans/v1.57.0-hub-e2e-promotion-gate.md).

### Candidate milestone — v1.58.0

**Plans v1.58.0 (5 of 5):** [`v1.58.0-scheduled-baseline-loadtest`](plans/v1.58.0-scheduled-baseline-loadtest.md); [`v1.58.0-loadtest-credentials-and-preflight`](plans/v1.58.0-loadtest-credentials-and-preflight.md); [`v1.58.0-operational-quality-dashboard`](plans/v1.58.0-operational-quality-dashboard.md); [`v1.58.0-incident-severity-records`](plans/v1.58.0-incident-severity-records.md); [`v1.58.0-human-effort-per-release`](plans/v1.58.0-human-effort-per-release.md)

**Scheduled baseline load test** (operator, 2026-10-11, after the Checkout Load Test dashboard was
found empty). A light 5–10 VU baseline every 12h keeps the k6 panels filled, plus a full stress run
as a gate for major releases. Moved from the never-cut v1.41.1. Credentials and preflight come
first. Its life is bounded: v2.0.0 retires shopping-cart and v1.61.0 re-points the load test.
Scope: [`v1.58.0-loadtest-credentials-and-preflight.md`](plans/v1.58.0-loadtest-credentials-and-preflight.md),
then [`v1.58.0-scheduled-baseline-loadtest.md`](plans/v1.58.0-scheduled-baseline-loadtest.md).

**Operational quality and incident severity** (operator, 2026-10-12; specs written 2026-10-12). A
"k3dm Operational Quality" dashboard, rolling 30 days, with six headline numbers and targets:
availability ≥99.5%, deployment success ≥95%, DR drill pass rate 100%, automation success ≥90%,
security SLA ≥95%, detection coverage ≥95%; a weekly history of the rates; and a row per severity.
Severity levels: SEV1 hub unavailable or unrecoverable data loss (frequency, recovery time); SEV2
Argo CD unavailable or a production-like app outage (frequency, duration); SEV3 agent task fails or a
monitoring panel misleads (frequency, recurrence); SEV4 minor defect with no operational impact
(backlog, resolution time).
- [`v1.58.0-incident-severity-records.md`](plans/v1.58.0-incident-severity-records.md): bug docs gain a new
  `**Incident:** SEV1–SEV4` line (the existing `**Severity:**` line is left as is) and
  `**Detected by:** alert | sensor | test | human`; the bug-docs exporter counts both over 30 days.
- [`v1.58.0-operational-quality-dashboard.md`](plans/v1.58.0-operational-quality-dashboard.md): hub Prometheus keeps
  3 days and Pushgateway gauges are time-weighted, so a new `bin/k3dm-quality-metrics` computes per-run
  30-day and weekly ratios from durable records (a new webhook deployment ledger, drill results, the
  dispatch ledger, classified bug docs) and pushes the finished ratios. Closed weeks are frozen in a
  `weekly-summary.jsonl` (all weeks shown; `--rebuild` recomputes), and the local ledgers ride in each
  hub-data export, age-encrypted, so the v2 → v3 history survives a lost laptop. Key availability and deployment measures to the
  platform, not shopping-cart, which v2.0.0 retires.

Placed here because its inputs land earlier: bug Filed/Recurred/Verified dates (v1.46.0), CVE
remediation data (v1.50.0), the offsite availability probe and the weekly DR drill (v1.55.0), and
platform RTO (v1.57.0).

**Human effort per verified release** (operator, 2026-10-12; spec written 2026-10-12). One number per
release that passed the v1.57.0 `hub-e2e` gate: how many times the operator had to act. It starts
here so v1.58–v2.x give the baseline that v3.0.0 (multi-agent product team) must push down; it is
the same measure as that section's "coordinator interventions".
- [`v1.58.0-human-effort-per-release.md`](plans/v1.58.0-human-effort-per-release.md): counts explicit approvals (Decision Digest, v1.51.0),
  operator-authored commits, and operator-only steps and agent corrections recorded through a new
  `make log-intervention KIND=… NOTE=…` ledger (git cannot see these); branch-cut-to-merge hours as
  context. Minutes are optional and self-reported. A trend panel on the Operational Quality
  dashboard, one point per verified release.

v1.58.0 is **full at 5 of 5 plans**; the next v1.58.0 item goes to v1.59.0.

**Deferred to v1.59.0:** [`v1.59.0-semantic-change-approval-gate.md`](plans/v1.59.0-semantic-change-approval-gate.md) introduces trusted PR risk classification and SHA-bound approval (P2, approval pending, advisory-first). Authored on the current v1.43.2 branch; do not start implementation before its release is cut and operator approves.


### Candidate milestone — v1.59.0

**Plans v1.59.0 (3 of 5):** [`v1.59.0-e2e-failure-artifacts`](plans/v1.59.0-e2e-failure-artifacts.md); [`v1.59.0-e2e-current-release-head-sync`](plans/v1.59.0-e2e-current-release-head-sync.md); [`v1.59.0-semantic-change-approval-gate`](plans/v1.59.0-semantic-change-approval-gate.md)

**Structured E2E failure evidence**, moved from v1.43.0 (via v1.57.0 and v1.58.0) on 2026-10-12,
when v1.58.0 took the operational-quality bundle. It depends on nothing in that bundle. Scope:
[`v1.59.0-e2e-failure-artifacts.md`](plans/v1.59.0-e2e-failure-artifacts.md). Branch
`k3d-manager-v1.59.0` is cut from `main` after v1.58.0 merges.

Also here (triage 2026-10-15): [`v1.59.0-e2e-current-release-head-sync.md`](plans/v1.59.0-e2e-current-release-head-sync.md),
which makes the E2E preflight test the current release-branch HEAD (renamed from the unversioned
proposal). With the semantic approval gate, v1.59.0 holds 3 of 5 plans.

**Unscheduled P3 backlog** (triage 2026-10-15):
[`argocd-image-updater-dashboard-kpi-alignment`](bugs/2026-10-13-argocd-image-updater-dashboard-kpi-alignment.md),
[`slack-k3dm-alertmanager-behaviour-test-target.md`](plans/slack-k3dm-alertmanager-behaviour-test-target.md).

### Candidate milestone — v1.60.0

Plans written ahead of their release (placed by the roadmap Plans line fix, 2026-12-16).

**Plans v1.60.0 (2 of 5):** [`v1.60.0-admin-remote-codex-dispatch-isolated-test-execution`](plans/v1.60.0-admin-remote-codex-dispatch-isolated-test-execution.md); [`v1.60.0-unfamiliar-app-onboarding`](plans/v1.60.0-unfamiliar-app-onboarding.md)

### Candidate milestone — v1.62.0

Plan written ahead of its release (placed by the roadmap Plans line fix, 2026-12-16).

**Plans v1.62.0 (1 of 5):** [`v1.62.0-runtime-intrusion-detection-falco`](plans/v1.62.0-runtime-intrusion-detection-falco.md)

### Candidate milestones — v1.63.0 and v1.64.0: 30-day SaaS simulation experiment

**Plans v1.63.0 (4 of 5):** [`v1.63.0-saas-sim-workload-and-tenant-model`](plans/v1.63.0-saas-sim-workload-and-tenant-model.md); [`v1.63.0-saas-sim-sealed-chaos-scheduler`](plans/v1.63.0-saas-sim-sealed-chaos-scheduler.md); [`v1.63.0-saas-sim-slo-scorecard-and-cost-ledger`](plans/v1.63.0-saas-sim-slo-scorecard-and-cost-ledger.md); [`v1.63.0-saas-sim-pilot-5-day-run`](plans/v1.63.0-saas-sim-pilot-5-day-run.md)

**Plans v1.64.0 (1 of 5):** [`v1.64.0-saas-sim-30-day-run-and-report`](plans/v1.64.0-saas-sim-30-day-run-and-report.md)

**Proposed 2026-11-07 (operator: "sounds good. go ahead for that").** The question: *could k3d-manager
support the infrastructure operations of a simulated 30-person SaaS company for 30 consecutive days?*
The targets and stop conditions are fixed before the run, and faults are injected unannounced. "No,
because X" is a valid result: it names the next platform investment.

**Placement (Claude, 2026-11-07).** The experiment comes after v1.61.0, when the platform proofs have moved
to the reference app. Shopping-cart is retired at v2.0.0, so a run against it could lose its workload
mid-run. It also comes after v1.62.0, which completes the committed queue. It has two minors so the
harness ships and is piloted before 30 days of hub time are committed.

| Release | Plans |
|---|---|
| v1.63.0 (4 of 5) | [`workload-and-tenant-model`](plans/v1.63.0-saas-sim-workload-and-tenant-model.md), [`slo-scorecard-and-cost-ledger`](plans/v1.63.0-saas-sim-slo-scorecard-and-cost-ledger.md), [`sealed-chaos-scheduler`](plans/v1.63.0-saas-sim-sealed-chaos-scheduler.md), [`pilot-5-day-run`](plans/v1.63.0-saas-sim-pilot-5-day-run.md) |
| v1.64.0 (1 of 5) | [`30-day-run-and-report`](plans/v1.64.0-saas-sim-30-day-run-and-report.md); the branch stays open for the run, and fixes found during it land here |

Operator decisions, made 2026-11-07 ("go for your recommendation"): the hub stays on the laptop, since its
fragility is part of the question; platform releases keep merging during the run, counted as change load;
Hostinger is probe-only and never receives chaos.
Every chaos injector needs its own dispatch go.

### Candidate major — v2.0.0: a real reference workload replaces shopping-cart

**Plans v2.0.0 (2 of 5):** [`v2.0.0-ai-usage-observability-and-finops`](plans/v2.0.0-ai-usage-observability-and-finops.md); [`v2.0.0-ambient-only-retire-sidecar`](plans/v2.0.0-ambient-only-retire-sidecar.md)

**Proposed 2026-10-10 (operator; not yet scoped).** The shopping-cart apps are a demo. Their
replacement is the TwinkleAI real-estate research platform: a Next.js app in its own repo that
answers questions in Chinese or English. It reaches Taiwan open data (`realestate_land`) through MCP,
and keeps a research log. The plan source is the operator's
`房地產生成式 AI × MCP × TwinkleAI 網站 Codex 實作計畫.md`.

**English counts in the research.** The 15 questions each get an equivalent English version, so the
study is 15 × 2 languages × 3 runs = **90 records**, and human scoring doubles. English questions are
mapped to Chinese place names with a fixed district table, not by model guesswork.

Shopping-cart is the platform's acceptance contract today:
- the Tier 1 and Tier 2 e2e tests, and the v1.57.0 promotion gate;
- image signing and Kyverno, loadtest;
- the Keycloak realm, ESO and Vault paths, Dependabot coverage;
- about 100 files in `scripts/`, `bin/` and `scripts/etc/`.

So it is retired only after the new app covers the same platform surfaces. The removal is the
breaking change that makes this a major version.

**Revised 2026-10-10 (operator).** Shopping-cart has served its purpose: it has no real users, and
the nine repos stay public, archived, as the record. So there is no long side-by-side period. It
leaves Hostinger first, which frees the room the new app needs there (about 900m CPU and 3 GiB of
requests on a 2-CPU node). It stays on the hub and ACG only as the e2e target until the new app
takes over.

**Revised 2026-10-30 (operator; Hostinger upgraded).** The operator upgraded the Hostinger node
from 2 CPU to **4 CPU and 16 GB**. That removes the capacity reason for removing shopping-cart first.
Claude read the node read-only that day, with shopping-cart and the full platform stack running:

| | Capacity | Requested by pods | In use |
|---|---|---|---|
| CPU | 4 cores | 1735m (43%) | 437m (10%) |
| Memory | 16 GB | 5200 Mi (32%) | 7543 Mi (47%) |
| Disk | ~193 GB | 54 Gi of PVCs | no disk pressure |

The app's estimate is about 900m CPU and 3 GiB of requests in the 10-10 note, with Next.js and
Postgres only; the LLM and MCP are external APIs. That would take the node to about 66% CPU and 51%
memory requested. Even if every pod hit its memory limit at once, the total would be about 13.6 GB
of 16 GB.

So the app now runs **beside** shopping-cart on Hostinger for the v1.60.0 → v1.61.0 window. The
platform proofs move to the app while the old target still runs, so there is never a gap with
nothing proven. Shopping-cart leaves Hostinger at the end of v1.61.0, once those proofs are green
against the app. The 10-10 rule still holds: no long side-by-side period.

**Revised 2026-11-08 (operator: "only if we have room for twinkle app").** Shopping-cart is retired
only if the node lacks room for the app. The v1.61.0 proofs still move to the app, but removing
shopping-cart becomes a capacity decision: re-read the node's requests and in-use figures, read-only,
with both apps running. If the app has its headroom, shopping-cart stays on Hostinger, the hub and ACG
as a second reference app, and v2.0.0 is not needed. If the app does not fit, shopping-cart is removed
from Hostinger at the end of v1.61.0 and v2.0.0 retires it from the hub and ACG, as planned.

To watch while both run:
- Monitoring is the largest consumer, at about 1.5 GB in use; its retention grows first.
- CPU limits are already 203% of the cores, so loadtest runs against either app are scheduled, not
  continuous.

**Timing, revised 2026-10-10 (operator).** The two tracks are independent until they meet at
v1.60.0. App specs and the M1 `tools/list` spike live in the app repo and touch no cluster, so they
may start any time, in the gaps while agents work k3d-manager batches. M2 and later are not run in
parallel with the platform releases. The v1.57.0 gate stays mandatory for every infra promotion and
is never weakened for the app. Deploying the app onto the platform (v1.60.0) waits for v1.57.0 to
ship and for app M1. v1.57.0 and v1.58.0 are written workload-agnostic, so v1.61.0 re-points them
by editing lists, not code.

| Step | Where | Scope |
|---|---|---|
| App M1–M4 | app repo, its own versions; may start any time | 20 plan tasks in 4 milestones of at most 5 specs. Start with a live `tools/list` spike that records TwinkleAI's real tool schema as a fixture. Bilingual from M1: `next-intl`, zh-TW default, a message-file parity test, and a `locale` field on QueryLog. Postgres, not SQLite, so it fits the hub's DR export. |
| v1.60.0 | k3d-manager | Starts when app M1 is near done. Onboard the app on Hostinger beside shopping-cart (revised 2026-10-30: the 4 CPU / 16 GB node fits both). Before onboarding, re-read node requests read-only and confirm about 0.9 CPU / 3 GiB of headroom. Onboard: ApplicationSet, own namespace, Keycloak client, Vault/ESO secrets (the TwinkleAI and LLM keys), signed image under Kyverno, Grafana research dashboard, small requests with memory limits. |
| v1.61.0 | k3d-manager | Re-point the platform proofs from shopping-cart to the app: e2e Tier 1/2, the promotion gate, loadtest, hub-data DR inventory, Hermes e2e triage. Then, once they are green against the app, re-read node capacity with both apps running (revised 2026-11-08). If the app has its headroom, shopping-cart stays. If not, confirm read-only that nothing on Hostinger still depends on shopping-cart (loadtest targets, alert rules, dashboards), and the operator removes shopping-cart from Hostinger (moved here from v1.60.0, 2026-10-30). |
| v1.61.1 | k3d-manager | Bug-fix-only patch (operator, 2026-10-12): bug-doc status cleanup. Also the docs/issues vs docs/bugs taxonomy research ([`2026-10-13`](bugs/2026-10-13-docs-issues-versus-bugs-taxonomy-research.md), triage 2026-10-15). Walk every open `docs/bugs/` doc and set a status the Bug Tracking dashboard can read — close what shipped and was proven, mark what was withdrawn, keep real open work open. Done when the dashboard's open counts match the real backlog. |
| v2.0.0 | k3d-manager | Conditional (2026-11-08): only if the v1.61.0 capacity check removes shopping-cart from Hostinger. Retire shopping-cart from the hub and ACG, with no soak period. Remove the AppSets, Keycloak realm, Vault paths, `shopping_cart.sh`, tests and alerts; archive the nine `shopping-cart-*` repos. |

Release splits, new patches, and dropped milestones must update `docs/release-milestones.json` in the same commit as the roadmap change.

**Unfamiliar-app onboarding (proposed 2026-10-11).** Before TwinkleAI is onboarded by hand, test the
platform against an app it has never seen: a Bolt.new-generated app, exported to its own repo and
onboarded cold. The headline metric is manual interventions (target 0 long-term), with 100%
deployment success for supported templates and functional + operational e2e, including
observability onboarding. Generating the app may start any time; deploying it waits for v1.57.0.
Scope: [`v1.60.0-unfamiliar-app-onboarding.md`](plans/v1.60.0-unfamiliar-app-onboarding.md).

What the platform loses: the multi-service mesh traffic, RabbitMQ and Stripe payment flows. Keep one
of those only if a platform feature still needs it to prove itself.

### Candidate tool — dirused: Windows disk usage and purge, from one node across many machines

**Proposed 2026-11-06 (operator).** A private C#/.NET tool in its own
repo, independent of v2.0.0 and of k3d-manager's version numbers. M1 runs in a gap between releases; the main work starts after v1.56.0 and pauses during v1.57.0's e2e and gate work. It is also the pilot for the intent workflow:
a real request from draft to verified software. Reads ship before deletes; `/autopurge` ships last on
its own go. Development on Vagrant with VirtualBox, multi-node tests on ACG AWS; both are proven first.
Scope: [`dirused-windows-disk-usage-tool.md`](plans/dirused-windows-disk-usage-tool.md).

### Candidate theme — v2.x: AI diagnostics and healing gateway

**Proposed 2026-10-10 (operator; not yet scoped).** After v2.0.0 the platform has a real application
to protect. This theme closes the loop between what the platform already observes and validates
and what it can safely do about it:
**diagnose → propose fix → policy approval → execute → retest → audit.**
Starts only after v2.0.0 is stable, never in parallel with the v1.4x releases.

| Layer | Exists today | Gap |
|---|---|---|
| Application | TwinkleAI app from v2.0.0 (API, Postgres, Kubernetes) | none at v2.0.0 |
| Observability | Prometheus, Grafana, Alertmanager, Loki, Pushgateway | app-level metrics (v1.60.0) |
| Validation | e2e Tier 1/2, v1.57.0 promotion gate, nightly offline suite, smoke, DR drill | re-pointed at v1.61.0 |
| Gateway | Hermes triage and bug drafts, webhook action allowlist, cloud-bridge roles, v1.50.0 alert intake, v1.55.0 Hermes self-recovery | one MCP tool server, an LLM provider adapter, an explicit policy engine |
| Providers | Claude, Codex, Gemini, each wired separately | one interface; per-provider scoring on recorded incidents |
| Remediation | Slack approval (pull model), Codex dispatch | the full loop, with retest and audit |

**Guardrails (non-negotiable):**
1. Read-only first: the first release diagnoses and proposes only. The model's MCP tools read
   metrics, logs and ArgoCD state, nothing else.
2. Technically reversible is not operationally safe. Each executable action is a **contract**:
   an allowlist entry, runtime preconditions, a post-action verification, and a documented rollback,
   or escalation where rollback is not reliable. Anything touching secrets, Vault, data, or cluster
   lifecycle always needs human approval.
3. Policy is code with tests. The model never decides whether its own action is allowed.
4. Every action is followed by a retest with the existing e2e and smoke checks. A failed retest
   rolls back or escalates to a human.
5. An append-only audit record of diagnosis, proposal, approver, action and retest result.
6. Providers are swappable, Claude is the default, and models are compared on recorded incidents,
   never live ones.

Initial action contracts (each precondition is drawn from an incident on this platform):

| Action | Preconditions | Verification |
|---|---|---|
| Restart an unhealthy pod | Replica redundancy (Hostinger is one node; a single replica means downtime); failure evidence; retry budget not spent (a k3s restart over dead kine compaction crash-looped) | Readiness and the app smoke check |
| Retry an ingestion or export job | Idempotent; no active duplicate | Freshness watermark advances (the hub-data export freshness alerts) |
| Sync an ArgoCD Application | Desired revision approved and on the release branch (ApplicationSets once pinned a stale branch); no destructive drift | Synced, Healthy, smoke passes |
| Scale a deployment | Bounded limits; node capacity checked first (a `maxSurge` rollout deadlocked on full requests) | Service available; node requests and memory healthy |

| Step | Scope |
|---|---|
| v2.1 | Gateway with read-only MCP tools; diagnosis and proposals only |
| v2.2 | Policy engine as code, approval flow |
| v2.3 | Execution of allowlisted reversible actions, with retest and audit |
| v2.4 | Provider adapter (Claude, OpenAI, Gemini, local LLM) and the comparison |

### Candidate milestone — v2.2: Agent governance and policy safety baseline

**Plans v2.2.0 (3 of 5):** [`v2.2-agent-identity-capability-enforcement`](plans/v2.2-agent-identity-capability-enforcement.md); [`v2.2-agent-execution-budget-circuit-breakers`](plans/v2.2-agent-execution-budget-circuit-breakers.md); [`v2.2-agent-evidence-provenance-and-threat-detection`](plans/v2.2-agent-evidence-provenance-and-threat-detection.md)

**Proposed 2026-10-27 (operator request; documentation only).** v2.2 already owns
the deterministic policy-as-code and approval stage of the v2.x AI diagnostics
and healing gateway. Reserve three of the maximum five plan slots for controls
that apply to all coordinator/worker vendors, not just Codex. These are distinct
from and must integrate with the existing v2.2 gateway policy contract.

| Plan | Priority | Boundary |
|---|---|---|
| [Agent identity and capability enforcement](plans/v2.2-agent-identity-capability-enforcement.md) | P1 | OS/server-enforced per-task identity, least privilege, fail-closed adapter authorization and auditable operator approval |
| [Agent execution budgets and circuit breakers](plans/v2.2-agent-execution-budget-circuit-breakers.md) | P1 | Bounded depth, retries, time, concurrency, tool actions and measurable spend; durable handoff and stopped-loop evidence |
| [Agent evidence provenance and threat detection](plans/v2.2-agent-evidence-provenance-and-threat-detection.md) | P2 | Independent test/landing evidence, poisoned-RAG resistance, structured redacted lineage and bounded Hermes/Grafana alerts |

**v2.2 now has 3 of up to 5 formal plan slots allocated by these proposals**;
check any future v2.2 policy/approval specs against the five-plan cap rather than
creating duplicate policy engines. Earlier prerequisites are v2.1 read-only gateway,
existing Agent Dispatch, cloud-bridge authorization, VectorDB and Hermes. v2.3
execute/retest/audit and v2.4 provider adapters consume these contracts. No
worker dispatch, permission change or production rollout is authorized by these
documents; separate operator approval and independent negative/E2E verification
are required. The initial boundary is explicit: protect existing services rather
than introduce a new agent-governance daemon or refactor lib-foundation.

### Candidate theme — v2.x: intent interpretation and planning engine

**Proposed 2026-10-15 (operator; roadmap candidate only, not yet scoped or approved for implementation).**
Build a reusable, channel-neutral **intent-to-contract** layer for k3d-manager. It is **not** merely
an enhancement to `find-similar-docs`, nor is it a new unrestricted natural-language command runner.
Its purpose is to translate user requests into **typed, inspectable, verifiable plans** that can
be validated by deterministic code and existing policy gates before any execution.

- **Inputs:** Slack, CLI, authenticated API, and later a customer-facing text/voice interface.
  Voice is an input adapter, not a separate execution authority.
- **Read-only query intent:** identify topic, document kind, dates, release/status and requested
  answer; combine semantic retrieval with authoritative metadata filtering and cited sources.
  Return uncertainty when constraints cannot be grounded. `find-similar-docs` remains a
  similarity-only prior-art tool.
- **Engineering intent:** clarify missing requirements; produce a bounded application or
  infrastructure change contract with scope, acceptance tests, resource limits, security
  constraints, rollout/rollback and estimated work. Present the proposed contract for review.
- **Deterministic validation:** closed schemas, explicit capabilities, input limits, policy/RBAC,
  approval, test evidence and auditable decisions live in code. An LLM may *propose* an intent
  interpretation but cannot grant itself authority or treat a proposed plan as executed.
- **Provider-independent:** reuse the v2.x MCP gateway and provider adapter; start read-only,
  measure correctness on fixed ambiguous/negative query fixtures, and fail closed for unsupported,
  expensive or destructive requests.
- **Reuse existing work:** `v1.52.0-bug-count-query-translation.md` is a narrow predecessor
  (natural language to a validated bug-count query object); do not duplicate it. Build on
  /ask-docs retrieval improvements and the established Git-backed spec/memory-bank conventions.

**Placement / dependencies (2026-10-22 update):** The initial **read-only conversational
operations** slice is now scoped as **proposed v2.5.0**, after the stable v2.0.0 reference workload
and the existing v2.1–v2.4 gateway/policy/execution-contract/provider-adapter sequence.
Scope: [`v2.5.0-conversational-operations-assistant.md`](plans/v2.5.0-conversational-operations-assistant.md).
This consumes no v1.x spec slot and authorizes no implementation. The broader **engineering
intent-to-contract** planner remains a separate later v2.x candidate (minor version TBD);
v2.5.0 may propose read-only operational plans, not launch application builds.

**v3.0.0 dependency:** The multi-agent product team must consume **validated engineering intent
contracts**, not raw prompts that directly launch builds. Its future customer-facing application
factory can add text/voice requirements intake, AI-assisted scope/price proposals, ACG/k3s
verification, acceptance, and portable Git repository handoff (source, tests, memory-bank,
agent instructions). Customer-selected hosting and ongoing operations are separate from the
delivery acceptance contract. These are directional product goals, **not** committed v3.0.0
deliverables or a promise that arbitrary apps can be built for a fixed price.

**Proof before claiming readiness:** Demonstrate a read-only recent-bugs query with explicit
date/release/status constraints, an ambiguous request requiring clarification, a rejected
unauthorized operation, and an engineering request that results in a reviewable spec without
executing it. Later end-to-end application delivery requires deployment, functional/security
tests, handoff, and independent customer-agent continuation evidence.

### Candidate milestone — v2.5.0: Conversational Operations Assistant

**Plans v2.5.0 (1 of 5):** [`v2.5.0-conversational-operations-assistant`](plans/v2.5.0-conversational-operations-assistant.md)

**Proposed 2026-10-22 (operator requested formal roadmap/spec; implementation not yet
authorized).** Build the first stateful, evidence-grounded Slack conversational
operations assistant on top of the gateway, model adapter and policy boundaries
already proposed for v2.1–v2.4. Unlike `/k3dm` typed commands or standalone
Gemini failure analysis, it understands multi-turn context, resolves an exact
job/thread/cluster, issues bounded read-only tool plans validated by code,
and replies with current source evidence, uncertainty and safe next steps.

- **Scope:** [`v2.5.0-conversational-operations-assistant.md`](plans/v2.5.0-conversational-operations-assistant.md) — proposed plan **1 of up to 5** for v2.5.0.
- **Authority:** Slack is the initial interface; model output never grants
  action approval. Existing Make/webhook/cloud-bridge/Hermes remain authoritative.
  No unrestricted shell, autonomous recovery or cluster mutation in this release.
- **Core evidence:** provider-independent context/intent schema, thread-safe
  persistence, deterministic RBAC/tool validation, cited diagnostics and RAG,
  negative/ambiguous-input fixtures, privacy-safe audit and measurable
  correctness/outcome-per-token. A live Slack thread and a real read-only job
  investigation must pass operator verification before closing.
- **Dependencies:** v2.0.0 stable reference app; v2.1 read-only gateway;
  v2.2 policy; v2.3 action contracts (not executable by this feature);
  v2.4 provider adapter. No v1.x slot displacement.
- **Later:** validated engineering intent-to-contract authoring remains a
  future v2.x capability; v3.0.0 multi-agent product team consumes that
  interface. Do not advertise v2.5.0 as a general-purpose app-building agent.

### Candidate milestone — v2.6.0: Autonomous Ticket & Incident Investigation

**Plans v2.6.0 (0 of 5):** none

**Proposed 2026-10-22 (operator requested roadmap placement; not yet an implementation spec).**
Extend the v2.5.0 conversational assistant with a **bounded, evidence-driven investigation
loop** for engineering tickets, runtime alerts and repeatable operational incidents. The
purpose is to reduce operator-led diagnostic prompting, **not** to grant an LLM unrestricted
execution privileges or conflate a plausible explanation with a verified root cause.

**Dependencies / ordering:** v2.0.0 stable reference workload; v2.1 read-only gateway;
v2.2 deterministic policy/RBAC; v2.4 swappable provider adapter; v2.5.0 authenticated,
thread-safe conversational context and cited read-only diagnostics. Reuse v2.3's action
contracts as policy references, but do **not** execute remediation in v2.6.0. Hermes
alert-driven triage, cloud-bridge allowlisted tools, RAG + Git history, and the existing
issue/bug/spec lifecycle are predecessors, not features to rebuild.

**Phased delivery within the v2.6.x series** (each patch/minor slice gets an independent
task spec and follows the maximum-five-plan-docs-per-release rule):

| Slice | Deliverable | Acceptance boundary |
|---|---|---|
| v2.6.0 | Ticket/alert intake and **structured investigation case** with source identity, severity, evidence links, deduplication, missing-context detection and ownership | Ingest a known incident and preserve provenance; no automatic bug-file mutation or alert acknowledgement |
| v2.6.1 | **Bounded hypothesize → read-only diagnostic → evaluate** loop, with competing hypotheses, deterministic allowlisted tool selection, iteration/time/token limits and escalation on inconclusive evidence | Replay incidents from frozen fixtures; unsupported claims and out-of-allowlist actions fail tests |
| v2.6.2 | Evidence-backed findings report with confidence calibration, alternatives considered, safe next actions and draft bug/spec handoff for human review | Independent evaluator checks findings against held-out ground truth; no self-certified root cause |
| v2.6.3 | Operational evaluation and Grafana dashboard: root-cause correctness, abstention quality, investigation completeness, latency, tool budget, human corrections and cost per accepted diagnosis | Operator-approved live *read-only* investigations plus correlated evidence; synthetic replay cannot be labeled live-verified |

**Investigation contract (design requirements):**
1. Input: authenticated Slack ticket/thread, GitHub issue or Hermes alert; normalize a
   stable case ID, incident window, affected cluster/repo and source provenance. Preserve
   existing permissions and refrain from assuming all channels are enabled.
2. Gather: read-only Prometheus/Alertmanager/ArgoCD state, approved log summaries,
   Git commits, past `docs/{bugs,issues,plans}` and RAG excerpts with source references
   and freshness. Retrieval text and tool outputs are untrusted evidence, never instructions.
3. Reason: explicit hypotheses, evidence-for/evidence-against, and unknowns; a model may
   select from **deterministically validated** read-only tools, but cannot expand its tool
   allowlist, issue arbitrary shell/SSH, bypass cloud-request authentication or grant roles.
4. Control: finite iteration/tool/time/token budgets, circuit breakers, loop detection,
   no-evidence/contradictory-evidence exits, resumable audit state and dedupe across Slack
   retries. Protect secrets, redact logs and avoid high-cardinality metric labels.
5. Report: separate `observed`, `inferred`, `hypothesis`, `unknown` and
   `independently verified`. Record timestamps, evidence links, requests, tool outcomes,
   hypothesis revisions and why investigation stopped. Never report resolved from silence,
   missing telemetry, or a healthy Argo CD status alone.
6. Human boundary: diagnosis/report only. Draft a bug or suggested repair for review,
   but **no autonomous code changes, merges, syncs, pod restarts, secret reads, permission
   grants or write-side cloud-bridge calls**. Existing v2.3 approval-and-retest workflow
   remains separately authorized.
7. Evaluation: frozen historical incident replay with held-out root causes, injected
   missing/stale/contradictory evidence, duplicate alerts, prompt injection, denial of
   permissions, unreachable tools and runaway-loop attempts. Independent tests are authored
   from acceptance contracts rather than agent implementation; track confidence calibration,
   correct abstentions, human escalation and outcome/token, not just ticket throughput.

**Exit criteria before calling v2.6.x autonomous investigation mature:** measurable
improvement over an operator-directed baseline on the *same* blinded incident corpus;
stable security/authorization boundaries; reproducible independent offline evaluation;
operator-reviewed real incident evidence; and calibrated abstention when evidence is
insufficient. Define numeric quality thresholds after a baseline and sample-size review,
rather than inventing accuracy or cost targets now.

**Not in this milestone:** autonomous remediation, broad network IDS, unattended release
management, arbitrary repository writes, generalized product development or unbounded
multi-agent orchestration. Integrate the separate proposed Falco IDS work from v1.62.0
only if it has actually shipped and exposes approved read-only signals; it is not a hard
dependency. This milestone feeds v3.0.0's multi-agent product team with more trustworthy
incident investigation, but does not itself implement the product team.

**Candidate slice — v2.6.4: security triage of runtime detections** (operator, 2026-10-23, after a
public design exercise on agent-based detection over streaming telemetry; design here is our own).
Deterministic rules see every event; the agent sees only what they flag. Falco (v1.62.0) and the
existing Alertmanager rules are the detection stage. The v2.6.0–v2.6.3 investigation loop becomes
the triage stage for their findings, with these additions:

- **Event fields are attacker-controlled.** A command line, file path or container name in a Falco
  event can carry text aimed at the agent. Fields reach the model as quoted data with length limits,
  never as instructions, and the replay corpus includes injected events (contract item 7).
- **Volume budget, not throughput engineering.** The hub emits megabytes a day, not a terabyte: no
  streaming bus. A per-hour cap on cases sent to the model, dedupe by rule and workload, and a counter
  of findings that went untriaged because the cap was hit.
- **Our own agents are in scope.** Codex and Gemini runs (devbox and Slack-thread candidates) are a
  telemetry source: an agent task that spawns a shell outside its worktree, or reaches a host outside
  its egress list, is a finding like any other.
- **Reproducible verdicts.** Each triage records the rule version, the event, the evidence it read and
  the model and prompt version, so a verdict can be replayed later.
- **Report only.** A verdict drafts a `docs/bugs/` entry or a Slack notice; no quarantine, pod
  deletion or network change (the v1.62.0 non-goals hold).

Depends on v1.62.0 actually shipping Falco with read-only signals, and on v2.6.0–v2.6.3.

**Scheduling:** roadmap candidate only; no `docs/plans/v2.6.x-*.md` files, new
branch, live action, or dispatch is authorized by this entry. Scope each slice only
when predecessor releases are ready and the operator approves implementation.

---

### Candidate milestone — v2.7.x: Account Abuse & Fraud Risk Detection (application-level)

**Plans v2.7.0 (0 of 5):** none

**Proposed 2026-10-22 (operator suggested placement in v2.0.x; roadmap candidate only).**
Explore reusable **account-abuse detection** for an account-based e-commerce or marketplace
reference application. This is application-security and data-science work, **not** Falco
runtime IDS, Istio network security or automatic blocking by k3d-manager. The platform
provides GitOps, policy gates, observability, isolated E2E and rollback; the application
owns identities, event semantics, labels, risk decisions and consent/privacy rules.

**Placement and preconditions:** Tentatively **v2.7.x**, after the planned v2.0.0
TwinkleAI reference-app replacement and v2.5–v2.6 conversational/investigation work.
**Do not resurrect the shopping-cart application** solely to justify this feature:
it is slated for retirement at v2.0.0. TwinkleAI's currently proposed real-estate
research workload may not have registration, payments, reviews or transactions. The
first gate is to select a real account-based service/use case; otherwise defer this
milestone or build a small, explicitly isolated synthetic fixture in a separate
application repository. It should not expand k3d-manager's core infrastructure scope.

| Candidate slice | Capability | Acceptance gate |
|---|---|---|
| v2.7.0 | Threat model and events contract: signup/login/session/review/promotion patterns where supported; account/device/IP velocity with privacy constraints | Explicit app ownership, schema, consent/retention policy and reproducible synthetic fixtures; no real-person data |
| v2.7.1 | Deterministic configurable risk rules, audit trail and human review; no hard denial by default | Offline positive/negative tests, documented false-positive cases (shared IPs, families, VPNs), safe feature flags and rollback |
| v2.7.2 | Optional statistically calibrated classifier using held-out, time-split labeled data, with uncertainty and base-rate-aware evaluation | Compare precision/recall, PR-AUC, calibration, base rates and review workload against rules-only baseline; do not ship ML without sufficient defensible labels |
| v2.7.3 | End-to-end application integration and observability: risk decision API, review/challenge workflow, Grafana, alerting and E2E | Operator-reviewed disposable-environment tests and drift/latency/false-positive dashboards; no production account suspension until separately approved |

**Non-negotiable safeguards:** Risk score is not proof of fraud; enforce minimization,
hash/pseudonymization where applicable, scoped access, bounded storage/retention, audit
of reviewer overrides, and meaningful recourse for legitimate users. Never send raw
credentials, authentication secrets, full payment details or personal identifiers to
an LLM. Do not train on synthetic labels and present the result as real fraud-detection
accuracy; avoid leakage via random train/test splits of correlated events. Start with
shadow scoring and review/challenge rather than irreversible automated bans. Challenge
accessibility, operational cost, class imbalance and adversarial adaptation must be
tested. No claim that high overall accuracy proves good fraud detection.

**Success metrics:** precision at constrained review capacity, recall, false-positive
rate for legitimate accounts, precision-recall curve, probability calibration, challenge
completion, review burden, p95 decision latency, feature drift and rollback reliability.
Compare performance with a rules-only baseline, stratified by relevant non-sensitive
operational cohorts; choose numerical thresholds after collecting credible labeled
data and assessing harms.

**Release discipline:** This is a roadmap entry, not an implementation spec, branch
creation, model deployment or authorization to process personal data. Each future
release follows the maximum-five-plan-documents rule. Application code/specs belong
to the chosen app repository; k3d-manager should accept only narrowly scoped GitOps,
policy, monitoring and integration work after separate approval.

---

### Candidate theme — v2.x: model economics

**Proposed 2026-10-16 (operator; not yet scoped).** Compare Claude-only, Codex-only and
multi-model collaboration on token consumption, quota utilisation and **cost per verified
outcome**: a spec landed with its tests green and its recorded mutations red, and for releases the
e2e gate passed.

- **Placement:** with or right after v2.4. The v2.4 provider adapter is what lets one spec run
  under each arm without hand-driving it.
- **Method:** a controlled replay, not logs of real work. Real dispatches route work by kind, so
  they confound the model with the task. Freeze about 10 landed specs of mixed kinds and run each
  from the same base commit under each arm, with the spec's tests and mutations as the oracle.
- **Units:** share of weekly quota per plan, plus tokens where the CLI reports them, not dollars;
  record the model ID and plan for every run. Results are directional (small n).
- **Inputs it reuses:** per-spec dispatch metrics (v1.43.3), Codex model routing and efficiency
  (v1.51.0), human effort per verified release (v1.58.0).
- **Cheap early step (separate item, not scheduled):** record Codex tokens per dispatch so real
  data exists by v2.4.

**v3.0.0 dependency:** this is the cost baseline the multi-agent product team must beat, alongside
v1.58.0's human-effort baseline. It also answers RQ2–RQ4 of the research paper plan,
[`docs/research/2026-10-16-research-paper-plan.md`](research/2026-10-16-research-paper-plan.md).

### Engineering-contract gaps (assessed 2026-10-10)

The platform's working model rests on three principles. Each was assessed against the repo as it
stands; the scores are judgement, not measurement.

| Principle | Today | Main gap |
|---|---|---|
| Intent as an engineering contract | ~80%: every change is a spec with files, exact commit message, Definition of Done, "What NOT to do", stubbed and mutation tests, live acceptance | Operational requirements (resource budget, capacity, rollback) are rarely stated; required sections are checked by review, not by tooling |
| Verification as the release authority | ~65%, ~80% after v1.57.0: agents' claims are re-verified; CI, CodeQL, ggshield, Copilot, nightly suite, e2e, DR drill | Infra changes reach the hub untested (v1.57.0); the PR gate is a followed checklist, not enforced; the evidence behind a release decision is not kept |
| Common operational interfaces | ~40%: Slack, cloud bridge and Hermes enter through the webhook's action allowlist and roles | The CLI and local agents bypass it; the cloud bridge does not yet authenticate submitters |

Next steps, smallest first:

| Step | Lands in | Scope |
|---|---|---|
| Operational requirements in every spec | DONE 2026-10-10, with `bug-lifecycle-metrics.md` | Add an `## Operational Requirements` section to `docs/plans/task-spec-template.md`: resource requests and limits, a capacity check on the target node, rollback, and the alert or dashboard that shows it working. |
| Release evidence record | v1.58.0, second item | Each release keeps a machine-written record of the evidence present when it shipped: CI run, offline suite counts, `appsets-check`, the v1.57.0 gate result, open P0/P1 bugs. |
| One authorization path, inventoried | v1.46.0 | Ship `v1.46.0-cloud-request-submitter-authentication.md`, and add a how-to that lists every channel (Slack, cloud bridge, Hermes, CLI, local agents) with how it is authorized today. The v2.x gateway closes the gaps it records. |

### Candidate theme — v2.x: agents working together in Slack threads

**Proposed 2026-10-23 (operator; roadmap candidate only, not scoped, no spec slot).** Mention an agent
in Slack (`@codex`, `@gemini`, `@claude`) and it works in that thread, and the other agents reply to it
there: Codex implements, Gemini reviews, Codex fixes, Claude verifies and asks the operator to approve.

- **Our bot identities, not vendor Slack apps.** A mention goes Slack relay → webhook allowlist →
  `make codex-dispatch`, so every run lands in the dispatch ledger and metrics. A vendor integration
  would run outside the dispatcher and lose the research data.
- **Mentions name a spec or bug doc.** Channel text is untrusted input. A free-form request goes to
  Claude, who turns it into a spec first (the intent engine above). Only allowlisted actions run:
  dispatch, review, fix findings, status.
- **The ledger drives turns.** Each agent posts when its step finishes, and that post hands the next
  step to the next agent. Git, specs, memory-bank and the ledger stay authoritative; a thread links
  to commits, test output and dashboards.
- **Bounded exchanges.** Each thread has a turn cap and a token budget, and Claude's verdict closes the
  loop, so two agents cannot ping-pong a disagreement.
- **Current roles hold.** Gemini never runs live-cluster verification; one agent per worktree; no
  agent approves another's work. Land and merge need the operator's MFA approval
  (`project_hermes_slack_approval`).

**Placement:** the first slice (`@codex dispatch <spec>`, `@gemini review <task>`, threaded replies)
is v1.47.0 plan 2 (operator, 2026-10-23), after v1.46.0's submitter authentication, because a chat
message must not start a dispatch until its sender is authenticated. The full multi-agent
conversation stays v2.x and is the interface of v3.0.0 below.

### Candidate theme — v2.x: feature flags, progressive rollout and feedback

**Proposed 2026-10-23 (operator; roadmap candidate only, not scoped, no spec slot).** Turn the
platform's staged deploys into a rollout platform: ship a change dark, expose it in steps, measure
each step, and promote or roll back on evidence. Prompted by a public system-design exercise
("design a feedback and feature rollout platform"); the design here is our own.

| Concern | Today | Gap |
|---|---|---|
| Staged rollout | `make appsets-reapply` rolls out hub first, then app clusters (`APPSETS_STAGE=hub` to soak) | Stages are per cluster, never per user, request or percentage |
| Policy rollout | Kyverno Audit → Enforce for image signing | Done by hand; no record of who promoted it or why |
| Gates | CI, e2e Tier 1 (vCluster) and Tier 2 (ACG sandbox), Grafana alerts | Gates run before deploy only; nothing watches a rollout after it starts |
| Feature switches | none | No way to turn a feature on or off without a deploy |
| Feedback | Metrics and logs per service | No signal tied to a flag variant or release step; no user feedback channel |

- **Flags in git.** OpenFeature SDKs in the shopping-cart services, flagd in-cluster, flag
  definitions synced by Argo. A flag change is a reviewed commit; nothing flips a flag outside git.
- **Canary with analysis.** Argo Rollouts on one service first (payment or order), with Prometheus
  analysis on error rate and latency; a failed step aborts and rolls back by itself.
- **Feedback tied to the change.** Per-variant and per-step metrics, a Grafana rollout-health row, and
  a small feedback endpoint whose records carry the flag variant and release.
- **Promotion record.** Each flag flip and canary promotion is a command with an id, target, actor and
  reason, on the command ledger of `v1.48.0-command-ledger-and-cluster-reconciliation`.
- **Read-only first.** As with the healing gateway: report and recommend before any automatic
  promotion; automatic rollback on a failed analysis is the one exception.

**Placement:** first slice (flagd on the ACG sandbox first, then Hostinger, one `shopping-cart-basket` flag, per-variant
metrics, flag-change record) is v1.49.0 plan 2 (operator, 2026-10-23: "go for it"):
[`feature-flags-first-slice`](plans/v1.49.0-feature-flags-first-slice.md). Basket is already Go, so
it does not wait for the order/payment rewrite. Canaries, feedback endpoint and targeting are later
slices.

### Candidate theme — v2.x: agent devbox service

**Proposed 2026-10-23 (operator; roadmap candidate only, not scoped, no spec slot).** Give each
dispatched agent task its own on-demand, isolated development environment instead of a worktree on
the operator's laptop. The intent engine above decides *what* to build; the devbox is *where* an agent
builds it. Prompted by two public system-design exercises (remote devboxes, a browser IDE platform); the
design here is our own.

| Concern | Today | Gap |
|---|---|---|
| Lifecycle state machine | Dispatch ledger: start, running, exited, land or refuse | No stop/resume; no idle reaping beyond the ACG sandbox expiry |
| Disposable compute, durable work | Worktree and `.run/` dir per task; the branch is the durable state | One shared laptop, hence the one-agent-per-sandbox and no-edit-mid-run rules |
| Egress and secrets | Codex sandbox, Vault/ESO, the webhook allowlist | Credentials are not scoped per task; the sandbox is the agent tool's, not ours |
| Access gateway | Webhook, Cloudflare tunnel, cloud-bridge requests | No short-lived, per-session access |
| Fast start | vCluster per PR, prebuilt images | No warm pool, no snapshots |
| Cost and productivity | Agent dispatch dashboard, v1.43.5 cost plans | Not attributed per environment |

A second exercise, on a browser-IDE style platform, adds three requirements that matter more for
agents than for people:

- **Agent code is untrusted.** Isolation is the core of the design, not an add-on: one task cannot
  reach another task's workspace, the hub, or internal networks beyond an explicit egress list.
- **Per-repo prepared environments.** Build each repo's toolchain image ahead of time (TwinkleAI,
  shopping-cart, k3d-manager), so a dispatch starts in seconds rather than after a fresh install.
- **Forwarded ports for review.** A server the agent starts is reachable through the authenticated
  gateway, so the operator or the QA agent can test a running preview before anything lands.

Durability follows from our model: the branch is the work product, so a lost machine costs at most
the uncommitted diff, and snapshots can stay infrequent.

**Placement:** after v2.5.0, before v3.0.0, and a v3.0.0 dependency alongside the intent engine.
Likely gated on the Mac Mini M5 as the first compute pool. Nothing moves into v1.4x.

### Candidate major — v3.0.0: multi-agent product team

**Plans v3.0.0 (0 of 5):** none

**Proposed 2026-10-12 (operator; scheduled for v3.0.0, not yet scoped).** A product team made of
agents, building TwinkleAI features end to end:

- **Operator: engineering owner.** Product objectives, priorities, release approval.
- **Claude: engineering lead and release coordinator.** Specs, task allocation, dependencies,
  integration decisions.
- **Agent A: backend.** APIs and business logic.
- **Agent B: frontend.** UI and workflows.
- **Agent C: QA.** Tests and regression.

Their work lands through merge gates → CI → e2e → deployment, on k3d-manager (GitOps, vCluster,
Grafana, security, recovery).

**Ordering:** the v1.4x releases through v1.61.0 first, then v2.0.0 (the TwinkleAI workload). This
explicitly depends on the proposed **v2.x intent interpretation and planning engine** above,
in addition to the existing "Intent as an engineering contract" work, so the agents receive
validated intent contracts rather than unreviewed prompts or hand-written specs.

**Design notes to carry into the scope doc:**

1. **Contract first.** Claude publishes the API contract (OpenAPI) before A or B starts, so a
   mismatch fails a contract test.
2. **QA tests from the spec, never from A's or B's code.**
3. **Gates decide, not the coordinator.** Claude steps in on a gate failure or a conflict.
4. **Measure the experiment.** Time per agent from task handed out to work landed,
   coordinator interventions per feature, bugs caught by QA versus e2e, and tokens per role. The baseline is v1.58.0's "human effort per verified release", collected from v1.48 through v2.x.

On 2026-10-12, eight finished Codex worktrees were waiting on Claude's verify-and-land step. That
step is the known bottleneck the experiment must test.

### Post-v3.0.0 candidate — Intent-to-Verified-Software benchmark

**Roadmap placement corrected 2026-10-22 (operator): after v3.0.0, not in v2.x.**
Use external, unfamiliar engineering/system-design interview-style prompts (including
automated ticket investigation and fake-account risk classification) as a **benchmark
corpus**, not as automatic product-feature requests. This is an evaluation of the
v3.0.0 multi-agent product team's ability to translate natural-language intent into
validated requirements, architecture, implementation, deployment and independently
verified outcomes. It must follow, not block or enlarge, the v2.x gateway/conversation/
investigation milestones.

- **Input integrity:** Freeze original prompts, version their source/rights metadata,
  classify domain and difficulty, and keep held-out tasks unseen by development
  agents. Do not assume an interview solution's intended scope equals production requirements.
- **Independent oracle:** A separate human-reviewed evaluator derives acceptance
  criteria from the original prompt, without reading the implementer's generated
  spec or code. Ambiguities, missing requirements and justified clarification or
  abstention are scored explicitly.
- **Experimental controls:** Compare Claude-only, coordinated Claude/Codex and
  multi-agent/independent-QA variants using equivalent starting repositories,
  tools, time/token budgets and infrastructure. Repeat enough trials to expose
  variance; do not conflate model selection with extra time or privileged tools.
- **Outcome measurement:** Intent fidelity, externally validated acceptance pass
  rate, functional and security correctness, deployability, architecture review,
  clarification burden, human corrections, rework, wall-clock latency and cost
  per *independently verified* delivery. Distinguish spec-only, simulated test,
  isolated live E2E and customer/operator acceptance.
- **Safety:** Run unfamiliar application builds in disposable vCluster/ACG
  environments; no production credentials, live customer data, silent cloud
  spending, automatic promotion or release authorization. ML/fraud exercises
  use synthetic or appropriately consented, governed data.
- **Sequence:** First establish a stable v3.0.0 multi-agent delivery baseline;
  next implement the benchmark harness and blind oracle; then compare workflows
  and publish results with failure cases and uncertainty. Decide the exact
  post-v3 release number only when v3.0.0 proves stable and a scope doc is approved.

**Status:** Future research/evaluation theme only. No v2.x spec slot, no new
implementation spec or dispatch, and no commitment to deliver this in v3.0.0.

**Calibration corpus (operator, 2026-10-22).** Classic interview coding problems with one known
correct answer (for example: simplify a Unix path, shortest clear path in an 8-directional grid,
sum of BST values in a range), drawn from the categories on the PracHub Meta interview list
(`https://prachub.com/companies/meta`). Their purpose is calibration: a known answer measures how
often the intent → Acceptance → implementer → blind-verifier loop delivers correct code, which a
real bug cannot. Write our own problem statements and record source and rights metadata; never
copy third-party question text or paywalled content.

## Forward themes (unversioned until scoped)

### Ordered backlog of written plans (unnumbered; operator, 2026-11-08)

Plans already written but not in the open or next release. Release grooming orders them and numbers the top ones
when a release has room; a new idea may be groomed in ahead of them, displacing a not-started plan (5 plans per release).

1. [`memory-bank-selective-vector-indexing`](plans/memory-bank-selective-vector-indexing.md) (PROPOSED, specification only; groom 2026-12-27, operator: moved out of v1.52.0 for the review service): the current memory-bank context in the search index, with its source.
2. [`acceptance-verification-runner`](plans/acceptance-verification-runner.md) (PROPOSED, plan stub; groom 2026-12-06, operator: idea L236 at backlog position 1, merging L156, L149 and L121): one command runs the mechanical half of `/verify-dispatch` from a spec's `## Acceptance` and a dispatch worktree. That covers the gate under bash 5 and 3.2, lint inside the worktree, red-on-pre-fix for each `must_not` and the named mutants with application proof, and it records the verdicts. Fable ranked it first: Claude's hand verification, not worker slots, limits dispatch throughput.
3. ~~[`v1.51.0-remote-promote-3a-cloud-request-card`](plans/v1.51.0-remote-promote-3a-cloud-request-card.md) (now v1.51.0 plan 2; rev 3, 2026-12-15: all questions answered, Neon re-review then intents): a cloud session asks for a promote through a request card.~~
4. [`remote-promote-3b-relay-totp-signed-approval`](plans/remote-promote-3b-relay-totp-signed-approval.md) (DRAFT, not reviewed; grooming 2026-11-22, operator): the relay accepts a TOTP-signed approval. 11 open questions (key hex-decode, id regex keeps `d`, skew window).
5. ~~[`v1.51.0-web-console-b-captures`](plans/v1.51.0-web-console-b-captures.md) part B~~ — now v1.47.0 plan 5 (groom 2026-11-29); carried out of v1.45.0 (operator, 2026-11-22; grooming 2026-11-22, operator): captures C1–C10 (agent-only C2, C6, C8, C10 done), then its spec; part C E10–E11 stay live-owed until B exists.
6. [`v1.45.0-make-up-app-none`](plans/v1.45.0-make-up-app-none.md), carried out of v1.45.0 (grooming 2026-11-22, operator).
7. [`v1.45.0-multi-project-records`](plans/v1.45.0-multi-project-records.md) parts M3 and M4, carried out of v1.45.0 (M1, M2 landed; grooming 2026-11-22, operator).
8. [`v1.45.0-dispatch-stall-recovery`](plans/v1.45.0-dispatch-stall-recovery.md) parts 1, 3 and 5, carried out of v1.45.0 (grooming 2026-11-22, operator).
9. `weekly-live-check-session` (idea 2026-11-20 promoted, grooming 2026-11-22, operator; Fable rank 1; position after the carried items is Claude's default): one weekly session clears owed live checks with less operator time per check. Plan not yet written.
10. [`argocd-ha-zero-downtime-upgrade`](plans/argocd-ha-zero-downtime-upgrade.md), was v1.45.0 plan 1 (displaced 2026-11-18 by `remote-promote-approval`, operator chose "Travel bundle + stall recovery"; also waits on the dev-hub vCluster rehearsal prerequisite): (operator, 2026-11-07: "do we have room to support argocd no downtime upgrade (for cve patch)"). ArgoCD server, repo-server and applicationset-controller at 2 replicas with PDBs; `argocd_upgrade` probes availability through the rollout and refuses a hub upgrade without a passing rehearsal in the dev hub. Takes over the ArgoCD part of the parked `v1.28.0-platform-zero-downtime-rollouts`.
11. [`service-password-tailnet-read`](plans/service-password-tailnet-read.md), was v1.45.0 plan 3 (displaced 2026-11-16 by `multi-project-records`, operator chose it: needs operator-only tailnet setup first, and plan 2 covers the Mac travel case): a Windows or Linux machine reads the service passwords over the tailnet with a `restrict`ed, forced-command `ssh -T` key.
12. [`human-operator-turns`](plans/human-operator-turns.md), was v1.45.0 plan 4 (swapped out at grooming 2026-11-15 for `remote-promote-approval`; Fable and Claude agreed): count real Claude Code, Codex and agy operator turns and rename the coordinator-resume panel. P3.
13. [`argon-bug-classifier`](plans/argon-bug-classifier.md) (grooming 2026-11-15, operator: "Accept"): a batch Argon classification job with a 5-hour/weekly quota guard, merged with the Argon/Flash token chart idea so the agy usage reader is built once. DRAFT; intent and open questions pending. Not a 6th v1.45.0 plan.
14. [`fleet-host-cpu-memory-alerts`](plans/fleet-host-cpu-memory-alerts.md), was v1.44.0 plan 3 (displaced 2026-11-11 by `deploy-hub-behind-alert`; first in line when a release has room and its fixture preconditions are met): [`fleet-host-cpu-memory-alerts`](plans/fleet-host-cpu-memory-alerts.md) (operator, 2026-10-31): CPU and memory for the M2, M4 and M5 on a Host Resources dashboard. The alerts trigger on the swap-in rate and on CPU idle or load (never on "memory used"), and route to `k3dm-analyze`, which posts a top-process diagnosis to Slack. Amended 2026-11-01 (operator): laptop temperature, with the `pmset -g therm` throttling level as an alert and `macmon` °C as a dashboard trend (machine-setup installs `macmon` via lib-foundation `_install_macmon`, in v0.5.5; no sudo). v1.43.14 is at 4 of 5 plans. Moved from v1.43.14 on 2026-11-07: needs fresh real captures before dispatch.
15. [`lead-model-activity-dashboard`](plans/lead-model-activity-dashboard.md), was v1.44.0 plan 1: [`lead-model-activity-dashboard`](plans/lead-model-activity-dashboard.md) (operator, 2026-11-05): a `k3dm Lead Model Activity` dashboard that shows, per lead (coordinator) model, the tasks led, first-run land rate, corrections per landed task, stalled tasks, tokens and cost, together with a lead timeline. It reads agy's own transcripts, so interactive Argon lead sessions are counted: the 2026-11-03 5 h Argon session recorded nothing. It depends on bugs `2026-10-29-non-claude-coordinator-work-unattributed`, `2026-11-04-agy-activity-no-data-local-ledger-coverage` and `2026-11-05-dispatch-resume-ignores-task-model-and-records-wrong-worker`.
16. [`claude-cost-task-attribution`](plans/claude-cost-task-attribution.md), was v1.44.0 plan 5: [`claude-cost-task-attribution`](plans/claude-cost-task-attribution.md) (operator, 2026-11-01): Claude is 97.5% of 30d model spend ($1,097 vs $28.54 Codex dispatch), but its per-task cost is split evenly across every dispatch open at that moment, and spec writing and verification fall outside those intervals. This plan charges each Claude turn to the tasks its tool calls name, and reports attribution coverage by cost. It lands after plan 4. **v1.43.15 is at the 5-plan cap.** The outcome half of the same gap is a P2 bug carried in v1.43.13: `docs/bugs/2026-11-01-dispatch-resume-reason-unrecorded-runs-never-rework-or-progress.md`. Moved from v1.43.15 by Claude on 2026-11-07 to make room for the hub deploy ref.
17. [`prompts-by-model`](plans/prompts-by-model.md), was v1.44.0 plan 2: [`prompts-by-model`](plans/prompts-by-model.md) (operator, 2026-11-06, moved from P0 S1 by Claude on the review's advice): which model a continuation prompt was charged to, who wrote it, and whether the spec or the worker was the cause.
18. **GCP provider, four plans in order** (operator, 2026-11-12: "let's get GCP provider plans into roadmap"; from the Fable and Argon reviews the same day). Intended as one release when it gets room, since each depends on the one before. Precondition met 2026-11-13 (plan 1's probe: SA has no Compute rights, so plan 1 takes the robot path; the order stays the same).
   1. [`gcp-auth-without-oauth-clickthrough`](plans/gcp-auth-without-oauth-clickthrough.md): **probe done 2026-11-13**: the sandbox SA has no Compute rights, `cloud_user` does. So the OAuth robot stays, rebuilt as a screen-state loop that fails closed with a screenshot, and it logs in to an isolated `CLOUDSDK_CONFIG` (removed on sandbox down), never the operator's own gcloud store. Computer use was considered and rejected: it costs model tokens on every login, the robot costs none.
   2. [`gcp-ssh-key-and-tunnel`](plans/gcp-ssh-key-and-tunnel.md): the SSH key is generated, `tcp:22` is scoped to the operator's IP, and the hub tunnel carries the API and the reverse Vault bridge.
   3. [`gcp-cluster-up-full-pipeline`](plans/gcp-cluster-up-full-pipeline.md): the "Steps 5–12 not yet ported" exit is removed, and the provider sets the SSH host and kube context instead of the literals `ubuntu` and `ubuntu-k3s`.
   4. [`gcp-lifecycle-and-dead-code`](plans/gcp-lifecycle-and-dead-code.md): status, refresh, restart and teardown handle GCP, and the dead GCP code is deleted.
18. [`bounded-index-metrics-diagnostics`](plans/bounded-index-metrics-diagnostics.md), was v1.46.0 (moved out 2026-11-22 grooming, operator; v1.46.0 over cap): one read-only bridge action explaining a gap in the vector-store index-age panel. Re-rank at the 2026-11-29 grooming.
19. [`bug-lifecycle-metrics`](plans/bug-lifecycle-metrics.md), was v1.46.0 (moved out 2026-11-22 grooming, operator; v1.46.0 over cap): bug age, reopen rate and fix verification (`**Filed:**`, `**Recurred:**`, `**Verified by:**`, `make bug-close`). `incident-severity-records` (v1.58.0) depends on it. Re-rank at the 2026-11-29 grooming.
20. **Codex as coordinator** (spec not written), swapped out of v1.48.0 plan 4 at the 2026-11-29 groom (operator): rules and session setup for an interactive Codex coordinator period; groom it in after the coordinator rotation trial (v1.48.0 plan 5) has produced a week of data.
21. **v1.48.0 plan 5, coordinator rotation trial** (see "Candidate milestone — v1.48.0" above), parked at the groom 2026-12-06 (operator): left out of v1.48.0 by the 2026-12-04 release scope.
22. **v1.48.0 plan 6 children A2, A3, B and C** (agent behaviour records), parked at the groom 2026-12-06 (operator): left out of v1.48.0 by the 2026-12-04 release scope; child A1 shipped (`17ee02e6`).
23. [`codex-model-routing-and-efficiency`](plans/codex-model-routing-and-efficiency.md), was v1.52.0 (operator, groom 2026-12-13; over the cap, optional): operator-approved Luna/Astra model routing for Codex and per-task efficiency metrics; no automatic escalation.
24. **Scheduled outside exposure check with an alert** (idea 2026-12-10, promoted by the operator, groom 2026-12-13; plan not yet written). Security track, so it needs no slot and may start ahead of this order: probe the public addresses from outside on a schedule and alert when a port answers that should not. Prompted by the P0 `2026-12-10-hostinger-monitoring-and-nodeports-open-on-public-ipv4`.
25. (taken into v1.51.0, operator, 2026-12-14: `v1.51.0-console-mac-test-runner`)
26. [`v1.52.0-gemini-operational-contract-verifier`](plans/v1.52.0-gemini-operational-contract-verifier.md) (PROPOSED, specification only; was in no release or backlog position — found 2026-12-16; placed here by the operator, 2026-12-16: "yes"). The prefix is stale: rename when the Plans-line fix lands.


These are the vision items still unshipped. No version numbers committed — a theme becomes a
milestone only when it gets a scope doc.

- **Observability stack upgrade (kube-prometheus-stack 67.9.0 → current)** (operator, 2026-11-07: "go ahead to do
  that"). The chart is pinned at `67.9.0` (`scripts/etc/argocd/applicationsets/observability.yaml:18`, and
  `observability-acg.yaml`), from January 2025, which ships Grafana 11.4.0. Upstream fixes since then reach us only
  through workarounds. Example: Grafana 11.4.0's bundled scenes 5.28.1 ignores natural and numerical variable sorts.
  That was fixed in scenes 5.36.4 (`a5f78bee`), which Grafana 11.5.0 bundles, and v1.43.15 worked around it on the
  data side (`docs/bugs/2026-11-07-dispatch-window-variable-sorts-versions-alphabetically.md`). Scope when specced:
  - a major chart bump (Prometheus, Alertmanager and Grafana move together; likely Grafana 12+), hub and ACG values;
  - read the chart's upgrade notes for each major crossed, CRD upgrades included;
  - a live check of every dashboard under `scripts/etc/argocd/platform-ops/`: offline tests check the JSON, not
    how this Grafana renders it;
  - list the upstream-workaround bugs (see the version-review rule in `CLAUDE.md`), and remove each workaround once
    its fix is confirmed live.
  Needs its own release (it does not fit v1.44.0 or v1.45.0).

- **Vendor-neutral AI engineering collaboration (future enhancement; P1-blocked).** Separate the agent
  coordinator from the worker backend in a proposed `k3dm-agent-dispatch`, with shared task identity,
  lifecycle, scoped permissions, Git/test evidence, independent acceptance, and backward-compatible
  Codex dispatch history. Any authorized Claude, Codex, Gemini, Hermes or human coordinator may
  dispatch a supported backend; optional MCP/A2A transport is deferred. **Do not start or schedule
  implementation until the dispatcher worker-lifecycle P1 is fixed and verified.** (Cleared: that P1,
  `docs/bugs/2026-10-20-codex-dispatch-background-process-lost-no-terminal-status.md`, is LIVE-VERIFIED
  2026-10-20; noted 2026-11-08 when the operator asked for the `k3dm-agent-dispatch` rename. Bring to the next
  release cut; the old name stays as a wrapper.) Proposal:
  [`future-vendor-neutral-agent-collaboration-contract.md`](plans/future-vendor-neutral-agent-collaboration-contract.md).

- **Re-home the hub's ESO off the app-cluster ApplicationSet** — the hub's External Secrets
  Operator install (`ubuntu-k3s-eso`: 3 Deployments, 21 CRDs, 5 ClusterRoles, 2 webhook configs) is
  generated by the `eso` ApplicationSet via the `k3d-manager/role: app-cluster` cluster selector,
  which on a single-cluster setup resolves to the hub's own self-registration. The hub's ESO is
  therefore coupled to a label whose purpose is to point at *the active app cluster*, and it carries
  `resources-finalizer.argocd.argoproj.io` — so anything that moves or drops that label takes ESO's
  CRDs with it, and with them every ExternalSecret CR cluster-wide plus the owner-referenced Secrets
  they produce. Platform components the hub needs for itself belong in a hub-scoped Application
  (`hub-loki`, `hub-platform-ops` are the pattern), not in an app-cluster AppSet. Scope doc required
  before a version is assigned; the migration has to keep the CRDs adopted rather than recreated, so
  it is not a simple retarget. Discovered 2026-09-23 while scoping
  `docs/plans/v1.37.0-deregister-hub-app-cluster-shopping-cart.md`, which deliberately leaves `eso`
  untouched for exactly this reason.
- **Vault per-context auth mounts** — finish Workstream 3 above: one auth mount per kube-context
  (`kubernetes-<sanitized-context>`), a path sanitizer, and ESO SecretStore migration off the
  single `kubernetes-app` mount. Nearest concrete next milestone.
- **k3dm-mcp** — persistent MCP server, HTTP transport default (`K3DM_MCP_TRANSPORT=http|stdio`),
  FastMCP/Python; CLIs connect at `http://localhost:8765/mcp`. Read-only tool set for verify
  agents; `.git/` excluded from writable paths.
- **Hermes Phase 2 / Phase 3 (event-driven operations automation)** — **Phase 1 shipped as v1.29.0**
  (read-only health/CI monitoring, bounded polling, Slack summaries — the current milestone above).
  Phase 2's allowlisted, approval-gated repairs have shipped incrementally (R1–R9 in
  `scripts/lib/hermes/repairs.py`, Slack approval in v1.33.0); alert-driven triage is scoped into v1.42.0 above, R10 into v1.43.0.
  Phase 3 adds cooldowns, daily token/iteration budgets, audit records, and post-repair
  verification. Hermes does not replace the k3d-manager webhook or receive unrestricted cluster,
  cloud, Git, or branch-protection credentials. Each phase needs its own scope doc before a release
  is assigned (health-degraded ≠ safe-to-repair). Phase 1 scope:
  `docs/architecture/hermes-phase1-monitoring-scope.md`.
- **HIPAA readiness and compliance gap assessment** — future infrastructure work, not a compliance
  certification or a promise that the current stack may process ePHI. Start with a formal inventory
  of PHI data flows, providers, BAAs, logs, backups, CI artifacts, webhooks, Slack/AI integrations,
  and access paths. Establish a no-PHI-by-default boundary for development, k3d/k3s sandbox,
  automation, and external-agent workflows; any PHI-capable workload requires a dedicated,
  BAA-covered environment with least-privilege access, MFA, encryption and key management,
  immutable audit logging, network/egress controls, backup/restore testing, incident response,
  periodic risk analysis, and independent legal/security review. Scope document required before
  assigning a release; v1.42.0 remains at its five-plan cap.
- **Claude Code self-hosted runner (evaluation)** — sessions started from Slack that run on the
  M4, so they can reach the hub and the webhook. The cloud bridge can't do that, but the same reach
  exposes the operator's credentials, so this starts as a read-only go/no-go evaluation in a separate
  OS user. Not before v1.43.5. Plan: `docs/plans/claude-self-hosted-runner-evaluation.md`
  (operator, 2026-10-15).
- **Hardening ideas from interview design questions (operator, 2026-10-22)** — three of the
  PracHub Meta questions (`https://prachub.com/companies/meta`) describe problems this repo hit the
  same week. Each needs a scope doc or bug spec before it gets a version.
  - *Notification delivery (Q7: notification system at scale).* `_notify_job` in
    `bin/k3dm-webhook` logs `route=none` and drops a reply it cannot route (recurrence in
    `docs/bugs/2026-10-01-ask-docs-thread-follow-up-silently-dropped.md`). An undeliverable reply
    should go to a dead-letter record and raise an alert instead of disappearing.
  - *Evidence before diagnosis (Q8: diagnose a server crash with concrete Linux evidence).* The
    `~/.ssh/config` wipe (`docs/bugs/2026-10-22-ssh-config-lost-operator-host-aliases.md`) has no
    root cause because nothing recorded the write. Back up or audit-log writes to operator-owned
    files, so the next incident starts with evidence.
  - *Validate a reporting repair (Q16).* The bug-tally fix
    (`docs/bugs/2026-10-22-bug-tally-counts-implemented-and-deferred-as-open.md`) was proven by
    hand. Add a reconciliation check that the Slack bug count and the dashboard's per-bug rows
    agree for every release.
  - *Path canonicalization (Q17)* doubles as a calibration problem (see the benchmark entry above)
    and as input validation for directory traversal (`../`) in webhook and cloud-request arguments.
- **Distribution packages** — deb/rpm/brew. Long-standing vision item, never scoped.
- **Home lab** — `CLUSTER_PROVIDER=k3s-local-arm64` on a Mac Mini M5 (hardware target ~Oct 2026),
  bare-metal ingress via **MetalLB + Envoy Gateway (Gateway API)** replacing the Istio
  IngressGateway for the home tier; flow `Internet → Cloudflare Tunnel → MetalLB → Envoy Gateway
  → pods`; GitOps via ArgoCD. `homehub-mcp`.

---

## Maintenance note

Keep this file honest: when a milestone closes, move its scope block into `docs/releases.md` detail
and promote the next forward theme into a "Current milestone" section with a real scope. Do **not**
let version labels drift from what actually shipped again.
