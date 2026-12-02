# Blind spec review brief — v1.48.0 plan 2 rev 2 (command ledger, cut slice)

**Status:** review brief, 2026-12-02
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Get 2 reviewed by fable an vs neon"; rev 2 slice per "we have to get this done here then we can go back to five plans rule"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

Rev 2 below (inlined), rewritten after rev 1 reviews as a smaller slice. Verify every code claim in this worktree.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-02-relay-and-thread-commands-default-provider.md`, `docs/howto/webhook-operations.md`, `scripts/lib/webhook/commands.py`, `scripts/lib/webhook/config.py`, `scripts/lib/webhook/lifecycle.py`, `scripts/lib/webhook/status.py`, `scripts/tests/bin/test_cloud_bridge.py`, `scripts/tests/bin/test_webhook_command_ledger.py`, `scripts/tests/bin/test_webhook_notify_route.py` | read only |

## Questions

1. Are the claims about today's code accurate (file:line), and is the list of mutating vs read-only routes right?
2. Does any change break a current caller (Slack relay, cloud bridge, thread commands, status polling)?
3. Acceptance: must_nots red on today's code or justified invariants; evidence intents; contract readers complete.
4. Ledger security and concurrency.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.

---

## The spec (rev 2, inlined)

## v1.48.0 plan 2 — webhook job ledger (lost, not failed) and explicit provider on mutating cluster routes

**Status:** DRAFT rev 2 — cut slice per operator 2026-12-02; Neon + Fable reviews applied; intents not approved
**Approval:** writing approved 2026-10-23 ("go ahead"); scope kept in v1.48.0 as the cut-down slice, operator 2026-12-02: "For plan 2, if we put to Sunday grooming then it will skip others. We already skip one so we have to get this done here then we can go back to five plans rule"
**Branch:** `k3d-manager-v1.48.0`
**Risk:** medium — touches the webhook's job state and three request contracts
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-10-23 (rev 1); rev 2 2026-12-02

### Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator, and Slack and cloud-session users of the webhook, who need to know what happened to a cluster
   job after the webhook restarts, and that a request starts work only where they said.
2. **Must never:** start an `up`, `down`, `refresh` or `resume` against a cluster the request did not name, block or
   change any read-only request, or record a token or request text in the job ledger.
3. **Done when:** after a webhook restart, a job that was running shows as `lost` (not `failed`) with when it started
   and which process ran it, nothing waits forever on it, and a mutating cluster request that names no provider is
   refused with a clear message.

### Problem (as of 2026-12-02)

Rev 1's three motivating bugs are fixed and live-verified 2026-10-24
(`docs/bugs/2026-10-23-bare-tunnel-start-repoints-hostinger-tunnel.md`,
`docs/bugs/2026-10-23-shared-observability-acg-appset-orphans-hostinger-monitoring.md`,
`docs/bugs/2026-10-23-status-snapshot-age-missing-unit.md`). Slack retries are already deduped by `event_id`
(`bin/k3dm-webhook:335`, `:2501-2508`), and the cloud bridge persists processed ids (`bin/k3dm-cloud-bridge:326-328`).
Two gaps remain:

1. **A restart erases what happened.** `_clear_stale_jobs` (`bin/k3dm-webhook:1818-1843`) rewrites every `running` job
   to `failed` and posts "orphaned"; `_running_cluster_job` (`:640-658`) rewrites an over-age `queued`/`running` job to
   `failed` on a lookup. The pid lives only in the in-memory `_running_procs` (`scripts/lib/webhook/lifecycle.py:388-389`),
   so after a restart nothing records which process ran the job or when it started, and `failed` is indistinguishable
   from a job that ran and failed.
2. **A missing provider silently picks a cluster.** `POST /api/v1/cluster` defaults and coerces to `aws`
   (`bin/k3dm-webhook:2764-2766`), `cluster-resume` to `aws` (`:2875-2877`), `cluster-refresh` to `hostinger`
   (`:2851`). A malformed request starts work on a cluster nobody named.

### Change 1 — `scripts/lib/webhook/commands.py` (new): the job ledger

- One JSON line per event in `${K3DM_COMMAND_LEDGER:-<JOB_DIR parent>/commands.jsonl}`; the env override lives in
  `scripts/lib/webhook/config.py` beside `K3DM_JOB_DIR` (`:30`), for test isolation.
- Events: `accepted`, `started`, `finished`, `lost`. Fields, and only these: `ts` (UTC ISO), `event`, `job_id`
  (must match the job-id regex in `scripts/lib/webhook/config.py:19`, `^[0-9a-f]{8}$`), `action` (from the route table),
  `provider` (enum below), `pid` and `pid_start` (on `started`), `status` (on `finished`: the job's terminal status),
  `reason` (on `lost`: `webhook_restart` or `over_age`), `submitter_role` (role name only). No request body, no
  `response_url`, no thread text, no token; every string field passes `scripts/lib/webhook/redact.py` before writing.
- Writes: file mode `0600` (created with `os.open(..., O_WRONLY|O_CREAT|O_APPEND, 0o600)`), one `os.write` per event
  under a module lock (handlers and runners are threads). A write failure logs and never fails the job.
- Rotation: when the file exceeds 5 MiB, rename to `commands.jsonl.1` (one generation) before the next write.
- `record_started(job_id, pid)` also writes `pid` and `pid_start` (process start time from `ps -o lstart= -p`) into
  the job directory (`<job>/pid`, mode 0600), so a restarted webhook can read them.

### Change 2 — record the lifecycle; `lost` replaces `failed` for jobs the webhook lost

- `accepted` where each executable job directory is created; `started` where the runner records its pid
  (`scripts/lib/webhook/lifecycle.py:388-389`, and the other `write_text("running")` sites at `lifecycle.py:195`, `:253`,
  `scripts/lib/webhook/status.py:180`, `:451`); `finished` where a terminal status is written.
- **Thread anchors are not jobs:** the two `thread-anchor` directories (`bin/k3dm-webhook:2554`, `:2572`) get no ledger
  events. `cve-remediate` (`:2668-2711`) creates no job directory and is out of scope.
- `_clear_stale_jobs`: a `running` job becomes status `lost` (not `failed`), with a `lost` event (`reason:
  webhook_restart`, plus the persisted `pid`/`pid_start` when present); the Slack notice says "lost — webhook restarted
  mid-job; started <ts> by pid <pid>". Purge treats `lost` as terminal for retention.
- `_running_cluster_job`: an over-age job becomes `lost` (`reason: over_age`) instead of `failed`.
- **`lost` is terminal everywhere a reader asks:** the status route classifies it (`bin/k3dm-webhook:3090-3092`, new key
  `"lost": "lost"`), and the cloud bridge adds it to `TERMINAL_JOB_STATES` (`bin/k3dm-cloud-bridge:52`), so neither
  polls it until timeout.
- **No lifecycle block and no `command-clear`:** a `lost` job blocks nothing; behaviour of the global 409 overlap check
  is unchanged.

### Change 3 — mutating cluster routes require `provider`

- `POST /api/v1/cluster` (up/down; `:2764-2766`), `/api/v1/cluster-resume` (`:2875-2877`) and `/api/v1/cluster-refresh`
  (`:2851`): a body without `provider`, or with one outside the route's set (`aws|gcp|az|hostinger` for cluster,
  `aws|gcp|az` for resume, `aws|gcp|az|hostinger` for refresh), gets `400 {"error": "provider is required: one of …"}`
  before any job directory is created.
- **Read-only routes keep their defaults:** `/api/v1/cluster-status` (`:2793`) and `/api/v1/hostinger-status` still
  accept `{}`, as the cloud actions send (`scripts/lib/webhook/cloud_actions.py:19-20`).
- Callers that already send a provider are unaffected: cloud `sandbox-up`/`sandbox-down` fix `provider: aws`
  (`cloud_actions.py:21-22`); the Slack relay always sends one (`workers/slack-relay/index.js:460`, `:486`,
  `resolveProvider(text, 'hostinger')`).
- **Follow-up, not this slice:** the relay's own `hostinger` default for `/cluster-refresh`, and the thread-command
  defaults (`bin/k3dm-webhook:624`, `:1088`, `:1119`), still pick a cluster when the user types none. A `docs/bugs/`
  capture records them.

### Out of scope (later)

- Command dedup by `command_id` (rev 1 D2): Slack and the bridge already dedup.
- Metrics and a Grafana row (rev 1 D5).
- `bin/k3dm-cluster-state` desired/observed report and its cloud action: decide after the problem is restated with an
  open defect.

### What NOT to do

- No block on lifecycle commands for `lost` jobs; no new clear command.
- No request body, URL, thread text or token in the ledger; nothing outside the listed fields.
- No change to read-only routes, `/api/v1/make`, the relay, or thread commands.
- Tests never touch the real `~/.local/share/k3d-manager`: `K3DM_JOB_DIR` and `K3DM_COMMAND_LEDGER` point at a tmp dir,
  asserted first.

### Files

| File | Change |
|---|---|
| `scripts/lib/webhook/commands.py` | new — ledger (Change 1) |
| `scripts/lib/webhook/config.py` | `K3DM_COMMAND_LEDGER` path |
| `scripts/lib/webhook/lifecycle.py` | `started` / `finished` events, persisted pid (Change 2) |
| `scripts/lib/webhook/status.py` | `started` / `finished` at `:180`, `:451` |
| `bin/k3dm-webhook` | `accepted` at job creation; `_clear_stale_jobs` and `_running_cluster_job` → `lost`; status classification; provider required (Change 3) |
| `bin/k3dm-cloud-bridge` | `lost` in `TERMINAL_JOB_STATES` |
| `scripts/tests/bin/test_webhook_command_ledger.py` | new |
| `scripts/tests/bin/test_webhook_notify_route.py` | update its `_clear_stale_jobs` expectations (`failed` → `lost`) |
| `scripts/tests/bin/test_cloud_bridge.py` | `lost` terminal |
| `docs/howto/webhook-operations.md` | `lost` status, ledger location, provider-required |
| `docs/bugs/2026-12-02-relay-and-thread-commands-default-provider.md` | new capture (follow-up) |

### Contract readers

- **Job `status` file** — writers: `bin/k3dm-webhook:651`, `:1830`, `lifecycle.py:195`, `:253`, `status.py:180`, `:451`;
  readers: status route `bin/k3dm-webhook:3088-3092` (adds `lost`), `_running_cluster_job` `:647` (unchanged: only
  `queued`/`running` count), `_clear_stale_jobs` purge set `:1839` (adds `lost`), cloud bridge
  `TERMINAL_JOB_STATES` `bin/k3dm-cloud-bridge:52` (adds `lost`), `scripts/tests/bin/test_webhook_notify_route.py`.
- **`provider` request field** — readers: `bin/k3dm-webhook:2764`, `:2851`, `:2875` (now required), `:2793`
  (unchanged default); writers: `scripts/lib/webhook/cloud_actions.py:19-22` (unchanged), `workers/slack-relay/index.js:460`,
  `:486` (unchanged; always sends a provider).
- **Ledger file** — new; writer `commands.py`; reader: none yet (operator, `jq`).

### Acceptance

```yaml
must:
  - id: M1
    text: "each executable job gets accepted, started (with pid and pid_start, also persisted in the job dir) and finished events; thread anchors get none"
  - id: M2
    text: "after a simulated restart, a job left running becomes status lost with a lost event naming reason, pid and pid_start, and the Slack notice says lost"
  - id: M3
    text: "the status route reports lost as terminal and the cloud bridge stops polling a lost job"
  - id: M4
    text: "POST /api/v1/cluster, /cluster-resume and /cluster-refresh without a valid provider return 400 and create no job directory; cluster-status and hostinger-status with {} still succeed"
