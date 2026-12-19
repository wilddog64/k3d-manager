# ArgoCD HA: CVE upgrades without ArgoCD downtime, rehearsed in the dev hub

**Status:** PLANNED — backlog since 2026-11-18 (was v1.45.0 plan 1; displaced by `remote-promote-approval`, operator); operator dispatch go 2026-11-07 applies when it is groomed into a release
**Priority:** P2 (an ArgoCD CVE patch today restarts single-replica pods, so the ArgoCD UI, API and sync go down during the rollout)
**Approval:** operator 2026-11-07: "by doing this, do we have room to support argocd no downtime upgrade (for cve patch)"; "go ahead"; 2026-11-08, A4 added: "go ahead to add retirement to v1.45.0, and I will delete /argocd-upgrade command now"
**Release:** backlog (was v1.45.0 plan 1 until 2026-11-18)
**Depends on:** [`v1.44.0-dev-hub-vcluster`](v1.44.0-dev-hub-vcluster.md) (D3 rehearsal target) and its operator prerequisite P0 (OrbStack 24 GB).
**Supersedes (ArgoCD part only):** [`v1.28.0-platform-zero-downtime-rollouts`](v1.28.0-platform-zero-downtime-rollouts.md), parked until the hub left the M4 Air. The M5 is that hardware. The rest of the v1.28.0 tier (Istio, Grafana, Loki, ESO, exporters) stays queued.

## Amended 2026-12-19 (before this plan is specced again)

**Operator:** "it's better we can automate this along with no down time upgrade if possible"; then "let's do A" to: "For step 2, do you want A, one tap from you before
each upgrade?" (A: everything runs by itself up to the last step, then a message and one tap; B, not chosen: small security patches install with no approval).
This replaces "a hub ArgoCD upgrade runs only from the operator's terminal" in A4. Security track: no release slot. It starts after the patch of
`docs/bugs/2026-12-19-hub-argocd-lacks-security-fixes-since-v3-5-5.md`.

- **A5, the public page.** `argocd.3ai-talk.org` goes to `127.0.0.1:8080` on the hub (`scripts/etc/cloudflared/config.yml:11`), a `kubectl port-forward`.
  That is tied to one pod even when it names a Service, so two replicas alone do not keep the page up. The spec must change the path or bridge the gap, and
  the probe of A2 must also measure the public address.
- **A6, daily check.** Compare the running version with Argo CD's published advisories and releases, including advisories without a CVE number and versions without a
  chart. Today `cve-scan.sh` looks for a newer chart only.
- **A7, prepare and ask.** On a fix within the same minor version: bump the pin, run the tests and the rehearsal (A3), then ask with the same signed approval card as the
  hub promote. A new minor version is only reported. Nothing is installed without the tap.
  **Where the card shows** (operator, 2026-12-19: "the last approval can also send to slack as a card. this should also happen on t-rex when it become real"):
  in Slack first; on the t-rex page once that page may approve deploys (`docs/plans/t-rex-waiting-page.md`). Both create the same approval request; an answer
  in one place closes the other. The card shows from and to version, the reason (advisory), the rehearsal result and how long the page was away in it.
- **Later, kgi-vm** (operator, 2026-12-19: "might consider kgi-vm too"): the same upgrade and approval card for that host. Not in this plan's scope. It starts only when the
  operator says so, needs the host owner's consent and its own access review, and the present read-only limit on that machine stays until then.
- A single-replica Deployment here already starts the new pod before it stops the old one (default strategy); syncing pauses while the controller restarts.

## Problem

All seven ArgoCD components on the hub run one replica, with no PodDisruptionBudget (measured 2026-11-07,
namespace `cicd`). `argocd_upgrade` (`scripts/plugins/argocd.sh`) snapshots Applications, upgrades the
chart and checks that healthy Applications stayed healthy, but nothing keeps `argocd-server` or
`argocd-repo-server` serving while their pods are replaced, and nothing measures whether they did.

The apps ArgoCD manages keep running through an ArgoCD upgrade either way. What goes down is the ArgoCD
UI and API, and syncing.

## Measured (read-only, hub, 2026-11-07)

ArgoCD 7-day peak working set 1.44 GiB; application-controller 934 MiB, every other component under
100 MiB. Estimated cost of this plan: about 0.5 GiB more requests, plus about 0.3 GiB of surge during a
rollout.

## Design

### A1 — replicas, disruption budgets, rollout strategy

In `scripts/etc/argocd/vars.sh` and `scripts/etc/argocd/values.yaml.tmpl`:

