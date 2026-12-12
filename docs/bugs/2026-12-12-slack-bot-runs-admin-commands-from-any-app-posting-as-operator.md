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

## Fix spec (rev 1)

**Status of this spec:** draft, not dispatched
**Intent approval words:** pending
**Intent approved:** pending
**Approval:** operator, 2026-12-12, verbatim: "cluster_down hostiger or hub should be execute from console (my labtop) never from slack". This is a hard rule (layer 2): tearing down Hostinger or the hub is refused on every Slack path, with or without an Approve click. The Approve card never offers it.
**Branch:** `k3d-manager-v1.50.0`
**Risk:** high (security track; changes what a Slack message can do, the Worker, and the webhook drain)
**Implementer:** Luna, one child at a time; children 2 and 3 depend on child 1
**Verifier:** Claude offline; live evidence by the operator after a promote, and for the Worker after the merge to `main`

### Split

| Child | Scope | Ships |
|-------|-------|-------|
| 1 | Hard rule: console-only teardown of Hostinger and the hub, on every Slack path; pin the ACG `make down` to an ACG provider; fix the wording | first, alone |
| 2 | Approve/Deny card for destructive admin commands that arrive as Slack messages (Events path); Worker accepts the new card prefix; webhook drains the click | after 1 |
| 3 | The same gate for slash commands (relay `/api/v1/*` routes) | after 2; outline only here, full spec after 2 lands |
| 4 (proposal) | Agent commands (`claude`, `codex`, `gemini`, `ask`) fix-mode and filing cap | proposal, see "Agent commands" |

### Before You Start

1. Read this bug doc, `docs/process/rules.md` (Acceptance block, Test controls, Contract readers, security first), and the existing flow you are reusing: `scripts/lib/webhook/cloud_approval.py` (state, card, `decide`), `scripts/lib/hermes/approvals.py` (`interactive_blocks`, `fetch_approvals`, `delete_approval`), `workers/slack-relay/index.js:202-320` (drain and interactivity), `bin/k3dm-cloud-bridge:697-840` (how the bridge drains and executes).
2. Facts established from the code at `8e1a0bfe` (read-only; nothing was posted or run):
   - Events path: `bin/k3dm-webhook:116-123` (`_slack_message_is_command_candidate`), `:2758` allowlist, `:2771` role, `:2780-2826` three call sites of `_run_thread_command_guarded` (thread reply to a known job, orphan thread reply, top-level). Every call ends in `_handle_thread_command` (`:908`), which is only called from those sites and tests.
   - The Worker forwards Events messages and filters only `bot_id` or any `subtype`: `workers/slack-relay/index.js:391`. It does not parse commands. So the Worker adds no authorship check; the fix does not rely on it.
   - Slash path: Worker `COMMAND_ROLES` (`index.js:10-25`) stamps role by command name, then `/api/v1/*` (`bin/k3dm-webhook:2664-2680`) caps it by the Slack user id (`_effective_make_role`, `:2864`). The only authorship evidence is Slack's own signature on the slash invocation (`verifySlack`). Whether an app posting with a user token can trigger a slash command is not stated in Slack's documentation we read; this spec does not assume either way (Open question 3).
   - `cluster-down` today: Events `:1189-1213`, API `:2997-3000` (accepts `hostinger`), Worker `index.js:7,72-82` (`ALL_PROVIDERS`), lifecycle `scripts/lib/webhook/lifecycle.py:380-383`. `_run_cluster` maps the provider but the ACG branch ignores it: it runs `make down KEEP_LOCAL=1` with the webhook's own environment, and `Makefile:31` is `CLUSTER_PROVIDER ?= k3s-aws`, which an inherited `CLUSTER_PROVIDER` overrides. So `cluster-down gcp` and `cluster-down az` run the default provider, and a webhook started with `CLUSTER_PROVIDER` set to anything else would tear that one down (reachable today only if that variable is set in the webhook's environment; not checked, see Open question 5). `_spawn_env = dict(os.environ)` at `lifecycle.py:385`. `DELETE_HUB`, `DISCARD_HUB_DATA` and `CLEANUP_STALE` in the inherited environment also change `make down` (`Makefile:300-303`); `DELETE_HUB=1` with `KEEP_LOCAL=1` on the command line is a Makefile error (`:293-295`), `DISCARD_HUB_DATA=1` is not.
   - Do not run `make -n down` or `make down` anywhere in the tests: `-n` still runs the teardown recipe (hub memory rule). Tests assert argv and environment only.
3. Every test stubs Slack payloads in the shape the repo already uses: Events requests from `scripts/tests/bin/test_webhook_thread_broadcast.py:51-69` (`_slack_request`, `_ImmediateThread`, the `monkeypatch` of `_verify_slack_signature`, `_slack_user_is_allowlisted`, `_slack_user_role`, `_handle_thread_command`), thread commands from `scripts/tests/bin/test_webhook_thread_dispatch.py:45-80` (`dispatch_env`), interactivity from `workers/slack-relay/test/relay.test.mjs:63-66` (`interactivityBody`, `signed`, `fakeKv`), drain from `relay.test.mjs:93-104`. No live Slack, no Keychain, no network. Slack ids in tests are `UADMIN1`, `UOTHER`, channels `C1`.

### Rule H: console-only teardown (child 1)

Tearing down Hostinger or the hub never runs from Slack. Allowlist, not denylist: from Slack, `cluster-down` accepts exactly `aws`, `gcp`, `az` (the Worker also maps `azure` to `az`). Any other value, including `hostinger`, `hub`, `k3s-hostinger`, `k3d`, `k3s-oci`, and `hostinger` hidden among other tokens, gets a fixed refusal that names the console command and runs nothing.

New pure module `scripts/lib/webhook/console_only.py`:

- `ACG_TEARDOWN_PROVIDERS = ("aws", "gcp", "az")`
- `CONSOLE_COMMANDS = {"hostinger": "make down CLUSTER_PROVIDER=k3s-hostinger", "hub": "<see Open question 1>"}`
- `refusal_text(token) -> str`: for example "`cluster-down hostinger` is not available from Slack. Run `make down CLUSTER_PROVIDER=k3s-hostinger` on the operator's laptop console." Built from the table only; never echoes the caller's text (a made-up token such as `<made-up>` is never reflected).
- `teardown_refusal(action, provider) -> str | None`: returns the refusal text when `action == "down"` and `provider` is not in `ACG_TEARDOWN_PROVIDERS` (fail closed on empty, `None`, mixed case is lowercased first); otherwise `None`.
- `acg_down_command(provider) -> list[str]`: returns `["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER={k3s-name}"]` for `aws`, `gcp`, `az`, raises `ValueError` otherwise.
- `ACG_DOWN_ENV_SCRUB = ("CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM")`.

#### Old and new behaviour, by path

