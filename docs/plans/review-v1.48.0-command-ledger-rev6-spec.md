# Blind spec review brief — v1.48.0 plan 2 rev 6 (detached jobs after a webhook restart)

**Status:** review brief, 2026-12-02
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Yes, and have neon and fable reviewed then send me intents"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

Rev 6 below (inlined). Focus on **Change 5** (detached jobs, process identity by libproc start time, the watcher,
`kill`, the next-step table), **M6-M8**, **N7-N8**, **E0**, **E5**, intent 3, and their Files and contract readers.
Changes 1-4 were reviewed in earlier revisions; flag anything in them that Change 5 breaks. Verify every code claim
in this worktree.

## Files

| File | Change |
|---|---|
| `bin/k3dm-webhook`, `bin/k3dm-cloud-bridge`, `bin/k3dm-plan2-launchd-probe`, `scripts/lib/webhook/proc.py`, `scripts/lib/webhook/lifecycle.py`, `scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl`, `docs/ideas.md` | read only |

## Questions

1. Is every claim about today's restart, overlap, Tier 2 and kill code accurate (file:line)? Is any reader of
   `queued`/`running` that must also treat `detached` as active missing?
2. Is matching by pid plus libproc start time sound (pid reuse, permissions, a `make` whose children outlive it,
   `setsid` process group), and is "libproc unavailable means gone" the right failure direction?
3. Races: the watcher vs `kill` vs a new job vs the next restart; a job detached across two restarts.
4. Do N7 and N8 go red on today's code, or are they justified invariants? Are E0 and E5 runnable and safe?
5. Is anything here better left out of this release?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.

---

## The spec (rev 6, inlined)

## v1.48.0 plan 2 — webhook job ledger (lost, not failed) and explicit provider on mutating cluster routes

**Status:** DRAFT rev 6 — a job still running after a webhook restart is `detached`, blocks other cluster jobs and can be killed; lost jobs say what to run next (operator 2026-12-02); intents not approved
**Approval:** writing approved 2026-10-23 ("go ahead"); scope kept in v1.48.0 as the cut-down slice, operator 2026-12-02: "For plan 2, if we put to Sunday grooming then it will skip others. We already skip one so we have to get this done here then we can go back to five plans rule"
**Branch:** `k3d-manager-v1.48.0`
**Risk:** medium — touches the webhook's job state and three request contracts
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-10-23 (rev 1); rev 2 and rev 3 2026-12-02

## Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator, and Slack and cloud-session users of the webhook, who need to know what happened to a cluster
   job after the webhook restarts, and that a request starts work only where they said.
2. **Must never:** start an `up`, `down`, `refresh` or `resume` against a cluster the request did not name, whether
   it came from the webhook API, a Slack slash command or a Slack thread command; block or change any read-only
   request; or record a token or request text in the job ledger.
3. **Done when:** after a webhook restart, a job whose process is still running shows as `detached`, blocks other
   cluster jobs until it ends, and can be stopped with `kill`; a job whose process is gone, or a detached job once it
   ends, shows as `lost` (not `failed`) with when it started, which process ran it for jobs that run one, and the
   command to run next; nothing waits forever on it, and a cluster-changing
   request that names no cluster (from the API, a slash command or a thread command) is refused with a message saying
   which clusters to choose from.

## Problem (as of 2026-12-02)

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

## Change 1 — `scripts/lib/webhook/commands.py` (new): one status writer and the ledger

**One status writer.** Every job status write goes through `commands.set_status(job_dir, status, **fields)`, which
writes the `status` file as today and appends the matching ledger event. Today there are ~40 direct
`(…/"status").write_text(...)` sites (`bin/k3dm-webhook`, `scripts/lib/webhook/lifecycle.py`, `status.py`), e.g.
`bin/k3dm-webhook:546`, `:911-1262` (thread commands), `:2239`, `:2391`, `:2415`, `:2659-3023` (routes), `:2744`
(`killed`), `lifecycle.py:195`, `:253`, `:599`, `status.py:180`, `:451`. The worker replaces all of them; a test greps
the three files and `scripts/lib/webhook/agent.py` and fails on any direct write outside `commands.py`. Event mapping:
`queued` → `accepted`; `running` → `started`; `success`, `failed`, `delivery_failed`, `killed`, `lost` → `finished`
(or `lost`). **Thread anchors** (`status = "thread-anchor"`, `bin/k3dm-webhook:2557`, `:2575`) are written through the
helper with no ledger event.

**Runners that never write `running` today** start doing so through the helper: `_run_cluster_refresh`
(`lifecycle.py:535`), `_run_cluster_diagnostics` (`status.py:457`), `_run_cluster_ask` (`agent.py:341`).

**Ledger file.** `${K3DM_COMMAND_LEDGER:-<JOB_DIR parent>/commands.jsonl}`; the override lives in
`scripts/lib/webhook/config.py` beside `K3DM_JOB_DIR` (`:30`). Opened with
`os.open(path, O_WRONLY|O_CREAT|O_APPEND|O_NOFOLLOW, 0o600)`, then `os.fchmod(fd, 0o600)` (a pre-existing file is
tightened); parent directory `0o700`. One `os.write` per event under a module lock. A write failure logs and never fails
the job. When the file exceeds 5 MiB it is renamed to `commands.jsonl.1` (one generation) before the next write.