must_not:
  - id: N1
    text: "a mutating cluster request without provider starts a job on aws or hostinger"
    red_on_prefix: "today POST /api/v1/cluster {action: up} creates a job with provider aws (bin/k3dm-webhook:2764-2766), and /cluster-refresh {} uses hostinger (:2851): the new test fails on both"
  - id: N2
    text: "a job the webhook lost is recorded as failed"
    red_on_prefix: "today _clear_stale_jobs writes failed (:1830): the restart test asserting lost fails"
  - id: N3
    text: "a lost job is polled forever"
    red_on_prefix: "today the status route classifies any unknown status as in_progress (:3090-3092) and lost is not in TERMINAL_JOB_STATES: the classification test fails"
  - id: N4
    text: "the ledger records a token, response_url or request text, or is world-readable"
    red_on_prefix: "invariant (ledger is new); pinned by a test sending a body with a fake token, a response_url and thread text: none appears in the ledger, and its mode is 0600; mutant writing the whole body fails"
  - id: N5
    text: "a read-only request is refused for lacking provider"
    red_on_prefix: "invariant (positive control for N1): cluster-status and hostinger-status with {} succeed before and after; mutant applying the check to cluster-status fails"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    kind: offline
    command: "Claude on m4: pytest scripts/tests/bin/test_webhook_command_ledger.py test_webhook_notify_route.py test_cloud_bridge.py with K3DM_JOB_DIR and K3DM_COMMAND_LEDGER in tmp; red on pre-fix for N1-N3; mutants for N4, N5 and one leaving failed in _clear_stale_jobs; make lint-python"
    intent: "The tests fail if a cluster job can start on a cluster the request did not name, if a job lost in a restart is reported as failed or polled forever, if a read-only check is refused, or if a token or request text lands in the job ledger."
  - id: E2
    proves: [M1, M2]
    kind: live
    command: "operator-run on the hub after the promote: start a harmless job (cluster-status), restart the webhook mid-job (make restart-webhook); Claude reads the job status, ledger lines (fields only) and the Slack notice, read-only"
    intent: "On the hub, a job caught by a webhook restart shows as lost with when it started and which process ran it, and the Slack message says so."
  - id: E3
    proves: [M4]
    kind: live
    command: "operator-run after the promote and after Claude confirms deploy/hub carries the fix (a pre-fix webhook would start a refresh): POST /api/v1/cluster-refresh with {} gets 400 and no job directory; POST /api/v1/cluster-status with {} still answers; Claude reads the results"
    intent: "On the hub, a cluster refresh with no cluster named is refused with a clear message, while a status check with no cluster named still works."