| Path | Old | New |
|------|-----|-----|
| Events text `cluster-down hostinger`, `down hostinger`, thread reply or top-level, anchor or known job (`bin/k3dm-webhook:1189-1213`) | `_down_provider` in `_PROVIDER_TOKENS` incl. `hostinger`: queues `_run_cluster(..., "down", "hostinger")`; reply says "lab sandbox only" | `_handle_thread_command` calls `teardown_refusal("down", token)` before any queueing; posts the refusal; creates no job directory, starts no thread. Token scan: the first token that is a known provider-like word (`hostinger`, `hub`, `k3s-hostinger`, `k3d`, `k3s-oci`) wins, even if an ACG token is also present (`cluster-down aws hostinger` is refused, not run as aws) |
| Events `cluster-down` with no provider | "Name the cluster: `cluster-down <aws\|gcp\|az\|hostinger>`" | same behaviour, usage text lists `<aws\|gcp\|az>` and adds "Hostinger and the hub are torn down from the console only" |
| Events `cluster-down aws\|gcp\|az` queued notice (`:1213`) | `... (aws) - lab sandbox only - queued` | `... (aws) - ACG lab sandbox - Hostinger and the hub are not affected - queued` (names the provider actually torn down) |
| Events `cluster-up hostinger` notice (`:1256`) | "lab sandbox only" for every provider, including hostinger | per provider: hostinger says "the permanent Hostinger app cluster"; others "ACG lab sandbox (<provider>)". Behaviour of `cluster-up` otherwise unchanged in child 1 (see classification) |
| API `POST /api/v1/cluster` `action=down` (`bin/k3dm-webhook:2997-3000`), reachable by the Worker and by every bearer token including `cloud-runner` | accepts `hostinger` | `action=down` with a provider outside the ACG set returns 400 with the refusal text, before any job directory; `action=up` unchanged; `trust_vault_ca` path unchanged |
| Worker `/cluster-down` (`index.js:7,72-82,168-180`) | `resolveProviderStrict` uses `ALL_PROVIDERS` incl. `hostinger`; reply "Tearing down the permanent Hostinger app cluster" | uses `VALID_PROVIDERS` (+ `azure` alias); `hostinger`, `hub` and everything else return the console refusal as an ephemeral reply and call no `relay()`; "no cluster named" and "unknown cluster" replies keep their current text for empty and unknown (non-provider) values; `CLUSTER_ARG_USAGE` for down no longer says hostinger can be torn down |
| `_run_cluster(..., "down", provider)` (`lifecycle.py:380-383`) | `k3s-hostinger` branch runs `make down CLUSTER_PROVIDER=k3s-hostinger`; ACG branch runs `make down KEEP_LOCAL=1` | the hostinger branch is deleted; at the top of the `try`, `teardown_refusal` non-None raises `RuntimeError` (job ends `failed`, nothing spawned); the ACG command is `acg_down_command(provider)`; `_spawn_env` for `down` removes `ACG_DOWN_ENV_SCRUB` keys before spawn (keeps `DRY_RUN`) |
| `/k3dm <target>` (`bin/k3dm-webhook:960-1026`, `scripts/lib/webhook/make_targets.py`) | allowlisted targets, argv `[target, KEY=value...]`; argument keys limited per target by `parse_make_request:86-88`; none of the 33 targets is `down`, `destroy`, a hub or Hostinger teardown, and no argument pattern can carry `CLUSTER_PROVIDER`, `KEEP_LOCAL`, `DELETE_HUB`, `DISCARD_HUB_DATA` | no code change; a test pins it: no `MAKE_TARGETS` key is `down`, `cluster-down`, `destroy_cluster` or contains `destroy`/`teardown`; no target's `required`/`optional` includes any teardown variable; `parse_make_request("down", {}, True)` and `("fix-status", {"NS": "x", "KEEP_LOCAL": "0"}, False)` both return an error. Open question 6: whether a listed make target itself calls `make down` internally was checked only for `e2e-sandbox` by name, not recipe by recipe |
| `cleanup-stale-sandbox` (`bin/k3dm-webhook:556-580`) | spawns `bin/cleanup-stale-sandbox --confirm\|--dry-run` with `CONFIRM`, `ACG_KUBE_CONTEXT`, `ARGOCD_APP_CLUSTER_NAME` scrubbed; the doc says it is local only (stops forwards, removes the stale `ubuntu-k3s` context) | no change in child 1; a test pins the spawned argv to exactly `[<repo>/bin/cleanup-stale-sandbox, "--confirm"]` and that it contains no provider argument. Card gating in child 2 |
| Cloud requests (`scripts/lib/webhook/cloud_actions.py:20-21`, `policy.py:35`) | `sandbox-down` fixed to `{"action": "down", "provider": "aws"}`; capability `cluster-down@aws` only | no change; a test pins that every `ACTION_ALLOWLIST` entry posting to `/api/v1/cluster` has provider `aws`, and `CLOUD_RUNNER_LIFECYCLE == {"cluster-up@aws", "cluster-down@aws"}` |
| `cluster-resume` | refuses providers outside `aws gcp az` (`:1167`, Worker `VALID_PROVIDERS`) | no change; named here as already console-safe: it never reaches Hostinger |
| `cluster-refresh hostinger` | `make refresh CLUSTER_PROVIDER=k3s-hostinger` (`lifecycle.py:594-625`): restores kubeconfig and the Argo CD registration; does not delete anything | no change; classified non-destructive (Open question 4) |
| `cluster-up hostinger` | `make up CLUSTER_PROVIDER=k3s-hostinger` = `deploy_cluster --confirm` (`Makefile:213`): provisions or re-converges the permanent cluster; not a teardown | no behaviour change in child 1 (operator did not ask for it); card-gated in child 2 like every `cluster-up`; Open question 4 asks whether it should also be console-only |

Pre-fix expectation for the ACG pin: with the webhook environment containing `CLUSTER_PROVIDER=<other provider>`, today's argv `["make", "down", "KEEP_LOCAL=1"]` plus the inherited environment resolves to that other provider. The new argv carries the provider explicitly and the scrub removes inherited overrides. `cluster-down gcp` and `cluster-down az` change from "runs the default provider" to "runs `k3s-gcp` / `k3s-az`" (Open question 5: confirm `bin/cluster-down` supports them, or keep gcp/az refused until it does).

### Child 2: Approve card for Events messages

Classification of the Events-path commands (`_THREAD_COMMANDS | _STANDALONE_CMDS`, `bin/k3dm-webhook:807-820`), decided from the handler code:

| Command (aliases) | Role floor (`policy.py:78-101`) | What it does | Class |
|-------------------|---------------------------------|--------------|-------|
| `cluster-down` (`down`) | admin | `make down KEEP_LOCAL=1` on ACG sandbox (after child 1: aws, gcp, az only) | CARD |
| `cluster-up` (`up`) incl. `--trust-vault-ca` | admin | `make up` for a provider (hostinger: `deploy_cluster --confirm`); `--trust-vault-ca` writes the macOS System Keychain trust | CARD (provider, dry-run and flag shown) |
| `cluster-resume` (`resume`) | admin | resumes an ACG provision from checkpoint; aws, gcp, az | CARD |
| `argocd-upgrade` | admin | patches the Argo CD chart version label on a cluster secret; `acg` and `infra` stages | CARD (all stages, with or without `confirm`) |
| `cleanup-stale-sandbox confirm` | admin | local ACG cleanup (launchd agents, plist, kube context) | CARD. `cleanup-stale-sandbox` or `preview`: RUN (read-only dry run). `apply`: RUN (fixed refusal text, runs nothing) |
| `k3dm <target>` | per target (`make_targets.py`) | allowlisted make target | CARD when the target's `min_role` is not `reader`, or the text has `confirm`; RUN for `help` and reader targets (14 read-only/test targets, 13 operator and 6 admin ones are carded). Card shows target and arguments |
| `cluster-refresh` (`refresh`) | operator | restores kubeconfig, tunnel, Argo registration | RUN (non-destructive; flagged in Open question 4) |
| `kill` | operator | kills one running job | RUN (a forged `kill` can interrupt a teardown mid-way: noted as a residual denial-of-service, Open question 7) |
| `status`, `logs`, `diagnosis`, `cluster-status`, `hostinger-status`, `cluster-diagnose`, `ask-docs` | reader | read-only | RUN |
| `ask`, `claude`, `codex`, `gemini` | reader | agent on the hub, see "Agent commands" | RUN in child 2; proposal below |
| `cluster-down hostinger`, `cluster-down hub` | any | torn down from console only | REFUSE (Rule H), never a card |

#### Mechanism (reuse, with exact differences)