**Fields — no free text at all.** Every field is an enum, id or number, validated before writing; an unknown value is
recorded as `"other"`, never copied:

| Field | Value | On |
|---|---|---|
| `ts` | UTC ISO-8601 from the webhook's clock (`datetime.now(timezone.utc)`) | all |
| `event` | `accepted` / `started` / `finished` / `lost` | all |
| `job_id` | `^[0-9a-f]{8}$` (`scripts/lib/webhook/config.py:19`) | all |
| `action` | the route's `action_name` (`bin/k3dm-webhook:2432+`) or the thread command name, matched against `^[a-z][a-z0-9-]{0,40}$` | `accepted` |
| `provider` | `aws`/`gcp`/`az`/`hostinger`/`hub`, or `null` when the job has none | `accepted` |
| `submitter_role` | a role name from `scripts/lib/webhook/policy.py`, else `other` | `accepted` |
| `kind` | `child` (a long-lived child process exists) or `in_process` | `started` |
| `pid` | child pid, only when `kind = child` | `started`, `lost` |
| `status` | the terminal status | `finished` |
| `reason` | `webhook_restart` / `over_age` | `lost` |

Because no field carries free text, no redaction is needed; a test still sends a body with a fake token,
`response_url` and thread text and asserts none appears.

**pid semantics.** A pid is recorded only where a long-lived child exists: `_run_cluster` (`lifecycle.py:388-389`),
`_run_cluster_resume` (`lifecycle.py:504-505`), and `_run_make_target` (after its spawn at `lifecycle.py:205`; its
`running` write at `:195` stays first, so `started` carries `kind: child` and a later `commands.record_pid` adds the
pid). `record_pid` writes `<job>/pid` as JSON `{"pid": <int>, "started_ts": "<UTC ISO>"}`, mode 0600. No `ps`/`lstart`
call (avoids the post-NEF fork hazard noted at `bin/k3dm-webhook:581-584` and the local-time format). Every other runner
is `kind: in_process`.

## Change 2 — `lost` replaces `failed` for jobs the webhook lost

- `_clear_stale_jobs` (`bin/k3dm-webhook:1818-1843`): a job whose status is `queued` **or** `running` (today only
  `running`, `:1829`) becomes `lost` with a `lost` event (`reason: webhook_restart`, plus `pid` from `<job>/pid` when
  present). Slack notice: `lost — webhook restarted mid-job; started <started_ts>` plus ` by pid <pid>` when `<job>/pid`
  exists; when it does not, `started <ts of the job's accepted event, else job dir mtime as UTC ISO>` and no pid clause.
  The purge set (`:1839`) adds `lost`.
- `_running_cluster_job` (`:642-660`; read `:649`, write `:652`): an over-age `queued`/`running` job becomes `lost`
  (`reason: over_age`) instead of `failed`.
- `lost` is terminal for every reader: the status route classification (`bin/k3dm-webhook:3090-3092`, add
  `"lost": "lost"`), the bridge's `TERMINAL_JOB_STATES` (`bin/k3dm-cloud-bridge:52`) and its `_result_classification`
  (`bin/k3dm-cloud-bridge:445-447`, add `"lost": "lost"`).
- No lifecycle block and no `command-clear`; the global 409 overlap check is unchanged.

## Change 3 — mutating cluster routes require `provider`

- `POST /api/v1/cluster` (up/down) and `/api/v1/cluster-resume`: validate `provider` **before** `_JOB_OVERLAP_LOCK`
  (on `/cluster`, after the action check and the `kill` branch, `bin/k3dm-webhook:2727-2752`; on `/cluster-resume`,
  before `:2870`), so a provider-less request gets 400 even while a job runs. Sets: `aws|gcp|az|hostinger` for
  `/cluster`, `aws|gcp|az` for resume. `/api/v1/cluster-refresh` (`:2851`): `aws|gcp|az|hostinger`, checked before the
  job directory is created. Error: `400 {"error": "provider is required: one of …"}`; no job directory, no ledger event.
- **`trust-vault-ca` is exempt:** `action: "trust-vault-ca"` and `trust_vault_ca: true` run `./bin/cluster-up
  --trust-vault-ca` (`lifecycle.py:370-371`) and never use `provider`, so they keep working without one
  (`scripts/tests/bin/webhook_make_targets.py:39` is the positive control and stays unchanged).
- `kill` needs no provider (unchanged).
- **Read-only routes keep their defaults:** `/api/v1/cluster-status` (`:2793`) and `/api/v1/hostinger-status` accept
  `{}` (`scripts/lib/webhook/cloud_actions.py:19-20`).
- Callers that already send a provider are unaffected: cloud `sandbox-up`/`sandbox-down` (`cloud_actions.py:21-22`);
  the Slack relay's `/cluster-up` and `/cluster-down` (`workers/slack-relay/index.js:428`, `:444`, strict). The relay's
  `/cluster-refresh` (`:486`) changes in Change 4.
- **Follow-up, not this slice:** thread `cleanup-stale-sandbox` reusing its parent job id (`:1156-1169`) goes in a
  `docs/bugs/` capture.

## Change 4 — Slack commands name their cluster (rev 4, operator 2026-12-02: "Yes, please")

Today a Slack request without a cluster still picks one, before the webhook's API check can see it:

