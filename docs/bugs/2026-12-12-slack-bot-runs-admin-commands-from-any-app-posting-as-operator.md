# The Slack bot runs admin commands from any app that posts as the operator

**Status:** LIVE-VERIFIED 2026-12-19 — admin commands run only as real slash commands (`docs/bugs/2026-12-19-slack-admin-commands-only-as-slash-commands.md`). Child 1 (console-only teardown) keeps its own live check for the Cloudflare Worker half. Not covered, as decided: `kill`, `cluster-refresh` and the agent commands.
**Fix commit:** `b75e8787`
**Live evidence:** 2026-12-19 · run slack-slash-only-20261219 · env hub/Slack · scenario admin-command-as-message-and-slash · commit b75e8787 · proves fix
**Live evidence detail:** proves SO-E2. Hub on `d7b9f498`. Audit log on m5 (UTC): 14:51:35 message posted by Claude's connector in the operator's name, denied `slash-only`; 14:54:04 the same words typed by the operator, denied `slash-only`; 14:50:58 and 14:52:58 `/cleanup-stale-sandbox preview`, allowed.
**Priority:** P0 (operator, 2026-12-19: "I think this should be P0 if any app can run as admin"; before: P1, proposed; raised from P2 by the operator 2026-12-12, "yes", after the Hostinger blast radius was found; security track)
**Introduced by:** pre-existing (Slack Events command path; predates agents that post with the operator's identity)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now → v1.50.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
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


## Fix options (decided)

Option 4 (Hostinger and hub teardown console-only) and option 2 (an Approve card for the commands on durable systems) were chosen by the operator; option 1 rests on undocumented Slack behaviour and option 3 on configuration, so neither is the defence. Details are in the two children below.

## Proof: DRY_RUN is safe on the gcp and az teardown branches (Claude, m4, 2026-12-12, read-only code at 46988177)

`bin/cluster-down:170-189` calls `_provider_k3s_gcp_destroy_cluster --confirm` and `_provider_k3s_az_destroy_cluster
--confirm` with no DRY_RUN check of its own, so safety rests inside those functions. GCP (`scripts/lib/providers/k3s-gcp.sh:247`ff):
the instance delete, firewall-rule delete and ssh-alias removal all run through `_dry_guard`, and the kubeconfig-context
removal checks `_dry_run_active` first. Azure (`scripts/lib/providers/k3s-az.sh:256`ff): the VM delete and ssh-alias removal
run through `_dry_guard`; the context removal is guarded the same way. `_dry_guard`
(`scripts/lib/foundation/scripts/lib/system.sh:2183-2191`) logs "DRY_RUN: would ..." and returns 0 when `DRY_RUN=1`.
The webhook sets `DRY_RUN=1` in the job environment for a dry run (`scripts/lib/webhook/lifecycle.py:386-387`).
**Superseded by child 1 rev 5 (2026-12-13, proposed, operator question 1):** no preview runs from Slack or the API, so the next paragraph no longer applies.

**Constraint on child 1:** the environment scrub must keep `DRY_RUN` (and `K3DM_DEPLOY_DRY_RUN`); a test asserts a dry-run
job's environment still carries `DRY_RUN=1` after the scrub, paired with a control that a non-dry-run job does not.


## Operator decisions (verbatim, 2026-12-12)

Rev-2 approval (hard rule, layer 2):

1. "cluster_down hostiger or hub should be execute from console (my labtop) never from slack"
2. "if someone or agent execute /cluster down from slack then we should record down and identify who issues command for security audit"
3. "AWS, Azure, and GCP are on ACG, which is our throwaway plaform. it should be fine to bring them down but audit trail is still needed"
4. "of cause this will change if we have real Cloud from those provider but for now it is like this" (the allowed set is one named constant)

Answers to the seven child-2 questions:

"1. 5 mins 2. what's different drain URL and keychain item? pro vs cron? 3. who ask for it, most of the time probably. however can this come from cloud-reqest? 4. if we only allow cluster-down hostiger from laptop console tthen is there a chance we need to run cluster-up from slack? does cluster-fresh can damnage hostiger? 5. ... if kill is all coming from slack then probably no need. however, this can also be determined by the role. lower level need high level approval if that is the case. the question is, we want security but not over complicate process 6. same as 5. if that all comes from slack then extra apprval seems to be overkilled 7. maybe we can research this first then make the final call"

then: "those three go with your recommendation. my cloudflare account is the free one"

Resulting decisions: (1) card lifetime 300 s; (2) reuse the existing drain URL and Keychain item `APPROVAL_DRAIN_SERVICE`, no new credential; (3) the clicker is the requester or any allowlisted admin, cloud requests keep their own cards; (4) `cluster-up hostinger` is console-only (`make up CLUSTER_PROVIDER=k3s-hostinger`), `cluster-refresh hostinger` stays on Slack; (5) `kill` gets no card and one audit line; (6) the card covers only `argocd-upgrade`, `cleanup-stale-sandbox confirm` and admin-level `k3dm` targets, ACG `cluster-up/down/resume` and `kill` run without a card with one audit line each; (7) Cloudflare Free plan (1,000 KV list calls per day shared by every poller), the webhook polls only while one of its cards is pending, every 30 s, with a test that no poll happens when nothing is pending.

Rev-1 to rev-2 review findings and the rev-2 text are in git history: `git log -p -- docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`.

## The fix, in two children (rev 3)

| Child | Spec | Scope | Proven in a scratch copy? |
|-------|------|-------|---------------------------|
| 1 | `docs/bugs/2026-12-12-slack-admin-child-1-console-only-teardown-and-audit.md` | Hostinger and hub teardown and Hostinger bring-up are console-only on every Slack path; each ACG `make down` is pinned to its own provider with a scrubbed environment; one audit line per Slack lifecycle attempt; Worker refusal and log line; needs operator approval for one removed test assertion | yes: exact blocks applied, must_not red on pre-fix, 30 mutants red on their named tests |
| 2 | `docs/bugs/2026-12-12-slack-admin-child-2-approve-card-for-events-commands.md` | Approve card for `argocd-upgrade`, `cleanup-stale-sandbox confirm`, admin `k3dm` targets; 300 s lifetime; poll only while pending | no: design, test names, mutants and Acceptance only; no code blocks, no run |

Child 1 lands first and alone. Children 3 (slash commands) and 4 (agent commands) from rev 2 are unchanged outlines in git history and are not part of this release.

**Status of the specs:** both drafts, `Intent approved: pending`.

## Findings of Neon's blind review of rev 2 (2026-12-12)

| Finding | Decision | Reason | Where |
|---------|----------|--------|-------|
| C1-B1 stale bats `git diff` guard (`slack_slash_commands.bats:141-143`) | accepted | proven: the test fails on any branch that edits the webhook | child 1 edit S2, "Needs operator approval", proof log |
| C1-B2 spawner guard conflicts with 13 existing lifecycle tests | accepted | the new lifecycle tests are a separate `TestCase` with its own `setUp`; module globals are snapshotted and restored | child 1 edit X4, Rules |
| C1-B3 API audit lacks sender and channel | accepted | validated body fallback inside `_audit_remote_action` | child 1 edit P2, tests for the API route |
| C1-B4 fold in `cluster-up hostinger` refusal | accepted | operator decision 4 | child 1 behaviour table, edits B7, L2, W3 |
| C1-S1 `source_command_label` must keep `direct-api` and `unknown` | accepted | | child 1 `audit_vocab.py`, test for the source-command vocabulary, mutant M1-za |
| C1-S2 parse the JS set and compare to Python | accepted | | child 1 test `test_worker_refusal_table_matches_the_python_module` |
| C1-S3 audit the unallowlisted `/down` alias | accepted | | child 1 edit B16, mutant M1-zc |
| C1-NIT stale E2 "not yet read for DRY_RUN" | accepted | the proof is in this doc | child 1 evidence E2 |
| C2-B1 reconcile with decisions | accepted | 300 s, card list, answered questions | child 2 decisions table |
| C2-B2 poll only while pending; no poll for tombstones; no-poll test; late-click best-effort | accepted | | child 2 mechanism item 8, U22, U27, U27b |
| C2-B3 four existing suites call the handler unapproved | accepted | named with line numbers | child 2 Files |
| C2-B4 strict parse only for CARD-eligible commands | accepted | `ask`, agents and job-id commands keep their parsers | child 2 mechanism item 1, U4b |
| C2-B5 no double or false `allowed` line | accepted | one terminal line from the deciding branch via `audit_ctx` | child 2 mechanism item 5, U35, U35b |
| C2-SHOULD roll back the pending record on card-post failure, audit `denied` | accepted | | child 2 mechanism item 6, U36b |
| C2-SHOULD re-check the requester's role at execute | accepted | | child 2 mechanism item 4, U19b |
| C2-SHOULD exact Worker refused-click vocabulary | accepted | five words taken from the branches of `handleInteractivity` | child 2 mechanism item 7 |
| C2-NIT do not pin a SHA-256 of `cloud_approval.py` | accepted | test the regex and run `test_cloud_approval.py` | child 2 U31 |

No Neon finding was rejected. New findings from the scratch-copy proof are listed in child 1 (open questions and the proof log).

## Simpler alternative to child 2 (Claude, 2026-12-19; operator: "yes"; spec `docs/bugs/2026-12-19-slack-admin-commands-only-as-slash-commands.md`)

Admin commands run only as a real slash command; the same words in a plain message or thread reply run nothing and answer
"type it as a slash command". All of them already have one: `workers/slack-relay/index.js:31-48` maps `/cluster-up`, `/cluster-down`,
`/cluster-resume`, `/argocd-upgrade`, `/cleanup-stale-sandbox` and `/k3dm` to `admin`. The change is one check at the top of
`_handle_thread_command` (`bin/k3dm-webhook:910`) on the existing table `_THREAD_COMMAND_MIN_ROLE` (`scripts/lib/webhook/policy.py:93`).

Proof so far (docs.slack.dev, read 2026-12-19): slash commands come from "a Slack user types in the message box with the command and
submits it" and cannot be used in threads (`interactivity/implementing-slash-commands`); no method in the public list runs one
(`reference/methods`; its second half was read only as a summary); `chat.postMessage` does not say that text starting with `/` is run.
NOT proven: the undocumented `chat.command` for old or browser tokens. Such a token is the operator's full login, against which the card
of child 2 helps only through `/hermes-auth`, itself a slash command.
Not covered by either: `kill` and `cluster-refresh` (operator level) and the agent commands.