1. `_handle_thread_command` gains `approved=False`. After the existing role check and before the `cmd ==` ladder: if `not approved` and `admin_gate.needs_card(command)` then post the card and return. `approved=True` is passed only by the drain (below). Rule H runs first, so a console-only teardown never reaches the card.
2. New `scripts/lib/webhook/admin_gate.py` (pure): `needs_card(command) -> bool` implementing the table above (uses `make_targets.MAKE_TARGETS`), and `canonical(command) -> dict` giving `cmd`, `provider`, `dry_run`, `target`, `args`, `text`. Commands whose text is longer than 300 characters are refused ("command too long to approve; shorten it"), so the card can never hide a tail.
3. New `scripts/lib/webhook/admin_approval.py` (pure, mirrors `cloud_approval.py`): `ADMIN_ACTION_ID_RE = ^a[0-9]+-[0-9a-f]{8}$`; fixed lifetime `ADMIN_LIFETIME = 600`; `MAX_PENDING = 3`; `MAX_CARDS_PER_HOUR = 10`; `admit(store, request_id, request, now, rand)` (id `a1-` plus 8 hex, nonce 16 hex, refusals "too many requests awaiting approval"); `card(pending)` builds the text and `hermes.approvals.interactive_blocks` blocks with the exact canonical action, provider, dry-run, channel, requester's Slack id, "Submitter not verified (a message can be posted by an app as this user)", expiry in UTC, and "press `/hermes-auth` in the channel first, then Approve"; it reuses `Store`, `Pending`, `Decision`, `decide`, `save`. `cloud_approval.load` gets an optional keyword `id_re=CLOUD_ACTION_ID_RE` (default unchanged) so the same loader validates `a` ids. `CLOUD_ACTION_ID_RE` itself must not change: the bridge calls `fetch_approvals(..., id_pattern=CLOUD_ACTION_ID_RE)` and deletes every id its `decide` drops (`bin/k3dm-cloud-bridge:745-751`), so widening it would make the bridge delete these approvals.
4. State file `<state dir>/admin-approvals.json`, mode 0600, same atomic save. The stored request holds `command` (original text), `job_id` (the anchor or job), `channel_id`, `thread_ts`, `requested_by`, `role`. Execution comes only from the stored request, never from the click payload (the click carries only `<action_id>|<nonce>`).
5. The Worker (`workers/slack-relay/index.js`): `HERMES_ACTION_ID_RE` becomes `/^[rdcsa][0-9]+-[0-9a-f]{8}$/`; `handleInteractivity` treats an `a` id like `c`/`s` (allowlisted approver via `APPROVER_ALLOWLIST`, `/hermes-auth` re-auth consumed, first decision wins via `approval:<id>`, stored with `decision`), with its own reply texts ("approved by <@id>, the webhook runs it within about 15 seconds", "denied", "not authorized to approve or deny admin commands"). No change to the Events filter at `:391`.
6. The webhook drains: a daemon thread started with the server, every 10 seconds, only if the store has pending entries (same gate as `due_for_drain`), using `fetch_approvals(drain_url, token, id_pattern=ADMIN_ACTION_ID_RE)` (drain URL from `K3DM_HERMES_APPROVAL_DRAIN_URL`, token from Keychain item `k3dm-hermes-approval-drain-token` through the existing `_keychain_secret`; a missing token or URL means no drain, and the card is not posted: the command gets "approval is not configured; nothing ran"). For each `execute` decision: delete the KV approval, then require `_slack_user_role(approved_by) == "admin"` (second check: the Worker allowlist is a separate list), re-run Rule H on the stored command, then call `_handle_thread_command(job_id, command, "admin", channel_id, user_id=approved_by, approved=True)` exactly once. `deny`, `expire` and `drop` post a short thread notice and run nothing. A corrupted store means no execution and a logged error (same stance as the bridge).
7. Not changed: allowlist check at `:2758`, `_slack_message_is_command_candidate`, role map, audit. Add an audit record (`_audit_remote_action`) for card posted, approved, denied, expired.

Slash commands (child 3 outline, not for dispatch yet): the code shows no check stronger than the Slack signature (`verifySlack`) plus the user-id role cap, so per the coordinator decision they get the same card. Design: for requests with `X-K3DM-Source-Command` starting with `/` and the CARD classification above, `/api/v1/cluster`, `cluster-resume`, `argocd-upgrade`, `cleanup-stale-sandbox` (confirm) and `/api/v1/make` (non-reader targets) post the same card and return 202 `{"status":"approval-pending"}`; the stored request is the equivalent thread command text and the drain runs it through `approved=True`. Direct bearer callers (no `/` source command) are unchanged. The Worker's acknowledgements ("Tearing down...") change to "approval card posted". Needs its own spec after child 2.

#### Residual risk (state in the release notes, do not solve here)

An agent with computer use on the operator's Mac (for example Claude Duet) can run `/hermes-auth` and click Approve in the real Slack client as the operator; the card and the re-auth step stop only agents that post messages through the API. Mitigation outside this spec: do not grant such agents a Slack window that is logged in as the operator. Also: a forged message can still spam cards (capped by `MAX_PENDING` 3 and 10 cards an hour), cause `kill`, and run reader commands.

### Agent commands (proposal, not decided)

From `scripts/lib/webhook/agent.py` and `policy.py:84-86`: `ask`, `claude`, `codex`, `gemini` are reader-level. They run an agent on the hub host (`claude -p` with the `Bash` tool, `agent.py:1030-1062`) with a read-only hub kubeconfig and a restricted bash wrapper, and answers go back to the channel; so a forged message can read hub state and repo contents and see them posted in the channel (information exposure inside the channel, redacted). Two escalations exist: fix mode (`_fix_mode_enabled`, `agent.py:599-607`) is unlocked by role `operator` or higher plus fix-sounding text, and `make fix-*` targets are write-capable; filing mode adds `Edit(docs/issues/**)` (`agent.py:1040`). A forged message from the operator's id carries role `admin`, so both unlock. Proposal (child 4): on the Events path, run agents at role `reader` unless a card is approved (fix and filing then need a card), leave plain questions ungated. Decision for the operator (Open question 8).

### Files

| File | Change | Child |
|------|--------|-------|
| `scripts/lib/webhook/console_only.py` | new, pure | 1 |
| `bin/k3dm-webhook` | Events `cluster-down`/`cluster-up` handling and wording (`:1189-1257`); API down check (`:2997-3000`); child 2: `approved` parameter, gate call, drain thread, store path | 1, 2 |
| `scripts/lib/webhook/lifecycle.py` | `_run_cluster` hostinger branch removed, refusal, `acg_down_command`, env scrub (`:380-390`) | 1 |
| `workers/slack-relay/index.js` | `/cluster-down` refusal and usage (`:7,72-82,168-180`); child 2: `HERMES_ACTION_ID_RE`, interactivity branch for `a` ids | 1, 2 |
| `scripts/lib/webhook/admin_gate.py` | new, pure | 2 |
| `scripts/lib/webhook/admin_approval.py` | new, pure | 2 |
| `scripts/lib/webhook/cloud_approval.py` | `load(path, id_re=CLOUD_ACTION_ID_RE)` only | 2 |
| `docs/howto/slack-slash-commands.md` | `/cluster-down` rows (`:134-139` manifest hint, `:354`), approval-card section | 1, 2 |
| `docs/howto/makefile.md` | the Slack admin commands paragraph (`:102-107`) | 1, 2 |
| `docs/architecture/cloudflare-slack-relay.md` | interactivity and card flow; `/api/v1/cluster` row (`:130`) | 2 |
| `scripts/tests/bin/test_webhook_console_only.py` | new, child 1 tests | 1 |
| `scripts/tests/bin/test_webhook_admin_gate.py` | new, child 2 tests | 2 |
| `scripts/tests/bin/test_admin_approval.py` | new, pure store tests | 2 |
| `workers/slack-relay/test/relay.test.mjs` | new Worker tests; existing `cluster-down` tests at `:262-267` and `:334-340` stay and must pass | 1, 2 |
| `scripts/tests/bin/webhook_lifecycle.py` | existing assertion at `:305` changes to the new argv; `:387` message text changes to the new argv | 1 |
| `scripts/tests/bin/test_webhook_thread_dispatch.py` | existing `test_successful_new_commands_ack_once_without_unknown` (`:88`, runs `argocd-upgrade` as admin and `k3dm test-all`), `test_mutating_cluster_thread_command_requires_provider_before_overlap` (`:101`), `test_thread_trust_vault_ca_remains_exempt_without_provider` (`:114`) call `_handle_thread_command` unapproved: child 2 passes `approved=True` in the ones that expect the job to start, and the first two keep their meaning | 2 |
| `scripts/tests/bin/test_webhook_thread_broadcast.py` | existing routing tests (`:72`, `:101`, `:126`) monkeypatch `_handle_thread_command`; unchanged, listed because they define the call signature | 2 |
| `scripts/tests/bin/test_webhook_make_lock_release.py` | existing `:82` calls `_handle_thread_command("job", "k3dm test-all", "admin", "C1")` (reader target, RUN class, unchanged) | 2 |
| `scripts/tests/plugins/slack_slash_commands.bats` | existing `:47-48` and `:69-71` assert the manifest hint and doc row `/cluster-down <aws\|gcp\|az\|hostinger>`; change to `<aws\|gcp\|az>`; `:74-80` (`cluster-refresh`) unchanged; bats under bash 5 and `/bin/bash` 3.2 | 1 |
| `scripts/tests/lib/webhook.bats` | existing `:449` asserts `_parse_cluster_args("cluster-down hostinger dry") == ("hostinger", True)`; the parser is unchanged so this stays green and proves the refusal is in the handler, not the parser | 1 |
| `scripts/tests/bin/test_cloud_approval.py` | existing store tests must stay green (default `id_re`) | 2 |
| `scripts/tests/bin/test_cloud_bridge.py` | existing drain tests must stay green; add nothing | 2 |
| `scripts/tests/bin/webhook_policy.py` | existing `:51` and `:270` pin `CLOUD_RUNNER_LIFECYCLE` and the `cluster-down` policy; must stay green | 1 |
| `memory-bank/activeContext.md` | status line | each |
| `memory-bank/progress.md` | status line | each |