- **Slash `/cluster-refresh`** (`workers/slack-relay/index.js:485-498`): `resolveProvider(text, 'hostinger')` sends
  `provider: hostinger` when the text is empty or unknown. Change to `resolveProviderStrict(text)` (`:33-39`, already
  used by `/cluster-up` `:428` and `/cluster-down` `:444`); on error reply in the same form as those, with the usage
  line `/cluster-refresh <cluster>`, clusters `aws, gcp, az, hostinger`, example `/cluster-refresh hostinger`, and send
  nothing to the webhook. `/cluster-up`, `/cluster-down` and `/cluster-resume` (`:500-504`, already strict) are
  unchanged.
- **Thread `cluster-up` / `cluster-down`** (`bin/k3dm-webhook:616-625` `_parse_cluster_args`, callers `:1139`,
  `:1176`): the provider defaults to `hostinger`, so a bare `cluster-up` in a thread brings up Hostinger. Return `None`
  when no provider token is present; both callers then reply with `_notify_job` "name the cluster: `cluster-up
  <aws|gcp|az|hostinger>`" (`cluster-down` likewise) and start no job and create no job directory. Fix the docstring
  (`:620`).
- **Thread `cluster-refresh`** (`:1087-1088`) and **thread `cluster-resume`** (`:1118-1119`): same rule; refresh
  accepts `aws|gcp|az|hostinger`, resume `aws|gcp|az` (matching the API, Change 3, and the slash command's
  `VALID_PROVIDERS`). The check runs before the job directory is created (`:1082` for refresh, `:1122` for resume).
- **Thread / standalone `refresh`** (`:1097-1111`; listed in `_STANDALONE_CMDS` `:781`, role in
  `scripts/lib/webhook/policy.py:87`) creates a job and runs `_run_cluster_refresh` with no cluster argument at all.
  Fold it into the `cluster-refresh` branch (`elif cmd in ("cluster-refresh", "refresh"):`) so it obeys the same rule;
  `refresh hostinger` then refreshes Hostinger as `cluster-refresh hostinger` does.
- **Order:** in every thread branch above (`up`/`cluster-up` `:1171`, `down`/`cluster-down` `:1134`,
  `resume`/`cluster-resume` `:1113`, refresh), the cluster check runs **before** `_running_cluster_job()`, so a bare
  command gets "name the cluster" even while another job runs (parity with Change 3's check before the lock).
- **`trust-vault-ca` stays exempt in threads too:** `cluster-up --trust-vault-ca` (or `trust-vault-ca`,
  `_has_trust_vault_ca_flag`, `:1187`) without a cluster still runs, as the API route does (Change 3).
- **Help text** `:1281`: `cluster-up <provider> [dry-run]`, `cluster-down <provider> [dry-run]`,
  `cluster-refresh <provider>`, `cluster-resume <provider>`.
- **Read-only Slack commands keep their defaults:** `/cluster-status` (`:460`) and `/cluster-diagnose` (`:81`) still
  default to `hostinger`.
- **Behaviour change for the operator:** a bare `/cluster-refresh` or thread `cluster-refresh` (today: Hostinger)
  now has to say `hostinger`. `docs/howto/slack-slash-commands.md` changes `[aws|gcp|az|hostinger]` (optional) to
  `<aws|gcp|az|hostinger>` (required) for `/cluster-refresh` (`:341` and its manifest `usage_hint`, `:154-158`).
  `scripts/tests/plugins/slack_slash_commands.bats:74` follows the table row; `:47` stays (it pins `/cluster-status`'s
  optional hint, `:143`); add one scoped check that `/cluster-refresh`'s manifest entry carries the required hint.
- **Deploy:** the relay is a Cloudflare Worker, not on the hub; `make hub-deploy` does not ship it.
  `.github/workflows/deploy-worker.yml:4-9` deploys it automatically when a merge to `main` touches
  `workers/slack-relay/**`; `make deploy-worker` (operator, Keychain) is only the fallback if that workflow fails.
  **Window:** if the hub is promoted before the merge, the old relay still sends `provider: hostinger` for a bare
  `/cluster-refresh`, which the new webhook accepts, so that one command keeps today's behaviour until the relay
  deploys. Harmless (no worse than today); E4 runs only after the workflow has deployed the relay.

## Change 5 — a job still running after a restart is `detached`, not `lost` (rev 6, operator 2026-12-02: "Yes")

**Why.** Cluster jobs are started with `posix_spawn(..., setsid=True)` (`bin/k3dm-webhook:599`,
`scripts/lib/webhook/proc.py:45`), and the webhook's LaunchAgent sets no `AbandonProcessGroup`
(`scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl`), so a running `make up`/`down` keeps running when the
webhook restarts. Proof (Claude, m4-air, macOS 26.5.2, 2026-12-02T21:55:25Z, a throwaway LaunchAgent running only
`sleep`): a `setsid` child of a booted-out agent was alive after `launchctl bootout`; the control without `setsid`
was not. Today the new webhook marks such a job `failed` and `_running_cluster_job` (`:649`) stops seeing it, so a
second `up` can start on the same cluster while the first is still running. **Before dispatch** the operator repeats
the probe on the hub (m5) to confirm the same OS behaviour; the probe script is `bin/k3dm-plan2-launchd-probe`
(committed with rev 6), which bootstraps a LaunchAgent under a `com.k3dm.probe.*` label that runs only `/bin/sleep`, boots it
out, reports `alive yes/no` for the `setsid` child and the control, and kills and removes what it made.

**Process identity without forking.** `commands.record_pid` stores `{"pid", "started_ts", "start_tv"}` where
`start_tv` is the child's own start time read with libproc `proc_pidinfo(pid, PROC_PIDTBSDINFO)`
(`pbi_start_tvsec`, `pbi_start_tvusec`) through `ctypes`, right after the spawn. A process **matches** a job when
`proc_pidinfo` succeeds for the pid and returns the same `start_tv`; it returns 0 with `ESRCH` once the process is
gone (probe above: struct 136 bytes, `pgid == pid` for a `setsid` child, start delta 0.0 s). A reused pid has a
different start time, so it never matches. No `ps`, no fork (the post-NEF hazard at `bin/k3dm-webhook:581-584`). If
libproc cannot be loaded, every job is treated as gone (today's behaviour), logged once.

**At startup** (`_clear_stale_jobs`, Change 2): a `queued`/`running` job whose `<job>/pid` matches a live process
becomes `detached` (ledger event `detached`, `reason: webhook_restart`, `pid`); Slack notice: "still running after a
webhook restart — pid <pid>, started <started_ts>; other cluster jobs wait for it; `kill` in this thread stops it".
Any other `queued`/`running` job becomes `lost` as in Change 2.

**While detached.**
- `detached` counts as active wherever `queued`/`running` do: `_running_cluster_job` (`:649`; the over-age rewrite
  at `:652` never applies to a detached job whose process still matches) and `_active_tier2_job` (`:673`). So a new
  `up`, `down`, `resume` or Tier 2 sandbox run is refused with the existing "already running" message.
- A watcher thread started after `_clear_stale_jobs` checks each detached job every 30 s. When the process no longer
  matches, the job becomes `lost` (`reason: detached_exit`): the exit code is not visible to a non-parent, so the
  notice says "ended after a webhook restart; result unknown", adds the redacted last lines of the job log
  (`read_job_output(..., redact=_redact_secrets)`, as the diagnosis command does) and the next step below.
- **`kill`** (thread `:1005-1015`, API `:2730-2746`): when the job is not in `_running_procs` but is `detached` and its
  pid matches, send `SIGTERM` to the process group (`os.killpg(pid, …)`; `pgid == pid` for a `setsid` child) and set
  `killed`. A pid that does not match is never signalled.
- Status route classification (`:3090-3092`) and the cloud bridge treat `detached` as `in_progress` (not terminal).

**Next step in every `lost` notice** (Change 2 and `detached_exit`), from the job's `action` and `provider` files
(Change 1 writes `<job>/provider` beside the existing `<job>/action` on the `accepted` event):

| Lost job | Next step in the notice |
|---|---|
| `up` on `aws`/`gcp`/`az` | `cluster-resume <provider>` — continues from the last checkpoint |
| `up` on `hostinger` | `cluster-up hostinger` — reruns from the start (Hostinger has no checkpoints yet; `docs/ideas.md`, 2026-12-02) |
| `resume` | `cluster-resume <provider>` |
| `down` | `cluster-down <provider>` |
| `refresh` | `cluster-refresh <provider>` |
| anything else, or provider unknown | `cluster-status` to see where things stand |

## Out of scope (later)

- Resumable bring-up and teardown for Hostinger and the hub (`docs/ideas.md`, 2026-12-02).
- Reporting a detached job's real exit code (needs a supervisor that outlives the webhook).

- Command dedup by `command_id` (rev 1 D2): Slack and the bridge already dedup.
- Metrics and a Grafana row (rev 1 D5).
- `bin/k3dm-cluster-state` desired/observed report and its cloud action: decide after the problem is restated with an
  open defect.

## What NOT to do

- No block on lifecycle commands for `lost` jobs (their process is gone); block only while a `detached` job's process
  still matches; no new clear command.
- Never signal a pid whose start time does not match the job's `start_tv`.
- No request body, URL, thread text or token in the ledger; nothing outside the listed fields.
- No change to read-only routes or commands (`/cluster-status`, `/cluster-diagnose`, `hostinger-status`), `/api/v1/make`,
  or any relay command other than `/cluster-refresh`.
- Tests never touch the real `~/.local/share/k3d-manager`: `K3DM_JOB_DIR` and `K3DM_COMMAND_LEDGER` point at a tmp dir,
  asserted first.

## Files

| File | Change |
|---|---|
| `scripts/lib/webhook/commands.py` | new — `set_status`, `record_pid` (with libproc `start_tv`), process match, ledger (Changes 1, 5) |
| `scripts/lib/webhook/config.py` | `K3DM_COMMAND_LEDGER` path |
| `scripts/lib/webhook/lifecycle.py` | status writes via helper; `record_pid` at `:205`, `:389`, `:505`; `running` in `_run_cluster_refresh` |
| `scripts/lib/webhook/status.py` | status writes via helper; `running` in `_run_cluster_diagnostics` |
| `scripts/lib/webhook/agent.py` | `running` (and terminal) via helper in `_run_cluster_ask` |
| `bin/k3dm-webhook` | status writes via helper; `_clear_stale_jobs` and `_running_cluster_job` → `lost`; status classification; provider checks before the lock (Change 3) |
| `bin/k3dm-cloud-bridge` | `lost` in `TERMINAL_JOB_STATES` and `_result_classification` |
| `scripts/tests/bin/test_webhook_command_ledger.py` | new |
| `scripts/tests/bin/test_webhook_notify_route.py` | add `"provider": "aws"` at `:638`, `:662`, `:688`, `:701`, `:738` (their role / 409 assertions unchanged); `:305` asserts the `lost` notice instead of `orphaned` |
| `scripts/tests/lib/webhook.bats` | `:269` becomes "unknown provider returns 400"; `:712-732` provider-less up/down bodies gain `"provider":"aws"` |
| `scripts/tests/bin/webhook_make_targets.py` | unchanged; listed as the `trust-vault-ca` exemption control |
| `scripts/tests/bin/test_cloud_bridge.py` | `lost` terminal and classified |
| `docs/howto/webhook-operations.md` | `lost` and `detached` statuses, next-step table, ledger location and fields, provider-required |
| `bin/k3dm-plan2-launchd-probe` | read only — written by Claude in rev 6 (shellcheck clean; m4 run 2026-12-02T21:57:27Z: setsid yes, control no); the operator runs it on the hub for E0 |
| `scripts/tests/bin/test_webhook_detached.py` | new — detached at startup, blocks new jobs, watcher turns it lost, kill, pid reuse, next-step table |
| `workers/slack-relay/index.js` | `/cluster-refresh` uses `resolveProviderStrict` (Change 4) |
| `workers/slack-relay/test/relay.test.mjs` | `/cluster-refresh` with empty or unknown text: usage reply, no webhook call; with `hostinger`: forwarded |
| `scripts/tests/bin/test_webhook_thread_dispatch.py` | bare thread `cluster-up`, `cluster-down`, `cluster-refresh`, `refresh`, `cluster-resume`: reply, no thread started, no job directory, also while another job runs; `cluster-up --trust-vault-ca` without a cluster still starts; named providers (`:161-162`) unchanged |
| `docs/howto/slack-slash-commands.md` | `/cluster-refresh <cluster>` required (`:341`, manifest `usage_hint`) |
| `scripts/tests/plugins/slack_slash_commands.bats` | `:74` follows the table row; `:47` unchanged; new scoped check of `/cluster-refresh`'s manifest hint |
| `scripts/tests/lib/webhook.bats` (rev 5 addition) | `:429` `_parse_cluster_args("cluster-down dryrun")` becomes `(None, True)` |
| `scripts/lib/webhook/policy.py` | read only (`refresh` role `:87` unchanged) |
| `docs/bugs/2026-12-02-thread-cleanup-reuses-parent-job-id.md` | new capture (follow-up) |

## Contract readers

- **Job `status` file** — writers: every direct write listed in Change 1 (moved behind `commands.set_status`); readers:
  status route `bin/k3dm-webhook:3088-3092` (adds `lost`), `_running_cluster_job` `:649` (unchanged: `queued`/`running`),
  `_clear_stale_jobs` `:1829` (now `queued`/`running`) and purge `:1839` (adds `lost`), thread-anchor check `:740`
  (unchanged), cloud bridge `TERMINAL_JOB_STATES` `:52` and `_result_classification` `:445-447` (add `lost`),
  `scripts/tests/bin/test_webhook_notify_route.py:305`.
- **`provider` request field** — readers: `bin/k3dm-webhook:2764`, `:2851`, `:2875` (now required, checked before the
  lock), `:2793` (unchanged default); writers: `scripts/lib/webhook/cloud_actions.py:19-22` (unchanged),
  `workers/slack-relay/index.js:428`, `:444` (unchanged; `:486` changes in Change 4); tests `scripts/tests/lib/webhook.bats:269`, `:712-732`,
  `scripts/tests/bin/test_webhook_notify_route.py:638-738`, `scripts/tests/bin/webhook_make_targets.py:39` (exempt).
- **Slack cluster argument** (rev 4) — writers: Slack users. Readers: relay `resolveProvider`/`resolveProviderStrict`
  (`workers/slack-relay/index.js:27-39`; `/cluster-refresh` `:486` now strict, `/cluster-status` `:460` and
  `/cluster-diagnose` `:81` unchanged), webhook `_parse_cluster_args` (`bin/k3dm-webhook:616-625`, callers `:1139`,
  `:1176`), thread refresh `:1088`, thread resume `:1119`; docs `docs/howto/slack-slash-commands.md:341`; tests
  `scripts/tests/plugins/slack_slash_commands.bats:74` (`:47` unchanged), `scripts/tests/bin/test_webhook_thread_dispatch.py:161-162`,
  `scripts/tests/lib/webhook.bats:429` (default becomes `None`), `:1017` (explicit `hostinger`, unchanged), thread
  `refresh` `bin/k3dm-webhook:1097-1111` (folded into refresh), help text `:1281`, `workers/slack-relay/test/relay.test.mjs`.
- **`<job>/pid`** — new; writer `commands.record_pid`; readers `_clear_stale_jobs`, the detached watcher, `kill`
  (thread `:1005-1015`, API `:2730-2746`).
- **`detached` status** (rev 6) — writer `_clear_stale_jobs`; readers `_running_cluster_job` `:649`, `_active_tier2_job`
  `:673`, diagnosis/logs reason `:1028`, `:1044` (treat as not finished), status route `:3090-3092`, cloud bridge
  `_result_classification` `:445-447` (both `in_progress`), purge `:1839` (never purged while detached).
- **`<job>/provider`** — new; writer `commands.set_status` on `accepted`; reader the next-step table.
- **Ledger file** — new; writer `commands.py`; reader: none yet (operator, `jq`).

## Acceptance

```yaml
must:
  - id: M1
    text: "every status write goes through set_status, so each job gets accepted, started (kind child with pid where a child exists, else in_process) and finished events; thread anchors get none; no direct status write remains outside commands.py"
  - id: M2
    text: "after a simulated restart, a job left queued or running becomes status lost with a lost event (reason, and pid when <job>/pid exists), and the Slack notice says lost with the start time and, when known, the pid"
  - id: M3
    text: "the status route and the bridge's _result_classification report lost as lost, and the bridge stops polling a lost job"
  - id: M4
    text: "POST /api/v1/cluster, /cluster-resume and /cluster-refresh without a valid provider return 400 (also while another job holds the overlap lock) and create no job directory; trust-vault-ca, kill, cluster-status and hostinger-status still succeed without one"
  - id: M6
    text: "after a simulated restart, a queued or running job whose recorded pid and start time match a live process becomes detached (ledger event detached), a new up/down/resume or Tier 2 run is refused while it lives, and when the process ends the job becomes lost with reason detached_exit, the redacted log tail and the next step"
  - id: M7
    text: "kill on a detached job whose pid matches signals its process group and sets killed; kill on one whose pid does not match signals nothing"
  - id: M8
    text: "every lost notice carries the next step from the table (cluster-resume for aws/gcp/az up, cluster-up hostinger for Hostinger up, cluster-down, cluster-refresh, cluster-status otherwise)"
  - id: M5
    text: "slash /cluster-refresh with empty or unknown text replies with usage naming the clusters and makes no webhook call; thread cluster-up, cluster-down, cluster-refresh, refresh and cluster-resume without a cluster reply naming the clusters (also while another job runs), start no thread and create no job directory; thread cluster-up --trust-vault-ca without a cluster still runs; with a named cluster all behave as today"
must_not:
  - id: N1
    text: "a mutating cluster request without provider starts a job on aws or hostinger"
    red_on_prefix: "today POST /api/v1/cluster {action: up} creates a job with provider aws (bin/k3dm-webhook:2764-2766), /cluster-resume {} uses aws (:2875-2877), and /cluster-refresh {} uses hostinger (:2851): the new test fails on all three; with a job running, today's /cluster {action: up} returns 409, not 400"
  - id: N2
    text: "a job the webhook lost is recorded as failed"
    red_on_prefix: "today _clear_stale_jobs writes failed for running (:1830) and ignores queued (:1829), and _running_cluster_job writes failed for over-age jobs (:652): the restart and over-age tests asserting lost fail"
  - id: N3
    text: "a lost job is polled forever"
    red_on_prefix: "today the status route and the bridge's _result_classification (:445-447) map any unknown status to in_progress, and lost is not in TERMINAL_JOB_STATES (:52): the classification tests fail"
  - id: N4
    text: "the ledger records a token, response_url or request text, or is world-readable"
    red_on_prefix: "invariant (ledger is new); pinned by a test sending a body with a fake token, a response_url and thread text: none appears in the ledger; a pre-existing 0644 ledger is 0600 after the first write; a symlinked ledger path is refused (O_NOFOLLOW); mutant writing the whole body fails"
  - id: N7
    text: "a second cluster job starts while a job from before the restart is still running"
    red_on_prefix: "today _clear_stale_jobs writes failed for a running job (:1830) whatever its process, and _running_cluster_job (:649) then ignores it: a test with a live matching child process and a new up after restart fails"
  - id: N8
    text: "a reused pid is treated as the job (blocked on, or signalled by kill)"
    red_on_prefix: "invariant (pid and start_tv are new); pinned by a test with a pid file whose start_tv differs from the live process: the job becomes lost, nothing is blocked, kill signals nothing; mutants comparing pid only, or killing without the match, fail"
  - id: N6
    text: "a Slack slash or thread command without a cluster starts work on hostinger"
    red_on_prefix: "today /cluster-refresh with empty text forwards provider hostinger (workers/slack-relay/index.js:486), thread cluster-up, cluster-down, cluster-refresh and cluster-resume default to hostinger (bin/k3dm-webhook:624, :1088, :1119), and thread refresh starts _run_cluster_refresh with no cluster (:1097-1111): the new relay and thread tests fail on all six"
  - id: N5
    text: "a read-only request is refused for lacking provider"
    red_on_prefix: "invariant (positive control for N1 and N6): cluster-status and hostinger-status with {}, trust-vault-ca without provider (webhook_make_targets.py:39), slash /cluster-status with empty text and /cluster-diagnose apps (verb without a cluster; index.js:81) still go to hostinger before and after, and empty-text /cluster-diagnose still returns usage (index.js:91-93, relay.test.mjs:589-595); mutants applying the check to cluster-status, trust-vault-ca or the relay's /cluster-status fail"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, M5, M6, M7, M8, N1, N2, N3, N4, N5, N6, N7, N8]
    kind: offline
    command: "Claude on m4: pytest scripts/tests/bin/test_webhook_command_ledger.py scripts/tests/bin/test_webhook_notify_route.py scripts/tests/bin/test_cloud_bridge.py scripts/tests/bin/webhook_make_targets.py scripts/tests/bin/test_webhook_thread_dispatch.py scripts/tests/bin/test_webhook_detached.py, node --test workers/slack-relay/test/relay.test.mjs, and bats scripts/tests/lib/webhook.bats scripts/tests/plugins/slack_slash_commands.bats (bash 5 and 3.2), with K3DM_JOB_DIR and K3DM_COMMAND_LEDGER in tmp; red on pre-fix for N1-N3, N6 and N7; mutants for N4, N5, one leaving failed in _clear_stale_jobs, one dropping queued from it, and one direct status write outside commands.py; make lint-python"
    intent: "The tests fail if a cluster job can start on a cluster the request did not name (from the API, a Slack slash command or a Slack thread command), if a job lost in a restart is reported as failed or polled forever, if a job still running after a restart can be joined by a second job on the same cluster or is mistaken for a reused process, if a read-only check is refused, or if a token or request text lands in the job ledger."
  - id: E2
    proves: [M1, M2]
    kind: live
    command: "operator-run on the hub after the promote: start a harmless job (cluster-status), restart the webhook mid-job (make restart-webhook); Claude reads the job status, ledger lines (fields only) and the Slack notice, read-only"
    intent: "On the hub, a job caught by a webhook restart shows as lost with when it started, and the Slack message says so."
  - id: E3
    proves: [M4]
    kind: live
    command: "operator-run after the promote and after Claude confirms deploy/hub carries the fix (a pre-fix webhook would start a refresh): POST /api/v1/cluster-refresh with {} gets 400 and no job directory; POST /api/v1/cluster-status with {} still answers; Claude reads the results"
    intent: "On the hub, a cluster refresh with no cluster named is refused with a clear message, while a status check with no cluster named still works."
  - id: E0
    proves: [M6]
    kind: live
    command: "before dispatch, operator on the hub (m5): bin/k3dm-plan2-launchd-probe; Claude reads its output (alive yes/no for the setsid child and the control); m4 result 2026-12-02T21:55:25Z: setsid yes, control no"
    intent: "On the hub, a process started the way the webhook starts cluster jobs keeps running when the webhook is restarted, which is the case this plan handles."
  - id: E5
    proves: [M6, M8, N7]
    kind: live
    command: "after the promote, during the next ACG cluster-up aws the operator runs anyway (ephemeral sandbox): operator restarts the webhook mid-run (make restart-webhook) and tries cluster-up aws in the thread; Claude reads, read-only, the job status (detached), the refusal, and when make up ends the lost notice with cluster-resume aws as next step"
    intent: "On the hub, a sandbox bring-up caught by a webhook restart keeps running, shows as detached, blocks a second bring-up, and when it ends says what happened and to run cluster-resume aws next."
  - id: E4
    proves: [M5, N6]
    kind: live
    command: "after the promote and after the merge's deploy-worker workflow (.github/workflows/deploy-worker.yml) has deployed the relay (make deploy-worker by the operator only if it failed): the operator types /cluster-refresh with no cluster in Slack and gets the usage reply, then cluster-refresh with no cluster in a job thread and gets the name-the-cluster reply; Claude confirms read-only that no new job directory appeared on the hub; /cluster-status with no cluster still answers"
    intent: "In Slack, a refresh with no cluster named, as a slash command or in a thread, is refused with the list of clusters and nothing runs, while a status check with no cluster still works."
interface:
  - "job status may be detached (in_progress); <job>/pid holds start_tv; Slack /cluster-refresh and thread cluster-up/down/refresh/resume require a cluster argument; POST /api/v1/cluster, /cluster-resume, /cluster-refresh require provider; GET /api/v1/status/{job_id} may return lost; ledger ${K3DM_COMMAND_LEDGER}"
```

## Worker environment

k3d-manager, branch from `k3d-manager-v1.48.0`. No network. All tests set `K3DM_JOB_DIR` and `K3DM_COMMAND_LEDGER` to a
tmp dir and assert it before acting.

## Worker definition of done

Changes 1-4 in the listed files; the listed pytest files, `node --test workers/slack-relay/test/relay.test.mjs` and
`bats scripts/tests/lib/webhook.bats` green; `make lint-python` green. (`scripts/tests/plugins/slack_slash_commands.bats`
has a guard, `:126-138`, that fails while `bin/k3dm-webhook` is uncommitted: Claude runs it after the land commit; do
not edit that guard.) Last message: the diff summary,
exact commands and counts, anything you could not run.

## Review dispositions (rev 1 → rev 2)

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

## Review dispositions (rev 2 → rev 3)

Neon blind review of rev 2 (`gemini-4-neon-medium`, 2026-12-02): NEEDS FIXES. Coordinator confirmed findings 1 and 3;
the fork checked the rest against the code.

| Finding | Verdict | Evidence | Change |
|---|---|---|---|
| 1 provider change breaks unlisted tests | CONFIRMED | `scripts/tests/lib/webhook.bats:269`, `:712-732`; `test_webhook_notify_route.py:638`, `:662`, `:688`, `:701`, `:738`; `webhook_make_targets.py:39` | all listed in Files and Contract readers with the exact edit; `:269` becomes 400 |
| 2 runners and pid semantics | CONFIRMED | ~40 direct status writes (e.g. `bin/k3dm-webhook:546`, `:2239`, `:2391`, `:2415`, `:2744`; `lifecycle.py:195`, `:599`); pid only at `lifecycle.py:389`, `:505` (+ spawn `:205`) | one `set_status` helper for every write, enforced by a grep test; pid only for `kind: child`; `agent.py` added |
| 3 `_clear_stale_jobs` ignores `queued` | CONFIRMED | `bin/k3dm-webhook:1829` | `queued` and `running` → `lost`; refresh, diagnostics and ask now write `running` |
| 4 provider read inside the lock; `trust-vault-ca` | CONFIRMED | `:2727-2756`, `:2870`; `lifecycle.py:370-371` | validated before the lock; `trust-vault-ca` and `kill` exempt (stated, with control) |
| 5 bridge `_result_classification` | CONFIRMED | `bin/k3dm-cloud-bridge:445-447` | `lost` added |
| 6 `ps lstart` after NEF; pid file format; redaction API | CONFIRMED | `bin/k3dm-webhook:581-584`; `redact.py` has `scrub_credentials`, no `redact()` | no `ps` call (ts from the webhook clock); pid file JSON pinned; fallback text defined; no free-text fields, so no redaction step |
| 7 per-event field rules | CONFIRMED | route table `:2432+`; diagnostics accepts `hub` (`cloud_actions.py:12`) | field table with event scope; `hub` in the enum; `null` provider when none; `other` for unknown |
| 8 Acceptance gaps | CONFIRMED | `:2875-2877`, `:652` | N1 adds resume and the 409-vs-400 case; N2 adds over-age; E1 full paths and test list |
| 9 line refs; `O_NOFOLLOW`; chmod | CONFIRMED | `:642-660`, `:649`, `:652`; `test_webhook_notify_route.py:305` asserts `orphaned` | refs fixed; `O_NOFOLLOW`, `fchmod 0o600`, parent `0o700` |

Intent wording changed (operator re-approval needed):

- Intent 3, **was:** "after a webhook restart, a job that was running shows as `lost` (not `failed`) with when it started
  and which process ran it, nothing waits forever on it, …" **now:** "after a webhook restart, a job that was queued or
  running shows as `lost` (not `failed`) with when it started, and which process ran it for jobs that run one, nothing
  waits forever on it, …"
- E2, **was:** "…shows as lost with when it started and which process ran it, and the Slack message says so." **now:**
  "…shows as lost with when it started, and the Slack message says so." (the live probe's `cluster-status` job runs
  in-process, so it has no pid)

## Rev 4 changes (operator 2026-12-02)

Asked whether the rule covered the ACG sandbox and Slack; answer: every cluster job through the webhook, but the Slack
relay and thread commands kept their own `hostinger` default. Operator: "Yes, please" (add them in this release).
Added Change 4, M5, N6, E4; intents 2 and 3 and E1 reworded to name Slack; the follow-up capture narrowed to the
thread cleanup job id. Needs intent re-approval and a Neon review of the delta before dispatch.

## Rev 5 changes (Neon blind review of rev 4, 2026-12-02, NEEDS FIXES; each finding checked against the code)

| Neon finding | Verdict | Evidence | Applied |
|---|---|---|---|
| 1 thread/standalone `refresh` missed | CONFIRMED | `bin/k3dm-webhook:1097-1111`, `:781` | folded into the refresh branch; M5, N6, test row |
| 2 `webhook.bats:429` asserts the `hostinger` default | CONFIRMED | `:429` | Files + contract readers |
| 3 wrong bats line; guard needs a clean diff | CONFIRMED | `slack_slash_commands.bats:47`, `:74`, `:126-138` | `:74` changes, `:47` stays, scoped manifest check; guard run after land commit |
| 4 N5 `/cluster-diagnose` empty text returns usage | CONFIRMED | `index.js:91-93` | N5 uses `/cluster-diagnose apps` |
| 5 rev 3 leftovers (`:486` unchanged; DoD Changes 1-3) | CONFIRMED | spec text | fixed |
| 6 trust-vault-ca in threads; check after `_running_cluster_job` | CONFIRMED | `:1171-1187` | exempt stated; check moved first |
| 7 relay auto-deploys on `main`; old-relay window | CONFIRMED | `deploy-worker.yml:4-9` | Deploy note + E4 |
| 8 help text shows `[provider]` | CONFIRMED | `:1281` | `<provider>` |

Intent text unchanged from rev 4 (the fixes are inside its wording); E4's command changed, its intent did not.

## Rev 6 changes (operator 2026-12-02)

Operator asked what happens when the webhook restarts mid `up`/`down`. Claude proved on m4 that a `setsid` child
survives `launchctl bootout` (control dies), so the job keeps running unwatched and today a second job can start on
the same cluster. Operator: "Hostinger [and the] hub should be able to resume from any situation if possible" (ideas
row, v1.49.0 candidate) and "Yes, and have neon and fable reviewed then send me intents". Added Change 5, M6-M8,
N7-N8, E0 (hub probe before dispatch), E5; intent 3 and E1 reworded; the "no block for lost jobs" rule narrowed.
