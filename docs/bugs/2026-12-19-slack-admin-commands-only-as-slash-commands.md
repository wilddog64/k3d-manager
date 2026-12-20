# Slack: admin commands run only as slash commands, never from a message

**Status:** LIVE-VERIFIED 2026-12-19 — landed `b75e8787`; offline SO-E1 (1132 webhook tests, all planted faults red), live SO-E2 on the hub.
**Fix commit:** `b75e8787`
**Live evidence:** 2026-12-19 · run slack-slash-only-20261219 · env hub/Slack · scenario admin-command-as-message-and-slash · commit b75e8787 · proves fix
**Live evidence detail:** proves SO-E2. Hub on `d7b9f498`. Audit log on m5 (UTC): 14:51:35 message posted by Claude's connector in the operator's name, denied `slash-only`; 14:54:04 the same words typed by the operator, denied `slash-only`; 14:50:58 and 14:52:58 `/cleanup-stale-sandbox preview`, allowed.
**Priority:** P0 (operator, 2026-12-19: "I think this should be P0 if any app can run as admin")
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Branch:** k3d-manager-v1.51.0
**Parent:** `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`. Replaces child 2 (the Approve card).
**Approval:** operator, 2026-12-19, "yes" (to "Shall I go with A, so admin commands only work as real slash commands?")
**Prior art:** the parent and child 2 — read, same root cause
**Implementer:** Luna; **Verifier:** Claude
**Intent approval words:** "both approved" (operator, 2026-12-19, to "Do you approve SO-E1 and SO-E2, including my one test message posted in your name, so I can start Luna on the Slack fix?")
**Intent approved:** operator, 2026-12-19
**Scope exception:** "yes" (operator, 2026-12-19, to "May I merge the Slack fix with that one extra file, `docs/architecture/webhook-server.md` (only its line count changes)?")

## Before You Start

Read `memory-bank/activeContext.md`; `bin/k3dm-webhook:796-943`, `:1373-1387`, `:2855-2912`; `scripts/lib/webhook/policy.py:93-125`.

## Problem

A Slack message that carries the operator's user id runs admin commands, whoever posted it. An app that holds the operator's user token can
post one. A slash command reaches us another way: Slack signs it, the Worker relays it to `/api/v1/*`, and the public Slack API has no method
that runs one (docs.slack.dev, read 2026-12-19; not proven for the undocumented `chat.command`).

## Change

1. `bin/k3dm-webhook`: new `_refuse_typed_admin_command(job_id, command, role, channel_id, user_id)`, called first inside the `try` of
   `_run_thread_command_guarded`; when it returns true, `_handle_thread_command` is not called. `_run_thread_command_guarded` is the only
   production caller of the handler (three event sites, `:2873`, `:2890`, `:2908`). Behaviour:
   - `parts = command.strip().lstrip("/").lower().split()`, `cmd` is the first part: the same word the handler takes (`:912`), but no error
     for a message of slashes only. No part: false.
   - `_THREAD_COMMAND_MIN_ROLE.get(cmd) != "admin"`: false. The table stays the only list: `cluster-up`, `up`, `cluster-down`, `down`,
     `cluster-resume`, `resume`, `cleanup-stale-sandbox`, `k3dm`, `argocd-upgrade` today, and any command added as admin later.
   - `not command.strip().startswith("/") and cmd not in _THREAD_COMMANDS`, exactly as `:914` (the text can arrive with spaces before the `/`,
     `:2865-2866`): false, so a plain "down" or "up" in a thread stays silent as today.
   - Otherwise: one audit line `thread-<cmd>`, `denied`, reason `slash-only`; one reply through `_notify_job`; true. Before the reply, write `channel_id` to
     `JOB_DIR / job_id / "channel_id"` when it is not empty and that directory exists, as `:916-917` does, or the reply can get lost. For every role, before
     any role, provider or usage check, so nothing about the command is parsed.
   - Reply: ``⛔ `<cmd>` does not run from a message. Type `/<full>` as a slash command in the channel (slash commands do not work in threads).``
     `<full>` is `cluster-up`, `cluster-down` or `cluster-resume` for the short forms, else `cmd`. Never repeat the rest of the message.