One full path per backtick above; the doc and test paths listed are the complete set found by grep in "Contract readers".

### Tests (named; pytest unless marked)

Child 1, `scripts/tests/bin/test_webhook_console_only.py`:

1. `test_teardown_refusal_allows_only_acg_providers`: parametrised over `aws`, `gcp`, `az` (None) and `hostinger`, `hub`, `k3s-hostinger`, `k3d`, `k3s-oci`, `""`, `None`, `AWS` (text or None as expected; mixed case lowercased).
2. `test_refusal_text_names_console_command_and_never_echoes_input`: input `<made-up>` absent from the text; contains `make down CLUSTER_PROVIDER=k3s-hostinger` for hostinger.
3. `test_events_cluster_down_hostinger_top_level_is_refused`: top-level message `cluster-down hostinger` from an admin (stubbed as in `test_webhook_thread_broadcast.py:101`); no job directory except the anchor, no thread started for `_run_cluster`, refusal notice posted.
4. `test_events_cluster_down_hostinger_thread_reply_is_refused`: reply under a known job (as `:72`).
5. `test_events_down_alias_hostinger_is_refused`: `down hostinger`.
6. `test_events_cluster_down_hostinger_among_acg_tokens_is_refused`: `cluster-down aws hostinger` and `cluster-down hostinger aws dry-run` run nothing.
7. `test_events_cluster_down_hub_is_refused`: `cluster-down hub`, `cluster-down k3d`.
8. `test_api_cluster_down_hostinger_returns_400_without_job`: handler call with a stub body, as the `/api/v1/cluster` tests in `scripts/tests/bin/test_webhook_detached.py` do; asserts 400 and no new job directory; also with a `cloud-runner` role.
9. `test_api_cluster_up_hostinger_still_accepted` (positive control for 8: same request with `action=up`).
10. `test_run_cluster_down_hostinger_never_spawns`: `lifecycle._run_cluster(job, "down", "hostinger")` with `_spawn_job` stubbed (as `webhook_lifecycle.py:248`); asserts nothing spawned, job `failed`.
11. `test_acg_down_command_is_pinned_per_provider`: `acg_down_command("aws")` equals `["make","down","KEEP_LOCAL=1","CLUSTER_PROVIDER=k3s-aws"]`; gcp, az likewise; `hostinger` raises.
12. `test_run_cluster_down_scrubs_inherited_overrides`: monkeypatch environment with `CLUSTER_PROVIDER=k3s-hostinger`, `DELETE_HUB=1`, `DISCARD_HUB_DATA=1`, `CLEANUP_STALE=1`, `KEEP_LOCAL=0`; the spawned env has none of them; the spawned argv is the pinned one. Positive control: `DRY_RUN=1` survives for a dry run. Fixture first asserts the stub spawner is the one called.
13. `test_k3dm_passthrough_has_no_teardown_target`: no key in `MAKE_TARGETS` is `down`, `cluster-down`, or contains `destroy`/`teardown`; no `required`/`optional` entry is `CLUSTER_PROVIDER`, `KEEP_LOCAL`, `DELETE_HUB`, `DISCARD_HUB_DATA`, `CLEANUP_STALE`.
14. `test_k3dm_rejects_teardown_arguments_and_targets`: `parse_make_request("down", {}, True)` and `parse_make_request("fix-status", {"NS": "x", "KEEP_LOCAL": "0"}, False)` return errors; positive control: `parse_make_request("fix-status", {"NS": "x"}, False)` succeeds.
15. `test_thread_k3dm_down_never_starts_a_job`: `_handle_thread_command("job", "k3dm down", "admin", "C1")` starts nothing (reply names an unknown target).
16. `test_cleanup_stale_sandbox_spawns_only_its_local_script`: spawn stubbed; argv equals `[<repo>/bin/cleanup-stale-sandbox, "--confirm"]`; positive control: preview spawns `--dry-run`.
17. `test_cloud_actions_down_is_aws_only`: every `ACTION_ALLOWLIST` entry whose path is `/api/v1/cluster` has fixed provider `aws`; `CLOUD_RUNNER_LIFECYCLE == {"cluster-up@aws", "cluster-down@aws"}`.
18. `test_events_cluster_down_aws_still_queues` (positive control for 3 to 7): `cluster-down aws dry-run` queues one `_run_cluster` thread with `("down", "aws")`, notice names "ACG lab sandbox" and "Hostinger and the hub are not affected", and not "lab sandbox only".
19. `test_cluster_up_notice_names_the_provider`: hostinger says "permanent Hostinger app cluster", aws says "ACG lab sandbox (aws)".

Child 1, Worker (`workers/slack-relay/test/relay.test.mjs`, node test runner, same harness: `signed`, `loadWorker`):

20. `test('cluster-down hostinger and hub are refused with the console command and never relayed')`: `/cluster-down` with text `hostinger`, `hub`, `k3s-hostinger`; asserts reply contains `make down CLUSTER_PROVIDER=k3s-hostinger`, `worker.fetches.length === 0` (cases mirror `:334-340`).
21. `test('cluster-down aws still relays')` (positive control): `aws` and `azure` relay once with provider `az` for the alias, to `/api/v1/cluster`.
22. `test('cluster-up hostinger still relays')`: positive control that only down changed.
23. `test('events messages are forwarded by the worker, which does not decide authorship')`: a signed `event_callback` message with no `bot_id` and no subtype and text `cluster-down hostinger` is forwarded once to `/slack/events` (pins `index.js:391`: the gate lives in the webhook); a message with `bot_id` is not forwarded (existing behaviour, control).

Child 1 bats (`scripts/tests/plugins/slack_slash_commands.bats`, bash 5 and `/bin/bash` 3.2): 24. the doc manifest hint and the doc table row for `/cluster-down` say `<aws|gcp|az>` and name the console command; the `/cluster-up` and `/cluster-refresh` rows still say `hostinger`.

Child 2:

