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