| Component | Replicas | PDB | Strategy |
|---|---|---|---|
| `argocd-server` | 2 (`ARGOCD_SERVER_REPLICAS`) | `minAvailable: 1` | `maxUnavailable: 0`, `maxSurge: 1` |
| `argocd-repo-server` | 2 (`ARGOCD_REPO_SERVER_REPLICAS`) | `minAvailable: 1` | same |
| `argocd-applicationset-controller` | 2 (`ARGOCD_APPLICATIONSET_REPLICAS`, leader election on) | `minAvailable: 1` | same |
| `argocd-application-controller` | 1 (StatefulSet; a restart pauses reconciliation, no app impact) | none | unchanged |
| `argocd-redis` | 1 (a cache; it refills after a restart) | none | unchanged |
| `argocd-notifications-controller`, `argocd-dex-server` | 1 | none | unchanged |

- Readiness probes stay at the chart defaults or longer; no probe with a 1 s period or timeout (the
  2026-09 CPU-starvation kill loop).
- Requests and limits are unchanged per pod.
- Replica and PDB values are variables, so the existing single-replica path (`=1`, no PDB) still renders
  for clusters that set them.

### A2 — measure availability during `argocd_upgrade`

- During the rollout, `argocd_upgrade` probes `argocd-server` `/healthz` through its Service every 2 s,
  and runs `argocd app list` (or the equivalent API GET) every 10 s. Each probe's time and result go to
  `$snapshot/availability.tsv`.
- The upgrade fails its postcheck if any `/healthz` probe fails, and prints the failure count and window.
  `--allow-downtime` turns that into a warning (for single-replica clusters).
- The result is pushed as `k3dm_argocd_upgrade_probe_failures` and `k3dm_argocd_upgrade_duration_seconds`
  through the existing Pushgateway path, so the CVE dashboard can show the last upgrade.

### A3 — rehearse in the dev hub first

- `argocd_upgrade --context dev-hub --to <version>` runs the same upgrade, probes and postcheck against
  the dev hub's ArgoCD. The current hub-only context check accepts exactly two contexts: the hub, or the
  dev-hub vCluster context written by `dev-hub-up`.
- An upgrade against the hub refuses unless a passing rehearsal for the same target version exists in
  `$K3DM_STATE_DIR/argocd-upgrade/` from the last 7 days (`availability.tsv` with no failure and a
  passing postcheck). `--no-rehearsal` overrides it and is recorded in the snapshot metadata.
- `make argocd-upgrade-rehearse TO=<version>` and `make argocd-upgrade TO=<version>` wrap them.

### A4 — retire the Slack and webhook upgrade path

`/argocd-upgrade` (Slack) and `POST /api/v1/argocd-upgrade` (webhook) upgrade ArgoCD with none of A1–A3: no
rehearsal gate, no availability record. They have never been run. On 2026-11-08 the operator deleted the slash
command from the Slack app (confirmed by screenshot of the Slash Commands page). After this plan, a hub ArgoCD upgrade runs only from the operator's terminal through the
A3 make targets.
- `workers/slack-relay/index.js`: remove `/argocd-upgrade` from `ALLOWED_COMMANDS` (line 1) and the role map
  (line 17), and remove `ARGOCD_UPGRADE_USAGE` (lines 66-67) and the handler (from line 567). Replace the
  `/argocd-upgrade` tests in `workers/slack-relay/test/relay.test.mjs` (lines 462, 472-495) with one test: a signed
  `/argocd-upgrade` gets `Unknown command: /argocd-upgrade` and makes no fetch.
- `bin/k3dm-webhook`: remove `argocd-upgrade` from the thread-command sets (lines 728, 734), the `argocd-upgrade`
  thread branch (lines 909-932), `_run_upgrade_thread_job` (around line 795), the `/api/v1/argocd-upgrade` route
  (line 2240) and its handler block (from line 2455). Remove `_run_upgrade` from the import at line 61.
- `scripts/lib/webhook/lifecycle.py`: remove `_run_upgrade` (line 232) and its `__all__` entry (line 20).
- `scripts/lib/webhook/policy.py`: remove the route (line 62) and the role (line 97).
- Docs: `docs/howto/slack-slash-commands.md` (lines 4, 72, the manifest block at 217, and lines 352 and 358),
  `docs/architecture/cloudflare-slack-relay.md` (the allowlist at 82, the route at 140) and
  `docs/architecture/webhook-server.md:175`. In `docs/howto/argocd-upgrade.md`, say the Slack command was retired
  and the make targets replace it.
- Keep `argocd_upgrade` in `scripts/plugins/argocd.sh`: A1–A3 build on it.

## Files