25. `test_admin_gate_classification_table`: parametrised over every row of the classification (including `k3dm help`, a reader target, an operator target, an admin target, `cleanup-stale-sandbox` bare, `preview`, `confirm`, `apply`, `cluster-up --trust-vault-ca`, `argocd-upgrade 9.9.9 acg`).
26. `test_admin_gate_refuses_overlong_command`: 301 characters is refused, no card, nothing runs.
27. `test_admin_approval_admit_and_limits`: id shape, nonce shape, lifetime exactly 600 seconds, 4th pending refused, 11th card in an hour refused.
28. `test_admin_approval_card_shows_exact_action_and_provider`: card text contains the canonical command, provider, dry-run flag, requester id, expiry; buttons carry `<id>|<nonce>`; a command containing backticks and angle brackets is rendered inert.
29. `test_admin_approval_decide_single_use_and_expiry`: execute once, second click dropped; expired is not executed; deny beats approve in one batch; wrong nonce dropped.
30. `test_admin_approval_load_rejects_bad_ids_and_accepts_a_ids`, and `test_cloud_approval_load_default_still_rejects_a_ids` (pins that `CLOUD_ACTION_ID_RE` is unchanged).
31. `test_events_cluster_down_aws_posts_card_and_does_not_run`: top-level `cluster-down aws dry-run`; one card posted in the thread via the stubbed `_post_slack_bot(..., blocks=...)`; no `_run_cluster` thread; a pending record exists.
32. `test_events_thread_reply_destructive_command_posts_card`: reply under a known job, parametrised over `cluster-up aws`, `cluster-resume aws`, `argocd-upgrade 9.9.9 acg`, `cleanup-stale-sandbox confirm`, `k3dm sync-apps`, `k3dm e2e-sandbox-provision confirm`: card, no job.
33. `test_events_orphan_thread_destructive_command_posts_card`: orphan thread path (as `test_webhook_thread_broadcast.py:101`).
34. `test_approve_click_runs_command_exactly_once` (paired positive control for 31 to 33): drain stub returns `{action_id, nonce, approved_by: UADMIN1, decision: approve}`; the handler runs once with `approved=True`, the `_run_cluster` thread is queued once; a second drain with the same item runs nothing.
35. `test_click_by_non_admin_runs_nothing`: `approved_by` mapped to `operator` and an unmapped id: nothing runs, notice posted.
36. `test_deny_and_expiry_run_nothing`: deny; time past 600 seconds.
37. `test_click_with_wrong_nonce_runs_nothing`.
38. `test_card_not_posted_when_approval_not_configured`: no drain URL or token: refusal "approval is not configured; nothing ran"; nothing runs. Control: configured case posts the card.
39. `test_approved_run_executes_stored_text_not_click_payload`: click payload carries a different `command` field; the stored text runs.
40. `test_console_only_wins_over_card`: `cluster-down hostinger` posts no card; and a stored-then-approved record whose command was edited on disk to `cluster-down hostinger` is refused at execute (Rule H re-run).
41. `test_reader_commands_still_run_without_card`: `status`, `logs`, `cluster-status`, `ask-docs`, `cluster-refresh hostinger`, `k3dm help`, `k3dm test`.
42. `test_forged_message_shape_without_bot_id_posts_card`: events payload of the shape used by the repo (no `bot_id`, no `app_id`, no `client_msg_id`) and a payload with `client_msg_id` present: both post a card (shows the gate does not depend on those fields).
43. `test('interactivity accepts an a-prefixed approval and stores it with its decision')`, `test('a-prefixed click needs allowlist and /hermes-auth like cloud cards')`, `test('second click on an a-prefixed id is not recorded')`, `test('drain lists a-prefixed approvals untouched')` (Worker).
44. `test_bridge_does_not_consume_admin_approvals`: `fetch_approvals(..., id_pattern=CLOUD_ACTION_ID_RE)` over a list that includes an `a1-12345678` item returns none of them.

### Acceptance

```yaml
must:
  - id: M1
    text: "cluster-down for Hostinger or the hub never runs from Slack, by any path (Events top-level, thread reply, orphan reply, alias, mixed tokens, slash command via the Worker, /api/v1/cluster, _run_cluster), with or without an Approve click; the refusal names the console command."
  - id: M2
    text: "ACG cluster-down aws, gcp and az still works: through the Approve card in child 2, directly in child 1."
  - id: M3
    text: "The ACG make down command carries an explicit ACG CLUSTER_PROVIDER and KEEP_LOCAL=1, and the inherited CLUSTER_PROVIDER, DELETE_HUB, DISCARD_HUB_DATA, CLEANUP_STALE and KEEP_LOCAL values cannot change it."
  - id: M4
    text: "After child 2, a Slack message (top-level or thread reply, with or without bot_id, app_id or client_msg_id) that names a CARD-class command posts an Approve/Deny card and runs nothing; only an Approve click by an allowlisted admin runs it, once, from the stored command, before the card expires (600 seconds)."
  - id: M5
    text: "The card shows the exact command text, provider, dry-run flag and requester; a command too long to show in full is refused."
  - id: M6
    text: "Cloud-bridge approvals are unaffected: the bridge neither drains nor deletes admin approvals."
  - id: M7
    text: "Reader commands still run with no card."
must_not:
  - id: N1
    text: "A Slack message must not start a job for cluster-down with a Hostinger or hub provider."
    red_on_pre_fix: "tests 3, 4, 5, 6, 7 fail on pre-fix code (hostinger is in _PROVIDER_TOKENS, bin/k3dm-webhook:627, and :1190-1203 queues it)."
  - id: N2
    text: "POST /api/v1/cluster must not accept action=down with a non-ACG provider."
    red_on_pre_fix: "test 8 fails (pre-fix :2999 accepts hostinger)."
  - id: N3
    text: "_run_cluster must not spawn make down for k3s-hostinger."
    red_on_pre_fix: "test 10 fails (pre-fix lifecycle.py:380-381 spawns it)."
  - id: N4
    text: "The ACG make down must not inherit its target provider or hub-deletion flags from the webhook environment."
    red_on_pre_fix: "tests 11 and 12 fail (pre-fix argv is [make, down, KEEP_LOCAL=1] and the environment is copied whole, lifecycle.py:385)."
  - id: N5
    text: "The Worker must not relay /cluster-down for hostinger or hub."
    red_on_pre_fix: "test 20 fails (pre-fix ALL_PROVIDERS includes hostinger, index.js:7,168-170)."
  - id: N6
    text: "After child 2, a message must not run a CARD-class command."
    red_on_pre_fix: "tests 31, 32, 33 fail (pre-fix runs the command at once)."
  - id: N7
    text: "A click by a non-admin, a wrong nonce, a second click, an expired card or a deny must not run anything."
    red_on_pre_fix: "tests 35, 36, 37 and the second-drain half of 34 have no pre-fix code (the modules do not exist); each is red against mutants M-b to M-e below."
  - id: N8
    text: "CLOUD_ACTION_ID_RE must not match an admin id."
    red_on_pre_fix: "test 30 and 44 are green pre-fix by construction; red against mutant M-f."
mutants:
  - id: M-a
    before: "_PROVIDER_TOKENS = {\"aws\", \"gcp\", \"az\", \"hostinger\"}   # bin/k3dm-webhook:627; handler checks teardown_refusal first"
    after: "teardown_refusal call removed from the cluster-down branch (hostinger queued again)"
    red: [3, 4, 5, 6, 7]
  - id: M-a2
    before: "if provider not in ACG_TEARDOWN_PROVIDERS: return refusal"
    after: "if provider == \"hostinger\": return refusal   (denylist)"
    red: [1, 7]
  - id: M-b
    before: "require _slack_user_role(approved_by) == \"admin\" in the drain"
    after: "check removed"
    red: [35]
  - id: M-c
    before: "pop the pending record on execute"
    after: "record kept after execute"
    red: [29, 34]
  - id: M-d
    before: "if now >= record.expires_at: expire"
    after: "expiry check removed"
    red: [29, 36]
  - id: M-e
    before: "nonce compared with the stored nonce"
    after: "nonce comparison removed"
    red: [29, 37]
  - id: M-f
    before: "CLOUD_ACTION_ID_RE = re.compile(r\"^c[0-9]+-[0-9a-f]{8}$\")"
    after: "CLOUD_ACTION_ID_RE = re.compile(r\"^[ca][0-9]+-[0-9a-f]{8}$\")"
    red: [30, 44]
  - id: M-g
    before: "the ACG argv includes CLUSTER_PROVIDER=<k3s name>"
    after: "argv is [make, down, KEEP_LOCAL=1]"
    red: [11, 12]
  - id: M-h
    before: "_spawn_env scrub of ACG_DOWN_ENV_SCRUB for action down"
    after: "scrub removed"
    red: [12]
  - id: M-i
    before: "execute runs the stored command text"
    after: "execute runs a command field read from the click payload"
    red: [39]
  - id: M-j
    before: "needs_card returns True for the CARD rows"
    after: "needs_card always returns False"
    red: [25, 31, 32, 33]
evidence:
  - id: E1
    proves: "Rule H on every Slack path, offline (tests 1 to 24, mutants M-a, M-a2, M-g, M-h red)."
    kind: offline
    intent: "You asked that Hostinger and the hub are never torn down from Slack; this proves every Slack route refuses them and tells you the console command, and that the lab sandbox teardown cannot be pointed at them by the webhook's environment."
  - id: E2
    proves: "The card gate and its single-use, admin-only, expiring click, offline (tests 25 to 44, mutants M-b to M-f, M-i, M-j red), each 'no longer runs' test paired with the Approve-click control (34)."
    kind: offline
    intent: "You asked that an app posting as you cannot run admin commands; this proves a message only asks, and only your click as an allowlisted admin runs it, once."
  - id: E3
    proves: "Child 1 live: after the promote (and the Worker deploy, which happens on the push to main and not before the merge), the operator types or has a message posted: cluster-down hostinger gets the console refusal in Slack and no job appears in the job directory listing."
    kind: live
    intent: "Confirms on the real hub and real Slack that the Hostinger teardown is gone, without touching Hostinger."
  - id: E4
    proves: "Child 2 live: the operator sends cluster-down aws dry-run, sees the card, presses /hermes-auth then Approve on one real card, and the dry-run job runs once; a second click does nothing; a card left alone expires."
    kind: live
    intent: "Confirms the card, the re-auth step, the Worker and the webhook drain work together on the real system with no real teardown."
interface:
  - "Events: POST /slack/events handled by _Handler.do_POST, then _handle_thread_command(job_id, command, role, channel_id, user_id=, approved=)"
  - "API: POST /api/v1/cluster body {action, provider}"
  - "Worker: POST /slack/commands (/cluster-down), POST /slack/interactivity, GET and DELETE /hermes/approvals"
  - "scripts/lib/webhook/console_only.py: teardown_refusal(action, provider), acg_down_command(provider)"
  - "scripts/lib/webhook/admin_gate.py: needs_card(command), canonical(command)"
  - "scripts/lib/webhook/admin_approval.py: admit, card, decide, load, save"
  - "lifecycle._run_cluster(job_id, action, provider, dry_run)"
```

