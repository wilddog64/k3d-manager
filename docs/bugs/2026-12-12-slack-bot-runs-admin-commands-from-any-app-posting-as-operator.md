# The Slack bot runs admin commands from any app that posts as the operator

**Status:** OPEN — captured, not triaged (security track)
**Priority:** P1 (proposed; raised from P2 by the operator 2026-12-12, "yes", after the Hostinger blast radius was found; security track)
**Introduced by:** pre-existing (Slack Events command path; predates agents that post with the operator's identity)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-12
**Classified:** P1 by Fable, 2026-12-12 (Neon quota exhausted until ~03:04Z; doc-only read). Noted: drops to P2 for the main path if Slack sets `bot_id` on user-token app posts; the Hostinger no-confirm path stays either way.
**Prior art:** `docs/bugs/2026-10-18-slack-thread-broadcast-reply-silently-ignored.md` (grep: `_slack_message_is_command_candidate`) — read, different root cause (broadcast subtype); `docs/plans/v1.47.0-slack-agent-dispatch-a3-hub-parser-claim.md` (grep: `bot_id`) — read, about the Worker relay, not authorship; `make find-similar-docs` not run

## What happened

Found by Claude on 2026-12-12 while answering the operator's question whether Claude Duet (which can post to Slack) could
talk to the coordinator. Read-only code reading at `131f9bc2`; nothing was posted to Slack.

- `bin/k3dm-webhook:116-123` treats a Slack `message` event as a command candidate when it has text, **no `bot_id`**,
  and subtype empty or `thread_broadcast`. `:2758` then checks only that the sender's Slack **user id** is
  allowlisted, and `:2771` takes the role from that user id.
- A top-level message whose first word is in `_STANDALONE_CMDS` (`:814`), or a thread reply under a job, runs the
  command with that role (`:2780-2826`). The operator's id maps to `admin`. Admin commands reachable this way include
  `cluster-down`, `argocd-upgrade`, `cleanup-stale-sandbox`, and the agent commands `claude`, `codex`, `gemini`
  (`scripts/lib/webhook/policy.py:93,100`). No Approve card sits in this path.
- So the bot trusts *who the message says it is from*, not *who typed it*. Any app that posts with the operator's
  **user** token produces a message with the operator's user id and, to our knowledge, no `bot_id`. Today that includes
  Claude's own Slack connector (it posts as the user) and Claude Duet, which posts to Slack for the operator.
- Blast radius of `cluster-down` (operator asked 2026-12-12 whether it is limited to the ACG sandbox; it is not):
  Slack accepts `aws`, `gcp`, `az` **and `hostinger`** (`bin/k3dm-webhook:627,1191`). For the ACG providers it runs
  `make down KEEP_LOCAL=1`. For `hostinger` it runs `make down CLUSTER_PROVIDER=k3s-hostinger`
  (`scripts/lib/webhook/lifecycle.py:380-381`); the Makefile adds `--confirm` itself (`Makefile:311`) and
  `_provider_k3s_hostinger_destroy_cluster` runs `k3s-uninstall.sh` over ssh on the Hostinger box
  (`scripts/lib/providers/k3s-hostinger.sh:1130`ff). The Slack reply nevertheless says "lab sandbox only"
  (`bin/k3dm-webhook:1213`). So one message uninstalls k3s on Hostinger with no confirmation step.
- A prompt injection in any such agent (Duet reads email and Slack; Claude sessions read issues and web pages) could
  post `cluster-down …` or `claude …` into a channel the bot reads, and the bot would run it as admin.

Not verified live, deliberately: no test message was posted. Unproven and owed before a fix spec: what fields Slack sets
on a message an app posts with a user token (`bot_id`, `app_id`, `client_msg_id`, `bot_profile`). A read-only capture
of event payloads already in the webhook's debug log, or a fixture from Slack's documentation, would settle it.

## Slack documentation check (Claude via a docs agent, 2026-12-12)

Read: https://docs.slack.dev/reference/events/message/, https://docs.slack.dev/reference/methods/chat.postMessage,
https://docs.slack.dev/reference/events/message/bot_message, https://docs.slack.dev/interactivity/handling-user-interaction.
Slack documents bot detection only by `bot_id` and `bot_profile` ("you can detect if a message was sent by a bot by the
presence of the `bot_id` and `bot_profile` fields"). What a message posted with a **user** token carries, and whether
`client_msg_id` or `app_id` are reliable, is **not stated**. So fix option 1 rests on undocumented behaviour and cannot
be the defence; the fix must not depend on message fields. The webhook's own logs cannot settle it either: it logs at
`info` to stderr, and its `debug` line records only `bot_id` and `subtype` (`scripts/lib/webhook/log.py:21-31`,
`bin/k3dm-webhook:2774`).

## Fix options (for triage)

1. Accept command messages only when Slack marks them as typed in a Slack client (for example, `client_msg_id` present
   and no `app_id`), if the capture shows these fields tell human-typed and app-posted messages apart.
2. Move admin commands behind an Approve card (button click), as cloud-runner requests already are, so a posted
   message can only *request* an action.
3. Restrict the bot to listening in one channel the operator does not grant to agents (Duet, the Claude Slack connector).
   This is weaker: it relies on configuration, not on the code.

4. Drop `hostinger` from the Slack `cluster-down` tokens (Hostinger teardown stays a terminal-only `make down`), or
   require an Approve card for it, and fix the "lab sandbox only" wording.

Options 1 and 2 together are the robust choice; option 4 is cheap and worth doing regardless.

## Proof: DRY_RUN is safe on the gcp and az teardown branches (Claude, m4, 2026-12-12, read-only code at 46988177)

`bin/cluster-down:170-189` calls `_provider_k3s_gcp_destroy_cluster --confirm` and `_provider_k3s_az_destroy_cluster
--confirm` with no DRY_RUN check of its own, so safety rests inside those functions. GCP (`scripts/lib/providers/k3s-gcp.sh:247`ff):
the instance delete, firewall-rule delete and ssh-alias removal all run through `_dry_guard`, and the kubeconfig-context
removal checks `_dry_run_active` first. Azure (`scripts/lib/providers/k3s-az.sh:256`ff): the VM delete and ssh-alias removal
run through `_dry_guard`; the context removal is guarded the same way. `_dry_guard`
(`scripts/lib/foundation/scripts/lib/system.sh:2183-2191`) logs "DRY_RUN: would ..." and returns 0 when `DRY_RUN=1`.
The webhook sets `DRY_RUN=1` in the job environment for a dry run (`scripts/lib/webhook/lifecycle.py:386-387`).
**Constraint on child 1:** the environment scrub must keep `DRY_RUN` (and `K3DM_DEPLOY_DRY_RUN`); a test asserts a dry-run
job's environment still carries `DRY_RUN=1` after the scrub, paired with a control that a non-dry-run job does not.

## Fix spec (rev 2)

Rev 1 is in git history (`git log -p -- docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`, commit `932bffe1`); it is not repeated here. Every finding of the two blind reviews is accounted for in "Review findings folded in (rev 1 -> rev 2)" below.

**Status of this spec:** draft rev 2, not dispatched
**Intent approval words:** pending
**Intent approved:** pending
**Approval:** operator, 2026-12-12, verbatim, three rules and two decisions:
1. "cluster_down hostiger or hub should be execute from console (my labtop) never from slack". Hard rule (layer 2): tearing down Hostinger or the hub is refused on every Slack path, with or without an Approve click; the Approve card never offers it.
2. "if someone or agent execute /cluster down from slack then we should record down and identify who issues command for security audit". Every Slack-originated `cluster-down` attempt, allowed or refused, writes one audit line naming who sent it.
3. "AWS, Azure, and GCP are on ACG, which is our throwaway plaform. it should be fine to bring them down but audit trail is still needed". `cluster-down aws|gcp|az` stays allowed from Slack.
4. "of cause this will change if we have real Cloud from those provider but for now it is like this". The allowed set is one named constant that is edited deliberately when a real cloud account appears.
**Branch:** `k3d-manager-v1.50.0`
**Risk:** high (security track; this spec's subject can uninstall k3s on a public host and delete the hub)
**Implementer:** Luna, one child at a time; child 2 depends on child 1; child 3 depends on child 2
**Verifier:** Claude offline; live evidence by the operator after a promote, and for the Worker after the merge to `main`

### Split

| Child | Scope | Ships |
|-------|-------|-------|
| 1 | Rule H (console-only Hostinger and hub teardown on every Slack path), pin each ACG `make down` to its own provider with an environment scrub, wording, and the audit lines for the child-1 paths (every `cluster-down` attempt, role denials, API route) | first, alone, no open question |
| 2 | Approve/Deny card for admin commands that arrive as Slack Events messages; Worker accepts the card prefix; webhook drains the click; card, click and refused-click audit lines | after 1; blocked by the child-2 open questions |
| 3 | The same gate for slash commands (relay `/api/v1/*` routes) | after 2; outline only |
| 4 (proposal) | Agent commands (`claude`, `codex`, `gemini`, `ask`) fix and filing authority | proposal only |

### Safety of the tests themselves (read first; applies to every child)

This spec's subject can run `make down CLUSTER_PROVIDER=k3s-hostinger`, which runs `k3s-uninstall.sh` over ssh on a public host, or delete the hub. The red-on-pre-fix and mutant runs execute the pre-fix or mutated code, so a test that can reach a real spawner would run it. Rev 1 had that defect (both blind reviews found it). Mandatory in every new or changed test file:

- One autouse fixture (pytest files) or `setUp` with `addCleanup` (the unittest file `scripts/tests/bin/webhook_lifecycle.py`) that, before the first call of each test, replaces with recorders that raise `AssertionError("unstubbed spawner reached")` and append to a list: `wh._run_cluster`, `wh._posix_spawn_job`, `wh._spawn_capture_text`, `wh._run_stale_sandbox_cleanup`, `wh._run_cluster_resume`, `wh._run_cluster_refresh`, `wh._run_make_target`, `wh._run_upgrade_thread_job`, `wh._run_cluster_diagnostics`, `lifecycle._posix_spawn_job`, `lifecycle._spawn_job`, `lifecycle._analyze_failure`, `lifecycle._push_metrics`, `subprocess.Popen`, `subprocess.run`, `os.posix_spawn`. It also sets `HOME` to a scratch directory and removes `SSH_AUTH_SOCK`. It then asserts, for every name, that the attribute is the recorder. A test that needs a working stub installs its own stub after the fixture and first asserts `is` identity with it.
- Handler tests use the non-starting `Thread` shown in `scripts/tests/bin/test_webhook_thread_dispatch.py:60-67` (`Thread.start` does nothing, the target is recorded). They never use `_ImmediateThread` with the real handler. Where a test needs to run the Events guarded wrapper, it calls the recorded `_run_thread_command_guarded` target itself; every other recorded target (for example `_run_cluster`) is only inspected, never called.
- The first test of each file is a canary: every guarded name is a recorder, and calling one raises.
- The verifier runs the pre-fix red proof and every mutant only with that fixture present, with the network disabled where the host allows it. A test that can reach an unstubbed spawner is a spec defect; stop.

### Before You Start

1. Read this bug doc, `docs/process/rules.md` (Acceptance block, Test controls, Contract readers, security first), and the code you change: `bin/k3dm-webhook` (`_THREAD_COMMANDS` and `_STANDALONE_CMDS` `:805-819`, `_DRY_RUN_TOKENS`/`_PROVIDER_TOKENS`/`_parse_cluster_args` `:626-639`, `_handle_thread_command` `:909`, its `cluster-down` branch `:1189-1213`, `cluster-up` `:1230-1257`, `_run_thread_command_guarded` `:1354`, Events handler `:2755-2826`, API policy and audit `:2863-2886`, API `cluster` route `:2995-3035`), `scripts/lib/webhook/lifecycle.py` (`_run_cluster` `:295`, the spawn block `:375-395`), `scripts/lib/webhook/policy.py` (`_audit_remote_action` `:227`, `_action_policy` `:183`, `_policy_allows` `:157`), `workers/slack-relay/index.js` (`:1-41`, `/cluster-down` `:451-470`).
2. Facts established read-only (no message was posted, no spawner ran):
   - Events path: `_slack_message_is_command_candidate` `bin/k3dm-webhook:116-123`; the allowlist check `:2758` returns before any audit; the role comes from the user id `:2771`; three call sites of `_run_thread_command_guarded` (`:2787`, `:2804`, `:2822`) each end in `_handle_thread_command`.
   - `_parse_cluster_args` takes the FIRST token that is in `_PROVIDER_TOKENS` (`:638`), so `cluster-down aws hostinger` runs aws today and `cluster-down hostinger aws` runs Hostinger.
   - Bare `down` and `up` are not in `_THREAD_COMMANDS` or `_STANDALONE_CMDS`, so `down hostinger` is ignored (top level) or returns at `:913` (thread). The alias forms that run today are slash-prefixed: `/down hostinger` as a thread reply under a known job (a leading `/` skips the `:913` check), and `/cluster-down hostinger` at top level (the command word is taken after `lstrip("/")`).
   - `_run_cluster` (`lifecycle.py:295-390`) maps providers with `.get(provider, "k3s-aws")` (unknown provider means aws), treats every non-`up` action as `down`, runs `["make","down","CLUSTER_PROVIDER=k3s-hostinger"]` for Hostinger and `["make","down","KEEP_LOCAL=1"]` for everything else with `dict(os.environ)` (`:385`); `Makefile:31` defaults `CLUSTER_PROVIDER ?= k3s-aws` and an inherited variable overrides it. So today `cluster-down gcp` and `cluster-down az` tear down the default provider, not the one named. That is the bug child 1 fixes for the ACG providers.
   - `bin/cluster-down:43` reads `CLUSTER_PROVIDER` from the environment; with `k3d` it forces `_keep_hub=0` (`:66-68`), so `make down CLUSTER_PROVIDER=k3d` deletes only the hub (subject to the snapshot guard, `:99-105`); `make down DELETE_HUB=1` also tears down the default ACG provider (`Makefile:293-303`). `bin/cluster-down:170-188` implements the GCP and Azure teardown.
   - API: the generic policy check (`:2863-2872`) runs first and returns 403 for a `cloud-runner` request whose capability is not `cluster-down@<provider>` (`policy.py:168-169`); the generic allow-audit is written at `:2879` before the route handler runs; the provider check at `:2998-3000` is skipped when `trust_vault_ca` is true, so `{"action":"down","provider":"hostinger","trust_vault_ca":true}` runs Hostinger today and `{"action":"down","trust_vault_ca":true}` runs aws.
   - Existing broadcast tests assert the handler call exactly: `scripts/tests/bin/test_webhook_thread_broadcast.py:81` expects kwargs `{"user_id": "U1"}`. So the audit context must NOT be a new argument of `_handle_thread_command`; child 1 carries it in a thread-local set by `_run_thread_command_guarded` (below).
   - `scripts/tests/conftest.py:36-40` already redirects `policy.AUDIT_DIR` per test; the audit tests also monkeypatch it explicitly and assert it is under `tmp_path` first.
   - Do not run `make down` or `make -n down` anywhere (`-n` still runs the teardown recipe). Tests assert argv and environment only.
3. Test ids: Slack ids in tests are clearly fake strings such as `U-TEST-ADMIN`, `U-TEST-READER`, channel `C-TEST`; text canaries are `CANARY-<made-up>`; field-value canaries are `B-<made-up>`, `A-<made-up>`, `M-<made-up>`. Payload shapes are copied from `scripts/tests/bin/test_webhook_thread_broadcast.py:51-69` (`_slack_request`), `scripts/tests/bin/test_webhook_thread_dispatch.py:45-80` (`dispatch_env`), `scripts/tests/bin/test_webhook_notify_route.py` (`_setup_webhook`, `_post`, read them first), and `workers/slack-relay/test/relay.test.mjs` (`signed`, `loadWorker`, `fakeKv`).

---

## Child 1: Rule H, ACG pin, audit of the child-1 paths

Child 1 has no open question. Decisions below are final.

### New module `scripts/lib/webhook/console_only.py` (pure: no I/O, no `os`, no `subprocess`; test T8 pins it)

```python
"""Slack teardown policy: which clusters Slack may tear down, and what it says otherwise."""

SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az"})
```

The constant carries this docstring, verbatim in the code: "Only throwaway ACG sandbox providers (operator decision 2026-12-12). If a real, non-sandbox cloud account is ever attached to one of these providers, remove it from this set in the same change so its teardown becomes console-only." Everything in the module and the webhook derives from this one constant (`classify_down`, `down_argv`, the API check, the refusal for `_run_cluster`); the Worker holds a copy that T29 pins equal.

Other contents:

- `DRY_RUN_TOKENS = frozenset({"dry", "dry-run", "--dry-run", "dryrun"})` (T4 pins it equal to `bin/k3dm-webhook:626`).
- `K3S_NAMES = {"aws": "k3s-aws", "gcp": "k3s-gcp", "az": "k3s-az"}`.
- `CONSOLE_WORDS = {"hostinger": "hostinger", "k3s-hostinger": "hostinger", "hub": "hub", "k3d": "hub"}`.
- `CONSOLE_COMMANDS = {"hostinger": "make down CLUSTER_PROVIDER=k3s-hostinger", "hub": "make down CLUSTER_PROVIDER=k3d"}`. The hub command is the one that deletes only the hub (`bin/cluster-down:66-68`); the module and the docs state it as the console instruction and never run it. The refusal text for the hub says so.
- `classify_down(tokens) -> (kind, value)`, tokens lowercased, dry-run tokens removed first. Order (decided): no token left -> `("usage", None)`; any remaining token in `CONSOLE_WORDS` (the first such token wins, even among other tokens) -> `("console", "hostinger"|"hub")`; exactly one token left and it is in `SLACK_TEARDOWN_PROVIDERS` -> `("ok", provider)`; anything else (two tokens, an unknown word, `trust-vault-ca`, `k3s-oci`, `k3s-aws`, `gcp aws`) -> `("unavailable", None)`. `None` is treated as no tokens.
- `refusal_text(kind, value, command_name)`, exact strings (constants; the input is never echoed; `command_name` is `cluster-down` for Events and `/cluster-down` for the Worker, never user text):
  - usage: ``Name the cluster: `{command_name} <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.``
  - console, hostinger: ``` `{command_name} hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`. ```
  - console, hub: ``` `{command_name} hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub). ```
  - unavailable: ``` `{command_name}` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack. ```
  (Trim the surrounding spaces of the console strings in code; they are shown with spaces only to keep the Markdown fence intact. T3 asserts the exact text.)
- `down_provider_refusal(provider, command_name="cluster-down") -> str | None`: `classify_down([provider])` (None or empty means usage); returns the text unless the kind is `ok`.
- `down_argv(provider) -> list[str]`: `["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER={K3S_NAMES[provider]}"]`; raises `ValueError` when `provider` is not in `SLACK_TEARDOWN_PROVIDERS` (a provider removed from the set is refused here too; T5).
- `DOWN_ENV_SCRUB = ("CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM", "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME")` (`CLEANUP_STALE` and `CONFIRM` stay from rev 1, `Makefile:300-303`; the rest is Fable S3 and Astra 2).
- `scrub_env(env) -> dict`: copy without those exact keys.

New module `scripts/lib/webhook/audit_vocab.py` (pure): `provider_label(value)` maps `aws`/`k3s-aws` -> `aws`, `gcp`/`k3s-gcp` -> `gcp`, `az`/`k3s-az` -> `az`, `hostinger`/`k3s-hostinger` -> `hostinger`, `hub`/`k3d` -> `hub`, `""`/`None` -> `""`, anything else -> `other`; `request_action_label(value)` in `up|down|kill|trust-vault-ca|""`, else `other`; `source_command_label(value)` in the Worker's `ALLOWED_COMMANDS` names (`workers/slack-relay/index.js:1`) or `""`, else `other`; `provenance_from_event(ev) -> dict` with booleans `has_bot_id`, `has_app_id`, `has_client_msg_id`, `has_bot_profile` (each `bool(ev.get(name))`) and `subtype` (`""`, `thread_broadcast`, otherwise `other`). Nothing in the gate or any decision reads these flags: they exist so the audit shows over time whether app-posted and human-typed messages differ (Slack documents only `bot_id` and `bot_profile`).

### Old and new behaviour, by path

| Path | Old | New |
|------|-----|-----|
| Events `cluster-down ...` as top-level, thread reply under a known job, or orphan thread reply, and slash-prefixed `/down ...` as a thread reply (`bin/k3dm-webhook:1189-1213`) | `_parse_cluster_args`; queues for `hostinger`; first token wins; unknown or hub gets "Name the cluster" | first statement of the branch: `classify_down` over the tokens after the command word. `console` -> post the console text, audit `denied` reason `console-only`, return. `unavailable` -> post the unavailable text, audit `denied` reason `not-from-slack`, return. `usage` -> post the usage text, audit `denied` reason `usage`, return. `ok` -> continue to the existing running-job check (audit `denied` reason `job-running` if one runs) and queue; audit `allowed` with the provider actually queued. No job directory is created and no thread started on any refusal. Dry-run tokens still work |
| Events bare `down ...` | ignored | unchanged and pinned (T12): not in `_THREAD_COMMANDS`/`_STANDALONE_CMDS`, so it never reaches the branch; no audit line (it is not a command) |
| Events queued notice (`:1213`) | `... (aws) - lab sandbox only - queued` | `... (<provider>){dry tag} - ACG lab sandbox (Hostinger and the hub are not affected) - queued - job <id>`; keep the existing leading characters and the existing dash character unchanged; tests assert the new phrase and that `lab sandbox only` is absent |
| Events `cluster-up` notice (`:1257`) | "lab sandbox only" for every provider | `hostinger` (including the default when only `--trust-vault-ca` is given, `:1240`): "the permanent Hostinger app cluster"; other providers: "ACG lab sandbox (<provider>)". Behaviour of `cluster-up` otherwise unchanged |
| `_run_cluster(job_id, action, provider, ...)` (`lifecycle.py:295`) | see Facts | FIRST statement, before the running-job check and before the `try`: if `action` is not `up` or `down`, or `action == "down"` and `down_provider_refusal(provider)` is not None: `commands.set_status(job_dir, "refused")`, one `_notify_job` of the refusal text, return. Nothing is spawned; `_analyze_failure`, `write_failure_note` and `_push_metrics` are not called (Fable S4). For `down` the command is `down_argv(provider)` and the spawn environment is `scrub_env(dict(os.environ))`, plus `DRY_RUN=1` when dry. `trust_vault_ca` is ignored for `down` (no `K3DM_ALLOW_GUI_SECURITY_AGENT`). The Hostinger branch of the command ladder is deleted. `up` is unchanged, including its inherited environment |
| API `POST /api/v1/cluster` `action=down` | accepts `hostinger`; skipped when `trust_vault_ca` | order, one terminal audit line per request: (1) existing policy check; a denial keeps its 403 and its existing denied audit line (a `cloud-runner` asking for Hostinger down gets 403 here, T21); (2) NEW, only for `action == "down"` and regardless of `trust_vault_ca`: `down_provider_refusal(body.get("provider"), "cluster-down")`; non-None -> HTTP 400 `{"error": <text>}`, one `denied` audit line (reason `console-only`, `not-from-slack` or `usage`), before the generic allow-audit and before any job directory; (3) the existing allow-audit; (4) the route, which no longer passes `trust_vault_ca` to `_run_cluster` for `down`. `action=up` unchanged |
| Worker `/cluster-down` (`index.js:7,28-41,451-470`) | `ALL_PROVIDERS` incl. `hostinger`; replies "Tearing down the permanent Hostinger app cluster" | JS port of `classify_down` over the whole `text`; the same decided order and texts with command name `/cluster-down`; usage reply text is the exact usage string prefixed by `no cluster named` on its own line so the existing test at `relay.test.mjs:334-341` keeps passing; `console` and `unavailable` return an ephemeral reply and call no `relay()`; each refusal emits ONE `console.log` JSON line `{"event":"slash-refused","command":"/cluster-down","user_id":<slack user id>,"decision":"denied","reason":<console-only|not-from-slack|usage>}`, never `text`. The Worker holds `SLACK_TEARDOWN_PROVIDERS = new Set(['aws','gcp','az'])` and keeps the `azure` alias. The reply for an allowed relay says ``Tearing down the ACG lab sandbox (<provider>); Hostinger and the hub are not affected`` |
| `/k3dm <target>`, `cleanup-stale-sandbox`, cloud requests, `cluster-resume`, `cluster-refresh hostinger`, `cluster-up hostinger` | see Facts and rev 1 classification | no behaviour change; pinned by tests T24 to T28 (no teardown target or teardown argument in `MAKE_TARGETS`; cleanup spawns only `[bin/cleanup-stale-sandbox, --confirm]`; cloud `sandbox-down` is aws only; `CLOUD_RUNNER_LIFECYCLE == {"cluster-up@aws","cluster-down@aws"}`). `k3dm` was read recipe by recipe by Fable: no non-reader recipe calls `down`, `destroy_cluster` or `bin/cluster-down`; `e2e-sandbox-provision` runs `make up CLUSTER_PROVIDER=k3s-aws` explicitly |

Because `gcp` and `az` stay allowed (operator decision 3), the live proof for the pin is a dry run of each (E2 below). Whether ACG teardown also needs the child-2 Approve card is a child-2 open question.

### Audit (child 1)

One `_audit_remote_action` call per attempt, through the existing writer (no second log, no second writer). Extension in `scripts/lib/webhook/policy.py`: new keyword-only optional parameters `slack_user_id=""`, `channel_id=""`, `source_id=""`, `decision=""` (`allowed` or `denied`; the existing `allowed` boolean stays and is derived), `provider=""` (a label already passed through `provider_label`; when empty, the existing body-derived value is passed through `provider_label`), `provenance=None`. Existing fields stay; `provider`, `request_action` and `source_command` are now always passed through `audit_vocab` (Astra 7: no raw values). Directory created with mode `0o700` and `chmod` to `0o700`; file opened with `os.open(..., O_WRONLY|O_APPEND|O_CREAT, 0o600)` plus `os.fchmod`; if narrowing fails the line is still written and one error is logged with the path only (T47). The `except OSError: pass` on the write stays (T48).

Audit context for the Events path (no signature change to `_handle_thread_command`): `_run_thread_command_guarded(job_id, command, role, channel_id, user_id="", audit_ctx=None)` sets a module-level `threading.local` value to `audit_ctx or {}` before calling the handler and clears it in `finally`; `_handle_thread_command` and the new helper `_audit_slack_attempt(action_name, role, user_id, decision, reason, provider="")` read it. The three Events call sites pass `audit_ctx={"source_id": event_id, "provenance": provenance_from_event(ev), "channel_id": ev_channel_id}`; a thread reply under a known job gets the same context directly (no anchor file needed).

| Attempt | Line | Written at |
|---------|------|------------|
| Events: sender not allowlisted, text is a `_THREAD_COMMANDS`/`_STANDALONE_CMDS` command | `denied`, reason `unallowlisted` | the existing unallowlisted branch `bin/k3dm-webhook:2758-2770`, same condition as the feedback post; no line for other text |
| Events: role refusal (existing site `:919`) | `denied`, reason `requires <role>` | extended with the new fields |
| Events `cluster-down`: usage, console, unavailable, job running | `denied`, reasons `usage`, `console-only`, `not-from-slack`, `job-running` | the `cluster-down` branch |
| Events `cluster-down` queued | `allowed`, provider = the provider queued | the branch, right after the job directory is created |
| API `cluster` down refusal | `denied` (one line) | step (2) of the API row |
| API `cluster` allowed | `allowed` (the existing generic line, now with the fixed vocabulary) | existing `:2879` |
| Worker refusal | one `console.log` JSON line (above) | Worker |

Retention and access: Slack identities are recorded here, in the Worker log lines above, and nowhere new. The Worker's `console.log` lines live in Cloudflare's Worker logs, outside the repo; their retention is the Cloudflare plan's and is documented in `docs/architecture/cloudflare-slack-relay.md`. No repo code, Slack command, API route or agent role reads `remote-operator.jsonl` (grep: only the writers listed under Contract readers); adding a reader needs its own spec.

### Tests (child 1; named; the first test of each file is its guard canary)

File A, `scripts/tests/bin/test_webhook_console_only.py` (new):

1. T1 `test_spawner_guard_is_installed`.
2. T2 `test_classify_down_table`: `[]`, `None`, `["dry"]` -> usage; `hostinger`, `k3s-hostinger`, `HOSTINGER` -> console hostinger; `hub`, `k3d` -> console hub; `aws`, `AWS`, `aws dry`, `gcp`, `az` -> ok with the lowercased provider; `aws hostinger`, `hostinger aws dry-run`, `hub gcp` -> console (first console word); `aws gcp`, `aws aws`, `aws <made-up>`, `trust-vault-ca aws`, `k3s-oci`, `k3s-aws`, `<made-up>` -> unavailable.
3. T3 `test_refusal_texts_are_exact_and_never_echo_input`: the four texts equal the strings above for both command names; classify with `<made-up>` never appears in any text.
4. T4 `test_dry_run_tokens_match_the_webhook`: equals `wh._DRY_RUN_TOKENS`.
5. T5 `test_teardown_provider_set_is_pinned_and_everything_else_is_refused`: `SLACK_TEARDOWN_PROVIDERS == frozenset({"aws","gcp","az"})`; for every name in `K3S_NAMES`, `CONSOLE_WORDS`, plus `k3s-oci`, `k3s-aws`, `<made-up>` outside the set, `down_provider_refusal` is a text that contains the words `operator's laptop console`; positive control: inside the set it is `None`; monkeypatching `console_only.SLACK_TEARDOWN_PROVIDERS` to `{"aws"}` makes `gcp` refused by `classify_down`, `down_provider_refusal` and `down_argv`.
6. T6 `test_down_argv_is_pinned_per_provider`: `aws`, `gcp`, `az` give `["make","down","KEEP_LOCAL=1","CLUSTER_PROVIDER=k3s-aws"]` and the `k3s-gcp`, `k3s-az` forms; `hostinger`, `hub`, `""`, `None` raise `ValueError`.
7. T7 `test_scrub_env_removes_every_listed_key_and_keeps_others`: each key of `DOWN_ENV_SCRUB` is set to `<made-up>`, removed; `DRY_RUN`, `PATH`, `HOME` kept (positive control); the input dict is not mutated.
8. T8 `test_console_only_and_audit_vocab_modules_are_pure`: `ast` parse of both files shows imports only from `__future__` and `typing`.
9. T9 `test_events_top_level_slash_cluster_down_hostinger_is_refused`: `do_POST` with `/cluster-down hostinger` from an admin; the recorded guarded target is run; the notice list equals `[console hostinger text]`; no recorded target is the `_run_cluster` recorder; the only new directory is the thread anchor; no `action` file anywhere.
10. T10 `test_events_thread_reply_cluster_down_hostinger_is_refused`: `wh._handle_thread_command("job", "cluster-down hostinger", "admin", "C-TEST")`, same assertions.
11. T11 `test_events_slash_down_alias_under_a_job_is_refused`: `/down hostinger`.
12. T12 `test_events_bare_down_alias_is_ignored`: `down hostinger` through the handler and through `do_POST` at top level: no notice, no thread, no audit line. Positive control: `/down aws` queues (covered with T17).
13. T13 `test_events_cluster_down_mixed_tokens_are_refused`: `cluster-down aws hostinger`, `cluster-down hostinger aws dry-run` -> console text; `cluster-down aws gcp`, `cluster-down aws <made-up>`, `cluster-down aws trust-vault-ca` -> unavailable text; nothing queued.
14. T14 `test_events_cluster_down_hub_k3d_and_k3s_hostinger_are_refused`: `hub`, `k3d` -> hub text; `k3s-hostinger` -> hostinger text.
15. T15 `test_events_cluster_down_unavailable_words`: `k3s-oci`, `k3s-aws`, `aws aws`, `<made-up>` -> unavailable text, nothing queued.
16. T16 `test_events_cluster_down_without_a_cluster_gets_usage`: `cluster-down`, `cluster-down dry-run` -> usage text.
17. T17 `test_events_cluster_down_acg_providers_still_queue_their_own_provider` (positive control for T9 to T16): `cluster-down aws dry-run`, `cluster-down gcp`, `/down az` each queue exactly one recorded `_run_cluster` target with args `(<id>, "down", <that provider>)`; notice contains `ACG lab sandbox (Hostinger and the hub are not affected) ` and a trailing `queued`, and does not contain `lab sandbox only`.
18. T18 `test_events_cluster_up_notice_names_the_provider`: `cluster-up hostinger`, `cluster-up --trust-vault-ca` (default provider hostinger) -> contains `permanent Hostinger app cluster`; `cluster-up aws` -> `ACG lab sandbox (aws)`.
19. T19 `test_events_role_refusal_precedes_rule_h`: reader sends `cluster-down hostinger` -> the existing role refusal text only (control: the new refusal text is absent).
20. T20 `test_api_cluster_down_outside_the_set_returns_400_without_a_job`: admin role; providers `hostinger`, `k3s-hostinger`, `hub`, `k3d`, `""`, absent, `<made-up>`, each with and without `trust_vault_ca: true`; HTTP 400, body error equals the refusal text, directory listing unchanged, no recorded thread.
21. T21 `test_api_cluster_down_cloud_runner_outside_aws_is_403`: `cloud-runner` role, `hostinger` -> 403, unchanged listing (control: the capability check still precedes).
22. T22 `test_api_cluster_down_acg_providers_still_queue`: admin `aws` (dry), `gcp`, `az` -> 202; recorded thread args `(<id>, "down", <provider>)` and no `trust_vault_ca` kwarg, also when the body carries `trust_vault_ca: true`; `cloud-runner` `aws` -> 202.
23. T23 `test_api_cluster_up_hostinger_still_accepted`: control, `action=up` -> 202.
24. T24 `test_k3dm_passthrough_has_no_teardown_target`: no `MAKE_TARGETS` key is `down`, `cluster-down`, or contains `destroy` or `teardown`; no `required`/`optional` entry is `CLUSTER_PROVIDER`, `KEEP_LOCAL`, `DELETE_HUB`, `DISCARD_HUB_DATA`, `CLEANUP_STALE`.
25. T25 `test_k3dm_rejects_teardown_arguments_and_targets`: `parse_make_request("down", {}, True)` and `("fix-status", {"NS": "x", "KEEP_LOCAL": "0"}, False)` return errors; control: `("fix-status", {"NS": "x"}, False)` succeeds.
26. T26 `test_thread_k3dm_down_never_starts_a_job`: handler call `k3dm down` as admin; no recorded thread; the reply names an unknown target.
27. T27 `test_cleanup_stale_sandbox_spawns_only_its_local_script`: with the `wh._spawn_capture_text` recorder returning `(0, "", False)` after the test installs a counting stub (identity asserted first), argv equals `[<repo>/bin/cleanup-stale-sandbox, "--confirm"]`; control: preview spawns `--dry-run`.
28. T28 `test_cloud_actions_down_is_aws_only`: every `ACTION_ALLOWLIST` entry posting to `/api/v1/cluster` has fixed provider `aws`; `CLOUD_RUNNER_LIFECYCLE == {"cluster-up@aws","cluster-down@aws"}`.
29. T29 `test_worker_refusal_table_matches_the_python_module`: reads `workers/slack-relay/index.js` as text; it contains both console commands, the four texts with `/cluster-down`, and `new Set(['aws','gcp','az'])`.

File L, `scripts/tests/bin/webhook_lifecycle.py` (existing unittest file; add `setUp` guard; add tests):

30. T30 `test_spawner_guard_is_installed`.
31. T31 `test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action`: `down` with `hostinger`, `k3s-hostinger`, `hub`, `k3d`, `""`, `<made-up>`, and action `<made-up>` with `aws`: both spawner recorders, `_analyze_failure`, `_push_metrics`, `write_failure_note` have zero calls; the status file reads `refused`; one notice equal to the refusal text.
32. T32 `test_run_cluster_down_pins_each_acg_provider`: with the test's own stub spawner (identity asserted), `aws`, `gcp`, `az` spawn exactly `down_argv(provider)`; the argv never contains `hostinger`.
33. T33 `test_run_cluster_down_scrubs_inherited_environment`: process environment holds every `DOWN_ENV_SCRUB` key (including `CLUSTER_PROVIDER=k3s-hostinger`); the spawned environment has none; `DRY_RUN=1` is present for a dry run and absent otherwise; `PATH` kept.
34. T34 `test_run_cluster_down_ignores_trust_vault_ca`: `trust_vault_ca=True` with `aws`: argv is the pinned down argv (not `./bin/cluster-up`), the environment has no `K3DM_ALLOW_GUI_SECURITY_AGENT` and no `CLUSTER_PROVIDER` even though the process environment sets both; with `hostinger` nothing spawns.
35. T35 `test_run_cluster_up_is_unchanged`: `up` with `hostinger` spawns `["make","up","CLUSTER_PROVIDER=k3s-hostinger"]` with the whole environment (control: the scrub is down-only).
Existing assertions that change: `:305` (`["make","down","KEEP_LOCAL=1"]` becomes `down_argv("aws")`) and `:387` (the message text `make down KEEP_LOCAL=1 exited 1` becomes the new argv text).

File B, `scripts/tests/bin/test_webhook_audit_trail.py` (new; child 2 appends):

36. T36 `test_spawner_guard_is_installed` (and `policy.AUDIT_DIR` is under `tmp_path`).
37. T37 `test_audit_vocab_maps_provider_action_and_source_command`: table including `k3s-hostinger` -> `hostinger`, `k3d` -> `hub`, `<made-up>` -> `other`, `""` -> `""`.
38. T38 `test_provenance_is_presence_booleans`: events with and without `bot_id`, `app_id`, `client_msg_id`, `bot_profile` (values `B-<made-up>`, `A-<made-up>`, `M-<made-up>`) and subtype `""`, `thread_broadcast`, `<made-up>`: booleans only, subtype `other` for the last; the values appear nowhere.
39. T39 `test_audit_line_for_queued_cluster_down`: `cluster-down aws dry-run`, `cluster-down gcp`, `/down az` (top level and thread reply): exactly one `allowed` line each with `path` `/slack/events`, `action` `cluster-down`, `provider` equal to the provider the recorded `_run_cluster` target received, `slack_user_id`, `channel_id`, `source_id` (the event id), provenance booleans; the keys also include the old ones.
40. T40 `test_audit_line_for_console_only_refusals`: `cluster-down hostinger`, `/down hostinger`, `cluster-down k3s-hostinger`, `cluster-down hub`, `cluster-down aws hostinger`: exactly one `denied` line, reason `console-only`, provider `hostinger` or `hub`; no `allowed` line.
41. T41 `test_audit_line_for_other_refusals`: `cluster-down aws gcp` and `cluster-down k3s-oci` -> `not-from-slack`; `cluster-down` -> `usage`; with `_running_cluster_job` stubbed to a running job, `cluster-down aws` -> `job-running`; each exactly one `denied` line.
42. T42 `test_audit_line_for_role_refusal`: reader sends `cluster-down aws`: one `denied` line with `slack_user_id` (red pre-fix: sender missing).
43. T43 `test_audit_line_for_unallowlisted_sender`: `_slack_user_is_allowlisted` false and text `cluster-down hostinger`: one `denied` line reason `unallowlisted` with the sender; text `hello`: no line (control).
44. T44 `test_audit_lines_for_the_api_route`: admin `hostinger` down -> 400 and exactly one `denied` line (reason `console-only`) and no `allowed` line; with `trust_vault_ca: true` likewise; `cloud-runner` `hostinger` -> 403 and exactly one `denied` line; admin `aws`, `gcp`, `az` -> 202 and exactly one `allowed` line each with that provider; `action=up` `hostinger` -> one `allowed` line (control).
45. T45 `test_audit_lines_never_contain_text_or_raw_values`: `CANARY-<made-up>` as the cluster-down token, the provider and `_source_command` in an API body, and in message text; across T39 to T44 inputs the file is non-empty first (at least one line per case) and then contains neither the canary nor `B-<made-up>`, `A-<made-up>`, `M-<made-up>`; `provider`, `request_action`, `source_command` are in their vocabularies.
46. T46 `test_audit_exactly_one_line_per_attempt`: a sweep over every input of T39 to T44 counting lines per attempt (one).
47. T47 `test_audit_dir_and_file_are_owner_only`: fresh case gives `0o700` and `0o600`; pre-existing `0o755` directory and `0o644` file are narrowed (positive control); with `policy.os.fchmod` raising `OSError` the line is still written and one error is logged.
48. T48 `test_audit_write_failure_does_not_block_a_refusal`: `policy.os.open` raising `OSError`: the refusal notice is still posted, nothing runs, no exception.
49. T49 `test_audit_line_keeps_the_old_keys`: `ts`, `path`, `action`, `actor`, `role`, `allowed`, `reason`, `provider`, `request_action`, `source_command` present.
50. T50 `test_audit_context_is_cleared_after_each_command`: after a guarded run the thread-local is empty; a second command without context writes empty `source_id` (control: with context it is set).

Worker, `workers/slack-relay/test/relay.test.mjs` (node test runner; existing harness):

51. T51 `test('cluster-down hostinger and k3s-hostinger are refused with the console command and never relayed')`: reply text equals the hostinger text with `/cluster-down`; `worker.fetches.length === 0`.
52. T52 `test('cluster-down hub and k3d are refused with the hub console command and never relayed')`.
53. T53 `test('cluster-down aws, gcp, az and azure still relay with their own provider')` (positive control; the `azure` case keeps `relay.test.mjs:357`).
54. T54 `test('cluster-down with other words or several words gets the fixed text and never relays')`: `k3s-oci`, `aws gcp`, `<made-up>` -> unavailable text; `aws hostinger` -> hostinger text; empty -> contains `no cluster named` and the usage text. The existing typo test at `relay.test.mjs:345` is split: `/cluster-up awz` keeps `unknown cluster`; `/cluster-down hostigner` now expects the unavailable text.
55. T55 `test('cluster-up hostinger and cluster-resume still relay')`: controls.
56. T56 `test('cluster-down refusals log user id, command and reason only')`: `console.log` stubbed; exactly one JSON line per refusal with those fields; `CANARY-<made-up>` in `text` is absent; an allowed relay logs nothing.
57. T57 `test('events messages are forwarded by the worker, which does not decide authorship')`: a signed message with no `bot_id` and no subtype and text `cluster-down hostinger` is forwarded once (pins `index.js:391`); one with `bot_id` is not (control); one with subtype `thread_broadcast` is not forwarded although the webhook accepts it (`bin/k3dm-webhook:116-123`): characterization, no change.

Bats, `scripts/tests/plugins/slack_slash_commands.bats` (bash 5 and `/bin/bash` 3.2):

58. T58 existing `:47-48`, `:60` (manifest hint) and `:69-71` (doc row and example) change for `/cluster-down` only: `<aws|gcp|az>  e.g. aws`, ``/cluster-down <aws\|gcp\|az>``, `/cluster-down aws`, plus a line naming the console command; the `/cluster-up` and `/cluster-refresh` rows still say `hostinger`.

### Mutants (child 1; exact before and after; each red list is complete)

| Id | Before | After | Red |
|----|--------|-------|-----|
| M1-a | the `cluster-down` branch begins with the `classify_down` block | the block is replaced by the old `_down_provider, _down_dry = _parse_cluster_args(command)` and `if _down_provider not in _PROVIDER_TOKENS:` with the old usage text | T9, T10, T11, T13, T14, T15, T16, T40, T41, T45, T46 |
| M1-b | `classify_down` returns `ok` only for exactly one token in `SLACK_TEARDOWN_PROVIDERS` | after the console check, `return ("ok", tokens[0])` (denylist) | T2, T5, T13, T15, T41, T46 |
| M1-c | `SLACK_TEARDOWN_PROVIDERS = frozenset({"aws","gcp","az"})` | `frozenset({"aws","gcp","az","hostinger"})` | T5, T6, T29 |
| M1-d | `cmd = down_argv(provider)` for down | `cmd = ["make","down","KEEP_LOCAL=1"]` | T32, T33, T34, and the changed assertions at `webhook_lifecycle.py:305` and `:387` |
| M1-e | `_spawn_env = scrub_env(dict(os.environ))` for down | `_spawn_env = dict(os.environ)` | T33, T34 |
| M1-f | `K3DM_ALLOW_GUI_SECURITY_AGENT` set only when `action == "up"` and `trust_vault_ca` | set whenever `trust_vault_ca` | T34 |
| M1-g | refusal is the first statement and returns | refusal raises `RuntimeError` inside the `try` | T31 |
| M1-h | `DOWN_ENV_SCRUB` contains `MAKEFLAGS` | `MAKEFLAGS` removed from the tuple | T7, T33 |
| M1-i | API Rule H check before the allow-audit | check after the allow-audit | T44, T46 |
| M1-j | API check applies to every `down` | `if not trust_vault_ca and ...` | T20, T44 |
| M1-k | audit `provider` passes through `provider_label` | raw value written | T37, T40, T45 |
| M1-l | `provenance_from_event` writes `bool(ev.get(name))` | writes `ev.get(name)` | T38, T45 |
| M1-m | `os.open(..., 0o600)` plus `os.fchmod` plus `chmod` of the directory | default mode, no chmod | T47 |
| M1-n | `_run_thread_command_guarded` clears the thread-local in `finally` | the `finally` removed | T50 |
| M1-o | Worker `/cluster-down` uses the three-provider classifier | uses `ALL_PROVIDERS` | T51, T52, T54, T56 |
| M1-p | Worker log carries user id, command and reason | log also carries `text` | T56 |
| M1-q | unallowlisted branch writes a `denied` line | line removed | T43 |
| M1-r | role-refusal call passes `slack_user_id` | argument removed | T42 |
| M1-s | queued path writes one `allowed` line | also writes one inside `_run_cluster` | T39, T46 |
| M1-t | `_run_cluster` first statement refuses unknown `action` | check removed | T31 |

### Child 1 Files (one full repo path per backtick)

| File | Change |
|------|--------|
| `scripts/lib/webhook/console_only.py` | new, pure |
| `scripts/lib/webhook/audit_vocab.py` | new, pure |
| `scripts/lib/webhook/policy.py` | `_audit_remote_action` keyword-only fields, vocabulary, owner-only creation |
| `scripts/lib/webhook/lifecycle.py` | `_run_cluster` first-statement refusal, `down_argv`, `scrub_env`, trust flag ignored for down, Hostinger branch removed |
| `bin/k3dm-webhook` | `cluster-down` branch, `cluster-up` notice, audit call sites and thread-local, API Rule H step, unallowlisted audit line |
| `workers/slack-relay/index.js` | `/cluster-down` classifier, texts, refusal log, set constant |
| `docs/howto/slack-slash-commands.md` | `/cluster-down` rows (`:134-139`, `:354`), an Audit paragraph |
| `docs/howto/makefile.md` | the Slack admin commands paragraph (`:102-107`) |
| `docs/architecture/cloudflare-slack-relay.md` | `/cluster-down` behaviour, Worker log line and its retention |
| `docs/architecture/webhook-server.md` | audit fields (`:247`) |
| `scripts/tests/bin/test_webhook_console_only.py` | new, T1 to T29 |
| `scripts/tests/bin/test_webhook_audit_trail.py` | new, T36 to T50 |
| `scripts/tests/bin/webhook_lifecycle.py` | guard, T30 to T35, assertions `:305` and `:387` |
| `workers/slack-relay/test/relay.test.mjs` | T51 to T57; existing `:334-341` stays, `:345` split |
| `scripts/tests/plugins/slack_slash_commands.bats` | T58 |
| `memory-bank/activeContext.md` | status line |
| `memory-bank/progress.md` | status line |

Existing tests that must stay green unchanged unless their expected raw value lies outside the audit vocabulary (then change only that value, nothing else): `scripts/tests/bin/webhook_policy.py` (`:51`, `:270`, `:327`), `scripts/tests/bin/test_role_capabilities.py`, `scripts/tests/bin/test_webhook_thread_actor.py`, `scripts/tests/bin/test_webhook_thread_dispatch.py`, `scripts/tests/bin/test_webhook_analyze_routing.py`, `scripts/tests/bin/test_webhook_notify_route.py` (`:273` stays: `cluster-refresh` still says `provider is required`), `scripts/tests/bin/test_webhook_cluster_status_thread.py`, `scripts/tests/bin/test_slack_dispatch_policy.py`, `scripts/tests/bin/test_cloud_bridge.py`, `scripts/tests/bin/webhook_make_targets.py`, `scripts/tests/bin/test_webhook_thread_broadcast.py` (`:81` kwargs assertion stays: the handler signature is unchanged), `scripts/tests/lib/webhook.bats:449` (`_parse_cluster_args("cluster-down hostinger dry") == ("hostinger", True)` stays: the parser is unchanged, the refusal lives in the handler).

### Child 1 Acceptance

```yaml
must:
  - id: M1
    text: "cluster-down for Hostinger or the hub never runs from Slack, by any path: Events top-level, thread reply, orphan reply, slash-prefixed alias, mixed tokens, the Worker slash command, POST /api/v1/cluster (with or without trust_vault_ca) and _run_cluster. The refusal names the console command and nothing is spawned or queued."
  - id: M2
    text: "cluster-down aws, gcp and az stay allowed from Slack and each tears down exactly the provider named: the make command carries CLUSTER_PROVIDER=k3s-aws, k3s-gcp or k3s-az and KEEP_LOCAL=1."
  - id: M3
    text: "The environment inherited by the webhook (CLUSTER_PROVIDER, KEEP_LOCAL, DELETE_HUB, DISCARD_HUB_DATA, CLEANUP_STALE, CONFIRM, MAKEFLAGS, GNUMAKEFLAGS, MAKEFILES, MAKEOVERRIDES, HUB_CLUSTER_NAME) cannot change a Slack-started teardown."
  - id: M4
    text: "The Slack-allowed teardown providers are one named constant, pinned by a test; every provider outside it is refused with text that points to the operator's laptop console."
  - id: M5
    text: "Every Slack-originated cluster-down attempt (Events including a non-allowlisted sender, and the API route) writes exactly one audit line through the existing writer with sender id, channel, source id, path, decision, reason, the provider actually run or refused (fixed vocabulary), and presence-only provenance booleans."
  - id: M6
    text: "The audit directory and file are created owner-only and narrowed when they pre-exist; a failure to narrow or to write never blocks the refusal or the command."
  - id: M7
    text: "The Worker refusal writes one console log JSON line with user id, command name and reason, and the Slack notices no longer say lab sandbox only for Hostinger."
must_not:
  - id: N1
    text: "A Slack message must not start a job, thread or process for cluster-down with a Hostinger or hub target, including when other tokens accompany it."
    red_on_pre_fix: "T9, T10, T11, T13 fail on pre-fix code (hostinger is in _PROVIDER_TOKENS, bin/k3dm-webhook:627, and :1190-1211 queues it; the first provider token wins, :638). T14, T15 and T16 are red on the asserted refusal text only (no job starts pre-fix)."
  - id: N2
    text: "POST /api/v1/cluster must not accept action=down for a provider outside the set, with or without trust_vault_ca."
    red_on_pre_fix: "T20 fails (pre-fix :2998-3000 accepts hostinger and skips the check under trust_vault_ca)."
  - id: N3
    text: "_run_cluster must not spawn anything for down outside the set or for an unknown action, and must not run failure analysis or push metrics for it."
    red_on_pre_fix: "T31 fails (pre-fix lifecycle.py:380-381 spawns Hostinger; unknown providers default to aws; any action but up is down). Runs only under the spawner guard."
  - id: N4
    text: "A Slack-started down must not resolve its provider, hub-deletion or make behaviour from the webhook environment, and gcp or az must not tear down the default provider."
    red_on_pre_fix: "T32, T33, T34 fail (pre-fix argv is [make, down, KEEP_LOCAL=1] and the environment is copied whole, lifecycle.py:385)."
  - id: N5
    text: "The Worker must not relay /cluster-down for Hostinger or the hub."
    red_on_pre_fix: "T51, T52, T54 fail (pre-fix ALL_PROVIDERS includes hostinger, index.js:7,451-453; hub is red on text only)."
  - id: N6
    text: "A refused attempt must not write an allowed audit line, and an attempt must not write two lines."
    red_on_pre_fix: "T40, T44, T46 fail (pre-fix the API writes the allow line at :2879 before any provider check; the Events path writes no line for allowed or Rule H outcomes)."
  - id: N7
    text: "An audit line must not contain message text, command arguments, raw provider, action or source-command values, the values of bot_id, app_id or client_msg_id, or a token."
    red_on_pre_fix: "T45 fails (pre-fix _audit_remote_action writes the raw body provider, action and _source_command, policy.py:227-245)."
  - id: N8
    text: "A role-refused or non-allowlisted cluster-down attempt must not go unrecorded."
    red_on_pre_fix: "T42 and T43 fail (pre-fix :919 writes a line without the sender; the unallowlisted branch :2758-2770 writes none)."
  - id: N9
    text: "Neither the pre-fix nor the post-fix tests may reach a real spawner."
    red_on_pre_fix: "T1, T30, T36 (the guard canaries) are green pre-fix by construction; the verifier shows the recorders were hit and nothing spawned."
mutants:
  - id: M1-a
    before: "the cluster-down branch begins with the classify_down block"
    after: "old _parse_cluster_args provider check and old usage text restored"
    red: [T9, T10, T11, T13, T14, T15, T16, T40, T41, T45, T46]
  - id: M1-b
    before: "ok only for exactly one token in SLACK_TEARDOWN_PROVIDERS"
    after: "after the console check: return ('ok', tokens[0])"
    red: [T2, T5, T13, T15, T41, T46]
  - id: M1-c
    before: "SLACK_TEARDOWN_PROVIDERS = frozenset({'aws','gcp','az'})"
    after: "frozenset({'aws','gcp','az','hostinger'})"
    red: [T5, T6, T29]
  - id: M1-d
    before: "cmd = down_argv(provider)"
    after: "cmd = ['make','down','KEEP_LOCAL=1']"
    red: [T32, T33, T34, "webhook_lifecycle.py:305", "webhook_lifecycle.py:387"]
  - id: M1-e
    before: "_spawn_env = scrub_env(dict(os.environ)) for down"
    after: "_spawn_env = dict(os.environ)"
    red: [T33, T34]
  - id: M1-f
    before: "GUI trust variable set only for up with trust_vault_ca"
    after: "set whenever trust_vault_ca"
    red: [T34]
  - id: M1-g
    before: "refusal is the first statement and returns"
    after: "refusal raises RuntimeError inside the try"
    red: [T31]
  - id: M1-h
    before: "DOWN_ENV_SCRUB contains MAKEFLAGS"
    after: "MAKEFLAGS removed"
    red: [T7, T33]
  - id: M1-i
    before: "API Rule H check before the allow-audit"
    after: "check after the allow-audit"
    red: [T44, T46]
  - id: M1-j
    before: "API check applies to every down"
    after: "if not trust_vault_ca and ..."
    red: [T20, T44]
  - id: M1-k
    before: "audit provider passes through provider_label"
    after: "raw value written"
    red: [T37, T40, T45]
  - id: M1-l
    before: "provenance values are bool(ev.get(name))"
    after: "provenance values are ev.get(name)"
    red: [T38, T45]
  - id: M1-m
    before: "os.open(..., 0o600) plus os.fchmod plus directory chmod 0o700"
    after: "default modes, no chmod"
    red: [T47]
  - id: M1-n
    before: "guarded wrapper clears the thread-local in finally"
    after: "finally removed"
    red: [T50]
  - id: M1-o
    before: "Worker /cluster-down uses the three-provider classifier"
    after: "uses ALL_PROVIDERS"
    red: [T51, T52, T54, T56]
  - id: M1-p
    before: "Worker log carries user_id, command, reason"
    after: "log also carries text"
    red: [T56]
  - id: M1-q
    before: "unallowlisted branch writes a denied line"
    after: "line removed"
    red: [T43]
  - id: M1-r
    before: "role-refusal call passes slack_user_id"
    after: "argument removed"
    red: [T42]
  - id: M1-s
    before: "queued path writes one allowed line"
    after: "also writes one inside _run_cluster"
    red: [T39, T46]
  - id: M1-t
    before: "_run_cluster first statement refuses an unknown action"
    after: "check removed"
    red: [T31]
evidence:
  - id: E1
    proves: "Rule H, the pinned provider, the environment scrub and the audit lines, offline, under the spawner guard (T1 to T58; mutants M1-a to M1-t red)."
    kind: offline
    intent: "You asked that Hostinger and the hub are never torn down from Slack and that every Slack teardown is recorded with who sent it; this proves every Slack route to teardown refuses them, tells you the console command, and writes one audit line per attempt, and that gcp and az now tear down their own provider and not the default one."
  - id: E2
    proves: "Child 1 live, after the promote and, for the Worker, after the merge to main: the operator (or Claude with the operator present) sends cluster-down gcp dry-run and cluster-down az dry-run, shows the job log naming the pinned provider (CLUSTER_PROVIDER=k3s-gcp, k3s-az) and the matching audit line (path, sender, provider, decision); then sends cluster-down hostinger and sees the console refusal, no job directory and a denied audit line. Prerequisite owed first (prove external behaviour): a read-only reading of bin/cluster-down at the deployed commit showing that DRY_RUN=1 performs no teardown on the k3s-gcp and k3s-az branches (the DRY_RUN branches at bin/cluster-down:99-156 were seen for the local and aws steps; gcp and az at :170-188 not yet read for DRY_RUN); if that is not proven, the operator picks other evidence."
    kind: live
    intent: "Confirms on the real hub and real Slack that a dry run names the provider you typed, that Hostinger is refused, and that the audit file records who asked, without tearing anything down."
  - id: E3
    proves: "Child 1 live: the operator reads the owner-only audit file on the hub host (path and mode, then the lines from E2; Claude is shown the lines)."
    kind: live
    intent: "Shows you, after one real dry run and one real refusal, exactly who asked and that only your account can read the file."
interface:
  - "Events: POST /slack/events handled by _Handler.do_POST, then _run_thread_command_guarded(job_id, command, role, channel_id, user_id=, audit_ctx=), then _handle_thread_command(job_id, command, role, channel_id, user_id=)"
  - "API: POST /api/v1/cluster body {action, provider, trust_vault_ca}"
  - "Worker: POST /slack/commands (/cluster-down)"
  - "scripts/lib/webhook/console_only.py: SLACK_TEARDOWN_PROVIDERS, classify_down, refusal_text, down_provider_refusal, down_argv, scrub_env"
  - "scripts/lib/webhook/audit_vocab.py: provider_label, request_action_label, source_command_label, provenance_from_event"
  - "scripts/lib/webhook/policy.py: _audit_remote_action(..., slack_user_id=, channel_id=, source_id=, decision=, provider=, provenance=)"
  - "lifecycle._run_cluster(job_id, action, provider, dry_run, trust_vault_ca)"
```

### Child 1 Contract readers

Found by grep at `db39e61b`; each says what changes.

- `_handle_thread_command` (`bin/k3dm-webhook:909`): signature UNCHANGED. Callers: `_run_thread_command_guarded` `:1356`; tests `scripts/tests/bin/test_webhook_thread_dispatch.py:91,108,116`, `scripts/tests/bin/test_webhook_make_lock_release.py:82`; monkeypatched in `scripts/tests/bin/test_webhook_thread_broadcast.py:81,110,135` (exact kwargs `{"user_id": ...}` asserted; unchanged).
- `_run_thread_command_guarded` (`:1354`): gains `audit_ctx=None`; call sites `:2787`, `:2804`, `:2822` pass it via `kwargs`; no other caller (grep `_run_thread_command_guarded` over `bin/`, `scripts/`: only these and the tests that monkeypatch `_handle_thread_command`).
- `_DRY_RUN_TOKENS`, `_PROVIDER_TOKENS`, `_parse_cluster_args` (`bin/k3dm-webhook:626-639`, used `:1190-1191`, `:1231`): parser unchanged; `scripts/tests/lib/webhook.bats:448-451` stays green; the refusal is in the handler.
- `_run_cluster` callers: `bin/k3dm-webhook:1207`, `:1251`, `:3032` (API route), imported `:65`; tests `scripts/tests/bin/webhook_lifecycle.py` (many; `:305`, `:387` change), `scripts/tests/bin/webhook_make_targets.py`, `scripts/tests/bin/test_webhook_thread_dispatch.py`, `scripts/tests/bin/test_make_job_output.py` (each now runs under a guard or stubs `_run_cluster`; confirm none starts a real spawn).
- `_audit_remote_action` writers: `bin/k3dm-webhook:919` (changes), `:2868` and `:2879` (the vocabulary applies; behaviour kept), `scripts/lib/webhook/policy.py:227` (changes), imported `bin/k3dm-webhook:98`; readers of `remote-operator.jsonl`: none (grep over `bin/`, `scripts/`, `docs/howto`, `docs/architecture`, `Makefile`); tests that read the file: `scripts/tests/bin/webhook_policy.py:327-329`, `scripts/tests/bin/test_slack_dispatch_policy.py:78-80`, `scripts/tests/bin/test_webhook_cluster_status_thread.py:379-380`, `scripts/tests/conftest.py:36-40`.
- `/api/v1/cluster` writers (callers that post `action=down`): the Worker (`workers/slack-relay/index.js:451-460`; changes), the cloud bridge via `scripts/lib/webhook/cloud_actions.py:20-24` (`sandbox-down`, provider `aws`; writer; unchanged), direct bearer holders (operator `curl`; no doc shows `provider: hostinger` for down: grep `cluster-down` over `docs/howto`, `docs/architecture`, `docs/api` shows only the rows listed under Files). A caller found later that posts down with a non-set provider is a spec defect.
- `bin/k3dm-webhook:2998-3000` provider error text `provider is required: one of aws, gcp, az, hostinger` also appears at `:3104` (`cluster-refresh`, unchanged, `test_webhook_notify_route.py:273`) and `:3129` (resume, unchanged).
- Policy: `scripts/lib/webhook/policy.py:35` (`CLOUD_RUNNER_LIFECYCLE`), `:78-101`, `:168-169`: unchanged.
- `bin/k3dm-webhook:1895-1905` `_lost_notice` suggests `cluster-down <provider>` for a lost down job (test `scripts/tests/bin/test_webhook_detached.py:222-232`): unchanged; with Hostinger refused it can only name a set provider.
- Docs and doc tests: `docs/howto/slack-slash-commands.md:3,73,79,134-139,354`, `docs/howto/makefile.md:102-107`, `docs/architecture/cloudflare-slack-relay.md:66,81,130,224`, `docs/architecture/webhook-server.md:247`, `docs/howto/cloud-session-requests.md:435-444` (unchanged), `docs/architecture/cloud-bridge.md:34,106-110` (unchanged); bats `scripts/tests/plugins/slack_slash_commands.bats:25-31,44-60,64-80,109-130,146-151`.
- Worker: `ALLOWED_COMMANDS` `index.js:1`, `ALL_PROVIDERS` `:7` (still used by `/cluster-up`, `/cluster-refresh`, `/cluster-status`; unchanged there), `resolveProviderStrict` `:33-39` (used by `/cluster-up`, `:436`, and by `/cluster-down` `:452`; `/cluster-down` stops using it), Events filter `:391` unchanged; tests `relay.test.mjs:262-267,334-341,345,357,370`.
- Deploy: the Worker deploys on push to `main` only (`.github/workflows/deploy-worker.yml`, `paths: workers/slack-relay/**`); webhook-side changes are live after `make hub-deploy REF=<commit-ish>` (operator).

### Child 1 Rules

- Write the tests first and show them red on pre-fix code, then implement. Both steps only under the spawner guard.
- A test that can reach an unstubbed spawner is a spec defect; stop and report; do not run it.
- `set -euo pipefail` on any new bash; LF only; no inline comments in shell blocks; Python modules pure and modular (no network, no Keychain, no `os` or `subprocess` in `console_only.py` and `audit_vocab.py`).
- Never run `make down`, `make -n down`, `bin/cluster-down` or anything that reaches a live system, in a test or by hand.
- Fixtures first assert their target (fake `JOB_DIR` under `tmp_path`, `policy.AUDIT_DIR` under `tmp_path`, recorder identity). Stubs of external tools come from a real read-only capture (host and date in a comment); none is needed here beyond recorders.
- bats under bash 5 and `/bin/bash` 3.2; `make lint-python` before landing Python.
- No literal invisible characters (keep the existing emoji characters in the notices untouched; do not retype them), no unicode escape sequences, no realistic credential strings (use `<made-up>`), no live hostnames, IPs or Slack ids in the repo.
- The allowed teardown set lives in one constant; widening or narrowing it is a deliberate, reviewed change (the operator's words in **Approval:** 4).

### Child 1 What NOT to do

- Do not rely on `bot_id`, `app_id`, `client_msg_id` or any message field for authorship or for any decision; they appear only in the audit as presence booleans.
- Do not add Hostinger or hub teardown behind an Approve card, a flag or a role: refusal only.
- Do not add a new parameter to `_handle_thread_command` (the broadcast tests pin its call shape); use the thread-local.
- Do not change `_parse_cluster_args`, `_THREAD_COMMAND_MIN_ROLE`, the role map, the Worker Events filter at `index.js:391`, `Makefile`, `bin/cluster-down` or `scripts/lib/providers/k3s-hostinger.sh`.
- Do not change non-destructive commands (`cluster-refresh`, `cluster-status`, reader targets, `cluster-resume`) or `cluster-up` behaviour beyond its notice text.
- Do not post to Slack, run the Worker, read the Keychain, deploy, commit to `main`, or dispatch before intent approval.
- Do not widen or share `CLOUD_ACTION_ID_RE`.

### Child 1 Definition of Done

All tests T1 to T58 written and red on pre-fix code (the `must_not` list) under the guard, then green; existing tests named under Files green; each mutant M1-a to M1-t proven applied and red on exactly the listed tests; `make test-pytest`, `node --test workers/slack-relay/test/`, the bats file under bash 5 and `/bin/bash` 3.2, and `make lint-python` green; docs updated; an independent verifier writes tests from the Acceptance block only (also under the guard); memory-bank updated; Claude verifies the SHA with `git log` and CI. Live evidence E2 and E3 are run by the operator or Claude, never Gemini, and recorded in this doc with the commit.

### Child 1 Open questions

None blocks child 1. (E2 has an evidence prerequisite stated above; it is a read-only reading, not a decision.)

---

## Child 2: Approve card for Events messages

Not for dispatch until child 1 has landed and the child-2 open questions below are answered.

### Classification of Events-path commands

Decided from the handler code (`_THREAD_COMMANDS | _STANDALONE_CMDS`, `bin/k3dm-webhook:805-819`), now including aliases (`/down`, `/up`, `/resume`, `/refresh`, with or without the slash, as the handler accepts them):

| Command | Role floor (`policy.py:78-101`) | What it does | Class |
|---------|--------------------------------|--------------|-------|
| `cluster-down aws\|gcp\|az` (`/down`) | admin | `make down` for one ACG provider | CARD (open question 11 asks whether ACG teardown needs a card at all) |
| `cluster-up` (`/up`), including `--trust-vault-ca` | admin | `make up` for a provider (hostinger: `deploy_cluster --confirm`); the flag writes the macOS System Keychain trust | CARD (provider, dry-run and flag shown) |
| `cluster-resume` (`/resume`) | admin | resumes an ACG provision; aws, gcp, az | CARD |
| `argocd-upgrade` | admin | patches the Argo CD chart version label on a cluster secret | CARD (all stages, with or without `confirm`) |
| `cleanup-stale-sandbox confirm` | admin | local ACG cleanup | CARD; bare or `preview`: RUN (read-only); `apply`: RUN (existing refusal text) |
| `k3dm <target>` | per target (`make_targets.py`) | allowlisted make target | CARD when the target's `min_role` is not `reader` or the text has `confirm`; RUN for `help` and reader targets |
| `cluster-refresh` (`/refresh`) | operator | restores kubeconfig, tunnel, Argo registration | RUN (non-destructive; open question 4) |
| `kill` | operator | kills one running job | RUN (open question 7: a forged `kill` can interrupt a teardown) |
| `status`, `logs`, `diagnosis`, `cluster-status`, `hostinger-status`, `cluster-diagnose`, `ask-docs` | reader | read-only | RUN |
| `ask`, `claude`, `codex`, `gemini` | reader | agent on the hub | RUN here; see child 4 |
| `cluster-down hostinger\|hub` and every non-set teardown | any | console only | REFUSE (Rule H, child 1), never a card |

### Mechanism (decided)

1. One shared parse. New pure `scripts/lib/webhook/admin_gate.py`: `parse_command(text)` takes the command word exactly as the handler does (`strip().lstrip("/").lower().split()[0]`), parses `k3dm` with `shlex.split` (the handler's `:962-978` branch is changed to read the parsed object, so gate and handler cannot differ), and the cleanup action as `_parts[1].lower()`. It fails closed: any character outside printable ASCII (0x20 to 0x7e; NBSP, bidi, zero-width), a backtick, an unterminated quote, or a length over 300 returns an error object; an error means no card and nothing runs ("not understood; nothing ran"). `classify(parsed)` returns `RUN`, `CARD`, `REFUSE` or `INVALID` per the table; unknown input is `INVALID`, never `RUN`. `canonical(parsed)` returns the normalized text shown on the card and stored.
2. Gate position (Fable B9, Astra 6). `_handle_thread_command` gains a keyword-only `approved=False`. In each CARD branch: role check (including the `k3dm` per-target role check at `:989`), Rule H, and the existing argument validation (missing provider, bad resume provider, bad cleanup action, argocd arguments, unknown target) run first and return their existing messages; only a valid command reaches the gate; then, if `not approved`, post the card and return; if `approved`, run the existing overlap check and the existing body. The running-job overlap is also checked when the card is created (reply "already running; nothing carded") and again at execute. The card shows the requester's role; execution re-checks the requester's stored role is still allowed (`_role_allows(role, required)`), Rule H, and all validation (re-validate at execute).
3. `approved` is drain-only (Fable B8). `_run_thread_command_guarded` gets no `approved` parameter. New `_handle_approved_command(record)` is the only caller that passes `approved=True`; T-U12 pins this by parsing `bin/k3dm-webhook` with `ast`. An event body field `approved` has no effect.
4. New pure `scripts/lib/webhook/admin_approval.py` with its OWN `Pending`, `Decision`, `admit`, `decide`, `load`, `save`; `cloud_approval.py` is not modified and its `decide` is not called (Astra 4, Fable S11). Ids `a<seq>-<8 hex>`, nonce 16 hex, `ADMIN_LIFETIME = 600`, `MAX_PENDING = 3`, `MAX_CARDS_PER_HOUR = 10`. A fresh random `request_id` per message (never the job id; two commands in one thread get two cards). `decide` accepts only an explicit `approve` or `deny`; a missing or unknown decision is dropped with reason `missing-decision`; the decision carries the validated clicker (`approved_by`), the stored requester metadata and a terminal reason from a fixed vocabulary; KV cleanup instructions are separate from user-visible outcomes. An admin Deny frees its slot at once.
5. State. `<state dir>/admin-approvals.json`, mode 0600, atomic save, with a one-hour tombstone map `{id: state}` for consumed, denied and expired ids (Fable S12): a late click posts "expired; nothing ran" in the thread and writes a `denied` line `expired-click`. One process-wide lock covers load-modify-save in `admit` and in the drain. Order for a click: lock, `decide`, `save`, delete the KV item, release, then act; a failed save means no execute; a restart reloads the store and cannot replay a consumed id; execution re-checks `now < expires_at` immediately before running. Execution uses only the stored request (`command`, `job_id`, `channel_id`, `thread_ts`, `requested_by`, `role`, `source_id`, `provenance`), never the click payload, which carries only `<action_id>|<nonce>`.
6. Card rendering. An untruncated renderer in `admin_approval.py`: the canonical text inside a code block, `&`, `<`, `>` escaped, ASCII only, the full command (limit 300), provider, dry-run flag, channel, requester id and role, expiry in UTC, "Submitter not verified (a message can be posted by an app as this user)", and "press `/hermes-auth` in the channel first, then Approve". The confirm dialog text is a fixed short sentence that does not carry the command (the existing helper cuts at 300, `scripts/lib/hermes/approvals.py:70-71`). A test re-parses the canonical text through `parse_command` and gets the same job.
7. Worker (`workers/slack-relay/index.js`): `HERMES_ACTION_ID_RE` becomes `/^[rdcsa][0-9]+-[0-9a-f]{8}$/` (`:4`); `handleInteractivity` (`:253-310`) treats `a` ids like `c`/`s` (allowlisted approver, `/hermes-auth` re-auth consumed, first decision wins via `approval:<id>`), stored with `decision` and `approved_by`; reply text says the webhook runs it within about 30 seconds. Every refused click (not allowlisted, no re-auth, already decided) emits one `console.log` JSON line `{"event":"approval-click-refused","user_id":...,"card_id":...,"reason":<vocabulary>}`; the Worker's identity retention is documented as in child 1. The Worker's KV check-then-put is not atomic; two simultaneous clicks can both be stored. That is accepted because the webhook is the single consumer and the store pop makes execution at-most-once (Astra 5, rejected as a Worker change: Workers KV has no atomic compare-and-set).
8. Webhook drain: a daemon thread started with the server, polling every 30 seconds, only when the store has pending entries or tombstones to serve, using `fetch_approvals(drain_url, token, id_pattern=ADMIN_ACTION_ID_RE)`. 30 seconds is the default because Cloudflare KV list limits are unproven (Fable S7; proving them is owed under "prove external behaviour" before any shorter interval). Drain URL from `K3DM_HERMES_APPROVAL_DRAIN_URL`, token from Keychain item `k3dm-hermes-approval-drain-token` through `_keychain_secret`; a missing URL or token means the card is not posted and the command gets "approval is not configured; nothing ran". `bin/k3dm-webhook-doctor` gains a presence-only check for both (never the value). For each `execute`: require `_slack_user_role(approved_by) == "admin"` (the Worker allowlist is a separate list), re-validate, then `_handle_approved_command`. `deny`, `expire`, `drop` post a short thread notice and run nothing.
9. Audit (child 2 owns these lines). `_audit_remote_action` gains keyword-only `clicker_id` and `card_id`. Lines: card posted is decision `requested`, with `card_id`; card refused (`too-many-pending`, `not-configured`, `too-long`, `not-understood`) `denied`; each refused admission audited; Approve click `allowed` with `card_id` and `clicker_id`, just before the run; `denied` with reasons `denied-by-user`, `expired`, `clicker-not-admin`, `bad-nonce`, `expired-click`; `already-decided` means the same KV item seen again by a later drain after the tombstone exists (the Worker's own refusals are in its log lines, item 7). Request and click lines join on `card_id`. Lines carry `source_id` and provenance copied from the stored record, never text, nonce or response URL.

### Tests (child 2; named; the first test of each file is a guard canary)

File G, `scripts/tests/bin/test_webhook_admin_gate.py` (new) and File S, `scripts/tests/bin/test_admin_approval.py` (new, pure), audit tests appended to `scripts/tests/bin/test_webhook_audit_trail.py`:

1. U1 `test_spawner_guard_is_installed` (each file).
2. U2 `test_parse_command_agrees_with_the_handler`: differential over `k3dm "sync-apps"`, `k3dm fix-delete-pod APP=x NS=y "confirm"`, `K3DM sync-apps`, `/k3dm sync-apps`, `cleanup-stale-sandbox  Confirm`, a command with NBSP, a command with a backtick, an unterminated quote: parsed fields equal what the handler uses; the last three are errors (fail closed).
3. U3 `test_gate_classification_table`: every row incl. aliases `/down aws`, `/up hostinger`, `/resume aws`, `/cluster-up hostinger` (top level), `argocd-upgrade 9.9.9 acg`, `cleanup-stale-sandbox` bare, `preview`, `confirm`, `apply`, `cluster-up --trust-vault-ca`, `k3dm help`, a reader, an operator and an admin target.
4. U4 `test_overlong_non_ascii_or_backtick_command_gets_no_card`: 301 characters, NBSP, backtick: no card, nothing runs, message "not understood; nothing ran".
5. U5 `test_events_top_level_destructive_command_posts_a_card_and_does_not_run`: `cluster-down aws dry-run`, `/up aws`: one card via the stubbed poster with blocks; no recorded `_run_cluster`; one pending record.
6. U6 `test_events_thread_reply_destructive_command_posts_a_card`: reply under a known job, parametrised over `cluster-up aws`, `/up hostinger`, `/resume aws`, `cluster-resume aws`, `argocd-upgrade 9.9.9 acg`, `cleanup-stale-sandbox confirm`, `k3dm sync-apps`, `k3dm "sync-apps"`, `k3dm e2e-sandbox-provision confirm`.
7. U7 `test_events_orphan_thread_destructive_command_posts_a_card`.
8. U8 `test_invalid_commands_get_no_card`: `cluster-up` (no provider), `cluster-resume gcpx`, `cleanup-stale-sandbox <made-up>`, unknown `k3dm` target: the existing message, no card. Existing `test_mutating_cluster_thread_command_requires_provider_before_overlap` keeps its meaning.
9. U9 `test_reader_k3dm_sync_apps_is_role_refused_without_a_card`.
10. U10 `test_card_shows_exact_command_role_and_full_text`: a 300-character command appears whole; requester role shown; `&`, `<`, `>` escaped; the confirm dialog text does not carry the command.
11. U11 `test_two_commands_in_one_thread_get_two_cards`: different texts, different ids.
12. U12 `test_approved_is_reachable_only_from_the_drain`: an event body with `"approved": true` still posts a card; `ast` finds exactly one call passing `approved=True`, inside `_handle_approved_command`.
13. U13 `test_approve_click_runs_the_command_exactly_once`: drain stub returns `{action_id, nonce, approved_by, decision: approve}`; one recorded `_run_cluster` target with the provider; a second drain with the same item runs nothing (positive control for U5 to U7).
14. U14 `test_click_by_non_admin_or_unmapped_user_runs_nothing`.
15. U15 `test_deny_and_expiry_run_nothing`: deny; time past 600 seconds.
16. U16 `test_click_with_wrong_nonce_runs_nothing`.
17. U17 `test_card_not_posted_when_approval_is_not_configured`: no URL or token: "approval is not configured; nothing ran"; control: configured posts the card.
18. U18 `test_approved_run_executes_the_stored_text_not_the_click_payload`.
19. U19 `test_execute_revalidates_and_rule_h_wins`: a stored record edited on disk to `cluster-down hostinger` is refused at execute; a record whose provider is no longer in the set is refused.
20. U20 `test_reader_commands_run_without_a_card`: `status`, `logs`, `cluster-status`, `ask-docs`, `cluster-refresh hostinger`, `k3dm help`, `k3dm test`.
21. U21 `test_forged_message_shapes_post_a_card`: payload with no `bot_id`, `app_id`, `client_msg_id`, and one with `client_msg_id`: both post a card.
22. U22 `test_late_click_on_an_expired_card_posts_a_notice`: tombstone present: "expired; nothing ran"; unknown id without tombstone: silent drop.
23. U23 `test_failed_save_means_no_execute`.
24. U24 `test_concurrent_admits_respect_the_pending_cap`: ten threads admit at once; at most 3 pending; the file parses.
25. U25 `test_restart_after_save_cannot_replay`: reload the store from disk after `decide` and before the run; the second drain runs nothing.
26. U26 `test_expiry_is_rechecked_at_execute`: click decided at 599 seconds, execute at 601 with an injected clock: nothing runs.
27. U27 `test_drain_polls_every_30_seconds_and_only_with_work`.
28. U28 `test_admit_and_limits`: id and nonce shape, lifetime exactly 600, the 4th pending and the 11th card in an hour refused, admin Deny frees a slot.
29. U29 `test_decide_single_use_expiry_deny_wins_and_bad_input`: execute once; expired not executed; deny beats approve in one batch; wrong nonce dropped; missing or unknown decision dropped.
30. U30 `test_decide_records_the_clicker_and_reason`.
31. U31 `test_cloud_bridge_never_sees_admin_approvals`: `CLOUD_ACTION_ID_RE` rejects an `a1-12345678` id; `fetch_approvals(..., id_pattern=CLOUD_ACTION_ID_RE)` over a list containing it returns none and no DELETE is issued; `cloud_approval.py` source is unchanged (hash recorded in the test).
32. U32 `test_card_renderer_round_trips`: canonical text re-parsed gives the same job; ASCII only.
33. U33 `test_tombstones_expire_after_an_hour`.
34. U34 `test_audit_line_for_card_posted`: one `requested` line with `slack_user_id`, `channel_id`, `source_id` (event id), `card_id`, provenance booleans.
35. U35 `test_audit_line_for_approve_click`: one `allowed` line with the same `card_id` and `clicker_id` (join test; control for U34).
36. U36 `test_audit_lines_for_every_denied_path`: deny, expiry, non-admin click, wrong nonce, expired-click, too-many-pending, not-configured, too-long, not-understood, each one `denied` line with its reason; refused admissions audited.
37. U37 `test_card_audit_lines_never_contain_text_or_nonce`: canary in text and in a `k3dm` argument; file non-empty first.
38. U38 `test_audit_exactly_one_line_per_step`: request, click, run sequence gives one `requested` and one `allowed`.
39. U39 `test_doctor_reports_missing_drain_url_and_token`: presence only, uses the doctor's existing test harness.
Worker (`workers/slack-relay/test/relay.test.mjs`):
40. U40 `test('interactivity accepts an a-prefixed approval and stores it with decision and approved_by')`.
41. U41 `test('an a-prefixed click needs the allowlist and /hermes-auth like cloud cards')`.
42. U42 `test('a second click on an a-prefixed id is not recorded')`.
43. U43 `test('refused a-prefixed clicks log user id, card id and reason only')`.
44. U44 `test('drain lists a-prefixed approvals untouched')`.
45. U45 `test('r, d, c and s approvals behave as before')` (existing tests `:63-66,93-104,106ff` stay green).

### Child 2 mutants (exact; each red list complete)

| Id | Before | After | Red |
|----|--------|-------|-----|
| M2-a | `classify` returns CARD for the CARD rows | always RUN | U3, U5, U6, U7, U10, U11, U13, U21, U34 |
| M2-b | drain requires `_slack_user_role(approved_by) == "admin"` | check removed | U14 |
| M2-c | `decide` pops the pending record on execute | record kept | U13, U25, U29 |
| M2-d | `decide` expires when `now >= expires_at` | check removed | U15, U29 |
| M2-e | nonce compared with the stored nonce | comparison removed | U16, U29 |
| M2-f | execute runs the stored command | runs a `command` field from the click payload | U18 |
| M2-g | `parse_command` uses `shlex.split` for `k3dm` | `str.split` | U2, U6 |
| M2-h | `_run_thread_command_guarded` has no `approved` parameter | takes `approved` from its kwargs | U12 |
| M2-i | `decide`, `save`, then act | act, then save | U23, U25 |
| M2-j | lock around load-modify-save | lock removed | U24 |
| M2-k | `now < expires_at` re-checked at execute | re-check removed | U26 |
| M2-l | re-validation and Rule H at execute | removed | U19 |
| M2-m | tombstones written on consume, deny, expire | not written | U22, U33 |
| M2-n | renderer shows the whole command | truncates at 120 characters | U10, U32 |
| M2-o | card shows requester role | role line removed | U10 |
| M2-p | fresh random request id per message | job id used | U11 |
| M2-q | missing decision is dropped | missing decision treated as approve | U29 |
| M2-r | gate after the `k3dm` per-target role check | gate before it | U9 |
| M2-s | gate after argument validation | gate before it | U8 |
| M2-t | `Decision` carries the clicker | field removed | U30, U35 |
| M2-u | Worker `HERMES_ACTION_ID_RE` includes `a` | `a` removed | U40, U41, U42 |
| M2-v | `CLOUD_ACTION_ID_RE = ^c[0-9]+-[0-9a-f]{8}$` | `^[ca][0-9]+-[0-9a-f]{8}$` | U31 |
| M2-w | Worker logs refused clicks | no log | U43 |
| M2-x | poll interval 30 | 10 | U27 |
| M2-y | `parse_command` rejects non-ASCII and backtick | accepts | U2, U4 |
| M2-z | admin Deny frees its slot | slot kept | U28 |

### Child 2 Acceptance

```yaml
must:
  - id: M1
    text: "A Slack Events message (top-level, thread reply or orphan reply, with or without bot_id, app_id or client_msg_id) that names a CARD-class command, in any alias or slash-prefixed form, posts an Approve/Deny card and runs nothing."
  - id: M2
    text: "Only an Approve click by an allowlisted admin runs the stored command, once, before the card expires (600 seconds), after re-validation and a re-check of Rule H and the requester's role."
  - id: M3
    text: "The gate and the handler parse the command identically; input that cannot be parsed exactly or contains characters outside printable ASCII gets no card and runs nothing."
  - id: M4
    text: "The card shows the whole command, provider, dry-run flag, requester and requester role, and expiry; a command too long to show is refused."
  - id: M5
    text: "Cloud-bridge approvals are unaffected: the bridge neither drains nor deletes admin approvals, and cloud_approval.py is unchanged."
  - id: M6
    text: "Reader commands still run with no card; invalid commands get their existing message and no card."
  - id: M7
    text: "Every card step writes one audit line (requested, allowed on click, denied with a reason, refused admission) joined by card_id and naming sender and clicker; every refused click at the Worker writes one log JSON line."
must_not:
  - id: N1
    text: "A message must not run a CARD-class command."
    red_on_pre_fix: "U5, U6, U7 fail (pre-fix runs the command at once)."
  - id: N2
    text: "A click by a non-admin, a wrong nonce, a second click, an expired card, a deny or a click with no decision must not run anything; a failed save or a restart must not allow a replay."
    red_on_pre_fix: "no pre-fix code exists for the store (the modules are new); each of U14, U15, U16, U23, U25, U26, U29 is red against mutants M2-b to M2-e, M2-i, M2-k and M2-q."
  - id: N3
    text: "The approved flag must not be reachable from an Events message body."
    red_on_pre_fix: "U12 is red against mutant M2-h."
  - id: N4
    text: "A reader must not obtain a privileged card, and an invalid command must not get a card."
    red_on_pre_fix: "U8, U9 are red against mutants M2-r and M2-s."
  - id: N5
    text: "CLOUD_ACTION_ID_RE must not match an admin id."
    red_on_pre_fix: "U31 is green pre-fix by construction; red against mutant M2-v."
  - id: N6
    text: "Execution must not use the click payload."
    red_on_pre_fix: "U18 is red against mutant M2-f."
  - id: N7
    text: "The tests must not reach a real spawner."
    red_on_pre_fix: "U1 canaries green pre-fix by construction; the verifier shows the recorders were hit."
mutants: "see the Child 2 mutants table (M2-a to M2-z); exact before and after code is listed there, each with its complete red list"
evidence:
  - id: E1
    proves: "The parse, gate, store, click rules, restart safety and audit lines, offline under the spawner guard (U1 to U45; mutants M2-a to M2-z red), each 'no longer runs' test paired with the Approve-click control U13."
    kind: offline
    intent: "You asked that a message posted as you cannot run the listed admin commands by itself; this proves a message only asks, only an allowlisted admin's click runs it, once, and every step is recorded. It does not cover kill, cluster-refresh, agent commands or slash commands."
  - id: E2
    proves: "Child 2 live, after the promote and the Worker deploy: the operator sends cluster-up aws dry-run, sees the card, presses /hermes-auth then Approve on one real card, and the dry-run job runs once; a second click does nothing; a card left alone expires and a late click gets the expired notice; the audit file holds the requested and allowed lines sharing one card_id."
    kind: live
    intent: "Confirms the card, the re-auth step, the Worker and the webhook drain work together on the real system with no real change, and shows you who asked and who approved."
interface:
  - "Events: _handle_thread_command(job_id, command, role, channel_id, user_id=, approved=) with approved passed only by _handle_approved_command"
  - "Worker: POST /slack/interactivity, GET and DELETE /hermes/approvals"
  - "scripts/lib/webhook/admin_gate.py: parse_command, classify, canonical"
  - "scripts/lib/webhook/admin_approval.py: admit, decide, load, save, render_card"
```

### Child 2 Files (one full repo path per backtick)

| File | Change |
|------|--------|
| `scripts/lib/webhook/admin_gate.py` | new, pure |
| `scripts/lib/webhook/admin_approval.py` | new, pure |
| `scripts/lib/webhook/policy.py` | `_audit_remote_action` keyword-only `clicker_id`, `card_id` |
| `bin/k3dm-webhook` | `approved` keyword-only parameter, gate per CARD branch, `k3dm` and cleanup branches read the shared parse, drain thread, `_handle_approved_command`, store path |
| `workers/slack-relay/index.js` | `HERMES_ACTION_ID_RE`, interactivity branch for `a` ids, refused-click log line |
| `bin/k3dm-webhook-doctor` | presence-only check of the drain URL and Keychain item |
| `docs/howto/slack-slash-commands.md` | approval-card section |
| `docs/architecture/cloudflare-slack-relay.md` | interactivity and card flow |
| `docs/architecture/cloud-bridge.md` | one row for the admin approval store |
| `scripts/tests/bin/test_webhook_admin_gate.py` | new |
| `scripts/tests/bin/test_admin_approval.py` | new |
| `scripts/tests/bin/test_webhook_audit_trail.py` | appended (child 1 file) |
| `workers/slack-relay/test/relay.test.mjs` | U40 to U45 |
| `scripts/tests/bin/test_webhook_thread_dispatch.py` | existing `:88` (`argocd-upgrade` and `k3dm test-all`), `:101`, `:114` call the handler unapproved; those expecting a job to start pass `approved=True`; `:101` keeps its meaning (validation precedes the card) |
| `scripts/tests/bin/test_webhook_make_lock_release.py` | existing `:82` (`k3dm test-all`, a RUN reader target) unchanged, listed because it defines the call |
| `scripts/tests/bin/test_cloud_approval.py` | must stay green; nothing changes |
| `scripts/tests/bin/test_cloud_bridge.py` | must stay green; nothing changes |
| `memory-bank/activeContext.md` | status line |
| `memory-bank/progress.md` | status line |

### Child 2 Contract readers

- `_handle_thread_command` callers: `_run_thread_command_guarded` `:1356` (unchanged: no `approved`), `_handle_approved_command` (new), tests `test_webhook_thread_dispatch.py:91,108,116`, `test_webhook_make_lock_release.py:82`, monkeypatched in `test_webhook_thread_broadcast.py:81,110,135`.
- `HERMES_ACTION_ID_RE` (`workers/slack-relay/index.js:4`) and `handleInteractivity` (`:253-310`): change; tests `relay.test.mjs:63-66,93-104,106ff`.
- Readers of the KV drain: `bin/k3dm-hermes:326-335` (default `ACTION_ID_RE`, `r` ids), `bin/k3dm-dispatch-recover:217-267` (`DISPATCH_ACTION_ID_RE`), `bin/k3dm-cloud-bridge:745-751` (`CLOUD_ACTION_ID_RE`, deletes every id its `decide` drops, so its pattern must never match an admin id). All use `fetch_approvals`/`delete_approval` in `scripts/lib/hermes/approvals.py` (filter by pattern; unchanged).
- Writers of approvals: the Worker only (interactivity). New reader: the webhook drain thread; Keychain item `k3dm-hermes-approval-drain-token` (presence only in tests and in the doctor; the value is never printed) and env `K3DM_HERMES_APPROVAL_DRAIN_URL` gain a reader (the webhook, in its launchd environment; open question 9).
- `cloud_approval.py` readers: `bin/k3dm-cloud-bridge:34,697`, `scripts/tests/bin/test_cloud_approval.py`: no change (file untouched).
- Audit: new fields, same writer as child 1; no reader.
- `docs/architecture/cloud-bridge.md:34,106-110`: add one row only.

### Child 2 Rules, What NOT to do, Definition of Done

- Rules: the child-1 Rules apply unchanged, including the spawner guard and "a test that can reach an unstubbed spawner is a spec defect; stop". Python modules `admin_gate.py` and `admin_approval.py` are pure (no network, no Keychain; the drain thread in `bin/k3dm-webhook` does the I/O).
- What NOT to do: do not modify `cloud_approval.py` or `CLOUD_ACTION_ID_RE`, or call or mutate the shared `cloud_approval.decide`; do not let any decision depend on `bot_id`, `app_id` or `client_msg_id`; do not execute from the click payload; do not add Hostinger or hub teardown behind a card; do not add an `approved` parameter to `_run_thread_command_guarded`; do not shorten the poll below 30 seconds without the proof; do not render the command inside the confirm dialog.
- Definition of Done: as child 1, with U1 to U45 and mutants M2-a to M2-z, the doctor check, and the live evidence E2 run by the operator or Claude after the promote and the Worker deploy.

### Residual risk (state in the release notes, do not solve here)

- An agent with computer use on the operator's Mac (for example Claude Duet) can run `/hermes-auth` and click Approve in the real Slack client as the operator; the card and the re-auth step stop only agents that post messages through the API. Mitigation outside this spec: do not give such agents a Slack window that is logged in as the operator.
- A forged message can fill the three pending slots for ten minutes and exhaust ten cards an hour, so the operator's own admin commands get "too many requests". Mitigations here: an admin Deny frees a slot at once, each refused admission is audited. It can also cause `kill` and run reader commands.
- Forged messages cannot be told from typed ones; the audit's presence booleans may show a difference over time, nothing decides on them.

### Child 2 Open questions (block child 2 only)

1. Card lifetime: is a fixed 600 seconds right, given `/hermes-auth` itself lasts 10 minutes (`REAUTH_TTL_SECONDS`, `index.js:3`) and slash commands do not work inside threads (the card is in a thread, the re-auth is typed in the channel)? (was rev 1 question 2)
2. Drain deploy step: who sets `K3DM_HERMES_APPROVAL_DRAIN_URL` and provisions the Keychain item for the webhook's launchd environment, and is a `webhook-doctor` presence check enough as the gate? Without it every CARD command answers "approval is not configured". (was question 9)
3. Must the clicker be the requester, or may a second allowlisted admin approve? (was questions 10 and 12)
4. Should `cluster-up hostinger` (provisions the permanent cluster) and `cluster-refresh hostinger` be console-only too? This spec leaves them, `cluster-up` carded.
5. Should a forged `kill` (can stop a teardown mid-way) be carded?
6. NEW (operator, 2026-12-12): ACG teardown (`cluster-down aws|gcp|az`) is allowed directly from Slack in child 1 with an audit line. Does it also need the child-2 Approve card, or stay direct? The classification above carries it as CARD pending your answer.
7. Cloudflare KV list limits: is a 30 second poll within the free plan? To be proven from Cloudflare's documentation before any shorter interval.

---

## Child 3: slash commands (outline, not for dispatch)

Follows child 2 for two reasons: the design reuses the card and the drain, and Fable S9 reports an undocumented Slack `chat.command` method that may let a user token invoke slash commands (unverified: no network here, Slack's documentation we read does not say). Until child 3 lands, these slash paths run with NO card, only the signature check and the user-id role cap: `/cluster-up` (including `hostinger`), `/cluster-down aws|gcp|az`, `/cluster-resume`, `/argocd-upgrade ... infra confirm`, `/cleanup-stale-sandbox confirm`, `/k3dm <non-reader target> ... confirm`, `/cluster-refresh`, and the agent commands (`workers/slack-relay/index.js:436-451,596-611`). Design: for requests with `X-K3DM-Source-Command` starting with `/` and the CARD classification, `/api/v1/cluster`, `cluster-resume`, `argocd-upgrade`, `cleanup-stale-sandbox` (confirm) and `/api/v1/make` (non-reader targets) post the same card and return 202 `{"status":"approval-pending"}`; the drain runs the equivalent thread command through `approved=True`; direct bearer callers are unchanged. Child 3 also owns: forwarding the slash `trigger_id` as `source_id` and the channel id that the refresh and Argo CD payloads omit (Astra 7); reconciling `apply` (the Worker treats it as confirm, `index.js:524-537`; Events refuses it, `bin/k3dm-webhook:1215-1224`); audit lines for slash allow, deny and request; the Worker acknowledgement text change.

## Child 4: agent commands (proposal only)

`ask`, `claude`, `codex`, `gemini` are reader level but run an agent on the hub with a read-only kubeconfig (`scripts/lib/webhook/agent.py:1030-1062`). Fix mode (`_fix_mode_enabled`, `agent.py:599-607`) checks role; filing mode (`agent.py:958-959,1018-1041`) checks only the question text, so capping the role at reader does not disable filing (Astra 8). A proposal needs separate explicit authorization for filing and for fixing, each with positive and negative controls over Events and slash requests; reconcile the prompt that says `make fix-*` targets fail (`agent.py:972-973`) with the fix-mode claim; pin `K3DM_ASK_OS_SANDBOX` not `0` on the hub (the OS sandbox is what stops `make down ... fix-list` today, `bin/k3dm-ask-bash:80-83,429-456`). Decision for the operator later; not part of children 1 to 3.

---

## Review findings folded in (rev 1 -> rev 2)

"Applied" names where; "rejected" gives the reason.

**Fable**

| Id | Result |
|----|--------|
| B1 | Applied: "Safety of the tests themselves"; guard canary per file; Rules and Definition of Done. |
| B2 | Applied: `/down hostinger` and `/cluster-down hostinger` forms (T9, T11), bare `down` pinned as ignored (T12), exact texts, corrected N1 (T14 to T16 red on text only). |
| B3 | Applied: hub console command `make down CLUSTER_PROVIDER=k3d`, exact order usage, console, unavailable; Worker set defined. |
| B4 | Applied: audit split per child; thread-local instead of a handler signature change (broadcast test pins it); Rule H before the allow-audit; `already-decided` redefined; `policy.AUDIT_DIR` patched; fixed vocabulary. |
| B5 | Applied: shared `parse_command`, fail closed, differential U2. |
| B6 | Applied: aliases in U3, U6, T11, T17. |
| B7 | Applied: fresh `request_id`, own `admit`, U11. |
| B8 | Applied: drain-only `approved`, U12. |
| B9 | Applied: gate after role and validation, re-validate at execute, requester role on the card (U8, U9). |
| B10 | Kept as explicit child-2 open questions 1, 2, 3; doctor presence check added to Files. |
| S1 | Applied: exactly-one-token allowlist rule in `classify_down`. |
| S2 | Applied: `trust_vault_ca` ignored for down (T20, T22, T34). |
| S3 | Applied: scrub extended. |
| S4 | Applied: refusal before the `try`, status `refused`. |
| S5 | Applied: lock and save before execute (U23 to U25). |
| S6 | Applied: untruncated escaped ASCII renderer, short confirm text, round-trip test; the backtick rule is a refusal rather than an escape (the command shown must equal the command run). |
| S7 | Applied: 30 seconds default; proof owed (open question 7). |
| S8 | Applied: residual risk, admin Deny frees a slot, refused admissions audited. |
| S9 | Applied: Child 3 outline records it and lists today's uncarded paths. |
| S10 | Applied: intents reworded per child; gcp and az now allowed by the operator's 2026-12-12 decision, so M2 says each tears down its own provider (the pin is the fix). |
| S11 | Applied: own `decide`; every mutant lists its complete red set. |
| S12 | Applied: tombstones, `expired-click`. |
| NIT line drift | Applied: current line numbers. |
| NIT header status | Applied: "draft rev 2"; Approval line has all quotes. |
| NIT Worker drops thread_broadcast | Applied: T57 characterization. |
| NIT cluster-up trust default | Applied: T18. |
| NIT fix-mode prompt conflict | Applied: Child 4 text. |

**Astra**

| Id | Result |
|----|--------|
| 1 | Applied: guard fixture; `_posix_spawn_job` named. |
| 2 | Applied: exact validated action and provider pair in `_run_cluster` (T31), scrub extended (T33). |
| 3 | Applied: single validation order in the API row, one terminal audit line, 403 for cloud-runner (T21), trust flag ignored. |
| 4 | Applied: own `decide` with clicker, explicit decision, reasons (U29, U30). |
| 5 | Applied for the webhook (lock, save before execute, final expiry check, restart tests). Rejected for the Worker's KV race: Workers KV has no atomic compare-and-set; accepted because the webhook is the single consumer and execution is at-most-once. |
| 6 | Applied: same as Fable B9. |
| 7 | Applied: audit ownership per child; unallowlisted line (T43); Worker refused-click and refusal log lines; fixed vocabularies; Worker identity retention documented. Refresh and Argo CD channel identity and `trigger_id` assigned to child 3. |
| 8 | Recorded in Child 4 (proposal); out of scope for children 1 to 3. |
| SHOULD alias coverage | Applied (T11, T12). |
| SHOULD mixed providers | Applied: exactly-one-token rule rejects two providers (T2, T13). |
| SHOULD slash cleanup `apply` | Deferred to child 3 by name. |
| SHOULD approval display | Applied (renderer, U10, U32). |
| SHOULD agent-independent `kill` | Kept RUN; open question 5; intents no longer claim every destructive command. |
| SHOULD audit permissions | Applied: narrow, and on failure still write and log once (T47). |
| SHOULD hub wording | Applied: hub text is the hub-only command and says so (T3). |
| Acceptance N1 to N9 | Applied: red lists corrected; text-only reds marked; N9 mutant M1-m removes both open mode and chmod and T47 starts from wide pre-existing modes. |
| Acceptance E1 to E4 | Applied: intents claim only what each child delivers; E2 of child 1 needs a read-only DRY_RUN proof first. |
| Mutant lists | Applied: recomputed; M-a removal now includes audit tests. |

## Operator answers to the child 2 questions (2026-12-12) and Claude's recommendations

Operator words, verbatim: "1. 5 mins 2. what's different drain URL and keychain item? pro vs cron? 3. who ask for it,
most of the time probably. however can this come from cloud-reqest? 4. if we only allow cluster-down hostiger from
laptop console tthen is there a chance we need to run cluster-up from slack? does cluster-fresh can damnage hostiger?
5. ... if kill is all coming from slack then probably no need. however, this can also be determined by the role. lower
level need high level approval if that is the case. the question is, we want security but not over complicate process
6. same as 5. if that all comes from slack then extra apprval seems to be overkilled 7. maybe we can research this
first then make the final call".

1. Card lifetime: 5 minutes (fits `cloud_approval.MIN_LIFETIME = 300`). Decided.
2. Drain URL = the Worker endpoint the webhook polls for clicks; Keychain item = the bearer secret for it. Recommendation:
   reuse the existing pair Hermes and the cloud bridge use (`/hermes/approvals`, Keychain `APPROVAL_DRAIN_SERVICE`);
   no new credential. Pending operator OK.
3. Clicker: the requester or any allowlisted admin. Cloud requests keep their own existing Approve cards (aws
   `cluster-up/down` only, `scripts/lib/webhook/policy.py:35`); out of scope here. Decided.
4. `cluster-refresh hostinger` rebuilds the local kubeconfig and the hub ArgoCD registration only
   (`scripts/lib/providers/k3s-hostinger.sh:1209`ff): stays on Slack. `cluster-up hostinger` reruns `k3sup install` on the
   live box (`:1066`ff; can restart k3s or change its version) and is only needed after a console-only teardown:
   recommendation console-only (Rule H). Pending operator OK.
5. `kill` stops only the job in the same Slack thread (`bin/k3dm-webhook:1052`ff) and already needs role operator
   (`scripts/lib/webhook/policy.py:79`): no card; audit line per kill. Decided.
6. ACG teardown (and ACG up/resume): no card, audit line only. Child 2's card narrows to actions on durable systems:
   `argocd-upgrade`, `cleanup-stale-sandbox confirm`, admin-level `k3dm` targets. Decided for ACG; the narrowed card
   list is pending operator OK.
7. Cloudflare Workers KV (https://developers.cloudflare.com/kv/platform/pricing/, limits/, read 2026-12-12): Free plan
   "List requests | 1,000 / day", separate from reads; exceeding fails "with an error" until 00:00 UTC; Paid 1 million/month.
   Existing pollers poll only while a card is pending (`bin/k3dm-cloud-bridge:745`, `bin/k3dm-dispatch-recover:217`).
   Recommendation: same pattern, every 30 s only while a card is pending (about 10 lists per 5-minute card). Owed:
   operator confirms whether the Cloudflare account is Free or Paid; design for Free either way.

**Operator decisions (2026-12-12, verbatim: "those three go with your recommendation. my cloudflare account is the free one"):**
- 2 decided: the webhook reuses the existing drain URL and Keychain item (`APPROVAL_DRAIN_SERVICE`); no new credential.
- 4 decided: `cluster-up hostinger` becomes console-only (Rule H extends to it); `cluster-refresh hostinger` stays on Slack.
- 6 decided: the Approve card covers only `argocd-upgrade`, `cleanup-stale-sandbox confirm` and admin-level `k3dm`
  targets; ACG `cluster-up/down/resume` and `kill` run without a card, each with one audit line.
- 7 decided: the Cloudflare account is on the **Free** plan (1,000 KV list calls/day shared by every poller); the
  webhook polls only while one of its cards is pending, every 30 s. Child 2 adds a test that no poll happens when nothing
  is pending.
- Child 1 gains `cluster-up hostinger` refusal (console text: `make up CLUSTER_PROVIDER=k3s-hostinger` from the laptop).
  All child 2 questions are now answered; rev 3 folds these and Neon's review.

