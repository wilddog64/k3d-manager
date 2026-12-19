# Child 2 (rev 3): Approve card for a few durable-system Slack commands

**Status:** SUPERSEDED — 2026-12-19 by `docs/bugs/2026-12-19-slack-admin-commands-only-as-slash-commands.md` (operator "yes" to slash commands only); never dispatched
**Priority:** P0 (operator, 2026-12-19: "I think this should be P0 if any app can run as admin"; before: P1, child 2 of the bug `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now → v1.50.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Dispatch gate:** after child 1 lands and the intent is approved
**Prior art:** the parent doc (rev 2 held this child) — read, same root cause

**Status of this spec:** draft rev 3. Design, test names, mutants and Acceptance are final in shape; unlike child 1 it carries NO exact old/new code blocks and no scratch-copy proof run (see "What is not done in this rev"). It must not be dispatched until those exist.
**Intent approval words:** pending
**Intent approved:** pending
**Approval:** operator, 2026-12-12, verbatim. The answers to the seven child-2 questions:
"1. 5 mins 2. what's different drain URL and keychain item? pro vs cron? 3. who ask for it, most of the time probably. however can this come from cloud-reqest? 4. if we only allow cluster-down hostiger from laptop console tthen is there a chance we need to run cluster-up from slack? does cluster-fresh can damnage hostiger? 5. ... if kill is all coming from slack then probably no need. however, this can also be determined by the role. lower level need high level approval if that is the case. the question is, we want security but not over complicate process 6. same as 5. if that all comes from slack then extra apprval seems to be overkilled 7. maybe we can research this first then make the final call"
then: "those three go with your recommendation. my cloudflare account is the free one".
**Branch:** `k3d-manager-v1.51.0`
**Depends on:** child 1 (`docs/bugs/2026-12-12-slack-admin-child-1-console-only-teardown-and-audit.md`), landed
**Implementer:** Luna; **Verifier:** Claude offline; live evidence by the operator

## What this child does, in plain words

A message posted as you can no longer, by itself, run `argocd-upgrade`, `cleanup-stale-sandbox confirm`, or an admin-level `k3dm` target. The bot posts a card with the exact command; only an Approve click by an allowlisted admin, after `/hermes-auth`, runs it, once, within 5 minutes. ACG `cluster-up`, `cluster-down`, `cluster-resume` and `kill` run without a card and write one audit line each (child 1). Hostinger and hub teardown and Hostinger bring-up are refused by child 1 and never get a card.

## Operator decisions applied (rev 2 open questions, now closed)

| # | Question | Decision | Effect in this spec |
|---|----------|----------|---------------------|
| 1 | Card lifetime | 300 seconds | `ADMIN_LIFETIME = 300`; tests assert exactly 300; `REAUTH_TTL_SECONDS` stays 600 (a re-auth outlives a card) |
| 2 | Drain URL and Keychain item | reuse the existing drain URL and the Keychain item named by `APPROVAL_DRAIN_SERVICE`; no new credential | no new Keychain item; the doctor check reads the existing names, presence only; pro-versus-cron: the same drain endpoint serves both the Hermes cron and the webhook poller, only the id prefix differs |
| 3 | Who may click | the requester or any allowlisted admin; cloud requests keep their own cards | clicker must be allowlisted and map to role admin; no requester match needed; `c`-prefixed cards unchanged |
| 4 | Hostinger bring-up and refresh | `cluster-up hostinger` console-only; `cluster-refresh hostinger` stays on Slack | done in child 1 (Rule H extension); no card for either |
| 5 | `kill` | no card; one audit line per kill | `kill` is RUN; the allowed line is written in child 1 |
| 6 | Which commands get a card | only `argocd-upgrade`, `cleanup-stale-sandbox confirm`, admin-level `k3dm` targets; ACG `cluster-up`, `cluster-down`, `cluster-resume` and `kill` run without a card, each with one audit line | classification below |
| 7 | KV list limits | Cloudflare Free plan: 1,000 KV list calls per day shared by every poller; the webhook polls only while one of its own cards is pending, every 30 seconds; add a no-poll-when-idle test | drain design below |

Budget: a card lives 300 s, so one card costs at most 10 list calls at 30 s; 1,000 calls per day is shared with the Hermes and bridge pollers, whose own use is not measured here. The no-poll-when-idle test is what keeps an idle day at zero calls from this poller. The 1,000 per day figure and the plan name come from the parent doc (Cloudflare pricing and limits pages read 2026-12-12, and the operator's statement that the account is Free); this rev did not re-read them.

## Classification of Events-path commands (changed from rev 2)

| Command | Class | Why |
|---------|-------|-----|
| `argocd-upgrade ...` (all stages) | CARD | changes the Argo CD chart version of a cluster |
| `cleanup-stale-sandbox confirm` | CARD; bare or `preview`: RUN; `apply`: existing refusal | deletes local ACG leftovers |
| `k3dm <target>` with `min_role` above reader, or with `confirm` | CARD; `help` and reader targets RUN | admin make targets |
| `cluster-up`, `cluster-down`, `cluster-resume` for aws, gcp, az (and the aliases) | RUN, one audit line | operator decision 6; ACG is throwaway |
| `kill` | RUN, one audit line | operator decision 5 |
| `cluster-refresh` (all providers) | RUN | non-destructive; operator decision 4 |
| `status`, `logs`, `diagnosis`, `cluster-status`, `hostinger-status`, `cluster-diagnose`, `ask-docs`, `ask`, `claude`, `codex`, `gemini` | RUN | read-only or agent (child 4) |
| `cluster-down hostinger|hub`, `cluster-up hostinger`, every non-set teardown | REFUSE (child 1) | console only |

## Mechanism (changed items marked "rev 3")

1. Shared parse (`scripts/lib/webhook/admin_gate.py`, pure). `parse_command(text)` takes the command word as the handler does and parses `k3dm` with `shlex.split`; the `k3dm` branch of `_handle_thread_command` reads the parsed object so gate and handler cannot differ. Rev 3 (Neon B4): the strict rejection (printable ASCII only, no backtick, at most 300 characters, balanced quotes) applies ONLY to CARD-eligible commands (`argocd-upgrade`, `cleanup-stale-sandbox`, `k3dm`). `ask`, `claude`, `codex`, `gemini` keep their existing parsers and may contain any text; job-id commands (`status`, `logs`, `diagnosis`, `kill`) keep accepting backtick-wrapped job ids. `classify(parsed)` returns `RUN`, `CARD`, `REFUSE` or `INVALID`; unknown CARD-eligible input is `INVALID`, never `RUN`.
2. Gate position. `_handle_thread_command` gains keyword-only `approved=False`. In each CARD branch the role check, Rule H and the existing argument validation run first; only a valid command reaches the gate; if not approved, post the card and return; if approved, run the existing overlap check and body. `approved` is passed only by `_handle_approved_command` (an `ast` test pins one call site).
3. Store (`admin_approval.py`, pure; `cloud_approval.py` untouched). Ids `a<seq>-<8 hex>`, nonce 16 hex, `ADMIN_LIFETIME = 300`, `MAX_PENDING = 3`, `MAX_CARDS_PER_HOUR = 10`; a fresh random request id per message; `decide` accepts only explicit `approve` or `deny`. State in `admin-approvals.json` (0600, atomic) with a one-hour tombstone map; one lock over load-modify-save; order for a click: lock, `decide`, `save`, delete the KV item, release, then act; execution uses only the stored request.
4. Execute, rev 3 (Neon SHOULD): `_handle_approved_command(record)` re-checks `_slack_user_role(record.requested_by)` still allows the stored command (the requester may have been demoted), the clicker's role is admin, Rule H and all validation, and `now < expires_at`, immediately before running.
5. Audit, rev 3 (Neon B5): no double or false `allowed` line. The card step writes `requested` (card posted) or `denied` (refused admission). The click step does NOT write an `allowed` line itself. `_handle_approved_command` passes `card_id` and `clicker_id` through the existing thread-local `audit_ctx` into the handler, and the terminal line (`allowed` after the run is actually queued, or `denied` after re-validation or an overlap check fails) is written by the branch that decides, once. A click that is denied before any handler call (deny, expired, non-admin, wrong nonce) writes its own `denied` line.
6. Card posting failure, rev 3 (Neon SHOULD): if posting the card fails, the pending record is rolled back and one `denied` line (reason `card-post-failed`) is written; nothing stays pending.
7. Worker (`workers/slack-relay/index.js`): `HERMES_ACTION_ID_RE` becomes `/^[rdcsa][0-9]+-[0-9a-f]{8}$/`; `handleInteractivity` treats `a` ids like `c`/`s` (allowlisted approver, `/hermes-auth` consumed, first decision wins). Rev 3 refused-click vocabulary (Neon SHOULD), exactly the branches of `handleInteractivity` today: `not-configured` (no KV), `approver-not-allowed`, `reauth-missing`, `reauth-failed` (the re-auth delete failed), `already-decided`. Each refused click on an `a` id writes one `console.log` JSON line `{"event":"approval-click-refused","user_id","card_id","reason"}`; never the nonce or response URL.
8. Drain, rev 3 (Neon B2, operator decision 7): a daemon thread polls every 30 seconds ONLY while at least one of this webhook's cards is pending (not for tombstones, not on a timer when idle) and stops when none is pending. A late click on an expired card is answered best-effort: the notice is posted only if a poll that is already running sees the item; no poll is started for a tombstone. Config: existing drain URL and the existing Keychain item (`APPROVAL_DRAIN_SERVICE`), read through `_keychain_secret`; missing means no card ("approval is not configured; nothing ran"). `bin/k3dm-webhook-doctor` gains a presence-only check.

## Tests (child 2, named; the first test of each file is a guard canary)

Files: `scripts/tests/bin/test_webhook_admin_gate.py` (new), `scripts/tests/bin/test_admin_approval.py` (new, pure), audit tests in `scripts/tests/bin/test_webhook_audit_trail.py` (new in this child, since child 1's audit tests live in `test_webhook_slack_lifecycle_policy.py`), Worker tests in `workers/slack-relay/test/relay.test.mjs`. Changed or new against rev 2 are marked.

| Id | Test | Notes |
|----|------|-------|
| U1 | `test_spawner_guard_is_installed` | each file |
| U2 | `test_parse_command_agrees_with_the_handler` | differential; NBSP, backtick and unterminated quote are errors for CARD-eligible commands |
| U3 | `test_gate_classification_table` | rev 3 table above: `cluster-up aws`, `/down aws`, `/resume aws`, `kill`, `cluster-refresh hostinger` are RUN; `argocd-upgrade`, `cleanup-stale-sandbox confirm`, admin `k3dm` targets CARD |
| U4 | `test_overlong_non_ascii_or_backtick_card_command_gets_no_card` | CARD-eligible only (rev 3) |
| U4b | `test_ask_claude_codex_gemini_and_job_id_commands_keep_their_parsers` | NEW (Neon B4): a long, non-ASCII `ask` runs; `status` with a backtick-wrapped job id runs; control for U4 |
| U5 | `test_events_top_level_card_command_posts_a_card_and_does_not_run` | `argocd-upgrade 9.9.9 acg`, `cleanup-stale-sandbox confirm` |
| U6 | `test_events_thread_reply_card_command_posts_a_card` | parametrised over the three CARD families and `k3dm` quoted forms |
| U7 | `test_events_orphan_thread_card_command_posts_a_card` | |
| U7b | `test_acg_lifecycle_and_kill_run_without_a_card_and_write_one_audit_line` | NEW (decision 5, 6): `cluster-up aws`, `cluster-down gcp dry-run`, `cluster-resume az`, `kill <id>`: no card, one `allowed` line each |
| U8 | `test_invalid_commands_get_no_card` | |
| U9 | `test_reader_k3dm_sync_apps_is_role_refused_without_a_card` | |
| U10 | `test_card_shows_exact_command_role_and_full_text` | |
| U11 | `test_two_commands_in_one_thread_get_two_cards` | |
| U12 | `test_approved_is_reachable_only_from_the_drain` | `ast` |
| U13 | `test_approve_click_runs_the_command_exactly_once` | control for U5 to U7 |
| U14 | `test_click_by_non_admin_or_unmapped_user_runs_nothing` | |
| U14b | `test_click_by_requester_or_another_allowlisted_admin_runs_it` | NEW (decision 3) |
| U15 | `test_deny_and_expiry_run_nothing` | expiry at 300 s |
| U16 | `test_click_with_wrong_nonce_runs_nothing` | |
| U17 | `test_card_not_posted_when_approval_is_not_configured` | |
| U18 | `test_approved_run_executes_the_stored_text_not_the_click_payload` | |
| U19 | `test_execute_revalidates_and_rule_h_wins` | |
| U19b | `test_execute_rechecks_the_requesters_role` | NEW (Neon SHOULD): requester demoted between card and click: nothing runs, one `denied` line |
| U20 | `test_reader_commands_run_without_a_card` | |
| U21 | `test_forged_message_shapes_post_a_card` | for a CARD command |
| U22 | `test_late_click_notice_is_best_effort_and_starts_no_poll` | CHANGED (Neon B2) |
| U23 | `test_failed_save_means_no_execute` | |
| U24 | `test_concurrent_admits_respect_the_pending_cap` | |
| U25 | `test_restart_after_save_cannot_replay` | |
| U26 | `test_expiry_is_rechecked_at_execute` | 299 s vs 301 s |
| U27 | `test_drain_polls_every_30_seconds_only_while_a_card_is_pending` | CHANGED (decision 7) |
| U27b | `test_no_poll_happens_when_nothing_is_pending` | NEW (decision 7, Neon B2): idle, tombstones only, and after the last card is decided: zero fetches over a simulated hour; control: one pending card gives polls |
| U28 | `test_admit_and_limits` | lifetime exactly 300 |
| U29 | `test_decide_single_use_expiry_deny_wins_and_bad_input` | |
| U30 | `test_decide_records_the_clicker_and_reason` | |
| U31 | `test_cloud_bridge_never_sees_admin_approvals` | CHANGED (Neon NIT): `CLOUD_ACTION_ID_RE` rejects `a1-12345678`; `fetch_approvals(..., id_pattern=CLOUD_ACTION_ID_RE)` over a list containing it returns none and issues no DELETE; run `test_cloud_approval.py` unchanged. No SHA-256 of `cloud_approval.py` is pinned |
| U32 | `test_card_renderer_round_trips` | |
| U33 | `test_tombstones_expire_after_an_hour` | |
| U34 | `test_audit_line_for_card_posted` | one `requested` line |
| U35 | `test_audit_line_for_approve_click_is_written_once_by_the_handler` | CHANGED (Neon B5): one `allowed` line with `card_id` and `clicker_id`, written after the run is queued |
| U35b | `test_audit_no_allowed_line_when_execute_revalidation_fails` | NEW (Neon B5): the line is `denied`, never `allowed` |
| U36 | `test_audit_lines_for_every_denied_path` | includes `card-post-failed` |
| U36b | `test_card_post_failure_rolls_back_the_pending_record` | NEW (Neon SHOULD) |
| U37 | `test_card_audit_lines_never_contain_text_or_nonce` | |
| U38 | `test_audit_exactly_one_line_per_step` | |
| U39 | `test_doctor_reports_missing_drain_url_and_token` | presence only; existing names |
| U40-U45 | Worker tests as in rev 2 | plus U43 asserts the five-word reason vocabulary, one case per word |
| U46 | `test_existing_suites_call_card_commands_with_approved_true` | NEW (Neon B3): the four suites below are updated and green |

## Mutants (exact code to be written with the blocks; names and expected reds)

| Id | Mutation | Tests expected red |
|----|----------|--------------------|
| M2-a | `classify` returns RUN for CARD rows | U3, U5, U6, U7, U10, U11, U13, U21, U34 |
| M2-b | drain skips the clicker-role check | U14 |
| M2-c | `decide` keeps the record on execute | U13, U25, U29 |
| M2-d | expiry check removed in `decide` | U15, U29 |
| M2-e | nonce comparison removed | U16, U29 |
| M2-f | execute reads `command` from the click payload | U18 |
| M2-g | `parse_command` uses `str.split` for `k3dm` | U2, U6 |
| M2-h | `_run_thread_command_guarded` takes `approved` from kwargs | U12 |
| M2-i | act before save | U23, U25 |
| M2-j | lock removed | U24 |
| M2-k | expiry re-check at execute removed | U26 |
| M2-l | re-validation and Rule H at execute removed | U19 |
| M2-m | tombstones not written | U22, U33 |
| M2-n | renderer truncates at 120 characters | U10, U32 |
| M2-o | role line removed from the card | U10 |
| M2-p | job id used as request id | U11 |
| M2-q | missing decision treated as approve | U29 |
| M2-r | gate before the `k3dm` role check | U9 |
| M2-s | gate before argument validation | U8 |
| M2-t | `Decision` drops the clicker | U30, U35 |
| M2-u | Worker regex drops `a` | U40, U41, U42 |
| M2-v | `CLOUD_ACTION_ID_RE` widened to include `a` | U31 |
| M2-w | Worker refused-click log removed | U43 |
| M2-x | poll interval 30 changed to 10 | U27 |
| M2-y | `parse_command` accepts backtick and non-ASCII for CARD commands | U2, U4 |
| M2-z | admin Deny keeps its slot | U28 |
| M2-aa | poll runs while idle | U27b |
| M2-ab | execute does not re-check the requester's role | U19b |
| M2-ac | terminal `allowed` written before re-validation | U35b |
| M2-ad | card-post failure leaves the pending record | U36b |
| M2-ae | strict parse applied to `ask` | U4b |
| M2-af | lifetime 600 | U28, U15, U26 |

## Child 2 Acceptance

```yaml
must:
  - id: M1
    text: "A Slack Events message (top-level, thread reply or orphan reply, with or without bot_id, app_id or client_msg_id) that names a CARD-class command (argocd-upgrade, cleanup-stale-sandbox confirm, an admin-level k3dm target), in any alias or slash-prefixed form, posts an Approve/Deny card and runs nothing."
  - id: M2
    text: "Only an Approve click by an allowlisted admin (the requester or another admin) runs the stored command, once, before the card expires (300 seconds), after re-validation, a re-check of Rule H, the clicker's role and the requester's current role."
  - id: M3
    text: "The gate and the handler parse CARD-eligible commands identically; a CARD-eligible command that cannot be parsed exactly, has characters outside printable ASCII or a backtick, or is over 300 characters gets no card and runs nothing; ask, claude, codex, gemini and job-id commands keep their existing parsers."
  - id: M4
    text: "The card shows the whole command, provider, dry-run flag, requester and role, and expiry; a command too long to show is refused."
  - id: M5
    text: "Cloud-bridge approvals are unaffected: the bridge neither drains nor deletes admin approvals."
  - id: M6
    text: "ACG cluster-up, cluster-down, cluster-resume and kill, reader commands and agent commands run with no card; ACG lifecycle and kill write one audit line each."
  - id: M7
    text: "Each card step writes exactly one audit line (requested, one terminal allowed or denied with a reason) joined by card_id and naming sender and clicker; no allowed line is written for a run that re-validation refused; a card-post failure leaves no pending record; every refused Worker click writes one log line from a fixed five-word vocabulary."
  - id: M8
    text: "The webhook calls the drain only while one of its cards is pending, every 30 seconds; with nothing pending it makes no call."
must_not:
  - id: N1
    text: "A message must not run a CARD-class command."
    red_on_pre_fix: "U5, U6, U7 (pre-fix runs the command at once)"
  - id: N2
    text: "A click by a non-admin, a wrong nonce, a second click, an expired card, a deny or a click with no decision must not run anything; a failed save or a restart must not allow a replay."
    red_on_pre_fix: "no pre-fix code exists for the store; red against mutants M2-b to M2-e, M2-i, M2-k, M2-q"
  - id: N3
    text: "The approved flag must not be reachable from an Events message body."
    red_on_pre_fix: "red against mutant M2-h (U12)"
  - id: N4
    text: "A reader must not obtain a privileged card; an invalid command must not get a card."
    red_on_pre_fix: "red against mutants M2-r, M2-s (U8, U9)"
  - id: N5
    text: "CLOUD_ACTION_ID_RE must not match an admin id."
    red_on_pre_fix: "green pre-fix by construction; red against M2-v (U31)"
  - id: N6
    text: "Execution must not use the click payload."
    red_on_pre_fix: "red against M2-f (U18)"
  - id: N7
    text: "The webhook must not poll the drain when none of its cards is pending."
    red_on_pre_fix: "no pre-fix poller exists; red against M2-aa (U27b)"
  - id: N8
    text: "The tests must not reach a real spawner."
    red_on_pre_fix: "U1 canaries; the verifier shows the recorders were hit"
evidence:
  - id: E1
    proves: "Parse, gate, store, click rules, restart safety, drain schedule and audit lines, offline under the spawner guard; mutants red; each no-longer-runs test paired with the Approve-click control U13."
    kind: offline
    intent: "You asked that a message posted as you cannot run the listed admin commands by itself. This proves a message only asks, only an allowlisted admin's click runs it, once, within five minutes, the webhook asks Cloudflare for clicks only while a card waits, and every step is recorded. It does not cover ACG commands (they run with an audit line), agent commands or slash commands."
  - id: E2
    proves: "Live after the promote and the Worker deploy: the operator sends cleanup-stale-sandbox confirm (or an admin k3dm target), sees the card, presses /hermes-auth then Approve, the job runs once; a second click does nothing; a card left alone expires after 5 minutes; the audit file holds requested and allowed lines sharing one card_id; a read-only count of the Cloudflare KV list calls of that day is shown."
    kind: live
    intent: "Confirms the card, the re-auth step, the Worker and the webhook poller work together on the real system, shows who asked and who approved, and shows the poller stayed far under the Free plan's daily list limit."
interface:
  - "Events: _handle_thread_command(job_id, command, role, channel_id, user_id=, approved=) with approved passed only by _handle_approved_command"
  - "Worker: POST /slack/interactivity, GET and DELETE /hermes/approvals"
  - "scripts/lib/webhook/admin_gate.py: parse_command, classify, canonical"
  - "scripts/lib/webhook/admin_approval.py: admit, decide, load, save, render_card"
```

## Child 2 Files (one full repo path per row)

| File | Change |
|------|--------|
| `scripts/lib/webhook/admin_gate.py` | new, pure |
| `scripts/lib/webhook/admin_approval.py` | new, pure |
| `scripts/lib/webhook/policy.py` | `_audit_remote_action` keyword-only `clicker_id`, `card_id` |
| `bin/k3dm-webhook` | `approved` keyword-only parameter, gate per CARD branch, shared parse in the `k3dm` and cleanup branches, drain thread (polls only while pending), `_handle_approved_command`, store path, rollback on card-post failure |
| `workers/slack-relay/index.js` | `HERMES_ACTION_ID_RE`, interactivity branch for `a` ids, refused-click log line with the five-word vocabulary |
| `bin/k3dm-webhook-doctor` | presence-only check of the existing drain URL and Keychain item |
| `docs/howto/slack-slash-commands.md`, `docs/architecture/cloudflare-slack-relay.md`, `docs/architecture/cloud-bridge.md` | card section, interactivity flow, one row for the admin store |
| `scripts/tests/bin/test_webhook_admin_gate.py`, `scripts/tests/bin/test_admin_approval.py`, `scripts/tests/bin/test_webhook_audit_trail.py` | new |
| `workers/slack-relay/test/relay.test.mjs` | U40 to U45 |
| `scripts/tests/bin/test_webhook_stale_cleanup.py` | EXISTING, changes (Neon B3): `:297-302` and `:347-355` call `_handle_thread_command` unapproved with CARD-class commands (cleanup confirm); the ones expecting a job to start pass `approved=True`, the ones expecting a card assert the card |
| `scripts/tests/bin/test_webhook_cluster_status_thread.py` | EXISTING, changes: `:277-308` (the admin command loop at `:306`) updated the same way for any command that is now CARD; `cluster-status` and read-only entries unchanged |
| `scripts/tests/bin/test_webhook_thread_dispatch.py` | EXISTING, changes: `:143-163` (admin `k3dm` and `argocd-upgrade` calls) pass `approved=True` where a job is expected; `:116` (`cluster-up --trust-vault-ca`) and `:238`, `:271` (`cluster-up aws`) stay unchanged because ACG lifecycle is RUN |
| `scripts/tests/bin/test_webhook_thread_actor.py` | EXISTING, changes: `:89-98` (`k3dm test-all confirm`) passes `approved=True` |
| `scripts/tests/bin/test_webhook_make_lock_release.py` | existing `:82` (`k3dm test-all`, RUN) unchanged |
| `scripts/tests/bin/test_cloud_approval.py`, `scripts/tests/bin/test_cloud_bridge.py` | must stay green; nothing changes |
| `memory-bank/activeContext.md`, `memory-bank/progress.md` | status lines |

## Child 2 Contract readers

- `_handle_thread_command` callers: `_run_thread_command_guarded` (`bin/k3dm-webhook:1357`, unchanged: no `approved`), `_handle_approved_command` (new), tests `test_webhook_thread_dispatch.py:91,108,116,127,135,158,170,238,271`, `test_webhook_make_lock_release.py:82`, `test_webhook_thread_actor.py:52-93`, `test_webhook_stale_cleanup.py:297,322,348`, `test_webhook_cluster_status_thread.py:258,306`; monkeypatched in `test_webhook_thread_broadcast.py:81,110,135`.
- `HERMES_ACTION_ID_RE` (`workers/slack-relay/index.js:4`) and `handleInteractivity` (`:253-310`): change; tests `relay.test.mjs:63-66,93-104,106ff`.
- Readers of the KV drain: `bin/k3dm-hermes:326-335`, `bin/k3dm-dispatch-recover:217-267`, `bin/k3dm-cloud-bridge:745-751` (`CLOUD_ACTION_ID_RE`; deletes every id its `decide` drops, so its pattern must never match an admin id). Rev-2 line numbers; re-grep at dispatch.
- Writers of approvals: the Worker only. New reader: the webhook poller; it reuses the existing drain URL variable and Keychain item, so there is no new credential.
- `cloud_approval.py` readers: `bin/k3dm-cloud-bridge:34,697`, `test_cloud_approval.py`: no change.
- Audit: new fields, same writer as child 1; no reader.

## Rules, What NOT to do, Definition of Done

- Rules: the child-1 Rules apply, including the spawner guard, one heavy test command at a time with `nice -n 15`, and exact old/new blocks proven on a scratch copy before dispatch.
- What NOT to do: do not modify `cloud_approval.py` or `CLOUD_ACTION_ID_RE`; do not decide anything on `bot_id`, `app_id`, `client_msg_id`; do not execute from the click payload; do not put Hostinger or hub teardown, or `cluster-up hostinger`, behind a card; do not add `approved` to `_run_thread_command_guarded`; do not poll when nothing is pending; do not add a credential; do not render the command in the confirm dialog.
- Definition of Done: as child 1, with U1 to U46, mutants M2-a to M2-af, the doctor check, and live evidence E2.

## Residual risk (release notes)

- An agent with computer use on the operator's Mac can run `/hermes-auth` and click Approve in the real Slack client as the operator.
- Forged messages can fill the three pending slots for five minutes and exhaust ten cards an hour; an admin Deny frees a slot at once and each refused admission is audited.
- Forged messages are indistinguishable from typed ones; ACG lifecycle and `kill` run on a forged message by decision, bounded by the audit line.

## What is not done in this rev (honest status)

- No exact old/new code blocks for the gate, store, drain, handler edits or Worker edits.
- No scratch-copy run: no must_not shown red on pre-fix code, no mutant run. The M2 expected-red lists are design, not proof.
- The four existing suites' edits are named with line numbers (re-grepped at `4660b965`) but their exact new lines are not written.
- The Free-plan figure was not re-read in this rev (see the Budget line).

## Child 2 Open questions

None left from the seven; two remain for the operator at dispatch time: (a) after child 1 lands, re-grep the drain readers (rev-2 line numbers); (b) whether `argocd-upgrade` without `confirm` (a preview stage) should be RUN instead of CARD (rev 2 carded all stages; kept).