### Contract readers

Found by grep at `8e1a0bfe`; each says what changes.

Callers and readers of the changed handlers:
- `bin/k3dm-webhook:2787`, `:2804`, `:2822` (`_run_thread_command_guarded` call sites) and `:1354` (the guarded wrapper): pass `approved` through; child 2.
- `_handle_thread_command`: tests `scripts/tests/bin/test_webhook_thread_dispatch.py:91,108,116`, `scripts/tests/bin/test_webhook_make_lock_release.py:82`, monkeypatched in `scripts/tests/bin/test_webhook_thread_broadcast.py:81,110,135`. No other caller in `bin/` or `scripts/` (grep).
- `_PROVIDER_TOKENS` (`bin/k3dm-webhook:627,638,1191`) and `_parse_cluster_args` (`:630`, `:1190`, `:1231`, test `scripts/tests/lib/webhook.bats:449-451`): parser unchanged; the refusal is added in the handler.
- `_run_cluster` callers: `bin/k3dm-webhook:1203`, `:1252`, and the tests in `scripts/tests/bin/webhook_lifecycle.py` (`:48,235,248,271,296,318,346,363,383,401,445,510`); `:305` and `:387` change (argv); the API route `bin/k3dm-webhook:3030ff` (`/api/v1/cluster` handler).
- `lifecycle._lost_notice` suggestion table (`bin/k3dm-webhook:1895-1905`; test `scripts/tests/bin/test_webhook_detached.py:222-232`): suggests `cluster-down <provider>` for a lost down job; with Hostinger refused it can no longer be a Hostinger down, so unchanged; named so a reviewer sees it was checked.
- `/api/v1/cluster` writers (bearer callers that post `action=down`): the Worker (`workers/slack-relay/index.js:174-176`), the cloud bridge via `scripts/lib/webhook/cloud_actions.py:20-21` (`sandbox-down`, provider `aws`; writer; unchanged), and direct token holders (operator `curl`, any docs showing `provider: hostinger` for down: none found in `docs/howto/` or `docs/architecture/`; grep `cluster-down` over `docs/` outside bugs, plans, reviews, issues). A caller found later that posts down with hostinger is a spec defect.
- Policy: `scripts/lib/webhook/policy.py:35` (`CLOUD_RUNNER_LIFECYCLE`), `:78-101` (`_THREAD_COMMAND_MIN_ROLE`), `:168-169`: unchanged; the gate is separate from role.
- Docs that describe Slack cluster commands: `docs/howto/slack-slash-commands.md:3,73,79,134-139,354`, `docs/howto/makefile.md:102-107`, `docs/architecture/cloudflare-slack-relay.md:81,130,224`, `docs/howto/cloud-session-requests.md:435-444` (cloud-runner capabilities; unchanged), `docs/architecture/cloud-bridge.md:34,106-110` (unchanged; add one row for the admin-approval store), `docs/api/functions.md` (no Slack row; unchanged). Doc test readers: `scripts/tests/plugins/slack_slash_commands.bats:25-31,44-60,64-80,109-130,146-151`.

Approval contract (child 2):
- Worker `HERMES_ACTION_ID_RE` (`workers/slack-relay/index.js:4`) and `handleInteractivity` (`:253-310`): changes (adds `a`); tests `workers/slack-relay/test/relay.test.mjs:63-66,93-104,106ff`.
- Readers of the KV drain (`GET /hermes/approvals`, `DELETE /hermes/approvals/<id>`): `bin/k3dm-hermes:326-335` (default `ACTION_ID_RE`, `r` ids; ignores `a` ids), `bin/k3dm-dispatch-recover:217-267` (`DISPATCH_ACTION_ID_RE`; ignores `a` ids), `bin/k3dm-cloud-bridge:745-751` (`CLOUD_ACTION_ID_RE`; ignores `a` ids, must not delete them). All use `fetch_approvals`/`delete_approval` in `scripts/lib/hermes/approvals.py`, which filter by pattern: unchanged. Tests `scripts/tests/hermes/`, `scripts/tests/bin/test_cloud_bridge.py`.
- Writers of approvals: the Worker only (interactivity). New reader: the webhook drain thread. Keychain item `k3dm-hermes-approval-drain-token` (read by presence in tests; the value is never printed) and env `K3DM_HERMES_APPROVAL_DRAIN_URL` gain a new reader (the webhook process, launchd environment; Open question 9).
- `cloud_approval.load` readers: `bin/k3dm-cloud-bridge:34,697`, `scripts/tests/bin/test_cloud_approval.py`: default argument unchanged.
- Worker Events filter `workers/slack-relay/index.js:391`: unchanged by design; pinned by test 23. The Worker deploys on push to `main` only (`.github/workflows/deploy-worker.yml`, `paths: workers/slack-relay/**`), so the Worker half of E3 and E4 waits for the release merge; webhook-side refusals are live after `make hub-deploy` (operator) promotes the branch.
- Slack app configuration: the interactivity URL is already configured for the cloud and Hermes cards; no new Slack scope. Block Kit buttons use the existing `hermes_approve` and `hermes_deny` action ids.

### Rules