2. `do_POST`: a message of slashes and spaces only no longer raises at `:2834` and `:2866` (`.split()[0]` of nothing); it is ignored.
3. Every admin command keeps its slash form; the Worker, `/api/v1/*` and `_handle_thread_command` do not change.
4. `docs/howto/slack-slash-commands.md`: lines 81-83 (message refusals now name the slash command; audit reason `slash-only`); the thread-reply section lists which commands still work as a message, and that admin commands do not.
   Correct any example there that types an admin command as a message.

## Contract readers

- `_THREAD_COMMAND_MIN_ROLE`: `policy.py:120`, `bin/k3dm-webhook:921`, new reader above; not changed.
- `_run_thread_command_guarded`: `bin/k3dm-webhook:2873,2890,2908`; tests `test_webhook_stale_cleanup.py:272`,
  `test_webhook_slack_lifecycle_policy.py:173,985,987,1513`.
- Slash forms: `workers/slack-relay/index.js:1` (`ALLOWED_COMMANDS`) and `:31-48` (`COMMAND_ROLES`) hold all six full names.
- Audit file: one new `reason` value; `audit_vocab.py` does not restrict `reason`.

## Existing tests that change (found by running the change on a scratch copy at `4585db8a`: 40 failed, 1115 passed)

- `test_webhook_thread_broadcast.py`: `test_thread_broadcast_routes_orphan_command_to_thread_anchor` and `test_duplicate_event_id_dispatches_once`
  use `cluster-refresh hostinger` instead of `k3dm e2e-replay ...`; `test_top_level_help_delivers_promptly_while_make_lock_is_held` expects the
  new reply instead of the help text, all delivery assertions kept.
- `test_webhook_stale_cleanup.py`: `test_thread_command_exception_is_correlated_and_persisted` uses `cluster-status` instead of `k3dm help`.
- `test_webhook_slack_lifecycle_policy.py`, the cases that go through `_events`: `test_events_top_level_slash_cluster_down_hostinger_is_refused`,
  `test_events_thread_replies_for_cluster_down_hostinger_are_refused`, `test_events_slash_down_alias_under_a_job_is_refused`: still refused, with
  the new reply. `test_audit_line_for_queued_cluster_down`, `test_audit_line_for_slash_down_alias_hostinger`,
  `test_audit_lines_for_refused_events_resume_and_kill`, `test_audit_lines_never_contain_text_or_raw_values`,
  `test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end`,
  `test_events_still_queue_a_lifecycle_command_with_ascii_space_at_either_end`: call the handler directly (`_handle`) so their
  parser and audit checks stay, plus an `_events` check that the same text is refused and starts nothing. No case is deleted or skipped.
  - `test_audit_line_for_queued_cluster_down`: the `_events` refusal line is checked for `source_id` and the full `provenance` (`:670` is the only such check).
  - `test_audit_lines_never_contain_text_or_raw_values`: keeps its `_events` call; `thread-cluster-down` joins the allowed actions at `:850`.
  - The non-ASCII case: a leading U+FEFF or U+200B is silently ignored through `_events`, as today.
  - `test_audit_context_is_cleared_after_each_command` (`:981-989`) did not fail but would no longer test the handler: use `cluster-status`.

## New tests (`scripts/tests/bin/test_webhook_slash_only_admin.py`; scratch state as in the lifecycle file's `rig`, asserted first)

1. `test_every_admin_command_is_refused_from_a_message` — parametrised over every `admin` row of the real table, not a copied list, with and
   without `/`, for top-level, thread and orphan thread: handler not called, no job beyond the anchor, one reply, one audit line
   (`denied`, `slash-only`). The short forms (not in `_STANDALONE_CMDS`) do this only with `/` in a job thread; in every other case they stay
   silent: no reply, no audit line, nothing started. One more row: a made-up `future-admin-cmd` added to the table as `admin`, sent as
   `/future-admin-cmd` in a job thread, is refused too. One case has no `channel_id` file in the job directory: the reply still goes out.
2. `test_shape_of_the_message_does_not_matter` — `bot_id` absent, `app_id`, `client_msg_id`, `thread_broadcast`, capitals, `/ cluster-down`,
   spaces and NBSP before the word, ` /down aws` and NBSP + `/down aws` in a job thread, several lines: never runs. `/`, `///` and `/ `: no error,
   nothing happens.