interface:
  - "POST /api/v1/cluster, /cluster-resume, /cluster-refresh require provider; GET /api/v1/status/{job_id} may return lost; ledger ${K3DM_COMMAND_LEDGER}"
```

### Worker environment

k3d-manager, branch from `k3d-manager-v1.48.0`. No network. All tests set `K3DM_JOB_DIR` and `K3DM_COMMAND_LEDGER` to a
tmp dir and assert it before acting.

### Worker definition of done

Changes 1-3 in the listed files; the listed pytest files green; `make lint-python` green. Last message: the diff summary,
exact commands and counts, anything you could not run.

### Review dispositions (rev 1 → rev 2)

Reviews: Fable (blind, 2026-12-02) and Neon (blind, `gemini-4-neon-medium` via `--role review`, 2026-12-02); both
NEEDS FIXES. Claude/fork checked each against the code.

| Finding | Verdict | Evidence | Change |
|---|---|---|---|
| F1 Problem stale (bugs fixed) | CONFIRMED | 3 bug docs LIVE-VERIFIED 2026-10-24 | Problem restated from the two open gaps |
| F2 / N(bridge) cloud dedup claim wrong; E3 can't prove dedup | CONFIRMED | `bin/k3dm-cloud-bridge:326-328`, `:156` | dedup cut |
| F3 Slack dedup exists | CONFIRMED | `bin/k3dm-webhook:335`, `:2501-2508` | dedup cut |
| F4 D3 ignores `_clear_stale_jobs`; pid not persisted | CONFIRMED | `:1818-1843`; `lifecycle.py:388-389` | Change 2 rewrites the sweep; pid persisted |
| F5 lost-job block locks out sandbox-up | CONFIRMED | global 409 `:2760-2763` | block and `command-clear` cut |
| F6 / Neon 1 Acceptance: no intents, red list, controls | CONFIRMED | rev 1 Acceptance | intents added; N1-N3 red on pre-fix; N5 positive control |
| F7 / Neon 4 no Contract readers; provider defaults | CONFIRMED | `:2764`, `:2793`, `:2851`, `:2875`, `cloud_actions.py:19-22` | section added; read-only defaults kept |
| F8 / Neon 3 anchors are not jobs | CONFIRMED | `:2554`, `:2572` | anchors excluded; `cve-remediate` out of scope |
| F9 / Neon 2 Files incomplete | CONFIRMED | `lifecycle.py`, `status.py`, `config.py` | Files completed; dashboard dropped with D5 |
| Neon 2 `lost` polled as in_progress / bridge terminal set | CONFIRMED | `:3090-3092`; `bin/k3dm-cloud-bridge:52` | `lost` terminal in both (N3) |
| Neon 2 relay defaults hostinger | CONFIRMED | `workers/slack-relay/index.js:460`, `:486` | relay always sends provider; its default is a captured follow-up |
| F10 / Neon 4 target vocabulary; `target` collides with `/api/v1/make` | CONFIRMED | `cloud_actions.py:12`; `:2918` | no `target` field: `provider` with per-route enums |
| F11 ledger security and concurrency | CONFIRMED | `config.py:19` | id regex, listed fields, 0600, O_APPEND under lock, redact, rotation |
| F12 metrics path wrong | CONFIRMED | `:123-124`, `:1866` | metrics cut |
| F13 24 h dedup blocks retries | CONFIRMED | rev 1 D2 | moot (dedup cut) |
| F14 header stale | CONFIRMED | rev 1 header | header rewritten |
| F15 `make status` drift line | CONFIRMED | `bin/cluster-status-summary:34-56` | moot (cluster-state cut) |
| Neon remaining findings (thread `cleanup-stale-sandbox` reuses parent job id) | PARTLY | `:1156-1169` | no new job minted here; recorded in the follow-up bug |