- Write each child's tests first and show them red on the pre-fix code (the must_not list above), then implement.
- `set -euo pipefail` on any new bash; LF only; no inline comments in shell blocks; Python modules are pure and modular (no network, no Keychain in `console_only.py`, `admin_gate.py`, `admin_approval.py`).
- Stubs of Slack payloads are copied from the shapes in the cited tests. Test fixtures first assert their target (fake `JOB_DIR` under `tmp_path`, stub spawner, scratch state dir), per the Test controls rule.
- Never run `make down`, `make -n down`, or anything that reaches a live system in a test.
- bats under bash 5 and `/bin/bash` 3.2 for the doc tests; `make lint-python` before landing Python.
- No literal invisible characters, no unicode escape sequences, no token-shaped or realistic credential strings anywhere (use `<made-up>`); no live hostnames, IPs or Slack ids in the repo (public).

### What NOT to do

- Do not rely on `client_msg_id`, `app_id` or `bot_id` for authorship anywhere in the new code.
- Do not widen `CLOUD_ACTION_ID_RE` or share the bridge's state file or id prefix.
- Do not add Hostinger or hub teardown behind an Approve card, a flag or a role: refusal only.
- Do not change non-destructive commands (`cluster-refresh`, `cluster-status`, reader targets) without a reason in this spec.
- Do not touch the Worker's Events filter at `index.js:391`, the role map, or `_THREAD_COMMAND_MIN_ROLE`.
- Do not edit `Makefile`, `bin/cluster-down`, or `scripts/lib/providers/k3s-hostinger.sh`.
- Do not post to Slack, run the Worker, read the Keychain value, or deploy; no commit to `main`; no dispatch before intent approval.

### Definition of Done