3. `test_other_commands_still_run_from_a_message` — `status`, `cluster-status`, `cluster-refresh hostinger`, `kill <id>`, `ask`, `claude` reach
   the handler once (positive control).
4. `test_reply_names_the_slash_command_and_nothing_else` — short form gives the full name; a marker word in the arguments is not in the reply
   or the audit file.
5. `test_every_admin_command_has_a_slash_form` — the full names of the table are in `ALLOWED_COMMANDS` and `COMMAND_ROLES` of the Worker file.
6. `test_the_handler_has_one_caller_behind_the_gate` — `ast`: `_handle_thread_command` is called once in `bin/k3dm-webhook`, in
   `_run_thread_command_guarded`, after the gate.
7. `test_slash_route_still_runs_admin_commands` — `/api/v1/cluster` with `down aws` and `/api/v1/make` still queue (positive control).

## Acceptance

```yaml
must:
  - id: SO-M1
    text: an admin command in a message gets one reply naming the slash command and one denied audit line
  - id: SO-M2
    text: the slash commands and all non-admin message commands work as before
must_not:
  - id: SO-N1
    text: a Slack message of any shape runs a command whose minimum role is admin
    red_on_prefix: tests 1 and 2 red on pre-fix; mutant S-h (no strip before the slash check) red on 2; mutant S-a (gate only for top-level messages) red on 1; S-b (gate only without a slash) red on 1
  - id: SO-N2
    text: an admin command added later is not covered
    red_on_prefix: mutant S-c (a fixed name list without argocd-upgrade) red on 1; S-g (a full copy of today's names) red on 1; S-d (second call of the handler outside the gate) red on 6
  - id: SO-N3
    text: ordinary words such as "down" in a thread get a reply
    red_on_prefix: mutant S-e (drop the _THREAD_COMMANDS check) red on 1
  - id: SO-N4
    text: the reply or the audit line repeats text from the message
    red_on_prefix: mutant S-f (reply shows the whole command) red on 4
evidence:
  - id: SO-E1
    kind: offline
    command: by Claude - pytest on the new file and the three changed files, make lint-python; pre-fix red; mutants S-a..S-h applied (count==1), each red on its named test
    proves: [SO-M1, SO-M2, SO-N1, SO-N2, SO-N3, SO-N4]
    intent: No Slack message can run an admin command any more, however it is written; real slash commands and the everyday commands still work.
  - id: SO-E2
    kind: live
    command: after the hub update, operator types `cleanup-stale-sandbox preview` as a message, then `/cleanup-stale-sandbox preview`; Claude posts the same message once through its own Slack connector, then reads the audit lines
    proves: [SO-M1, SO-M2, SO-N1]
    intent: On the real Slack, a message from you and one that Claude's app posts in your name are both refused, and your slash command still works. Only a harmless preview is used.
```

## Files

`bin/k3dm-webhook`, `docs/howto/slack-slash-commands.md`, `scripts/tests/bin/test_webhook_slash_only_admin.py` (new),
`scripts/tests/bin/test_webhook_thread_broadcast.py`, `scripts/tests/bin/test_webhook_stale_cleanup.py`,
`scripts/tests/bin/test_webhook_slack_lifecycle_policy.py`.

## Rules

- `nice -n 15`; `make lint-python`; pytest on the four test files, then `scripts/tests/bin -k webhook`; `_agent_audit` as AGENTS.md requires.
- Write all 7 tests with these names. LF endings.

## What NOT to Do

- Do NOT decide anything on `bot_id`, `app_id` or `client_msg_id`: Slack does not document them for user-token posts.
- Do NOT change roles, the Worker, `/api/v1/*`, or `_handle_thread_command`; do NOT remove or skip an existing case.
- Do NOT post to Slack; do NOT update `memory-bank/`, commit, push, open a PR or skip hooks; do NOT modify files outside Files.

## Definition of Done

- [ ] Changes 1-4, 7 new tests, the listed old tests adapted, all green; changes left in the working tree; every changed file listed.
      (Coordinator's commit message: `fix(webhook): admin commands run only as slash commands`.)

## Not covered (known, told to the operator 2026-12-19)

`kill` and `cluster-refresh` (operator level) and the agent commands `ask`, `claude`, `codex`, `gemini` still run from a message.