- `scripts/etc/argocd/vars.sh`, `scripts/etc/argocd/values.yaml.tmpl`
- `scripts/plugins/argocd.sh` (`argocd_upgrade` only)
- `Makefile` (`argocd-upgrade-rehearse`, `argocd-upgrade`; help text)
- `scripts/tests/plugins/argocd.bats` and `scripts/tests/plugins/argocd_upgrade_ha.bats` (new)
- `docs/howto/argocd-upgrade.md` (new or extended)
- `CHANGELOG.md` (one `### Added` bullet under `[Unreleased]`, and one `### Removed` bullet for A4)
- A4: `workers/slack-relay/index.js`, `workers/slack-relay/test/relay.test.mjs`, `bin/k3dm-webhook`,
  `scripts/lib/webhook/lifecycle.py`, `scripts/lib/webhook/policy.py`, `docs/howto/slack-slash-commands.md`,
  `docs/architecture/cloudflare-slack-relay.md`, `docs/architecture/webhook-server.md`, and the webhook tests that
  cover the removed route and thread command

## What NOT to Do

- Do not run `argocd_upgrade`, `helm upgrade` or any `make` target against a cluster. The operator runs
  E2 and E3.
- Do not change the ArgoCD chart version, the application-controller, Redis, Dex or notifications.
- Do not add probes with a 1 s period or timeout.
- Do not change other platform components from the v1.28.0 plan.
- Do not edit CLAUDE.md, `memory-bank/` or `docs/roadmap.md`. Do not commit to `main`, create a PR or skip
  hooks.
- Stubs for `helm`, `kubectl` and `curl` take output from a real read-only capture, with host and date in
  a comment beside it.
- Write the must_not tests first and show them red on the pre-fix tree.
- A4: do not remove or rename `argocd_upgrade` in `scripts/plugins/argocd.sh`, and do not add any other Slack or
  webhook entry point that can upgrade ArgoCD.

## Acceptance

```yaml
interface:
  - "scripts/k3d-manager argocd_upgrade [--context dev-hub] --to <chart-version> [--dry-run] [--allow-downtime] [--no-rehearsal]"
  - "make argocd-upgrade-rehearse TO=<version>; make argocd-upgrade TO=<version>"
  - "POST /slack/commands on the relay (relay.test.mjs harness); the webhook's route table and thread-command handler"
  - "rendered scripts/etc/argocd/values.yaml.tmpl with scripts/etc/argocd/vars.sh defaults"
  - "env: PATH stubs for helm, kubectl, curl; a scratch K3DM_STATE_DIR; Pushgateway at 127.0.0.1:9"
must:
  - id: M1
    text: "With defaults, the rendered values give argocd-server, repo-server and applicationset-controller 2 replicas, a PDB with minAvailable 1, and maxUnavailable 0 / maxSurge 1; the other components are unchanged."
  - id: M2
    text: "argocd_upgrade writes availability.tsv with /healthz probes every 2 s during the rollout and fails the postcheck on any failed probe unless --allow-downtime."
  - id: M3
    text: "argocd_upgrade --context dev-hub runs the full upgrade and postcheck against the dev-hub context and records a rehearsal for the target version."
  - id: M4
    text: "A hub upgrade proceeds when a passing rehearsal for the same target from the last 7 days exists."
must_not:
  - id: N1
    text: "A hub upgrade refuses with no rehearsal, a failed rehearsal, a rehearsal for another version, or one older than 7 days, unless --no-rehearsal (which is recorded) (paired control: M4)."
  - id: N2
    text: "argocd_upgrade refuses any context other than the hub or dev-hub."
  - id: N3
    text: "No rendered probe has periodSeconds or timeoutSeconds of 1."
  - id: N4
    text: "Setting the three replica variables to 1 renders no PDB and the pre-plan single-replica values."
  - id: N5
    text: "A signed Slack /argocd-upgrade request to the relay reaches the webhook, or the webhook accepts POST /api/v1/argocd-upgrade or an argocd-upgrade thread command (paired control: M3 and M4, the make-target path still upgrades)."
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    kind: offline
    what: "bats on rendered values and argocd_upgrade with captured stubs; a relay test that /argocd-upgrade is an unknown command with no fetch, and webhook tests that the route and thread command are gone; must_not tests red on the pre-fix tree."
  - id: E2
    proves: [M2, M3]
    kind: live
    what: "Operator: make argocd-upgrade-rehearse TO=<next patch> in the dev hub; availability.tsv has zero failures."
  - id: E3
    proves: [M1, M2, M4]
    kind: live
    what: "Operator: make argocd-upgrade TO=<same version> on the hub; zero /healthz failures, Applications unchanged, ArgoCD UI reachable throughout."
```