Per child: tests listed for the child written and red on pre-fix code; all green after; existing tests named in Files green; mutants proven applied and red; `make test-pytest`, the Worker tests (`node --test workers/slack-relay/test/`), the changed bats files under bash 5 and `/bin/bash`, and `make lint-python` green; docs updated; an independent verifier writes tests from the Acceptance block only; memory-bank updated; Claude verifies the SHA with `git log` and CI. Live evidence (E3 after child 1's promote and merge, E4 after child 2) is run by the operator or Claude, never by Gemini, and recorded in this doc with the commit.

### Open questions

1. Exact console command for tearing down the hub (`make down` with `DELETE_HUB=1`, or another): which text goes in the refusal? (Hostinger: `make down CLUSTER_PROVIDER=k3s-hostinger`, confirmed from `Makefile:311`.)
2. Is a fixed 600-second card lifetime right, given `/hermes-auth` itself lasts 10 minutes and "slash commands do not work in threads" (the card is in a thread, the re-auth must be typed in the channel)?
3. Can an app posting with a user token trigger a slash command? Slack's docs (read 2026-12-12) do not say. Child 3 gates slash commands regardless; a read-only docs check could let us skip child 3 if the answer is a documented no.
4. Should `cluster-up hostinger` (provisions the permanent cluster) and `cluster-refresh hostinger` (restores kubeconfig and Argo registration) also be console-only? This spec leaves them as is, `cluster-up` carded in child 2.
5. Does `bin/cluster-down` support `k3s-gcp` and `k3s-az`? Today `cluster-down gcp|az` silently runs the default provider. Pinning the mapped provider changes that; alternative: refuse gcp and az until supported. Also: is `CLUSTER_PROVIDER` set in the webhook's launchd environment (not checked: no Keychain, hub or plist reads here)?
6. Does any `MAKE_TARGETS` recipe call `make down`/`bin/cluster-down` internally? Checked by name and arguments only; a recipe-by-recipe read is owed before dispatch.
7. Should a forged `kill` (operator role, can stop a teardown mid-way) be carded?
8. Agent commands: cap Events-path `claude`, `codex`, `gemini`, `ask` at role `reader` unless a card is approved (child 4), or accept the current reader-level exposure?
9. The webhook needs `K3DM_HERMES_APPROVAL_DRAIN_URL` and the drain-token Keychain item in its own environment (the bridge has both): an operator deploy step, to be named in the child spec.
10. Should the clicker have to be the requester (the operator), or may a second admin approve?

### Audit requirement (operator, 2026-12-12; applies to children 1, 2 and 3)

Operator, verbatim: "if someone or agent execute /cluster down from slack then we should record down and identify who issues command for security audit". Add this to **Approval:** above as a second approval; it is part of the security track and needs no groom slot.

Current state, from code: the Events path audits only denied commands (`bin/k3dm-webhook:919`); an allowed message-triggered command writes no audit line, and the job ledger records `submitter_role` (`scripts/lib/webhook/commands.py`, `set_status(..., submitter_role=role)`), not who. The API route path already audits allow and deny (`bin/k3dm-webhook:2868`, `:2879`) through `_audit_remote_action` (`scripts/lib/webhook/policy.py:227-245`) into `remote-operator.jsonl` under `AUDIT_DIR` (`scripts/lib/webhook/config.py:33`). That function opens the file with the default umask and `mkdir` with default mode; the audit directory on the operator's laptop was seen as `drwxr-xr-x`, so the file is not owner-only today. No code in the repo reads `remote-operator.jsonl` (grep over `bin/`, `scripts/`, `docs/howto`, `docs/architecture`, `Makefile`: only the three writers above).

Rule A: every Slack-originated destructive or admin command attempt writes exactly one audit line for that step through `_audit_remote_action` (extend it with keyword-only optional fields; do not add a second log or a second writer). "Destructive or admin command" is the classification table (CARD rows plus the Rule H refusals), `cluster-refresh`, `kill`, and every `/api/v1/*` route reachable from the Worker. Steps, one line each:

| Step | `decision` | Written at |
|------|------------|-----------|
| Events message, thread reply, orphan reply, top-level: command refused by role | `denied` | existing site `:919`, extended with the new fields |
| Events message: Rule H console-only refusal | `denied`, reason `console-only` | `_handle_thread_command`, before any card |
| Events message: command runs without a card (RUN class admin or operator command: `cluster-refresh`, `kill`) | `allowed` | `_handle_thread_command` |
| Events message: card posted | `requested`, with `card_id` | the gate (child 2) |
| Events message: card refused (too many pending, not configured, too long) | `denied`, with reason | the gate |
| Approve click | `allowed`, `card_id`, `clicker_id` | the drain, just before `_handle_thread_command(..., approved=True)` |
| Deny click, expiry, non-admin click, wrong nonce, second click | `denied` with reason `denied-by-user`, `expired`, `clicker-not-admin`, `bad-nonce`, `already-decided` | the drain |
| Slash command at the API route (allowed and denied) | `allowed`/`denied`/`requested` (child 3) | existing sites `:2868`, `:2879`, extended |
| API `cluster` down refusal (Rule H) | `denied`, reason `console-only` | the `/api/v1/cluster` handler |
| Worker `/cluster-down` refusal (Rule H) | no webhook line is possible (the Worker never relays it); the Worker writes one `console.log` JSON line (visible in the Worker's own log, not in the repo) with the Slack user id, command name and `decision: denied`, never the text after the command name | `workers/slack-relay/index.js` |

Fields on each line (existing ones kept): `ts`, `path`, `action`, `provider`, `decision` (`allowed`, `denied`, `requested`; the existing `allowed` boolean stays, derived from it), `reason`, `actor`, `role`, plus new:

- `slack_user_id`: the sender (Events `user`, slash `user_id`). For a click line this is still the original requester.
- `clicker_id`: the clicking user, click lines only, else empty.
- `channel_id`.
- `source_id`: Events `event_id`, slash `trigger_id`; empty if Slack did not send one (the Worker does not forward the slash `trigger_id` today: child 3 adds it to the relay payload, `index.js` `relay()` call sites, and Contract readers lists the webhook route handlers that read the body).
- `card_id`: the `a`-id, on `requested`, click, expiry and denial lines, so request and click join on it.
- `provenance`: object of presence booleans and one short token only: `has_bot_id`, `has_app_id`, `has_client_msg_id`, `has_bot_profile` (all `bool(field)`), and `subtype` (the value of `subtype`, which is a fixed Slack vocabulary such as `thread_broadcast`, empty if none). Slash commands carry `{"source": "slash"}` and no message flags. Never the field values of `bot_id`, `app_id`, `client_msg_id`, never message text, never the question, arguments or `k3dm` target arguments (the `action` is the command word only: `cluster-down`, `cluster-up`, `k3dm`, with `k3dm` target name allowed because it is an allowlisted identifier, arguments not), never a token or response URL.

Purpose of the flags, to record in the doc: Slack's documentation does not say what a user-token app post carries. Over time the audit shows whether app-posted and human-typed messages can be told apart, with no live probe now. Nothing in the gate reads these flags.

Retention and access: the audit file stays owner-only on the hub host. `_audit_remote_action` creates `AUDIT_DIR` with mode 0700 (and `chmod`s an existing directory to 0700) and opens `remote-operator.jsonl` with mode 0600 (`os.open` with `0o600`, `os.fchmod` for an existing file); a failure to set the mode is logged and does not drop the line. Who can read it: the macOS user that runs the webhook (the operator's account) and root; no repo code, Slack command, API route, or agent role reads it (`/k3dm` has no target for it; Rule: never add one without a new spec). Slack identities are kept here by design and in no other store: the paper-cut store, the job ledger notes, the approval store (`admin-approvals.json` keeps only `requested_by`, needed to show the card; drop it when the record is removed) and logs must not gain new Slack user ids. Rotation is not in scope (Open question 11).

Files added to the table: `scripts/lib/webhook/policy.py` (extend `_audit_remote_action`: new keyword-only parameters `slack_user_id`, `clicker_id`, `channel_id`, `source_id`, `card_id`, `decision`, `provenance`; owner-only creation), `bin/k3dm-webhook` (call sites: `:919` and the new ones), `workers/slack-relay/index.js` (refusal `console.log`, `trigger_id` passthrough in child 3), `scripts/tests/bin/test_webhook_audit_trail.py` (new), and existing tests that already assert audit lines and must stay green: `scripts/tests/bin/webhook_policy.py`, `scripts/tests/bin/test_role_capabilities.py`, `scripts/tests/bin/test_webhook_thread_actor.py`, `scripts/tests/bin/test_webhook_thread_dispatch.py`, `scripts/tests/bin/test_webhook_analyze_routing.py`, `scripts/tests/bin/test_webhook_notify_route.py`, `scripts/tests/bin/test_webhook_cluster_status_thread.py`, `scripts/tests/bin/test_slack_dispatch_policy.py`, `scripts/tests/bin/test_cloud_bridge.py`, `scripts/tests/bin/webhook_make_targets.py` (each found by grep for `_audit_remote_action`/`remote-operator`; the new parameters are optional, so their assertions on the old fields stay valid; confirm line by line, and any that asserts the exact key set of a line changes to the new set).

Tests (pytest; fixtures point `AUDIT_DIR` at `tmp_path` and first assert it is under `tmp_path`; Slack payloads from the cited shapes; canary text `CANARY-<made-up>` placed in every message body, question and `k3dm` argument):

45. `test_audit_line_events_cluster_down_aws_requested`: top-level `cluster-down aws dry-run` writes exactly one `requested` line with `slack_user_id`, `channel_id`, `source_id` (the `event_id`), `card_id`, provenance flags.
46. `test_audit_line_approve_click_allowed`: the click writes exactly one `allowed` line with `card_id` equal to the request line's and `clicker_id`; positive control for 45, and a join test: both lines share `card_id`.
47. `test_audit_line_denied_paths`: deny, expiry, non-admin click, wrong nonce, second click: one `denied` line each with the stated reason.
48. `test_audit_line_console_only_refusal_events`: `cluster-down hostinger` and `cluster-down hub` (top-level, thread reply, `down` alias): one `denied` line each, reason `console-only`, none `allowed`.
49. `test_audit_line_console_only_refusal_api`: `/api/v1/cluster` down hostinger: one `denied` line.
50. `test_audit_line_role_denied_events`: reader sends `cluster-down aws`: one `denied` line (pre-fix writes a line without the new fields; the sender id is missing).
51. `test_audit_line_run_class_admin_command_allowed`: `cluster-refresh aws` and `kill` by an operator: one `allowed` line each (pre-fix: none).
52. `test_audit_line_slash_cluster_down_allowed_and_denied` (child 3): route call with `X-K3DM-Source-Command` `/cluster-down`, allowed and reader-denied; `source_id` from the stub `trigger_id`.
53. `test_audit_provenance_flags_are_presence_booleans`: parametrised over events with and without `bot_id`, `app_id`, `client_msg_id`, `bot_profile`, and each `subtype` in `""`, `thread_broadcast`; the line holds booleans, never the values (use `B-<made-up>`, `A-<made-up>`, `M-<made-up>` as field values and assert they are absent from the file).
54. `test_audit_lines_never_contain_message_text`: for every path in 45 to 52, the whole audit file does not contain the canary, a question text, a `k3dm` argument value, the response URL, or the card nonce.
55. `test_audit_exactly_one_line_per_step`: counts lines across a full request, click, run sequence: one `requested`, one `allowed`; a refused command writes one line, not two (a refusal that also triggers the role check must not double-write).
56. `test_audit_file_is_owner_only`: after a write, `AUDIT_DIR` mode is 0700 and the file 0600, including when the directory and file pre-exist with 0755 and 0644 (positive control: pre-existing wide modes are narrowed); a write failure on `chmod` still writes the line.
57. `test_audit_write_failure_does_not_block_refusal`: `OSError` on open: the command is still refused or carded (the existing `except OSError: pass` stays; the failure is logged once without the payload).
58. `test('cluster-down refusal in the worker logs user id and command name only')` (Worker): `console.log` stub receives one JSON line with `user_id` and `command`, not the `text` field (canary in `text`).

Acceptance additions (append to the YAML list when the spec is finalised; written here so the verifier sees them):

- must `M8`: every Slack-originated destructive or admin attempt (Events, thread reply, slash, click, refusal) writes exactly one audit line naming the sender, channel, source id, card id, clicker, decision and reason, with provenance booleans.
- must `M9`: the audit file and directory are owner-only.
- must_not `N9`: an audit line must not contain message text, question text, command arguments (other than the command word and the allowlisted `k3dm` target name), field values of `bot_id`/`app_id`/`client_msg_id`, a response URL or a nonce. Red pre-fix: tests 50, 51 fail (no sender, no line); test 54 passes vacuously unless 45 to 52 exist, so it is paired with them (the canary file is non-empty in each case; each test asserts the line count is at least 1 before the absence check). Mutant M-k: before `provenance = {name: bool(ev.get(name)) ...}`, after `provenance = {name: ev.get(name) ...}`: red 53. Mutant M-l: before one `_audit_remote_action` call per step, after the call also made inside the drain's execute helper: red 55. Mutant M-m: before `os.open(..., 0o600)`, after default mode: red 56.
- evidence `E5` (live, operator or Claude after the promote): send `cluster-down aws dry-run` in the bot channel, press Approve on the card, then read the owner-only audit file on the hub host (path only, presence and the one `requested` and one `allowed` line sharing a `card_id`; the operator reads it, Claude is shown the lines with the Slack ids as they appear). Intent: "shows you, after one real dry-run, exactly who asked and who approved, and that the file is readable only by you."

Contract readers for the audit (found by grep, none read the file): writers `scripts/lib/webhook/policy.py:227`; callers `bin/k3dm-webhook:919,2868,2879` (change) and the new sites; imports `bin/k3dm-webhook:98`; module list `docs/architecture/webhook-server.md:247` (add the new fields to the description); `docs/howto/slack-slash-commands.md` (add a short "Audit" paragraph: where the file is, who can read it, what is recorded). Reader: none; adding one needs its own spec and must not widen access.

Open question 11: audit rotation and size (the file is append-only and unrotated today). Open question 12: should Approve clicks also require the clicker to equal the requester (see 10), now that the audit records both?
