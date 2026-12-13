# Child 1 (rev 6): Slack teardown of Hostinger and the hub is console-only, Hostinger bring-up is console-only, no preview from Slack, every Slack lifecycle attempt that reaches the webhook is audited

**Status:** LANDED — `00c82d56` on `k3d-manager-v1.50.0` (2026-12-13, dispatch `slack-admin-c1-console-only`, Luna; offline_tested); not live until the hub update, the Cloudflare Worker half until the v1.50.0 merge
**Priority:** P1 (child 1 of the bug `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`; blocks the v1.50.0 release)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-13 (only the Cloudflare Worker half of E2, after the v1.50.0 merge)
**Prior art:** `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md` (parent; rev 2 of this child was inside it) — read, same root cause

**Status of this spec:** rev 6, READY; lands alone, before child 2
**Intent approval words:** "approved" (2026-12-13, to: "Do you approve the three Slack checks and my advice on all five questions, so Luna can build the Slack fix?"; the operator was told that `cluster-down gcp` in E2 really runs and is only sent when that sandbox is already gone or may be lost)
**Intent approved:** operator, 2026-12-13
**Approval:** operator, 2026-12-12, verbatim, in the parent doc:
1. "cluster_down hostiger or hub should be execute from console (my labtop) never from slack". Hard rule (layer 2): tearing down Hostinger or the hub is refused on every Slack path, with or without an Approve click.
2. "if someone or agent execute /cluster down from slack then we should record down and identify who issues command for security audit". Every Slack-originated lifecycle attempt, allowed or refused, writes one audit line naming who sent it.
3. "AWS, Azure, and GCP are on ACG, which is our throwaway plaform. it should be fine to bring them down but audit trail is still needed". `cluster-down aws|gcp|az` stays allowed from Slack.
4. "of cause this will change if we have real Cloud from those provider but for now it is like this". The allowed set is one named constant.
5. Child-2 answers (2026-12-12), items that belong to this child: "4. if we only allow cluster-down hostiger from laptop console tthen is there a chance we need to run cluster-up from slack? does cluster-fresh can damnage hostiger?" and "those three go with your recommendation". Resolved as: `cluster-up hostinger` is refused from Slack with the console command in the text; `cluster-refresh hostinger` and the aws, gcp, az forms stay on Slack. Decision 6 ("ACG cluster-up/down/resume and kill run without a card, each with one audit line") puts an allowed audit line on `cluster-up`, `cluster-resume` and `kill`.

**Rev 6 rulings.** Rev 5 was reviewed once more (`docs/assets/2026-12-13-slack-admin-child-1-r5-astra-review.md`, NOT READY: no teardown route for Hostinger or the hub was found, five smaller promises broke). The rulings below came from the spec owner's brief for this revision. They are not operator approvals; the operator approved the intents and the five questions on 2026-12-13 from a plain summary. Every rev 5 ruling (no preview, deploy order, audit gaps, one token rule, refusal route) still holds and is described in the sections below.

1. `dry_run` present with any value other than `false` is one shared check, an audited 400 before anything starts, for `/api/v1/cluster` (kill included), `/api/v1/cluster-resume` and `/api/v1/argocd-upgrade`.
2. Events `cluster-resume` uses the same token parser as up and down and accepts exactly one of `aws`, `gcp`, `az`; `cluster-resume aws hostinger` and `cluster-resume aws dry-run` are refused and audited. The rev 5 note that said otherwise is gone.
3. The inherited-preview guard also recognises `K3DM_DEPLOY_DRY_RUN`, a real alias (`bin/cluster-up:43`, `bin/cluster-down:35`, `scripts/lib/system_overrides.sh:7-12`). Both names refuse on any value other than empty or `0`; every script reads exactly `== "1"`, so the guard refuses a superset of what the scripts would treat as a preview and lets the same two values (empty, `0`) through that they do.
4. A kill of a running or detached job: a failed signal leaves no marker, so a retry (also after a webhook restart) sends again. The readers of `kill_requested` decided the order (Facts): the runner of a running job reads it at exit, so the marker is written first and removed again if the signal fails, by one helper (`_signal_job`) used by the Events kill, the API kill and the detached kill. The fast-exit race has its own test.
5. Text fields must be encodable as UTF-8 (a lone surrogate is an audited 400 before any job directory exists), in the same shared check as the type check.
6. If the marker cannot be written the attempt is still audited as allowed, the error is logged, no exception escapes, and a later retry may send the signal again (a limit, below).
7. Events validate the original text: a leading or trailing non-ASCII space or control character refuses `cluster-down`, `cluster-up` and `cluster-resume` like one in the middle. No other command's text changes.
8. The refusal route checks the keys of the request as the client sent them, before the server adds its own field.
9. Two limits are written plainly and every sentence that claimed more is corrected: a request refused by the rate limiter has no audit line, and a top-level `/down hub` message from an allowlisted person is not a known command, so nothing runs and nothing is recorded.

Then one look for the same pattern as rulings 1 and 2 (a rule applied to up and down but not to resume, upgrade or kill); what was checked is in the Notes.

**Branch:** `k3d-manager-v1.50.0`
**Risk:** high (this spec's subject can uninstall k3s on a public host and delete the hub)
**Implementer:** Luna; child 2 depends on this child
**Verifier:** Claude offline; live evidence by the operator after a promote, and for the Worker after the merge to `main`

## What this child does, in plain words

- A Slack message can no longer tear down Hostinger or the hub, by any route. It can no longer bring Hostinger up either, and the ArgoCD ACG upgrade can no longer bring up whatever provider the webhook's environment names (it now brings up `k3s-aws` only). The reply tells the sender the command to type at the laptop console.
- `cluster-down aws`, `gcp` and `az` still work from Slack, and each one now tears down the provider it names (before, `gcp` and `az` tore down whatever the webhook's default provider was).
- A teardown started from Slack cannot be changed by the listed variables the webhook happens to carry. Variables outside the list still reach `make` (the scrub is a denylist; see Facts).
- Every Slack lifecycle attempt (`cluster-down`, `cluster-up`, `cluster-resume`, `kill`, `argocd-upgrade`) that reaches the webhook's command handling, allowed or refused, on Events or the API, and every known command from a sender who is not allowlisted, writes one line to the audit file naming the Slack account, the channel, the path, the decision and the reason. A refusal the Worker makes on its own is reported to the webhook and recorded the same way. Two attempts leave no line (Known limits): a request the rate limiter refuses, and a top-level `/down hub`-style message, which is not a known command and does nothing.
- Slack and the API cannot start a preview, on any lifecycle route (cluster, kill, resume, ACG upgrade). A dry-run word is refused with the console text (a preview of `up` still changes the cluster: `make up` goes on to `make observability` and `make platform-ops` after the bring-up script's dry run), and a webhook whose own environment carries `DRY_RUN` or `K3DM_DEPLOY_DRY_RUN` (anything but empty or `0`) refuses to start a job and says why.
- `cluster-refresh hostinger` and the ACG commands stay on Slack. Nothing here depends on message fields such as `bot_id`.

## The git-diff guard test of `slack_slash_commands.bats` is expected red until the work is committed

The guard test ("the hostinger-status API stays while protected webhook files remain unchanged", numbered 8 in the file as it stands after this change) runs `git diff --name-only` over four files and requires empty output. `git diff --name-only` lists only unstaged edits. While a worker's edits to `bin/k3dm-webhook` and `scripts/lib/webhook/policy.py` are uncommitted the test is `not ok 7`; once they are committed (or staged) it passes, and `bin/k3dm-codex-dispatch land` runs tests on a clean tree. This revision does not touch the test body. The worker is told: that test is expected red until commit, and that is not a failure of the work. Proof is under "Proof run" (red on the dirty tree, green on the same tree committed in a scratch repository).

## Rev 6: every review finding, and the test that covers it (red on rev 5) or the reason it was rejected

| Finding | What it was | Covered by | Mutants |
|---|---|---|---|
| Astra B1 | `dry_run:true` on the API resume and ACG upgrade returned 202 and queued; on a kill it sent a signal. | One shared check in the response wrapper: `test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade` (36 cases), positive control `test_api_dry_run_false_or_absent_is_the_positive_control_on_kill_resume_and_upgrade`; `test_api_dry_run_is_refused_unless_it_is_false_and_nothing_starts` still covers up and down | M5-76, M5-77 |
| Astra B2 | Events `cluster-resume aws dry-run` queued a job and recorded `allowed`. | `test_events_cluster_resume_takes_exactly_one_provider_and_audits_every_refusal` (9 texts), positive control `test_events_cluster_resume_with_one_provider_still_queues_as_the_positive_control`, `test_resume_provider_wants_exactly_one_sandbox_provider_and_names_a_console_word_for_the_audit` | M5-78, M5-91 |
| Astra B3 | `K3DM_DEPLOY_DRY_RUN=1` is the scripts' own alias of `DRY_RUN` and bypassed the guard (reasoning only in the review; proved here by test and by the readers listed under Facts). | `test_either_inherited_preview_variable_stops_every_job_that_runs_make_up_or_down`, `test_an_inherited_preview_variable_set_to_zero_or_empty_is_not_a_preview` (positive control), `test_the_inherited_preview_guard_refuses_whatever_the_scripts_would_treat_as_a_preview` (reads the scripts' conditions and compares every value) | M5-53, M5-79, M5-80 |
| Astra B4 | A failed kill signal on a running job left a marker that survived a restart; the retry answered `already_requested` with no signal and the watcher could escalate the stale marker. | `test_a_failed_kill_signal_leaves_no_marker_and_a_retry_sends_again_even_after_a_restart` (Events and API, then a simulated restart and a detached retry), `test_a_failed_signal_does_not_remove_a_marker_that_an_earlier_kill_wrote`; the readers decided the order, and `test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed` (passes on rev 5 and on the fix) guards against the obvious wrong fix of writing the marker after the signal | M5-81 to M5-84 |
| Astra B5 | A lone surrogate in `response_url` raised `UnicodeEncodeError` after the job directory was created and left no audit line. | `test_text_fields_that_cannot_be_encoded_get_one_audited_400_before_any_job_directory_exists` (16 cases), `test_a_job_id_or_chart_version_that_cannot_be_encoded_is_the_same_audited_400`, positive control `test_text_fields_with_ordinary_non_ascii_letters_are_still_accepted_as_the_positive_control` | M5-55, M5-85 |
| Astra SHOULD 1 | A marker that could not be written after a successful signal lost the audit line and let a retry signal twice. | `test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill`, `test_a_running_jobs_marker_that_cannot_be_written_does_not_stop_the_kill` | M5-86, M5-87 |
| Astra SHOULD 2 | Events stripped a trailing non-ASCII space before the check: `cluster-down aws` plus U+0085 queued aws. | `test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end` (42 cases), positive control `test_events_still_queue_a_lifecycle_command_with_ascii_space_at_either_end`, `test_events_leave_the_text_of_every_other_command_stripped_as_before` | M5-88, M5-89 |
| Astra SHOULD 3 | The refusal route accepted a client-supplied `_source_command` because the server added its own before the keys were checked. | `test_slack_refusal_route_refuses_a_client_supplied_source_command_key_before_the_server_adds_its_own` | M5-90 |
| Astra SHOULD 4 | A rate-limited request and a top-level `/down hub` message leave no audit line. | Not fixed (ruling 9): written plainly under Known limits of the audit, in the how-to and in M6; every sentence that claimed more is corrected. | - |


## Facts the spec rests on (read-only, repo at `6be73197`)

- Events path: `_slack_message_is_command_candidate`; the allowlist check returns before any audit; role comes from the user id; three call sites of `_run_thread_command_guarded` each end in `_handle_thread_command`.
- `_parse_cluster_args` (first provider token wins, so `cluster-down hostinger aws` ran Hostinger) is deleted with the dry-run feature; the decision uses `classify_down` and `classify_up`.
- Bare `down` and `up` are not in `_THREAD_COMMANDS` or `_STANDALONE_CMDS`, so they are ignored; the aliases that run are slash-prefixed (`/down ...` as a thread reply, `/cluster-down ...` at top level).
- `Makefile`: `CLUSTER_PROVIDER ?= k3s-aws`; `make up` with `k3s-hostinger` runs `deploy_cluster`; `make down` with `k3s-hostinger` runs `destroy_cluster --confirm`. Before this change `_run_upgrade` stage `acg` ran plain `["make","up"]` with the inherited environment, so a webhook started with `CLUSTER_PROVIDER=k3s-hostinger` brought Hostinger up from `/argocd-upgrade <v> acg` (Astra B1, confirmed in the code).
- `_posix_spawn_job` runs `/bin/bash -c "cd ... && cmd"` when `cwd` is given, so `BASH_ENV` and `ENV` are read by that shell; both are in the scrub list now.
- `make` treats a command-line `CLUSTER_PROVIDER=...` as an override of the environment, so the pin on the command line is what makes the listed variables harmless; the scrub is the second layer.
- API: the policy check runs first (403 for a `cloud-runner` outside `cluster-down@aws`). With `trust_vault_ca: true` the policy name was `cluster-trust-vault-ca` whatever the action; it is now that only for `action=trust-vault-ca` or `action=up` with the flag.
- Existing broadcast tests pin `_handle_thread_command`'s call shape (`test_webhook_thread_broadcast.py` expects kwargs `{"user_id": "U1"}`), so the audit context travels in a thread-local, not an argument.
- The Worker passes the Slack user id to the webhook as `slack_user_id` in the body and `channel_id` in the payload. The audit function reads both from the body when the caller gives none.
- On the API path the account is asserted by the bearer-token holder; on Events it is the Slack account that posted. Neither identifies the person or agent at the keyboard.
- A preview of `up` is not a preview. `make up` (Makefile `up` target, about lines 206 to 219 at `6be73197`) runs `bin/cluster-up`, whose `DRY_RUN` mode only skips its own provisioning, and then `$(MAKE) observability` and `$(MAKE) platform-ops` unconditionally (the second reads and applies `deploy/hub`). `bin/cluster-up --trust-vault-ca` has its own trust path (`bin/cluster-up` lines 151 to 174 and 460 to 466 as Astra read them) that a dry flag does not stop. So a "dry" `up` changes the hub, and the feature is removed from Slack instead of being narrowed (operator question 1).
- The pre-fix Worker posts the webhook's HTTP 400 text back to the sender (`workers/slack-relay/index.js` at `6be73197`, the `relay` helper, read by Fable), so a new webhook refusing an old Worker's relay is visible to the sender.
- Readers of `kill_requested` at `6be73197` (grep over `bin/`, `scripts/`, `workers/`): `commands.set_status` (`scripts/lib/webhook/commands.py:61`) turns a finishing job's `success`, `failed` or `delivery_failed` into `killed` when the marker exists, and the runner of a running job calls it when its process exits, so for a running job the marker must exist before the process can exit; `_watch_detached_tick` (`bin/k3dm-webhook` around 1988) reads the marker to choose `killed` over `lost` and its time to escalate to SIGKILL after the grace period; `_clear_stale_jobs` (around 2095) reads it to mark a detached job `killed` after a restart; `_request_detached_kill` reads it to answer a repeat. Rev 5 wrote the marker before the signal on the running path and after it on the detached path; Astra showed that a failed signal on the running path left a marker that survived a restart and turned a retry into `already_requested` with no signal. Writing the marker after the signal (the obvious fix) would let a job that exits at once be recorded `failed`, so the order is marker first, removed again if the signal fails (and only if this request created it).
- The inherited preview variables: `bin/cluster-up:43-45` and `bin/cluster-down:35-37` set `DRY_RUN=1` when `K3DM_DEPLOY_DRY_RUN` is `1`; `scripts/lib/system_overrides.sh:7-12` defines `_dry_run_active` as `DRY_RUN == 1` or `K3DM_DEPLOY_DRY_RUN == 1`; `bin/cluster-down:99,104` read both; `scripts/k3d-manager:531` exports the alias; `scripts/plugins/hub_snapshot.sh:102` sets both to `0`. Every reader compares with `"1"`; `0` and empty are off. The `Makefile` `up` target then runs `observability` and `platform-ops` whatever the variables say.
- Do not run `make down` or `make -n down` anywhere (`-n` still runs the teardown recipe).

### Every spawn of `make` or a cluster script in the webhook (Astra B1 ruling: what each does, what changes)

| Site | What it spawns | Provider pinned? | Environment | Change |
|------|----------------|------------------|-------------|--------|
| `lifecycle.py` `_run_make_target` | allowlisted `make --no-print-directory <target>` for `/k3dm` and `/api/v1/make` | no provider argument is accepted for these targets (`MAKE_TARGETS`; pinned by `test_k3dm_passthrough_has_no_teardown_target`) | `{**os.environ, ...}` | none |
| `lifecycle.py` `_run_upgrade`, stage `acg` | was `make up` | NO (inherited) | inherited | now `make up CLUSTER_PROVIDER=k3s-aws`, `scrub_env` |
| `lifecycle.py` `_run_cluster`, `up` | `make up CLUSTER_PROVIDER=k3s-<p>` (or `./bin/cluster-up --trust-vault-ca`) | yes, on the command line | inherited | none (first-statement refusal added; a command-line variable overrides the environment) |
| `lifecycle.py` `_run_cluster`, `down` | was `make down CLUSTER_PROVIDER=k3s-hostinger` or `make down KEEP_LOCAL=1` | Hostinger yes, others NO | inherited | now only `down_argv(provider)` for aws, gcp, az, with `scrub_env`; the Hostinger branch is deleted |
| `lifecycle.py` `_run_cluster_resume` | `make up CLUSTER_PROVIDER=k3s-<p> K3DM_RESUME=1` | yes | inherited | first-statement refusal for anything but one of aws, gcp, az; spawn unchanged |
| `lifecycle.py` cluster-refresh capture spawns (`bin/cluster-refresh` and `make refresh CLUSTER_PROVIDER=k3s-hostinger`) | reconcile and status, not teardown or bring-up (Fable read them) | yes | inherited | none |
| `bin/k3dm-webhook` `_run_stale_sandbox_cleanup` | the local `bin/cleanup-stale-sandbox` script | n/a | inherited | none (pinned by `test_cleanup_stale_sandbox_spawns_only_its_local_script`) |

A permanent test (`test_every_make_up_or_down_argv_in_the_webhook_names_its_provider`) walks every list literal that starts `["make", "up"|"down", ...]` in `bin/k3dm-webhook` and `scripts/lib/webhook/*.py` and requires a `CLUSTER_PROVIDER=` element; it is red on the pre-fix `["make","up"]` and `["make","down","KEEP_LOCAL=1"]`.

## Behaviour, by path

| Path | Old | New |
|------|-----|-----|
| Events `cluster-down ...` (top-level, thread reply, orphan reply, slash-prefixed `/down ...`) | queues for `hostinger`; first provider token wins; hub or unknown gets "Name the cluster" | first statement of the branch: `classify_down` over the lower-cased tokens after the command word. `console` (any token is `hostinger`, `k3s-hostinger`, `hub`, `k3d`; first wins): console text, audit `denied` reason `console-only`. `unavailable` (anything not exactly one of aws, gcp, az): unavailable text, `denied` reason `not-from-slack`. `preview` (any dry-run word, checked after the console words): the preview text, `denied` reason `not-from-slack`. `usage` (no token): usage text, `denied` reason `usage`. `ok`: running-job check (`denied` reason `job-running`), queue, `allowed`. No lifecycle job (a job directory with an `action` file, or a worker thread) on any refusal; the existing reply anchor and dispatch thread may exist |
| Events bare `down ...` | ignored | unchanged and pinned; no audit line (it is not a command) |
| Events `cluster-up ...` | queues any provider and any extra word; default Hostinger label under the trust flag | `classify_up`: a Hostinger word anywhere: console text (`make up CLUSTER_PROVIDER=k3s-hostinger`), `denied` `console-only`. Any dry-run word: the preview text, `denied` `not-from-slack`. Exactly one of aws, gcp, az: queued. Exactly `--trust-vault-ca` or `trust-vault-ca` (and no dry word): trust-only, queued, labelled `trust-vault-ca`, notice "Vault CA trust on the hub Mac only (no cluster is brought up)" and no mention of Hostinger. Anything else (`cluster-up aws gcp`, `cluster-up aws dry_run`, `cluster-up aws --trust-vault-ca`, `cluster-up hub`): usage text, `denied` `usage` |
| Events queued notices | "lab sandbox only" for any provider | `... (<provider>) — ACG lab sandbox (Hostinger and the hub are not affected) — queued — job <id>`; `cluster-up` says `ACG lab sandbox (<provider>)` |
| Events `cluster-resume` | spawned for the first token whatever followed it | the token parser of up and down (`command_args`, then `resume_provider`): exactly one of aws, gcp, az queues; a Hostinger or hub word anywhere, a dry-run word, a second token, a trust flag or any other whitespace or control character is refused with the resume usage text, `denied` `usage`, the provider label of a console word kept for the audit |
| Events `cluster-down`, `cluster-up`, `cluster-resume` text | the text was stripped of every Unicode space before it was checked, so `cluster-down aws` followed by U+0085 queued aws | the original text is checked: a non-ASCII space or control character at either end refuses like one in the middle (`denied` `not-from-slack` for down, `usage` for up and resume); ASCII space, tab and newline at the ends are still fine; other commands keep the stripped text |
| Events `cluster-resume`, `kill`, `argocd-upgrade` | no audit line | one line per attempt: `allowed` after the job is queued or the signal sent; `denied` with `usage`, `job-running`, `no-such-job` or `signal-failed` otherwise. A kill whose signal raises now answers "Kill not sent" (it used to say sent) |
| Events, sender not allowlisted, text is a known command or a slash-prefixed `down`, `up` or `resume` | feedback post only | feedback post unchanged, plus one `denied` line reason `unallowlisted`; no line for other text |
| Role refusal | line without the sender | same line now carries sender and channel; the action label is `thread-<known command>` or `thread-other` |
| `_run_cluster` | see Facts | FIRST statement: `cluster_refusal(action, provider, trust_vault_ca)`; non-None sets status `refused`, posts the text once and returns, before the running-job check and the `try`; no analysis, no metrics, nothing spawned. `DRY_RUN` or `K3DM_DEPLOY_DRY_RUN` set to anything but empty or `0` in the process environment is a refusal too (status `refused`, the text names the variable and says nothing ran). For `down`: `trust_vault_ca` ignored, argv `down_argv(provider)`, environment `scrub_env(dict(os.environ))` (GUI variable never set). The Hostinger branch and the `dry_run` parameter are deleted. `cluster_refusal("up", "hostinger", True)` is a refusal; trust-only passes no provider |
| `_run_cluster_resume` | spawned for any provider | FIRST statement: refusal text for anything but one of aws, gcp, az, or for a preview variable in the environment (status `refused`) |
| `_run_upgrade` stage `acg` | `make up`, inherited provider and environment | `make up CLUSTER_PROVIDER=k3s-aws` with `scrub_env`; a preview variable in the environment fails the job with the reason in its log before anything is spawned |
| API `POST /api/v1/cluster` | accepts `hostinger`; check skipped under `trust_vault_ca`; lower-cased and split spellings passed the helper | after the policy check (403 stays first): the text fields `job_id`, `response_url`, `channel_id`, `thread_ts`, `chart_version`, `slack_user_id` must be strings that can be encoded as UTF-8 (else an audited 400 before anything else, same for `cluster-resume` and `argocd-upgrade`); `dry_run` present with any value other than `false` is the same kind of 400 for `cluster` (kill included), `cluster-resume` and `argocd-upgrade`; `api_cluster_refusal` on the EXACT provider value (no case folding, no splitting): for `down`, `hostinger`, `k3s-hostinger`, `hub`, `k3d`, and for `up`, `hostinger` and `k3s-hostinger`, give the console text and `denied` `console-only`; any other value outside aws, gcp, az gives `provider is required: one of aws, gcp, az`, `denied` `invalid-request`; `action=down` with `trust_vault_ca` is 400. Trust-only (`action=trust-vault-ca`, or `up` with the flag and no provider) is unchanged |
| API audit | one allow line written before every handler | for `cluster`, `cluster-resume` and `argocd-upgrade` exactly one line is written when the response is sent: `allowed` for a 2xx, otherwise `denied` with `invalid-request` (400), `no-such-job` (404), `job-running` (409), `console-only` (the Hostinger and hub refusals) `signal-failed` (503 when the signal raises), `already-gone` (409) or `already-requested` (a repeat kill, 202, decision `denied`). Other routes keep the allow line |
| Worker `/cluster-down`, `/cluster-up`, `/cluster-resume`, `/argocd-upgrade` | `ALL_PROVIDERS`, relays Hostinger | JS port of `classify_down` and `classify_up` (alias `azure` kept) over the untrimmed text, ASCII-whitespace token rule, refuses a dry-run word with the preview text and never sends `dry_run`; refuses with the same texts as the webhook; each refusal (including the `/argocd-upgrade` usage refusals) is reported best effort to `/api/v1/slack-refusal` through `waitUntil` and never delays the reply; a valid `/argocd-upgrade` carries `channel_id` |
| `POST /api/v1/slack-refusal` (new) | did not exist | reader role, same bearer auth, its OWN rate bucket (`slack-refusal`, the general `api` bucket is not used); body exactly `{command, reason, provider, channel_id, slack_user_id}` (any extra or missing key is 400, checked on the keys the client sent, before the server adds its own `_source_command`); `command` one of the four Worker commands, `reason` from the fixed vocabulary, `provider` one of `""`, `hostinger`, `hub`; `channel_id` and `slack_user_id` must be Slack-id shaped; invalid body 400 with no line; writes exactly one `denied` line with path `/slack/commands` built from the validated fields only; no other effect |
| `kill` of a running job (Events and API) | marker written first and kept when the signal failed | `_signal_job`: marker first (only if none exists), signal, marker removed again if the signal fails and this request created it; a failed signal answers the same "Kill not sent" or HTTP 500 and leaves no marker, so a retry (also after a restart) signals again; a marker that cannot be written is logged and the signal is still sent |
| Detached `kill` (Events and API) | marker written first; a retry could answer 202 without a signal | the same `_signal_job` under `_JOB_OVERLAP_LOCK`; `PermissionError` and other `OSError`: 503, no marker, a retry sends again; `ProcessLookupError`: 409 `process is already gone`, no marker; a repeat after success: 202 `already_requested`, no signal, audit `denied` `already-requested`; a marker write failure after a successful signal is logged, the attempt is `allowed`, and a retry may signal again |
| `cluster-refresh hostinger`, `cluster-status`, `/k3dm`, `cleanup-stale-sandbox`, cloud requests | see rev 2 | no behaviour change; pinned by tests |

Exact texts (also in the module below; a test pins each):

- down usage: ``Name the cluster: `cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.``
- down Hostinger: `` `cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`. ``
- down hub: `` `cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub). ``
- down unavailable: `` `cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack. ``
- up Hostinger: `` `cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`. ``
- up usage: ``Name the cluster: `cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack.``
- resume: `` `cluster-resume` from Slack accepts exactly one of `aws`, `gcp`, `az`; nothing ran. ``
- preview: ``A dry-run word is not available from Slack: a preview of `up` still changes the cluster (`make up` goes on to the observability and platform-ops steps). Run any preview from the operator's laptop console.``
- inherited preview variable (`<NAME>` is `DRY_RUN` or `K3DM_DEPLOY_DRY_RUN`): ``<NAME> is set in the webhook's environment, so this command would run as a preview and still change the cluster; nothing ran. Unset <NAME> and restart the webhook.``
- API dry_run: ``dry_run is not available from the API; run any preview from the operator's laptop console``

## Audit (child 1)

One `_audit_remote_action` call per attempt through the existing writer. New keyword-only parameters `slack_user_id`, `channel_id`, `source_id`, `decision`, `provider`, `provenance`. When the caller gives no sender or channel (the API route), the validated values from the relayed body are used. Existing keys stay. `provider`, `request_action`, `source_command` and (rev 4) `actor` and `action` pass through `audit_vocab` labels: fixed vocabularies for the first three, shape checks for the last two (`actor`: `[A-Za-z0-9][A-Za-z0-9:_.@-]{0,79}`, `action`: `[a-z0-9][a-z0-9:_.-]{0,63}`; anything else becomes `other`). `source_command` keeps `direct-api` and `unknown`. Slack ids pass a regex and become `other` when invalid. No message text, no raw provider or command values; `bot_id`, `app_id`, `client_msg_id` and `bot_profile` appear only as presence booleans.

Known limit of the shape labels: a lowercase, shape-valid free word in `action` (for example an unlisted `make:<word>` name) still passes; the test canary is upper-case and becomes `other`. The claim is "listed fields are labelled", not "no free text anywhere". Directory mode `0700`, file `0600` through `os.open` (`O_NONBLOCK`, `O_NOFOLLOW`) plus `fstat` (regular file only) plus `fchmod`; a failure to narrow is logged once with the path only and the line is still written; every exception on the write path is swallowed, so an audit failure never blocks a refusal or a command. "Identify who" means which Slack account: on Events the account that posted; on the API the account the caller put in the body.

| Attempt | Line | Written at |
|---------|------|------------|
| Events: sender not allowlisted, command text or slash-prefixed down/up/resume | `denied` reason `unallowlisted` | the unallowlisted branch |
| Events: role refusal | `denied` reason `requires <role>` | the existing site, now with sender |
| Events `cluster-down`, `cluster-up`, `cluster-resume`: usage, console, unavailable, job running | `denied` reasons `usage`, `console-only`, `not-from-slack`, `job-running` | the branch |
| Events `cluster-down`, `cluster-up`, `cluster-resume`, `argocd-upgrade` queued; `kill` signalled | `allowed` | after the job is created or the signal sent |
| Events `kill`, `argocd-upgrade` refused | `denied` `usage`, `no-such-job`, `signal-failed`, `already-gone`, `already-requested` | the branch |
| API wrongly typed text field | `denied` `invalid-request`, before any job directory | the response wrapper |
| API `cluster`, `cluster-resume`, `argocd-upgrade` | one line per response, decision from the status | the response wrapper |
| API other routes | the existing allow line, now with sender and channel | existing |
| Worker refusal (including `/argocd-upgrade`) | one `denied` line via `/api/v1/slack-refusal` | the report route |

Retention: the audit file is local to the hub host, has no reader in the repo (grep under Contract readers), no rotation and is writable by the webhook's own user. Rev 3's claim about Cloudflare Worker log retention is removed: the Worker no longer relies on its own log, it reports to the webhook. The report is best effort: if the Worker cannot reach the webhook the refusal reply still goes out and no line is written (open question 2).

### Known limits of the audit (ruling 9; not fixed here)

- A request the rate limiter refuses (HTTP 429, on the general `api` bucket or the `slack-refusal` bucket) is answered before any handler runs and has no audit line, so a flood can be answered without being recorded. Pinned by `test_a_burst_of_refusal_reports_does_not_rate_limit_the_next_api_call` for the answer; the missing line is stated here, not tested.
- A top-level message such as `/down hub` from an allowlisted person is not one of the standalone commands (bare `down`, `up` and `resume` are not commands; only the slash-prefixed forms inside a thread run), so the Events handler runs nothing and writes nothing. No lifecycle command is reachable that way, and no line says someone tried.
- A leading U+FEFF or U+200B in front of a lifecycle word is not whitespace to Python, so the text is not recognised as a command at all (nothing runs, nothing is recorded); a trailing one is refused and recorded.
- A marker that cannot be written (full disk, wrong owner) is logged and the kill is still sent and audited as allowed; the job is then recorded `failed` or `lost` rather than `killed`, and a later retry may send the signal again.
- Rev 5 claimed every Slack lifecycle attempt is audited; that sentence is replaced everywhere (the plain words above, M6, the how-to and the architecture text) by "every attempt that reaches the command handling, except the two cases above".

### Report route cost

Production lines for the report route: about 35 (policy row 1, route row 1, audit-skip line 1, handler 15, validator 8 plus the `WORKER_COMMANDS` constant 1 plus one blank, Worker helper 3 plus 4 call lines). The route is a new path (`/api/v1/slack-refusal`), so an older webhook answers 404 and runs nothing, whichever side deploys first; the Worker never relays the refused command itself, only the command name, a reason code, one of `""`, `hostinger`, `hub`, the channel and the Slack account. Known limits, kept: a bearer holder can name any account in a report, and more than 60 reports a minute from the shared bucket window are answered 429 and dropped; there is no signing.

### Deploy order (ruling 2): what is true

Method: the real Worker source of each version (pre-fix, rev 4, this revision) ran in a `vm` context, a fixed list of slash commands went through it, and every request it made was replayed into the real webhook handler of each version (pre-fix, rev 4, this revision) with the spawner replaced by a recorder. "RUNS" means the handler queued a job; the list is the 30 commands in `mixed/cases.json` and the replay harness is `mixed/dump_worker.mjs` plus `mixed/replay.py` (in the proof tree; they are a proof run, not a repository test; the permanent guards are the Worker test that no request carries `dry_run` and the table test).

| Command text | old Worker, new webhook | new Worker, old webhook | new Worker, new webhook | rev 4 Worker, old webhook |
|---|---|---|---|---|
| `/cluster-down aws` | RUNS down/aws | RUNS down/aws | RUNS down/aws | RUNS down/aws |
| `/cluster-down gcp dry` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | RUNS down/gcp |
| `/cluster-down aws dry-run` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | RUNS down/aws |
| `/cluster-down dry az` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | RUNS down/az |
| `/cluster-down hostinger` | http 400 `cluster-down hostin | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-down hub` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-down aws hostinger` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-down hostinger dry` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-down azure` | RUNS down/az | RUNS down/az | RUNS down/az | RUNS down/az |
| `/cluster-down (empty)` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-down --trust-vault-ca` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-up aws` | RUNS up/aws | RUNS up/aws | RUNS up/aws | RUNS up/aws |
| `/cluster-up gcp dry` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | RUNS up/gcp |
| `/cluster-up aws dry-run` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | RUNS up/aws |
| `/cluster-up dry az` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | RUNS up/az |
| `/cluster-up hostinger` | http 400 `cluster-up hostinge | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-up hub` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-up aws hostinger` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-up hostinger dry` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-up azure` | RUNS up/az | RUNS up/az | RUNS up/az | RUNS up/az |
| `/cluster-up (empty)` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-up --trust-vault-ca` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-resume aws` | RUNS aws | RUNS aws | RUNS aws | RUNS aws |
| `/cluster-resume hostinger` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-resume (empty)` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, report 404 ignored |
| `/cluster-resume gcp` | RUNS gcp | RUNS gcp | RUNS gcp | RUNS gcp |
| `/argocd-upgrade 7.9.1 acg` | RUNS 7.9.1/acg | RUNS 7.9.1/acg | RUNS 7.9.1/acg | RUNS 7.9.1/acg |
| `/argocd-upgrade 7.9.1 infra confirm` | RUNS 7.9.1/infra | RUNS 7.9.1/infra | RUNS 7.9.1/infra | RUNS 7.9.1/infra |
| `/argocd-upgrade (empty)` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, sends nothing |
| `/argocd-upgrade 7.9.1 infra` | Worker refuses, sends nothing | Worker refuses, report 404 ignored | Worker refuses, one denied line | Worker refuses, sends nothing |

What is true:

- New Worker, pre-fix webhook (Worker deployed first): nothing runs that should not. Hostinger and hub teardown or bring-up, every dry-run word and every unknown extra word are refused by the Worker itself; the report gets a 404 that the Worker ignores; an allowed command (`aws`, `gcp`, `az`) relays unchanged. The new Worker never sends `dry_run`, so the pre-fix webhook cannot turn a refused preview into a real run. (Rev 4's Worker did send `dry_run: true`, and the pre-fix webhook ignored it and ran a real teardown: `cluster-down gcp dry` against the pre-fix webhook queued a real `down gcp` in the replay. That is the Astra B1 hole, closed here because the Worker no longer sends it.) Until the webhook is updated, the Events path and a direct API caller can still reach Hostinger, and nothing is audited.
- Pre-fix Worker, new webhook (webhook deployed first): the pre-fix Worker never had a dry-run word (it answers an unknown cluster itself); `cluster-down hostinger` and `cluster-up hostinger` are relayed and the new webhook refuses them with HTTP 400 and the console text (the sender sees the text, because the old Worker posts the webhook's 400 back; the Worker's own first reply, "Tearing down the permanent Hostinger app cluster", has already been shown). Nothing is torn down and the refusal is audited. A direct API caller that sends `dry_run: true` now gets 400.
- Either order is therefore safe for Slack slash commands: no order lets a Slack message tear down Hostinger or the hub or run a preview. The webhook promote is still the one that closes the Events path, the API and the audit, so the Definition of Done keeps webhook first, then Worker.
- The `/argocd-upgrade` Worker change adds `channel_id` to the relayed body and a report for refusals; the pre-fix webhook ignores the extra key (RUNS in the table) and answers 404 to the report.

Rev 6 changes no Worker file. The table above is the rev 5 replay and still describes the Worker side. The rev 6 webhook is stricter than rev 5 in four places only (dry_run on kill, resume and upgrade; extra words after a resume provider; a preview variable; the original Events text), each of which turns a request that used to run into a refusal; so no Worker version meets a looser webhook, and the order in the Definition of Done (webhook first, then Worker) is unchanged. The replay was not re-run for rev 6 (see Proof run, Not proven).

## How the blocks below were produced

Each Old block is a substring replacement: it need not start or end on a line boundary (six of them are mid-line fragments), and it must match exactly once in the file as it stands when that edit is applied. Every block was applied to a fresh clone of the repository at `6be73197` and the result was compared with the prototype tree the tests ran on (identical, byte for byte, see Proof run). The edit ids (P1, L2, B4, W1, X4, ...; the test and docs edits are `X`, `Y`, `R`, `S`, `T`, `D1` to `D5`) are the order they were applied in. Apply them in that order; each Old block must match exactly once at the moment it is applied. Run `python3 scripts/docs-regen.py` last (it rewrites the generated blocks of `docs/architecture/webhook-server.md`; edits D2 touch prose only).

### New files (copy exactly)

#### New file `scripts/lib/webhook/console_only.py`

````python
"""Slack lifecycle policy: which clusters Slack may bring up or tear down, and what it says otherwise."""

import re
import unicodedata

SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az"})
"""Only throwaway ACG sandbox providers (operator decision 2026-12-12). If a real, non-sandbox cloud account is ever attached to one of these providers, remove it from this set in the same change so its teardown becomes console-only."""

DRY_RUN_TOKENS = frozenset({"dry", "dry-run", "--dry-run", "dryrun"})
TRUST_TOKENS = frozenset({"--trust-vault-ca", "trust-vault-ca"})
K3S_NAMES = {"aws": "k3s-aws", "gcp": "k3s-gcp", "az": "k3s-az"}
CONSOLE_WORDS = {"hostinger": "hostinger", "k3s-hostinger": "hostinger", "hub": "hub", "k3d": "hub"}
UP_CONSOLE_WORDS = {"hostinger": "hostinger", "k3s-hostinger": "hostinger"}
CONSOLE_COMMANDS = {
    ("down", "hostinger"): "make down CLUSTER_PROVIDER=k3s-hostinger",
    ("down", "hub"): "make down CLUSTER_PROVIDER=k3d",
    ("up", "hostinger"): "make up CLUSTER_PROVIDER=k3s-hostinger",
}
ENV_SCRUB = (
    "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
    "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT", "BASH_ENV", "ENV",
)
REASONS = {"console": "console-only", "unavailable": "not-from-slack", "preview": "not-from-slack", "usage": "usage"}
WORKER_COMMANDS = ("/cluster-down", "/cluster-up", "/cluster-resume", "/argocd-upgrade")
WORKER_FIELDS = frozenset({"command", "reason", "provider", "channel_id", "slack_user_id"})
API_PROVIDER_TEXT = "provider is required: one of aws, gcp, az"
RESUME_TEXT = "`cluster-resume` from Slack accepts exactly one of `aws`, `gcp`, `az`; nothing ran."


def command_args(command):
    text = str(command).lower()
    if any(unicodedata.category(c) in ("Cc", "Cf", "Zs", "Zl", "Zp") and c not in " \t\n\r\x0b\x0c" for c in text):
        return None
    return text.split()[1:]


def resume_provider(tokens):
    console = [CONSOLE_WORDS[token] for token in tokens or () if token in CONSOLE_WORDS]
    if console:
        return None, console[0]
    return (tokens[0], tokens[0]) if tokens and len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS else (None, "")


def classify_down(tokens):
    if tokens is None:
        return ("unavailable", None)
    for token in tokens:
        if token in CONSOLE_WORDS:
            return ("console", CONSOLE_WORDS[token])
    if any(token in DRY_RUN_TOKENS for token in tokens):
        return ("preview", None)
    if not tokens:
        return ("usage", None)
    if len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS:
        return ("ok", tokens[0])
    return ("unavailable", None)


def classify_up(tokens):
    if tokens is None:
        return ("usage", None)
    for token in tokens:
        if token in UP_CONSOLE_WORDS:
            return ("console", UP_CONSOLE_WORDS[token])
    if any(token in DRY_RUN_TOKENS for token in tokens):
        return ("preview", None)
    if len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS:
        return ("ok", tokens[0])
    if len(tokens) == 1 and tokens[0] in TRUST_TOKENS:
        return ("trust", None)
    return ("usage", None)


def _verb(command_name):
    verb = str(command_name).lstrip("/")
    if verb == "cluster-down":
        return "down"
    if verb == "cluster-up":
        return "up"
    raise ValueError("unsupported command name")


def refusal_text(kind, value, command_name):
    verb = _verb(command_name)
    if kind == "usage":
        if verb == "down":
            return (
                f"Name the cluster: `{command_name} <aws|gcp|az>`. "
                "Hostinger and the hub are torn down from the operator's laptop console only, never from Slack."
            )
        return (
            f"Name the cluster: `{command_name} <aws|gcp|az>`. "
            "Hostinger is brought up from the operator's laptop console only, never from Slack."
        )
    if kind == "preview":
        return (
            "A dry-run word is not available from Slack: a preview of `up` still changes the cluster "
            "(`make up` goes on to the observability and platform-ops steps). Run any preview from the operator's laptop console."
        )
    if kind == "console":
        console = CONSOLE_COMMANDS[(verb, value)]
        if verb == "down" and value == "hub":
            return (
                f"`{command_name} hub` is not available from Slack. "
                f"Tear down the hub from the operator's laptop console: `{console}` (this deletes only the hub)."
            )
        action = "Tear down" if verb == "down" else "Bring up"
        return (
            f"`{command_name} hostinger` is not available from Slack. "
            f"{action} Hostinger from the operator's laptop console: `{console}`."
        )
    if kind == "unavailable" and verb == "down":
        return (
            f"`{command_name}` from Slack accepts exactly one of `aws`, `gcp`, `az`. "
            "Any other cluster is torn down from the operator's laptop console, not from Slack."
        )
    raise ValueError("unsupported refusal kind")


def down_argv(provider):
    if provider not in SLACK_TEARDOWN_PROVIDERS:
        raise ValueError("provider is not allowed for a Slack teardown")
    return ["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER={K3S_NAMES[provider]}"]


def scrub_env(env):
    return {key: value for key, value in env.items() if key not in ENV_SCRUB}


def cluster_refusal(action, provider, trust_vault_ca=False):
    tokens = [provider] if isinstance(provider, str) else []
    if action == "down":
        kind, value = classify_down(tokens)
        return None if kind == "ok" else refusal_text(kind, value, "cluster-down")
    if action == "resume":
        return None if tokens and tokens[0] in SLACK_TEARDOWN_PROVIDERS else RESUME_TEXT
    if action == "up":
        kind, value = classify_up(tokens)
        return refusal_text(kind, value, "cluster-up") if kind == "console" else None
    return "Unsupported cluster action; nothing ran."


def api_cluster_refusal(action, provider, trust_only=False):
    """Return (reason, text) for a refused POST /api/v1/cluster body, else None. Exact values only."""
    if trust_only and provider is None:
        return None
    kind, value = (classify_down if action == "down" else classify_up)([provider] if isinstance(provider, str) else [])
    if kind == "ok":
        return None
    if kind == "console":
        return (REASONS[kind], refusal_text(kind, value, f"cluster-{action}"))
    return ("invalid-request", API_PROVIDER_TEXT)


def worker_refusal_valid(body):
    return (
        set(body) == WORKER_FIELDS
        and body["command"] in WORKER_COMMANDS
        and body["reason"] in REASONS.values()
        and body["provider"] in ("", "hostinger", "hub")
        and all(isinstance(body[k], str) and re.fullmatch(r"[A-Z0-9_-]{1,32}", body[k]) for k in ("channel_id", "slack_user_id"))
    )
````

#### New file `scripts/lib/webhook/audit_vocab.py`

````python
"""Fixed vocabularies for audit lines: free text never reaches the audit file."""

import re

PROVIDERS = {
    "aws": "aws", "k3s-aws": "aws", "gcp": "gcp", "k3s-gcp": "gcp", "az": "az", "k3s-az": "az",
    "hostinger": "hostinger", "k3s-hostinger": "hostinger", "hub": "hub", "k3d": "hub",
}
REQUEST_ACTIONS = frozenset({"up", "down", "kill", "trust-vault-ca"})
SOURCE_COMMANDS = frozenset({
    "/cluster-up", "/cluster-down", "/cluster-status", "/cluster-diagnose", "/cluster-refresh",
    "/cluster-resume", "/cleanup-stale-sandbox", "/ask", "/ask-docs", "/claude", "/gemini",
    "/codex", "/argocd-upgrade", "/hermes-auth", "/k3dm", "direct-api", "unknown",
})
PROVENANCE_FIELDS = ("bot_id", "app_id", "client_msg_id", "bot_profile")
_SLACK_ID_RE = re.compile(r"[A-Z0-9_-]{1,32}")
_SOURCE_ID_RE = re.compile(r"[A-Za-z0-9._-]{1,64}")
_ACTOR_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9:_.@-]{0,79}")
_ACTION_RE = re.compile(r"[a-z0-9][a-z0-9:_.-]{0,63}")


def _shaped(value, pattern):
    if not value:
        return ""
    return value if isinstance(value, str) and pattern.fullmatch(value) else "other"


def provider_label(value):
    if not value:
        return ""
    return PROVIDERS.get(value, "other") if isinstance(value, str) else "other"


def request_action_label(value):
    if not value:
        return ""
    return value if isinstance(value, str) and value in REQUEST_ACTIONS else "other"


def source_command_label(value):
    if not value:
        return ""
    return value if isinstance(value, str) and value in SOURCE_COMMANDS else "other"


def slack_id_label(value):
    return _shaped(value, _SLACK_ID_RE)


def source_id_label(value):
    return _shaped(value, _SOURCE_ID_RE)


def actor_label(value):
    return _shaped(value, _ACTOR_RE)


def action_label(value):
    return _shaped(value, _ACTION_RE)


def provenance_from_event(ev):
    ev = ev if isinstance(ev, dict) else {}
    result = {f"has_{name}": bool(ev.get(name)) for name in PROVENANCE_FIELDS}
    subtype = ev.get("subtype", "")
    result["subtype"] = subtype if subtype in ("", "thread_broadcast") else "other"
    return result
````

#### New file `workers/slack-relay/test/lifecycle-table.json`

````json
{
 "comment": "One table of inputs and outcomes, run against the Python policy module and against the Worker. 'js' differs from 'python' only in the rows that carry a note, and the test names exactly those rows. A row's text writes a non-ASCII character as <U+XXXX>; both loaders turn it back.",
 "texts": {
  "/cluster-down": {
   "usage": "Name the cluster: `/cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.",
   "console:hostinger": "`/cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`.",
   "console:hub": "`/cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub).",
   "unavailable": "`/cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack."
  },
  "/cluster-up": {
   "usage": "Name the cluster: `/cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack.",
   "console:hostinger": "`/cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."
  }
 },
 "rows": [
  {
   "command": "/cluster-down",
   "text": "aws",
   "python": "ok:aws",
   "js": "ok:aws"
  },
  {
   "command": "/cluster-up",
   "text": "aws",
   "python": "ok:aws",
   "js": "ok:aws"
  },
  {
   "command": "/cluster-down",
   "text": "gcp",
   "python": "ok:gcp",
   "js": "ok:gcp"
  },
  {
   "command": "/cluster-up",
   "text": "gcp",
   "python": "ok:gcp",
   "js": "ok:gcp"
  },
  {
   "command": "/cluster-down",
   "text": "az",
   "python": "ok:az",
   "js": "ok:az"
  },
  {
   "command": "/cluster-up",
   "text": "az",
   "python": "ok:az",
   "js": "ok:az"
  },
  {
   "command": "/cluster-down",
   "text": "AWS",
   "python": "ok:aws",
   "js": "ok:aws"
  },
  {
   "command": "/cluster-up",
   "text": "AWS",
   "python": "ok:aws",
   "js": "ok:aws"
  },
  {
   "command": "/cluster-down",
   "text": "aws dry-run",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "aws dry-run",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-down",
   "text": "dry az",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "dry az",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-down",
   "text": "gcp --dry-run dryrun",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "gcp --dry-run dryrun",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-down",
   "text": "dry dry aws",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "dry dry aws",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-down",
   "text": "azure",
   "python": "refused:not-from-slack:",
   "js": "ok:az",
   "note": "the Worker keeps its old azure alias; the Events path never had one"
  },
  {
   "command": "/cluster-up",
   "text": "azure",
   "python": "refused:usage:",
   "js": "ok:az",
   "note": "the Worker keeps its old azure alias; the Events path never had one"
  },
  {
   "command": "/cluster-down",
   "text": "hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-down",
   "text": "k3s-hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "k3s-hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-down",
   "text": "HOSTINGER",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "HOSTINGER",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-down",
   "text": "aws hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "aws hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-down",
   "text": "hostinger aws dry-run",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "hostinger aws dry-run",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+00A0>hostinger",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+00A0>hostinger",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-down",
   "text": "hub",
   "python": "refused:console-only:hub",
   "js": "refused:console-only:hub"
  },
  {
   "command": "/cluster-down",
   "text": "k3d",
   "python": "refused:console-only:hub",
   "js": "refused:console-only:hub"
  },
  {
   "command": "/cluster-down",
   "text": "hub gcp",
   "python": "refused:console-only:hub",
   "js": "refused:console-only:hub"
  },
  {
   "command": "/cluster-down",
   "text": "aws hub",
   "python": "refused:console-only:hub",
   "js": "refused:console-only:hub"
  },
  {
   "command": "/cluster-down",
   "text": "aws gcp",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws aws",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws trust-vault-ca",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "k3s-oci",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "k3s-aws",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws CANARY-lemon-42",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-up",
   "text": "hub",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "k3d",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws gcp",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws aws",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws dry_run",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws dryrun2",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "k3s-oci",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "k3s-aws",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws CANARY-lemon-42",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-down",
   "text": "",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-down",
   "text": "dry-run",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "dry-run",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-down",
   "text": "dry dry",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "dry dry",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "--trust-vault-ca",
   "python": "trust",
   "js": "refused:usage:",
   "note": "the Worker never relays a trust-only bring-up"
  },
  {
   "command": "/cluster-up",
   "text": "aws --trust-vault-ca",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-down",
   "text": "aws --trust-vault-ca",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+FEFF>hostinger",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+FEFF>",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+001F>hostinger",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+0085>hub",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+2028>hostinger",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+00A0>",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+200B>",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws\tgcp",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "aws<U+000B>gcp",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:"
  },
  {
   "command": "/cluster-down",
   "text": "gcp dry",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-down",
   "text": "dry",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-down",
   "text": "az dry-run hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-down",
   "text": "hostinger dryrun",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+FEFF>hostinger",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+FEFF>",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+001F>hostinger",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+0085>hub",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+2028>hostinger",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+00A0>",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+200B>",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws\tgcp",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "aws<U+000B>gcp",
   "python": "refused:usage:",
   "js": "refused:usage:"
  },
  {
   "command": "/cluster-up",
   "text": "gcp dry",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "dry",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  },
  {
   "command": "/cluster-up",
   "text": "az dry-run hostinger",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "hostinger dryrun",
   "python": "refused:console-only:hostinger",
   "js": "refused:console-only:hostinger"
  },
  {
   "command": "/cluster-up",
   "text": "--trust-vault-ca dry",
   "python": "refused:not-from-slack:",
   "js": "refused:not-from-slack:",
   "answer": "preview"
  }
 ],
 "preview_text": "A dry-run word is not available from Slack: a preview of `up` still changes the cluster (`make up` goes on to the observability and platform-ops steps). Run any preview from the operator's laptop console."
}
````

#### New file `scripts/tests/bin/test_webhook_console_only.py`

````python
"""Offline tests: the pure Slack lifecycle policy and audit vocabulary modules."""

import ast
import importlib.util
import json
import os
import re
import subprocess
import sys
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import audit_vocab, console_only  # noqa: E402

_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_console_only", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_console_only", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)

CANARY = "CANARY-lemon-42"
NBSP = chr(0xA0)
BOM = chr(0xFEFF)
TABLE = json.loads((ROOT / "workers" / "slack-relay" / "test" / "lifecycle-table.json").read_text(encoding="utf-8"))
for _row in TABLE["rows"]:
    _row["text"] = re.sub(r"<U\+([0-9A-F]{4})>", lambda m: chr(int(m.group(1), 16)), _row["text"])
SPAWNERS = (
    (wh, "_run_cluster"), (wh, "_posix_spawn_job"), (wh, "_spawn_capture_text"),
    (subprocess, "Popen"), (subprocess, "run"), (os, "posix_spawn"),
)


@pytest.fixture(autouse=True)
def spawner_guard(monkeypatch, tmp_path):
    hits = []

    def make(label):
        def recorder(*args, **kwargs):
            hits.append(label)
            raise AssertionError("unstubbed spawner reached")
        recorder.guard_name = label
        return recorder

    for obj, name in SPAWNERS:
        monkeypatch.setattr(obj, name, make(f"{obj.__name__}.{name}"))
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.delenv("SSH_AUTH_SOCK", raising=False)
    for obj, name in SPAWNERS:
        assert getattr(getattr(obj, name), "guard_name") == f"{obj.__name__}.{name}"
    return hits


def test_spawner_guard_is_installed(spawner_guard):
    for obj, name in SPAWNERS:
        with pytest.raises(AssertionError, match="unstubbed spawner reached"):
            getattr(obj, name)()
    assert len(spawner_guard) == len(SPAWNERS)


@pytest.mark.parametrize(("tokens", "expected"), [
    ([], ("usage", None)), (["dry"], ("preview", None)), (["dry", "dryrun"], ("preview", None)),
    (["hostinger"], ("console", "hostinger")), (["k3s-hostinger"], ("console", "hostinger")),
    (["hub"], ("console", "hub")), (["k3d"], ("console", "hub")),
    (["aws"], ("ok", "aws")), (["aws", "dry"], ("preview", None)), (["gcp"], ("ok", "gcp")), (["az"], ("ok", "az")),
    (["aws", "hostinger"], ("console", "hostinger")),
    (["hostinger", "aws", "dry-run"], ("console", "hostinger")),
    (["hub", "gcp"], ("console", "hub")),
    (["AWS"], ("unavailable", None)), (["HOSTINGER"], ("unavailable", None)),
    (["aws", "gcp"], ("unavailable", None)), (["aws", "aws"], ("unavailable", None)),
    (["aws", CANARY], ("unavailable", None)), (None, ("unavailable", None)), (["trust-vault-ca", "aws"], ("unavailable", None)),
    (["k3s-oci"], ("unavailable", None)), (["k3s-aws"], ("unavailable", None)), ([CANARY], ("unavailable", None)),
])
def test_classify_down_table(tokens, expected):
    assert console_only.classify_down(tokens) == expected


@pytest.mark.parametrize(("tokens", "expected"), [
    ([], ("usage", None)), (["dry"], ("preview", None)), (["aws"], ("ok", "aws")), (["gcp", "dry-run"], ("preview", None)),
    (["--trust-vault-ca"], ("trust", None)), (["trust-vault-ca", "dry"], ("preview", None)), (None, ("usage", None)),
    (["hostinger"], ("console", "hostinger")), (["k3s-hostinger"], ("console", "hostinger")),
    (["aws", "hostinger"], ("console", "hostinger")), (["hostinger", "--trust-vault-ca"], ("console", "hostinger")),
    (["aws", "gcp"], ("usage", None)), (["aws", "dry_run"], ("usage", None)), (["aws", "--trust-vault-ca"], ("usage", None)),
    (["hub"], ("usage", None)), (["k3s-aws"], ("usage", None)), ([CANARY], ("usage", None)), (["AWS"], ("usage", None)),
])
def test_classify_up_table(tokens, expected):
    assert console_only.classify_up(tokens) == expected


def test_refusal_texts_are_exact_and_never_echo_input():
    for command in ("cluster-down", "/cluster-down"):
        for (kind, value), key in (((("usage", None)), "usage"), (("console", "hostinger"), "console:hostinger"),
                                   (("console", "hub"), "console:hub"), (("unavailable", None), "unavailable")):
            assert console_only.refusal_text(kind, value, command) == TABLE["texts"]["/cluster-down"][key].replace("/cluster-down", command)
    for command in ("cluster-up", "/cluster-up"):
        for (kind, value), key in ((("usage", None), "usage"), (("console", "hostinger"), "console:hostinger")):
            assert console_only.refusal_text(kind, value, command) == TABLE["texts"]["/cluster-up"][key].replace("/cluster-up", command)
        with pytest.raises(ValueError):
            console_only.refusal_text("unavailable", None, command)
    kind, value = console_only.classify_down([CANARY])
    assert CANARY not in console_only.refusal_text(kind, value, "cluster-down")
    with pytest.raises(ValueError):
        console_only.refusal_text("usage", None, CANARY)


def test_trust_tokens_match_the_webhook_and_the_webhook_keeps_no_preview_parser():
    assert not hasattr(wh, "_parse_cluster_args") and not hasattr(wh, "_DRY_RUN_TOKENS")
    assert console_only.DRY_RUN_TOKENS == frozenset({"dry", "dry-run", "--dry-run", "dryrun"})
    assert console_only.TRUST_TOKENS == frozenset(wh._TRUST_VAULT_CA_TOKENS)


def test_teardown_provider_set_is_pinned_and_everything_else_is_refused(monkeypatch):
    assert console_only.SLACK_TEARDOWN_PROVIDERS == frozenset({"aws", "gcp", "az"})
    outside = list(console_only.K3S_NAMES.values()) + list(console_only.CONSOLE_WORDS) + ["k3s-oci", CANARY]
    for name in outside:
        text = console_only.cluster_refusal("down", name)
        assert text is not None and "operator's laptop console" in text, name
    for name in console_only.SLACK_TEARDOWN_PROVIDERS:
        assert console_only.cluster_refusal("down", name) is None
    monkeypatch.setattr(console_only, "SLACK_TEARDOWN_PROVIDERS", frozenset({"aws"}))
    assert console_only.classify_down(["gcp"]) == ("unavailable", None)
    assert console_only.cluster_refusal("down", "gcp") is not None
    assert console_only.cluster_refusal("resume", "gcp") is not None
    with pytest.raises(ValueError):
        console_only.down_argv("gcp")
    assert console_only.down_argv("aws")[-1] == "CLUSTER_PROVIDER=k3s-aws"


def test_cluster_refusal_covers_down_up_resume_and_unknown_actions():
    assert "make up CLUSTER_PROVIDER=k3s-hostinger" in console_only.cluster_refusal("up", "hostinger")
    for name in ("aws", "gcp", "az", "", None, "k3s-aws", CANARY):
        assert console_only.cluster_refusal("up", name) is None
    assert console_only.cluster_refusal("up", "hostinger", True) == console_only.cluster_refusal("up", "hostinger")
    assert console_only.cluster_refusal("up", None, True) is None
    assert console_only.cluster_refusal("down", "hostinger", True) is not None
    assert console_only.cluster_refusal("down", "aws", True) is None
    for name in ("aws", "gcp", "az"):
        assert console_only.cluster_refusal("resume", name) is None
    for name in ("hostinger", "k3s-hostinger", "hub", "AWS", "", None, 5, ["aws"], CANARY):
        assert console_only.cluster_refusal("resume", name) == console_only.RESUME_TEXT
    assert console_only.cluster_refusal(CANARY, "aws") == "Unsupported cluster action; nothing ran."
    assert CANARY not in console_only.RESUME_TEXT


@pytest.mark.parametrize("provider", ["AWS", " aws", "aws ", "aws" + NBSP, "aws dry-run", "dry-run", "", None, 5, ["aws"],
                                       {"a": 1}, "k3s-aws", "hub", CANARY, "aws,gcp", "HOSTINGER"])
def test_api_refusal_takes_exact_values_only_for_down_and_up(provider):
    for action in ("down", "up"):
        reason, text = console_only.api_cluster_refusal(action, provider)
        assert reason == "invalid-request" if not (action == "down" and provider == "hub") else reason == "console-only"
        assert CANARY not in text


def test_api_refusal_exact_cases_and_the_trust_only_exemption():
    for action in ("down", "up"):
        for name in ("aws", "gcp", "az"):
            assert console_only.api_cluster_refusal(action, name) is None
    assert console_only.api_cluster_refusal("down", "hostinger") == ("console-only", console_only.refusal_text("console", "hostinger", "cluster-down"))
    assert console_only.api_cluster_refusal("down", "k3d") == ("console-only", console_only.refusal_text("console", "hub", "cluster-down"))
    assert console_only.api_cluster_refusal("up", "k3s-hostinger") == ("console-only", console_only.refusal_text("console", "hostinger", "cluster-up"))
    assert console_only.api_cluster_refusal("up", None, True) is None
    assert console_only.api_cluster_refusal("up", None, False)[0] == "invalid-request"
    assert console_only.api_cluster_refusal("up", "hostinger", True)[0] == "console-only"
    assert console_only.api_cluster_refusal("up", "--trust-vault-ca")[0] == "invalid-request"
    assert console_only.api_cluster_refusal("down", None)[1] == console_only.API_PROVIDER_TEXT


def test_down_argv_is_pinned_per_provider():
    assert console_only.down_argv("aws") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"]
    assert console_only.down_argv("gcp") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-gcp"]
    assert console_only.down_argv("az") == ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-az"]
    for bad in ("hostinger", "hub", "", None):
        with pytest.raises(ValueError):
            console_only.down_argv(bad)


def test_scrub_env_removes_every_listed_key_and_keeps_others():
    env = {key: CANARY for key in console_only.ENV_SCRUB}
    env.update({"DRY_RUN": "1", "PATH": "/usr/bin", "HOME": "/home/test"})
    before = dict(env)
    scrubbed = console_only.scrub_env(env)
    assert env == before
    assert sorted(scrubbed) == ["DRY_RUN", "HOME", "PATH"]
    assert sorted(console_only.ENV_SCRUB) == sorted([
        "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
        "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
        "K3DM_ALLOW_GUI_SECURITY_AGENT", "BASH_ENV", "ENV"])


def test_worker_refusal_report_is_valid_only_for_the_fixed_vocabulary():
    good = {"command": "/cluster-down", "reason": "console-only", "provider": "hostinger", "channel_id": "C1TEST", "slack_user_id": "U1TEST"}
    assert console_only.worker_refusal_valid(good)
    for command in console_only.WORKER_COMMANDS:
        for reason in ("usage", "console-only", "not-from-slack"):
            for provider in ("", "hostinger", "hub"):
                assert console_only.worker_refusal_valid({**good, "command": command, "reason": reason, "provider": provider})
    for bad in ({}, {**good, "command": "/cluster-down hostinger"}, {**good, "command": CANARY}, {**good, "reason": CANARY},
                {**good, "reason": "job-running"}, {**good, "provider": CANARY}, {**good, "provider": "aws"},
                {**good, "command": ["/cluster-down"]}, {**good, "reason": {"a": 1}}, {**good, "provider": 5},
                {k: v for k, v in good.items() if k != "provider"}, {k: v for k, v in good.items() if k != "slack_user_id"},
                {k: v for k, v in good.items() if k != "channel_id"}, {**good, "extra": "x"}, {**good, "slack_user_id": ""},
                {**good, "slack_user_id": "u lower"}, {**good, "channel_id": 5}, {**good, "channel_id": "C" * 40}):
        assert not console_only.worker_refusal_valid(bad), bad


def test_console_only_and_audit_vocab_modules_are_pure():
    for module in (console_only, audit_vocab):
        tree = ast.parse(Path(module.__file__).read_text(encoding="utf-8"))
        imported = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                imported |= {alias.name.split(".")[0] for alias in node.names}
            elif isinstance(node, ast.ImportFrom):
                imported.add((node.module or "").split(".")[0])
        assert imported <= {"re", "__future__", "typing", "unicodedata"}, (module.__name__, imported)


def test_audit_vocab_maps_provider_action_and_source_command():
    for raw, label in [("aws", "aws"), ("k3s-aws", "aws"), ("gcp", "gcp"), ("k3s-gcp", "gcp"), ("az", "az"),
                       ("k3s-az", "az"), ("hostinger", "hostinger"), ("k3s-hostinger", "hostinger"),
                       ("hub", "hub"), ("k3d", "hub"), ("", ""), (None, ""), (CANARY, "other"), (5, "other")]:
        assert audit_vocab.provider_label(raw) == label
    for raw, label in [("up", "up"), ("down", "down"), ("kill", "kill"), ("trust-vault-ca", "trust-vault-ca"),
                       ("", ""), (CANARY, "other")]:
        assert audit_vocab.request_action_label(raw) == label
    for raw, label in [("/cluster-down", "/cluster-down"), ("direct-api", "direct-api"), ("unknown", "unknown"),
                       ("", ""), (CANARY, "other")]:
        assert audit_vocab.source_command_label(raw) == label
    for raw, label in [("U-TEST-ADMIN", "U-TEST-ADMIN"), ("", ""), (CANARY, "other"), ("U" * 40, "other")]:
        assert audit_vocab.slack_id_label(raw) == label
    assert audit_vocab.source_id_label("Ev-test-1") == "Ev-test-1"
    assert audit_vocab.source_id_label("a b") == "other" and audit_vocab.source_id_label("") == ""


def test_actor_and_action_labels_are_shape_checked():
    for raw, label in [("slack:john.doe:U-TEST-ADMIN", "slack:john.doe:U-TEST-ADMIN"), ("direct-token", "direct-token"),
                       ("slack-thread:U-TEST-ADMIN", "slack-thread:U-TEST-ADMIN"), ("", ""), (None, ""),
                       ("CANARY lemon 42 free text", "other"), ("a\nb", "other"), ("x" * 81, "other"), (5, "other")]:
        assert audit_vocab.actor_label(raw) == label
    for raw, label in [("cluster-down", "cluster-down"), ("thread-kill", "thread-kill"), ("make:fix-status", "make:fix-status"),
                       ("cluster-trust-vault-ca", "cluster-trust-vault-ca"), ("", ""), (None, ""),
                       ("make:CANARY-lemon-42", "other"), ("make:a b", "other"), ("x" * 65, "other"), (["a"], "other")]:
        assert audit_vocab.action_label(raw) == label


def test_provenance_is_presence_booleans():
    event = {"bot_id": "B-TESTBOT1", "app_id": "A-TESTAPP1", "client_msg_id": "M-TESTMSG1",
             "bot_profile": {"name": "B-TESTBOT1"}, "subtype": "thread_broadcast", "text": CANARY}
    result = audit_vocab.provenance_from_event(event)
    assert result == {"has_bot_id": True, "has_app_id": True, "has_client_msg_id": True,
                      "has_bot_profile": True, "subtype": "thread_broadcast"}
    assert audit_vocab.provenance_from_event({}) == {
        "has_bot_id": False, "has_app_id": False, "has_client_msg_id": False, "has_bot_profile": False,
        "subtype": ""}
    assert audit_vocab.provenance_from_event({"subtype": CANARY})["subtype"] == "other"
    flat = repr(result)
    for value in ("B-TESTBOT1", "A-TESTAPP1", "M-TESTMSG1", CANARY):
        assert value not in flat


def _python_outcome(command, text):
    tokens = console_only.command_args(command.lstrip("/") + " " + text)
    classify = console_only.classify_down if command == "/cluster-down" else console_only.classify_up
    kind, value = classify(tokens)
    if kind == "ok":
        return f"ok:{value}"
    if kind == "trust":
        return "trust"
    return f"refused:{console_only.REASONS[kind]}:{value or ''}"


DOCUMENTED_DIFFERENCES = [
    ("/cluster-down", "azure"), ("/cluster-up", "azure"), ("/cluster-up", "--trust-vault-ca"),
]


def test_the_shared_table_runs_against_the_python_module():
    assert len(TABLE["rows"]) >= 80
    seen = set()
    for row in TABLE["rows"]:
        assert _python_outcome(row["command"], row["text"]) == row["python"], row
        seen.add((row["command"], row["python"].split(":")[0]))
    assert seen >= {("/cluster-down", "ok"), ("/cluster-down", "refused"), ("/cluster-up", "ok"),
                    ("/cluster-up", "refused"), ("/cluster-up", "trust")}
    for command, texts in TABLE["texts"].items():
        for key, text in texts.items():
            kind, _, value = key.partition(":")
            assert console_only.refusal_text(kind, value or None, command) == text
    for command in ("cluster-down", "cluster-up", "/cluster-down", "/cluster-up"):
        assert console_only.refusal_text("preview", None, command) == TABLE["preview_text"]
    assert [(r["command"], r["text"]) for r in TABLE["rows"] if r["js"] != r["python"]] == DOCUMENTED_DIFFERENCES
    assert all(r.get("note") for r in TABLE["rows"] if r["js"] != r["python"])
    assert not [r for r in TABLE["rows"] if r.get("note") and r["js"] == r["python"]]


def test_every_dry_word_with_any_provider_is_refused_with_the_console_text():
    for word in sorted(console_only.DRY_RUN_TOKENS):
        for command, classify in (("cluster-down", console_only.classify_down), ("cluster-up", console_only.classify_up)):
            for tokens in ([word], ["aws", word], [word, "gcp"], ["az", "--trust-vault-ca", word]):
                kind, value = classify(tokens)
                assert kind == "preview" and value is None, (command, tokens)
                assert "dry-run word is not available from Slack" in console_only.refusal_text(kind, value, command)
    assert console_only.classify_down(["hostinger", "dry"]) == ("console", "hostinger")
    assert console_only.classify_up(["aws"]) == ("ok", "aws")


@pytest.mark.parametrize("char", [
    chr(0xfeff), chr(0x1f), chr(0x1c), chr(0x85), chr(0xa0), chr(0x2028), chr(0x2029), chr(0x200b), chr(0x2003),
    chr(0x1680), chr(0x3000), chr(0), chr(0x7f), chr(0x180e),
])
def test_command_text_with_any_non_ascii_space_or_control_character_is_refused_whole(char):
    text = "cluster-down aws" + char + "hostinger"
    assert console_only.command_args(text) is None
    assert console_only.classify_down(console_only.command_args(text)) == ("unavailable", None)
    assert console_only.classify_up(console_only.command_args("cluster-up aws" + char)) == ("usage", None)


def test_command_args_splits_on_ascii_whitespace_only_and_lowercases():
    assert console_only.command_args("  CLUSTER-DOWN \tAws\x0bgcp\x0c\n") == ["aws", "gcp"]
    assert console_only.command_args("cluster-down") == []
    assert console_only.command_args("") == []
    assert console_only.command_args(5) == []


@pytest.mark.parametrize(("text", "expected"), [
    ("cluster-resume aws", ("aws", "aws")), ("cluster-resume GCP", ("gcp", "gcp")), ("/cluster-resume az", ("az", "az")),
    ("cluster-resume aws hostinger", (None, "hostinger")), ("cluster-resume hostinger", (None, "hostinger")),
    ("cluster-resume hub aws", (None, "hub")), ("cluster-resume aws dry-run", (None, "")), ("cluster-resume aws aws", (None, "")),
    ("cluster-resume aws gcp", (None, "")), ("cluster-resume", (None, "")), ("cluster-resume aws --trust-vault-ca", (None, "")),
    ("cluster-resume aws" + chr(0xA0), (None, "")), ("cluster-resume" + chr(0x85) + "aws", (None, "")),
])
def test_resume_provider_wants_exactly_one_sandbox_provider_and_names_a_console_word_for_the_audit(text, expected):
    assert console_only.resume_provider(console_only.command_args(text)) == expected
    assert console_only.resume_provider(None) == (None, "")
````

#### New file `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py`

````python
"""Offline tests: Slack may not tear down or bring up Hostinger or the hub, and every attempt is audited."""

import collections
import importlib.util
import io
import _thread
import ast
import json
import os
import stat
import subprocess
import sys
import threading
import types
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import commands, config, lifecycle, policy  # noqa: E402

_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_slack_lifecycle_policy", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_slack_lifecycle_policy", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)
_REAL_STALE_CLEANUP = wh._run_stale_sandbox_cleanup

ADMIN = "U-TEST-ADMIN"
READER = "U-TEST-READER"
CHAN = "C-TEST"
CANARY = "CANARY-lemon-42"
NBSP = chr(0xA0)
BOM = chr(0xFEFF)
PROV_A = "A-TESTAPP1"
PROV_B = "B-TESTBOT1"
PROV_M = "M-TESTMSG1"

DOWN_USAGE = "Name the cluster: `cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack."
DOWN_HOSTINGER = "`cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`."
DOWN_HUB = "`cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub)."
DOWN_UNAVAILABLE = "`cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack."
UP_USAGE = "Name the cluster: `cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack."
PREVIEW_TEXT = "A dry-run word is not available from Slack: a preview of `up` still changes the cluster (`make up` goes on to the observability and platform-ops steps). Run any preview from the operator's laptop console."
UP_HOSTINGER = "`cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."
API_TEXT = "provider is required: one of aws, gcp, az"

_WH_GUARDED = (
    "_run_cluster", "_posix_spawn_job", "_spawn_capture_text", "_run_stale_sandbox_cleanup",
    "_run_cluster_resume", "_run_cluster_refresh", "_run_make_target", "_run_upgrade_thread_job",
    "_run_cluster_diagnostics",
)
_LC_GUARDED = ("_posix_spawn_job", "_spawn_job", "_analyze_failure", "_push_metrics")


def _guard_targets():
    targets = [(wh, name) for name in _WH_GUARDED]
    targets += [(lifecycle, name) for name in _LC_GUARDED]
    targets += [(subprocess, "Popen"), (subprocess, "run"), (os, "posix_spawn")]
    return targets


@pytest.fixture(autouse=True)
def spawner_guard(monkeypatch, tmp_path):
    hits = []

    def make(label):
        def recorder(*args, **kwargs):
            hits.append(label)
            raise AssertionError("unstubbed spawner reached")
        recorder.guard_name = label
        return recorder

    for obj, name in _guard_targets():
        monkeypatch.setattr(obj, name, make(f"{obj.__name__}.{name}"))
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.delenv("SSH_AUTH_SOCK", raising=False)
    for obj, name in _guard_targets():
        assert getattr(getattr(obj, name), "guard_name") == f"{obj.__name__}.{name}"
    monkeypatch.setattr(policy, "AUDIT_DIR", tmp_path / "audit")
    assert str(policy.AUDIT_DIR).startswith(str(tmp_path))
    return hits


@pytest.fixture
def rig(spawner_guard, monkeypatch, tmp_path):
    jobs = tmp_path / "jobs"
    jobs.mkdir(mode=0o700)
    monkeypatch.setattr(wh, "JOB_DIR", jobs)
    monkeypatch.setattr(config, "JOB_DIR", jobs)
    monkeypatch.setattr(lifecycle, "JOB_DIR", jobs)
    monkeypatch.setattr(commands, "COMMAND_LEDGER", tmp_path / "commands.jsonl")
    assert wh.JOB_DIR == jobs and lifecycle.JOB_DIR == jobs
    assert str(commands.COMMAND_LEDGER).startswith(str(tmp_path))
    (jobs / "job").mkdir()
    started = []
    notices = []

    class Thread:
        def __init__(self, *, target, args=(), kwargs=None, daemon=None):
            started.append((target, args, kwargs or {}))

        def start(self):
            return None

    monkeypatch.setattr(wh.threading, "Thread", Thread)
    monkeypatch.setattr(wh, "_notify_job", lambda _job, text: notices.append(text))
    monkeypatch.setattr(wh, "_running_cluster_job", lambda: None)
    monkeypatch.setattr(wh, "_rate_limited", lambda _bucket: False)
    monkeypatch.setattr(wh, "_post_slack_bot", lambda *a, **k: None)
    monkeypatch.setattr(wh, "_active_tier2_job", lambda: None)
    monkeypatch.setattr(wh, "_sandbox_lock_dir", lambda: tmp_path / "no-sandbox-lock")
    return types.SimpleNamespace(started=started, notices=notices, jobs=jobs, tmp=tmp_path, mp=monkeypatch)


def _audit_lines():
    path = policy.AUDIT_DIR / "remote-operator.jsonl"
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def _handle(rig, text, role="admin", user=ADMIN):
    wh._handle_thread_command("job", text, role, CHAN, user_id=user)
    return list(rig.notices)


def _cluster_targets(rig):
    return [item for item in rig.started if item[0] is wh._run_cluster]


def _slack_request(event, event_id):
    body = json.dumps({"type": "event_callback", "event_id": event_id, "event": event}).encode()
    result = {}
    handler = type("FakeHandler", (), {
        "path": "/slack/events",
        "headers": {"Content-Length": str(len(body)), "X-Slack-Request-Timestamp": "1700000000",
                    "X-Slack-Signature": "v0=test"},
        "rfile": io.BytesIO(body),
        "wfile": io.BytesIO(),
        "send_response": lambda self, code: result.update(code=code),
        "send_header": lambda self, key, value: None,
        "end_headers": lambda self: None,
        "_json": lambda self, code, response: result.update(code=code, response=response),
    })()
    handler.result = result
    return handler


def _events(rig, text, *, mode="top", user=ADMIN, role="admin", allowlisted=True, event_id="Ev-test-1",
            extra=None):
    mp = rig.mp
    mp.setattr(wh, "_seen_event_ids", collections.OrderedDict())
    mp.setattr(wh, "_verify_slack_signature", lambda *args: True)
    mp.setattr(wh, "_slack_user_is_allowlisted", lambda _user: allowlisted)
    mp.setattr(wh, "_slack_user_role", lambda _user: role)
    mp.setattr(wh, "_find_job_by_thread_ts", lambda _ts, channel_id="": "job" if mode == "thread" else None)
    event = {"type": "message", "subtype": "", "user": user, "channel": CHAN,
             "ts": "1700000000.000002", "text": text}
    if mode in ("thread", "orphan"):
        event["thread_ts"] = "1700000000.000001"
    event.update(extra or {})
    request = _slack_request(event, event_id)
    wh._Handler.do_POST(request)
    assert request.result["code"] == 200
    guarded = [item for item in rig.started if item[0] is wh._run_thread_command_guarded]
    for target, args, kwargs in guarded:
        target(*args, **kwargs)
    return list(rig.notices)


def _api(rig, body, role="admin", path="/api/v1/cluster", headers=None):
    encoded = json.dumps(body).encode("utf-8")
    handler = object.__new__(wh._Handler)
    handler.path = path
    handler.headers = {"Content-Length": str(len(encoded)), **(headers or {})}
    handler.rfile = io.BytesIO(encoded)
    responses = []
    handler._auth = lambda: True
    handler._token_role = role
    handler._json = lambda status, payload: responses.append((status, payload))
    handler.do_POST()
    assert len(responses) == 1
    return responses[0]


def _listing(rig):
    return sorted(p.name for p in rig.jobs.iterdir())


def _lifecycle_jobs(rig):
    return sorted(p.parent.name for p in rig.jobs.glob("*/action"))


def _line_summary(lines):
    return [(line["action"], line["decision"], line["reason"], line["provider"]) for line in lines]


def test_spawner_guard_is_installed(spawner_guard):
    for obj, name in _guard_targets():
        recorder = getattr(obj, name)
        assert recorder.guard_name == f"{obj.__name__}.{name}"
        with pytest.raises(AssertionError, match="unstubbed spawner reached"):
            recorder()
    assert len(spawner_guard) == len(_guard_targets())
    assert os.environ["HOME"].startswith(str(policy.AUDIT_DIR.parent))
    assert "SSH_AUTH_SOCK" not in os.environ


def test_events_top_level_slash_cluster_down_hostinger_is_refused(rig, spawner_guard):
    before = _listing(rig)
    notices = _events(rig, "/cluster-down hostinger")
    assert notices == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []
    created = [name for name in _listing(rig) if name not in before]
    assert len(created) == 1
    assert (rig.jobs / created[0] / "status").read_text().strip() == "thread-anchor"
    assert _lifecycle_jobs(rig) == []
    assert spawner_guard == []


@pytest.mark.parametrize("mode", ["thread", "orphan"])
def test_events_thread_replies_for_cluster_down_hostinger_are_refused(rig, mode):
    notices = _events(rig, "cluster-down hostinger", mode=mode)
    assert notices == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []
    assert _lifecycle_jobs(rig) == []


def test_handler_cluster_down_hostinger_is_refused(rig):
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


def test_events_slash_down_alias_under_a_job_is_refused(rig):
    notices = _events(rig, "/down hostinger", mode="thread")
    assert notices == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []


def test_events_bare_down_alias_is_ignored(rig):
    assert _handle(rig, "down hostinger") == []
    assert rig.started == []
    notices = _events(rig, "down hostinger")
    assert notices == [] and rig.started == []
    assert _audit_lines() == []


@pytest.mark.parametrize("text", [
    "cluster-down aws hostinger", "cluster-down hostinger aws dry-run", "cluster-down hub gcp",
    "CLUSTER-DOWN HOSTINGER", "cluster-down   hostinger",
])
def test_events_cluster_down_mixed_tokens_with_a_console_word_are_refused(rig, text):
    notices = _handle(rig, text)
    assert len(notices) == 1 and notices[0] in (DOWN_HOSTINGER, DOWN_HUB)
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


@pytest.mark.parametrize("text", [
    "cluster-down aws gcp", "cluster-down aws aws", "cluster-down aws trust-vault-ca",
    f"cluster-down aws {CANARY}", f"cluster-down {CANARY}", "cluster-down k3s-oci", "cluster-down k3s-aws",
    "cluster-down azure", "cluster-down aws" + NBSP + "hostinger", "cluster-down aws" + BOM + "hostinger",
    "cluster-down aws\x85hub", "cluster-down aws\x1fhostinger",
])
def test_events_cluster_down_with_other_words_gets_the_unavailable_text(rig, text):
    assert _handle(rig, text) == [DOWN_UNAVAILABLE]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


@pytest.mark.parametrize(("text", "expected"), [
    ("cluster-down hub", DOWN_HUB), ("cluster-down k3d", DOWN_HUB),
    ("cluster-down k3s-hostinger", DOWN_HOSTINGER),
    ("cluster-down", DOWN_USAGE), ("cluster-down dry-run", PREVIEW_TEXT),
])
def test_events_cluster_down_hub_k3d_and_usage(rig, text, expected):
    assert _handle(rig, text) == [expected]
    assert _cluster_targets(rig) == []


@pytest.mark.parametrize(("text", "provider"), [
    ("cluster-down gcp", "gcp"), ("/down az", "az"), ("CLUSTER-DOWN AWS", "aws"),
])
def test_events_cluster_down_acg_providers_still_queue_their_own_provider(rig, text, provider):
    notices = _handle(rig, text)
    targets = _cluster_targets(rig)
    assert len(targets) == 1
    _target, args, kwargs = targets[0]
    assert args[1:] == ("down", provider)
    assert kwargs == {}
    assert len(notices) == 1
    assert "ACG lab sandbox (Hostinger and the hub are not affected) — queued" in notices[0]
    assert "lab sandbox only" not in notices[0]


@pytest.mark.parametrize("text", [
    "cluster-up hostinger", "/up hostinger", "cluster-up aws hostinger", "cluster-up k3s-hostinger",
    "cluster-up hostinger --trust-vault-ca", "cluster-up hostinger dry-run",
])
def test_events_cluster_up_hostinger_is_refused(rig, text):
    assert _handle(rig, text) == [UP_HOSTINGER]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


@pytest.mark.parametrize("text", [
    "cluster-up", "cluster-up aws dry_run", "cluster-up aws gcp", "cluster-up hub",
    "cluster-up aws --trust-vault-ca", "cluster-up k3s-oci",
    f"cluster-up aws {CANARY}", "cluster-up azure", "cluster-up aws" + NBSP + "hostinger", "cluster-up aws" + BOM + "hostinger",
    "cluster-up aws\x85hub", "cluster-up aws\x1fhostinger",
])
def test_events_cluster_up_with_anything_but_one_cluster_gets_the_usage_text(rig, text):
    assert _handle(rig, text) == [UP_USAGE]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []
    lines = _audit_lines()
    assert _line_summary(lines) == [("cluster-up", "denied", "usage", "")]


def test_events_cluster_up_acg_and_trust_only_still_queue(rig):
    notices = _handle(rig, "cluster-up aws")
    assert [t[1][1:] for t in _cluster_targets(rig)] == [("up", "aws")]
    assert _cluster_targets(rig)[0][2] == {"trust_vault_ca": False}
    assert "ACG lab sandbox (aws)" in notices[-1] and "lab sandbox only" not in notices[-1]
    rig.started.clear()
    notices = _handle(rig, "cluster-up --trust-vault-ca")
    targets = _cluster_targets(rig)
    assert len(targets) == 1 and targets[0][2]["trust_vault_ca"] is True
    assert targets[0][1][1:] == ("up", "trust-vault-ca")
    assert "Vault CA trust on the hub Mac only" in notices[-1]
    assert all("hostinger" not in notice.lower() and "lab sandbox only" not in notice for notice in notices)
    assert (rig.jobs / targets[0][1][0] / "provider").read_text() == "trust-vault-ca"
    assert all("hostinger" not in p.read_text() for p in rig.jobs.glob("*/provider"))


def test_events_role_refusal_precedes_the_console_refusal(rig):
    notices = _handle(rig, "cluster-down hostinger", role="reader", user=READER)
    assert len(notices) == 1 and "requires role" in notices[0]
    assert DOWN_HOSTINGER not in notices


API_BAD_PROVIDERS = [
    "hostinger", "k3s-hostinger", "hub", "k3d", "", None, "k3s-oci", CANARY, "aws hostinger",
    "AWS", " aws", "aws ", "aws" + NBSP, "aws dry-run", "dry-run", 5, ["aws"], {"a": "aws"}, "k3s-aws", "azure",
]


def test_api_cluster_down_outside_the_set_returns_400_without_a_job(rig):
    for provider in API_BAD_PROVIDERS:
        for trust in (False, True):
            body = {"action": "down", "trust_vault_ca": trust}
            if provider is not None:
                body["provider"] = provider
            before, before_lines = _listing(rig), len(_audit_lines())
            status, payload = _api(rig, body)
            assert status == 400, (provider, trust, payload)
            assert _listing(rig) == before
            assert CANARY not in payload["error"]
            assert len(_audit_lines()) == before_lines + 1
            assert _audit_lines()[-1]["decision"] == "denied", (provider, trust)
    assert rig.started == []


@pytest.mark.parametrize(("provider", "text", "reason"), [
    ("hostinger", DOWN_HOSTINGER, "console-only"), ("k3s-hostinger", DOWN_HOSTINGER, "console-only"),
    ("hub", DOWN_HUB, "console-only"), ("k3d", DOWN_HUB, "console-only"),
    ("AWS", API_TEXT, "invalid-request"), (None, API_TEXT, "invalid-request"), ("aws gcp", API_TEXT, "invalid-request"),
])
def test_api_cluster_down_refusal_text_and_reason(rig, provider, text, reason):
    status, payload = _api(rig, {"action": "down", "provider": provider})
    assert (status, payload["error"]) == (400, text)
    assert _audit_lines()[-1]["reason"] == reason


def test_api_cluster_down_hostinger_by_trust_action_is_refused(rig):
    status, payload = _api(rig, {"action": "down", "provider": "hostinger", "trust_vault_ca": True})
    assert status == 400 and payload["error"] == DOWN_HOSTINGER
    assert rig.started == []


def test_api_cluster_down_with_trust_vault_ca_is_refused_whatever_the_provider(rig):
    for provider in ("aws", "gcp", "az"):
        status, payload = _api(rig, {"action": "down", "provider": provider, "trust_vault_ca": True})
        assert status == 400 and "trust_vault_ca" in payload["error"]
        line = _audit_lines()[-1]
        assert line["action"] == "cluster-down" and line["request_action"] == "down"
        assert (line["decision"], line["reason"]) == ("denied", "invalid-request")
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    for provider in ("AWS", "aws dry-run"):
        assert _api(rig, {"action": "down", "provider": provider, "trust_vault_ca": True}) == (400, {"error": API_TEXT})
    status, _payload = _api(rig, {"action": "down", "provider": "aws", "trust_vault_ca": False})
    assert status == 202


def test_api_cluster_down_cloud_runner_outside_aws_is_403(rig):
    before = _listing(rig)
    status, _payload = _api(rig, {"action": "down", "provider": "hostinger"}, role="cloud-runner")
    assert status == 403
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize("provider", ["aws", "gcp", "az"])
def test_api_cluster_down_acg_providers_still_queue(rig, provider):
    status, payload = _api(rig, {"action": "down", "provider": provider})
    assert status == 202, payload
    targets = _cluster_targets(rig)
    assert len(targets) == 1
    assert targets[0][1][1:] == ("down", provider)
    assert "kwargs" not in targets[0][2] and targets[0][2] == {}
    rig.started.clear()
    status, _ = _api(rig, {"action": "down", "provider": "aws"}, role="cloud-runner")
    assert status == 202


@pytest.mark.parametrize("body", [
    {"action": "up", "provider": "hostinger"},
    {"action": "up", "provider": "hostinger", "trust_vault_ca": True},
    {"action": "trust-vault-ca", "provider": "hostinger"},
    {"action": "up", "provider": "k3s-hostinger"},
])
def test_api_cluster_up_hostinger_is_refused(rig, body):
    before = _listing(rig)
    status, payload = _api(rig, body)
    assert status == 400 and payload["error"] == UP_HOSTINGER
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize("provider", ["AWS", " aws", "aws ", "hub", "azure", 5, ["aws"], "aws dry-run", "", None])
def test_api_cluster_up_takes_exact_providers_only(rig, provider):
    body = {"action": "up"} if provider is None else {"action": "up", "provider": provider}
    status, payload = _api(rig, body)
    assert (status, payload["error"]) == (400, API_TEXT)
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    assert _audit_lines()[-1]["reason"] == "invalid-request"


def test_api_cluster_up_acg_and_trust_only_are_accepted(rig):
    for body in ({"action": "up", "provider": "aws"}, {"action": "trust-vault-ca"},
                 {"action": "up", "trust_vault_ca": True}):
        rig.started.clear()
        status, payload = _api(rig, body)
        assert status == 202, (body, payload)
        assert len(_cluster_targets(rig)) == 1
    started = _cluster_targets(rig)[0]
    assert started[1][1:] == ("up", "trust-vault-ca") and started[2] == {"trust_vault_ca": True}
    assert all("hostinger" not in p.read_text() for p in rig.jobs.glob("*/provider"))


def test_api_dry_run_is_refused_unless_it_is_false_and_nothing_starts(rig):
    for body in ({"action": "down", "provider": "az", "dry_run": False}, {"action": "up", "provider": "aws"}):
        rig.started.clear()
        status, payload = _api(rig, body)
        assert status == 202, (body, payload)
        targets = _cluster_targets(rig)
        assert len(targets) == 1 and targets[0][1][1:] == (body["action"], body["provider"]) and targets[0][2] == {}
    before = _lifecycle_jobs(rig)
    for action in ("down", "up"):
        for bad in (True, "true", "false", 1, 0, None, "", [True], {"a": 1}, "dry-run", [], 0.0):
            rig.started.clear()
            status, payload = _api(rig, {"action": action, "provider": "aws", "dry_run": bad})
            assert status == 400 and "dry_run" in payload["error"], bad
            assert rig.started == [] and _lifecycle_jobs(rig) == before
            assert _line_summary(_audit_lines()[-1:]) == [(f"cluster-{action}", "denied", "invalid-request", "aws")]
    rig.started.clear()
    status, _payload = _api(rig, {"action": "up", "trust_vault_ca": True, "dry_run": True})
    assert status == 400 and rig.started == []


def test_api_cluster_kill_and_resume_and_upgrade_audit_every_outcome(rig):
    (rig.jobs / "deadbeef").mkdir()
    killed = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: killed.append(pid))

    def one(body, path="/api/v1/cluster", role="admin"):
        before = len(_audit_lines())
        status, payload = _api(rig, body, path=path, role=role)
        lines = _audit_lines()
        assert len(lines) == before + 1, (body, status)
        return status, lines[-1]

    assert one({"action": "kill"})[0] == 400
    assert _audit_lines()[-1]["reason"] == "invalid-request" and _audit_lines()[-1]["action"] == "cluster-kill"
    assert one({"action": "kill", "job_id": "not a job id"})[0] == 400
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"]) == (404, "denied", "no-such-job")
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"], killed) == (200, "allowed", "", [987654])

    def boom(pid, sig):
        raise ProcessLookupError("gone")

    rig.mp.setattr(wh.os, "killpg", boom)
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"]) == (500, "denied", "signal-failed")
    wh._running_procs.pop("deadbeef", None)
    (rig.jobs / "deadbeef" / "status").write_text("detached")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (202, {"status": "detached"}))
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"]) == (202, "allowed")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (409, {"error": "pid no longer matches the job"}))
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"]) == (409, "denied", "signal-failed")
    status, line = one({"action": "kill", "job_id": "deadbeef"}, role="reader")
    assert status == 403 and line["reason"].startswith("requires ")

    status, line = one({"provider": "hostinger"}, path="/api/v1/cluster-resume")
    assert (status, line["decision"], line["reason"], line["path"]) == (400, "denied", "invalid-request", "/api/v1/cluster-resume")
    assert one({"provider": "aws"}, path="/api/v1/cluster-resume")[1]["decision"] == "allowed"
    rig.mp.setattr(wh, "_running_cluster_job", lambda: ("run1", "up"))
    status, line = one({"provider": "aws"}, path="/api/v1/cluster-resume")
    assert (status, line["decision"], line["reason"]) == (409, "denied", "job-running")
    status, line = one({"action": "down", "provider": "aws"})
    assert (status, line["decision"], line["reason"]) == (409, "denied", "job-running")
    rig.mp.setattr(wh, "_running_cluster_job", lambda: None)
    status, line = one({"chart_version": "1.2.3", "stage": "bad"}, path="/api/v1/argocd-upgrade")
    assert (status, line["decision"], line["reason"]) == (400, "denied", "invalid-request")
    status, line = one({"chart_version": "1.2.3", "stage": "infra"}, path="/api/v1/argocd-upgrade")
    assert (status, line["decision"]) == (400, "denied")
    status, line = one({"chart_version": "1.2.3", "stage": "acg"}, path="/api/v1/argocd-upgrade")
    assert (status, line["decision"], line["action"]) == (202, "allowed", "argocd-upgrade")


def test_api_cluster_audit_never_writes_allowed_for_a_refused_request(rig):
    bodies = [{"action": "up", "provider": "bad"}, {"action": "up"}, {"action": "kill"}, {"action": "down", "provider": "gcp",
              "trust_vault_ca": True}, {"action": "nope"}, {"action": "up", "provider": "aws", "notify_route": 5},
              {"action": "up", "provider": "aws", "dry_run": "yes"}]
    for body in bodies:
        status, _payload = _api(rig, body)
        assert status == 400, body
    lines = _audit_lines()
    assert len(lines) == len(bodies)
    assert {line["decision"] for line in lines} == {"denied"} and {line["allowed"] for line in lines} == {False}
    rig.mp.setattr(wh, "_running_cluster_job", lambda: ("run1", "up"))
    assert _api(rig, {"action": "down", "provider": "gcp"})[0] == 409
    assert _audit_lines()[-1]["decision"] == "denied"


REPORT = {"command": "/cluster-up", "reason": "usage", "provider": "", "channel_id": CHAN, "slack_user_id": ADMIN}


def test_slack_refusal_route_writes_exactly_one_denied_line_and_nothing_else(rig):
    before = _listing(rig)
    body = {"command": "/cluster-down", "reason": "console-only", "provider": "hostinger",
            "slack_user_id": ADMIN, "channel_id": CHAN}
    status, payload = _api(rig, body, path="/api/v1/slack-refusal", headers={
        "X-K3DM-Source-Command": "/cluster-down", "X-K3DM-Actor": "slack:john.doe:" + ADMIN})
    assert (status, payload) == (200, {"ok": True})
    lines = _audit_lines()
    assert len(lines) == 1
    line = lines[0]
    assert (line["decision"], line["allowed"], line["reason"], line["provider"]) == ("denied", False, "console-only", "hostinger")
    assert (line["path"], line["action"], line["slack_user_id"], line["channel_id"]) == ("/slack/commands", "cluster-down", ADMIN, CHAN)
    assert line["actor"] == "slack:john.doe:" + ADMIN and line["source_command"] == "/cluster-down"
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize("command", ["/cluster-down", "/cluster-up", "/cluster-resume", "/argocd-upgrade"])
def test_slack_refusal_route_accepts_each_worker_command_and_reason(rig, command):
    for reason in ("usage", "console-only", "not-from-slack"):
        status, _payload = _api(rig, {**REPORT, "command": command, "reason": reason}, path="/api/v1/slack-refusal")
        assert status == 200
    assert [(l["action"], l["reason"]) for l in _audit_lines()] == [(command.lstrip("/"), r) for r in ("usage", "console-only", "not-from-slack")]


def test_slack_refusal_route_rejects_anything_outside_the_vocabulary_without_a_line(rig):
    for bad in ({}, {"command": "/cluster-up", "reason": "usage"}, {"command": CANARY, "reason": "usage"}, {"command": "/cluster-down hostinger", "reason": "usage"},
                {"command": "/cluster-down", "reason": CANARY}, {"command": "/cluster-down", "reason": "job-running"},
                {"command": "/cluster-down", "reason": "usage", "provider": CANARY},
                {"command": "/cluster-down", "reason": "usage", "provider": "aws"},
                {"command": "/cluster-down", "reason": ["usage"]}):
        status, payload = _api(rig, bad, path="/api/v1/slack-refusal")
        assert status == 400 and CANARY not in json.dumps(payload), bad
    assert _audit_lines() == [] and rig.started == [] and _lifecycle_jobs(rig) == []


def test_slack_refusal_route_is_rate_limited_and_policy_checked(rig):
    good = dict(REPORT)
    rig.mp.setattr(wh, "_rate_limited", lambda bucket: bucket == "slack-refusal")
    assert _api(rig, good, path="/api/v1/slack-refusal")[0] == 429
    assert _audit_lines() == []
    rig.mp.setattr(wh, "_rate_limited", lambda bucket: False)
    status, _payload = _api(rig, good, path="/api/v1/slack-refusal", role="cloud-runner")
    assert status == 403
    lines = _audit_lines()
    assert len(lines) == 1 and lines[0]["decision"] == "denied" and lines[0]["action"] == "slack-refusal"
    assert _api(rig, good, path="/api/v1/slack-refusal", role="reader")[0] == 200
    assert len(_audit_lines()) == 2 and rig.started == []


def test_every_make_up_or_down_argv_in_the_webhook_names_its_provider():
    found = []
    for path in [ROOT / "bin" / "k3dm-webhook", *sorted((ROOT / "scripts" / "lib" / "webhook").glob("*.py"))]:
        for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
            if isinstance(node, ast.List) and len(node.elts) >= 2 and all(isinstance(e, ast.Constant) for e in node.elts[:2]):
                if [node.elts[0].value, node.elts[1].value] in (["make", "up"], ["make", "down"]):
                    found.append((path.name, node.lineno, "CLUSTER_PROVIDER=" in ast.unparse(node)))
    assert sorted({name for name, _line, _pinned in found}) == ["console_only.py", "lifecycle.py"], found
    assert len(found) >= 4, found
    assert all(pinned for _name, _line, pinned in found), found


def test_k3dm_passthrough_has_no_teardown_target():
    for name, spec in wh.MAKE_TARGETS.items():
        assert name not in ("down", "up", "cluster-down", "cluster-up")
        assert "destroy" not in name and "teardown" not in name
        for key in tuple(spec.get("required", ())) + tuple(spec.get("optional", ())):
            assert key not in ("CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE")


def test_k3dm_rejects_teardown_arguments_and_targets():
    assert wh.parse_make_request("down", {}, True)[1] is not None
    assert wh.parse_make_request("fix-status", {"NS": "x", "KEEP_LOCAL": "0"}, False)[1] is not None
    assert wh.parse_make_request("fix-status", {"NS": "x"}, False)[1] is None


def test_thread_k3dm_down_never_starts_a_job(rig):
    notices = _handle(rig, "k3dm down")
    assert rig.started == []
    assert any("unknown target" in n for n in notices)


def test_cleanup_stale_sandbox_spawns_only_its_local_script(rig):
    assert wh._spawn_capture_text.guard_name == "k3dm_webhook_slack_lifecycle_policy._spawn_capture_text"
    calls = []

    def counting(cmd, **kwargs):
        calls.append(list(cmd))
        return 0, "", False

    rig.mp.setattr(wh, "_spawn_capture_text", counting)
    rig.mp.setattr(wh, "_run_stale_sandbox_cleanup", _REAL_STALE_CLEANUP)
    wh._run_stale_sandbox_cleanup("job", True, "")
    wh._run_stale_sandbox_cleanup("job", False, "")
    assert calls == [[str(ROOT / "bin" / "cleanup-stale-sandbox"), "--confirm"],
                     [str(ROOT / "bin" / "cleanup-stale-sandbox"), "--dry-run"]]


def test_cloud_actions_down_is_aws_only():
    from webhook import cloud_actions
    seen = []
    for name, (_method, path, _params, fixed) in cloud_actions.ACTION_ALLOWLIST.items():
        if path == "/api/v1/cluster":
            seen.append(name)
            assert fixed["provider"] == "aws", name
    assert seen == ["sandbox-up", "sandbox-down"]
    assert policy.CLOUD_RUNNER_LIFECYCLE == {"cluster-up@aws", "cluster-down@aws"}


def test_audit_line_for_queued_cluster_down(rig):
    cases = [("cluster-down aws", "top", "aws"), ("cluster-down gcp", "thread", "gcp"),
             ("/down az", "thread", "az")]
    for index, (text, mode, provider) in enumerate(cases):
        rig.started.clear()
        _events(rig, text, mode=mode, event_id=f"Ev-test-q{index}",
                extra={"app_id": PROV_A, "client_msg_id": PROV_M})
        lines = _audit_lines()
        assert len(lines) == index + 1
        line = lines[-1]
        queued = _cluster_targets(rig)
        assert line["decision"] == "allowed" and line["allowed"] is True
        assert line["path"] == "/slack/events" and line["action"] == "cluster-down"
        assert line["provider"] == provider == queued[0][1][2]
        assert line["slack_user_id"] == ADMIN and line["channel_id"] == CHAN
        assert line["source_id"] == f"Ev-test-q{index}" and line["actor"] == f"slack-thread:{ADMIN}"
        assert line["provenance"] == {"has_bot_id": False, "has_app_id": True, "has_client_msg_id": True,
                                      "has_bot_profile": False, "subtype": ""}
        for key in ("ts", "role", "reason", "request_action", "source_command"):
            assert key in line


@pytest.mark.parametrize("text", [
    "cluster-down hostinger", "/cluster-down hostinger", "cluster-down k3s-hostinger", "cluster-down hub",
    "cluster-down aws hostinger",
])
def test_audit_line_for_console_only_refusals(rig, text):
    _handle(rig, text)
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["decision"] == "denied" and lines[0]["allowed"] is False
    assert lines[0]["reason"] == "console-only" and lines[0]["slack_user_id"] == ADMIN
    assert lines[0]["provider"] in ("hostinger", "hub")


def test_audit_line_for_slash_down_alias_hostinger(rig):
    _events(rig, "/down hostinger", mode="thread")
    lines = _audit_lines()
    assert len(lines) == 1 and lines[0]["reason"] == "console-only" and lines[0]["provider"] == "hostinger"


def test_audit_lines_for_other_refusals(rig):
    for text, reason in (("cluster-down aws gcp", "not-from-slack"), ("cluster-down k3s-oci", "not-from-slack"),
                         ("cluster-down", "usage"), ("cluster-up hostinger", "console-only")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1 and lines[-1]["reason"] == reason and lines[-1]["decision"] == "denied"
    rig.mp.setattr(wh, "_running_cluster_job", lambda: ("run1", "up"))
    for text, provider in (("cluster-down aws", "aws"), ("cluster-up gcp", "gcp"), ("cluster-resume az", "az")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1 and lines[-1]["reason"] == "job-running" and lines[-1]["provider"] == provider
    assert _cluster_targets(rig) == []


def test_audit_line_for_role_refusal(rig):
    _handle(rig, "cluster-down aws", role="reader", user=READER)
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["slack_user_id"] == READER and lines[0]["decision"] == "denied"
    assert lines[0]["reason"].startswith("requires ") and lines[0]["channel_id"] == CHAN
    assert lines[0]["action"] == "thread-cluster-down"


def test_audit_line_for_unallowlisted_sender(rig):
    _events(rig, "cluster-down hostinger", allowlisted=False, user="U-TEST-STRANGER")
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["decision"] == "denied" and lines[0]["reason"] == "unallowlisted"
    assert lines[0]["slack_user_id"] == "U-TEST-STRANGER" and lines[0]["source_id"] == "Ev-test-1"
    assert _cluster_targets(rig) == []
    for index, text in enumerate(("/down hostinger", "/resume aws", "/up aws", "kill deadbeef", "cluster-resume aws"), start=2):
        _events(rig, text, allowlisted=False, user="U-TEST-STRANGER", mode="thread", event_id=f"Ev-test-{index}")
        assert len(_audit_lines()) == index, text
        assert _audit_lines()[-1]["reason"] == "unallowlisted"
    count = len(_audit_lines())
    _events(rig, "hello there", allowlisted=False, user="U-TEST-STRANGER", event_id="Ev-test-9")
    _events(rig, "resume aws", allowlisted=False, user="U-TEST-STRANGER", event_id="Ev-test-10")
    assert len(_audit_lines()) == count


def test_audit_lines_for_allowed_cluster_up_resume_and_kill(rig):
    _handle(rig, "cluster-up aws")
    _handle(rig, "cluster-resume aws")
    (rig.jobs / "deadbeef").mkdir()
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: None)
    _handle(rig, "kill deadbeef")
    _handle(rig, "cluster-up --trust-vault-ca")
    lines = _audit_lines()
    assert [(l["action"], l["decision"], l["provider"]) for l in lines] == [
        ("cluster-up", "allowed", "aws"), ("cluster-resume", "allowed", "aws"), ("kill", "allowed", ""),
        ("cluster-up", "allowed", "")]
    assert all(l["slack_user_id"] == ADMIN for l in lines)


def test_audit_lines_for_refused_events_resume_and_kill(rig):
    for text in ("cluster-resume hostinger", "cluster-resume hub", "cluster-resume", "/resume hostinger"):
        before = len(_audit_lines())
        rig.started.clear()
        _events(rig, text, mode="thread")
        lines = _audit_lines()
        assert len(lines) == before + 1, text
        assert (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "usage")
    assert [l["provider"] for l in _audit_lines()] == ["hostinger", "hub", "", "hostinger"]
    (rig.jobs / "deadbeef").mkdir()
    for text, reason in (("kill", "usage"), ("kill ffffffff", "no-such-job"), ("kill deadbeef", "no-such-job")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1, text
        assert (lines[-1]["action"], lines[-1]["decision"], lines[-1]["reason"]) == ("kill", "denied", reason)
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)

    def boom(pid, sig):
        raise ProcessLookupError("gone")

    rig.mp.setattr(wh.os, "killpg", boom)
    before = len(_audit_lines())
    notices = _handle(rig, "kill deadbeef")
    lines = _audit_lines()
    assert len(lines) == before + 1 and (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "signal-failed")
    assert notices[-1].startswith("Kill not sent")
    wh._running_procs.pop("deadbeef", None)
    (rig.jobs / "deadbeef" / "status").write_text("detached")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (409, {"error": "pid no longer matches the job"}))
    _handle(rig, "kill deadbeef")
    assert (_audit_lines()[-1]["decision"], _audit_lines()[-1]["reason"]) == ("denied", "signal-failed")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (202, {"status": "detached"}))
    _handle(rig, "kill deadbeef")
    assert _audit_lines()[-1]["decision"] == "allowed"


def test_audit_lines_for_events_argocd_upgrade(rig):
    for text, decision, reason in (("argocd-upgrade", "denied", "usage"), ("argocd-upgrade 1.2.3 infra", "denied", "usage"),
                                   ("argocd-upgrade 1.2.3 bogus", "denied", "usage"),
                                   ("argocd-upgrade 1.2.3 acg", "allowed", ""),
                                   ("argocd-upgrade 1.2.3 infra confirm", "allowed", "")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1, text
        assert (lines[-1]["action"], lines[-1]["decision"], lines[-1]["reason"]) == ("argocd-upgrade", decision, reason)
    assert [item[1][2] for item in rig.started if item[0] is wh._run_upgrade_thread_job] == ["acg", "infra"]


def test_audit_lines_for_the_api_route(rig):
    def count():
        return len(_audit_lines())

    for body, role, status, decision, reason, provider in [
        ({"action": "down", "provider": "hostinger"}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "down", "provider": "hostinger", "trust_vault_ca": True}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "down", "provider": "hostinger"}, "cloud-runner", 403, "denied", "requires admin", "hostinger"),
        ({"action": "up", "provider": "hostinger"}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "up", "provider": "hub"}, "admin", 400, "denied", "invalid-request", "hub"),
        ({"action": "down", "provider": "aws"}, "admin", 202, "allowed", "", "aws"),
        ({"action": "down", "provider": "gcp"}, "admin", 202, "allowed", "", "gcp"),
        ({"action": "down", "provider": "az"}, "admin", 202, "allowed", "", "az"),
        ({"action": "up", "provider": "aws"}, "admin", 202, "allowed", "", "aws"),
    ]:
        before = count()
        got, _payload = _api(rig, {**body, "slack_user_id": ADMIN, "channel_id": CHAN},
                             role=role, headers={"X-K3DM-Source-Command": "/cluster-down"})
        assert got == status, (body, role, _payload)
        lines = _audit_lines()
        assert len(lines) == before + 1, (body, role)
        line = lines[-1]
        assert line["decision"] == decision and line["provider"] == provider
        assert line["reason"] == reason or reason == "requires admin" and line["reason"].startswith("requires ")
        assert line["slack_user_id"] == ADMIN and line["channel_id"] == CHAN
        assert line["source_command"] == "/cluster-down" and line["path"] == "/api/v1/cluster"


def test_audit_lines_never_contain_text_or_raw_values(rig):
    _handle(rig, f"cluster-down {CANARY}")
    _handle(rig, f"cluster-down hostinger {CANARY}")
    _events(rig, f"cluster-down aws {CANARY}", extra={"bot_profile": {"name": PROV_B}, "app_id": PROV_A,
                                                    "client_msg_id": PROV_M})
    _api(rig, {"action": "down", "provider": CANARY, "slack_user_id": CANARY, "channel_id": CANARY},
         headers={"X-K3DM-Source-Command": CANARY, "X-K3DM-Actor": f"{CANARY} free text"})
    _api(rig, {"action": CANARY, "provider": CANARY, "slack_user_id": CANARY},
         headers={"X-K3DM-Source-Command": CANARY})
    _api(rig, {"target": CANARY}, path="/api/v1/make")
    _handle(rig, "/canary-lemon-42", role="cloud-runner")
    raw = (policy.AUDIT_DIR / "remote-operator.jsonl").read_text(encoding="utf-8")
    assert len(raw.splitlines()) >= 7
    for secret in (CANARY, CANARY.lower(), PROV_A, PROV_B, PROV_M):
        assert secret not in raw
    for line in _audit_lines():
        assert line["provider"] in ("", "aws", "gcp", "az", "hostinger", "hub", "other")
        assert line["request_action"] in ("", "up", "down", "kill", "trust-vault-ca", "other")
        assert line["source_command"] in ("", "direct-api", "other") or line["source_command"].startswith("/")
        assert line["slack_user_id"] in ("", ADMIN, "other")
        assert line["actor"] in ("direct-token", f"slack-thread:{ADMIN}", "other", "slack-thread:cloud-runner")
        assert line["action"] in ("cluster", "cluster-down", "cluster-up", "cluster-kill", "other", "thread-other")
        assert line["action"] != "make:" + CANARY


def test_audit_actor_and_action_keep_their_legitimate_values(rig):
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Actor": "slack:john.doe:" + ADMIN})
    _api(rig, {"action": "down", "provider": "aws"})
    _handle(rig, "cluster-down aws")
    assert [(l["actor"], l["action"]) for l in _audit_lines()] == [
        ("slack:john.doe:" + ADMIN, "cluster-down"), ("direct-token", "cluster-down"), (f"slack-thread:{ADMIN}", "cluster-down")]


def test_audit_source_command_vocabulary_keeps_direct_api_and_unknown(rig):
    _api(rig, {"action": "down", "provider": "aws"})
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Source-Command": "unknown"})
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Source-Command": CANARY})
    assert [l["source_command"] for l in _audit_lines()] == ["direct-api", "unknown", "other"]


def test_audit_exactly_one_line_per_attempt(rig):
    attempts = ["cluster-down aws", "cluster-down gcp", "cluster-down hostinger", "cluster-down hub",
                "cluster-down aws gcp", "cluster-down", "cluster-up hostinger", "cluster-up aws",
                "cluster-resume az", "cluster-resume hostinger", "kill", "argocd-upgrade 1.2.3 acg", "argocd-upgrade"]
    for count, text in enumerate(attempts, start=1):
        rig.started.clear()
        _handle(rig, text)
        assert len(_audit_lines()) == count, text


def test_audit_dir_and_file_are_owner_only(rig):
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    audit_dir = policy.AUDIT_DIR
    assert stat.S_IMODE(audit_dir.stat().st_mode) == 0o700
    assert stat.S_IMODE((audit_dir / "remote-operator.jsonl").stat().st_mode) == 0o600
    audit_dir.chmod(0o755)
    (audit_dir / "remote-operator.jsonl").chmod(0o644)
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert stat.S_IMODE(audit_dir.stat().st_mode) == 0o700
    assert stat.S_IMODE((audit_dir / "remote-operator.jsonl").stat().st_mode) == 0o600
    (audit_dir / "remote-operator.jsonl").chmod(0o644)
    errors = []
    rig.mp.setattr(policy._LOG, "error", lambda msg, *a: errors.append(msg % a))

    def boom(fd, mode):
        raise OSError("no")

    rig.mp.setattr(policy.os, "fchmod", boom)
    before = len((audit_dir / "remote-operator.jsonl").read_text().splitlines())
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert len((audit_dir / "remote-operator.jsonl").read_text().splitlines()) == before + 1
    assert len(errors) == 1 and str(audit_dir) in errors[0]


@pytest.mark.parametrize("error", [OSError("disk full"), RuntimeError("unexpected"), TypeError("odd")])
def test_audit_write_failure_never_blocks_a_refusal_or_an_allowed_command(rig, error):
    def boom(path):
        raise error

    rig.mp.setattr(policy, "_audit_open", boom)
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []
    status, payload = _api(rig, {"action": "down", "provider": "hostinger"})
    assert status == 400 and payload["error"] == DOWN_HOSTINGER
    assert _api(rig, dict(REPORT), path="/api/v1/slack-refusal")[0] == 200
    notices = _handle(rig, "cluster-down aws")
    assert len(_cluster_targets(rig)) == 1 and "queued" in notices[-1]
    status, _payload = _api(rig, {"action": "down", "provider": "gcp"})
    assert status == 202 and len(_cluster_targets(rig)) == 2
    (rig.jobs / "deadbeef").mkdir()
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: None)
    assert _api(rig, {"action": "kill", "job_id": "deadbeef"})[0] == 200
    assert not (policy.AUDIT_DIR / "remote-operator.jsonl").exists()


def test_audit_destination_that_is_not_a_regular_file_is_refused_without_blocking(rig):
    policy.AUDIT_DIR.mkdir(mode=0o700)
    fifo = policy.AUDIT_DIR / "remote-operator.jsonl"
    os.mkfifo(fifo)
    done = threading.Event()

    def attempt():
        wh._audit_remote_action("/x", "a", "actor", "admin", True)
        done.set()

    _thread.start_new_thread(attempt, ())
    finished = done.wait(5)
    if not finished:
        wake = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
        done.wait(5)
        os.close(wake)
    assert finished, "the audit write blocked on a FIFO"
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    reader = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
    try:
        wh._audit_remote_action("/x", "a", "actor", "admin", True)
        assert os.read(reader, 100) == b""
    finally:
        os.close(reader)
    fifo.unlink()
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert stat.S_ISREG((policy.AUDIT_DIR / "remote-operator.jsonl").stat().st_mode)
    assert len(_audit_lines()) == 1


def test_audit_symlink_destination_is_refused_and_the_target_is_not_written(rig):
    policy.AUDIT_DIR.mkdir(mode=0o700)
    target = rig.tmp / "elsewhere.txt"
    target.write_text("keep\n", encoding="utf-8")
    link = policy.AUDIT_DIR / "remote-operator.jsonl"
    os.symlink(target, link)
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert target.read_text(encoding="utf-8") == "keep\n"
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    link.unlink()
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert len(_audit_lines()) == 1 and link.is_file() and not link.is_symlink()


def test_audit_line_keeps_the_old_keys(rig):
    wh._audit_remote_action("/api/v1/x", "act", "actor", "admin", True, body={"provider": "aws", "action": "up",
                                                                           "_source_command": "/cluster-up"},
                            reason="r")
    line = _audit_lines()[0]
    for key in ("ts", "path", "action", "actor", "role", "allowed", "reason", "provider", "request_action",
                "source_command"):
        assert key in line
    assert (line["provider"], line["request_action"], line["source_command"]) == ("aws", "up", "/cluster-up")


def test_audit_context_is_cleared_after_each_command(rig):
    ctx = {"source_id": "Ev-ctx-1", "provenance": {"has_bot_id": False}, "channel_id": CHAN}
    rig.mp.setattr(wh, "_handle_thread_command",
                   lambda *a, **k: wh._audit_slack_attempt("cluster-down", "admin", ADMIN, "denied", "usage"))
    wh._run_thread_command_guarded("job", "cluster-down", "admin", CHAN, user_id=ADMIN, audit_ctx=ctx)
    assert wh._AUDIT_CTX.value == {}
    wh._run_thread_command_guarded("job", "cluster-down", "admin", CHAN, user_id=ADMIN)
    lines = _audit_lines()
    assert lines[0]["source_id"] == "Ev-ctx-1" and lines[1]["source_id"] == ""


DRY_TEXTS = ["cluster-down aws dry", "cluster-down dry-run gcp", "cluster-down az --dry-run", "cluster-down dryrun aws",
             "cluster-up aws dry-run", "cluster-up dry gcp", "cluster-up az dryrun", "cluster-up --trust-vault-ca dry",
             "cluster-up trust-vault-ca --dry-run", "cluster-down dry", "cluster-up dry"]


@pytest.mark.parametrize("text", DRY_TEXTS)
def test_events_every_dry_word_is_refused_with_the_console_text_and_nothing_starts(rig, text):
    assert _handle(rig, text) == [PREVIEW_TEXT]
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    verb = text.split()[0]
    assert _line_summary(_audit_lines()) == [(verb, "denied", "not-from-slack", "")]


def test_events_plain_cluster_commands_still_queue_as_the_positive_control(rig):
    _handle(rig, "cluster-down aws")
    _handle(rig, "cluster-up gcp")
    assert [t[1][1:] for t in _cluster_targets(rig)] == [("down", "aws"), ("up", "gcp")]
    assert all("dry_run" not in t[2] for t in _cluster_targets(rig))


def test_a_job_started_for_a_cluster_action_never_gets_a_preview_flag():
    import inspect
    assert "dry_run" not in inspect.signature(lifecycle._run_cluster).parameters
    assert "dry_run" not in inspect.getsource(lifecycle)
    assert 'spawn_env["DRY_RUN"]' not in inspect.getsource(lifecycle)


def _fake_spawn(rig):
    seen = []

    def spawn(cmd, out, **kwargs):
        seen.append((list(cmd), sorted(kwargs.get("env", {}))))
        raise RuntimeError("stop after the spawn point")

    rig.mp.setattr(lifecycle, "_posix_spawn_job", spawn)
    rig.mp.setattr(lifecycle, "_notify_job", lambda _job, text: rig.notices.append(text))
    rig.mp.setattr(lifecycle, "_push_metrics", lambda *args: None)
    rig.mp.setattr(lifecycle, "_analyze_failure", lambda *args, **kwargs: "")
    rig.mp.setitem(lifecycle._helpers, "running_cluster_job", lambda: None)
    rig.mp.setitem(lifecycle._helpers, "running_procs", {})
    rig.mp.setitem(lifecycle._helpers, "running_procs_lock", threading.Lock())
    return seen


@pytest.mark.parametrize("action", ["up", "down"])
def test_an_inherited_dry_run_variable_stops_up_and_down_before_anything_is_spawned(rig, action):
    seen = _fake_spawn(rig)
    (rig.jobs / "j1").mkdir()
    rig.mp.setenv("DRY_RUN", "1")
    lifecycle._run_cluster("j1", action, "aws")
    assert seen == [] and (rig.jobs / "j1" / "status").read_text().strip() == "refused"
    assert len(rig.notices) == 1 and "DRY_RUN" in rig.notices[0] and "nothing ran" in rig.notices[0]
    rig.notices.clear()
    rig.mp.setenv("DRY_RUN", "")
    lifecycle._run_cluster("j1", action, "aws")
    assert len(seen) == 1 and seen[0][0][0] == "make"
    rig.mp.delenv("DRY_RUN")
    seen.clear()
    lifecycle._run_cluster("j1", action, "aws")
    assert len(seen) == 1


def test_an_inherited_dry_run_variable_stops_resume_and_the_acg_upgrade(rig):
    seen = _fake_spawn(rig)
    (rig.jobs / "j2").mkdir()
    rig.mp.setenv("DRY_RUN", "yes")
    lifecycle._run_cluster_resume("j2", "aws")
    assert seen == [] and (rig.jobs / "j2" / "status").read_text().strip() == "refused" and "DRY_RUN" in rig.notices[-1]
    (rig.jobs / "j3").mkdir()
    rig.mp.setattr(lifecycle, "_current_label", lambda _env: "other")
    lifecycle._run_upgrade("j3", "9.9.9", "acg")
    assert seen == [] and (rig.jobs / "j3" / "status").read_text().strip() == "failed"
    assert "DRY_RUN" in (rig.jobs / "j3" / "output").read_text()
    rig.mp.delenv("DRY_RUN")
    lifecycle._run_upgrade("j3", "9.9.9", "acg")
    assert len(seen) == 1 and seen[0][0] == ["make", "up", "CLUSTER_PROVIDER=k3s-aws"]


def test_internal_hostinger_up_with_the_trust_flag_is_refused_and_trust_only_is_not(rig):
    seen = _fake_spawn(rig)
    (rig.jobs / "j4").mkdir()
    lifecycle._run_cluster("j4", "up", "hostinger", trust_vault_ca=True)
    assert seen == [] and (rig.jobs / "j4" / "status").read_text().strip() == "refused"
    lifecycle._run_cluster("j4", "up", "trust-vault-ca", trust_vault_ca=True)
    assert len(seen) == 1 and seen[0][0] == ["./bin/cluster-up", "--trust-vault-ca"]


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": 5}),
    ("/api/v1/cluster", {"action": "kill", "job_id": ["deadbeef"]}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "response_url": 5}),
    ("/api/v1/cluster", {"action": "down", "provider": "aws", "response_url": {"a": 1}}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "thread_ts": 3}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "channel_id": 7}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "slack_user_id": 7}),
    ("/api/v1/cluster-resume", {"provider": "aws", "response_url": 5}),
    ("/api/v1/cluster-resume", {"provider": "aws", "thread_ts": 3.5}),
    ("/api/v1/cluster-resume", {"provider": "aws", "channel_id": ["C"]}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "response_url": 5}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "channel_id": 7}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "thread_ts": 7}),
    ("/api/v1/argocd-upgrade", {"chart_version": 123, "stage": "acg"}),
])
def test_wrongly_typed_fields_get_one_audited_400_before_any_job_directory_exists(rig, path, body):
    before = _listing(rig)
    lines_before = len(_audit_lines())
    status, payload = _api(rig, body, path=path)
    assert status == 400 and "must be strings" in payload["error"]
    lines = _audit_lines()
    assert len(lines) == lines_before + 1
    assert (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "invalid-request")
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "response_url": "https://hooks.slack.test/r", "thread_ts": "1.2", "channel_id": "C1", "slack_user_id": "U1"}),
    ("/api/v1/cluster-resume", {"provider": "aws", "response_url": "https://hooks.slack.test/r", "thread_ts": "1.2", "channel_id": "C1"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "response_url": "https://hooks.slack.test/r", "channel_id": "C1"}),
])
def test_the_same_requests_with_string_fields_are_accepted_as_the_positive_control(rig, path, body):
    status, _payload = _api(rig, body, path=path)
    assert status == 202
    assert _audit_lines()[-1]["decision"] == "allowed"


def _detached_job(rig, name="deadbeef"):
    job_dir = rig.jobs / name
    job_dir.mkdir()
    (job_dir / "status").write_text("detached")
    rig.mp.setattr(commands, "process_matches", lambda _job: ("ok", {"pid": 4242}))
    return job_dir


def test_detached_kill_leaves_a_marker_only_when_the_signal_was_sent(rig):
    job_dir = _detached_job(rig)
    signals = []

    def failing(pid, sig):
        signals.append((pid, sig))
        raise PermissionError("denied")

    rig.mp.setattr(wh.os, "killpg", failing)
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 503 and not (job_dir / "kill_requested").exists() and len(signals) == 1
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 503 and len(signals) == 2 and not (job_dir / "kill_requested").exists()
    sent = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: sent.append((pid, sig)))
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 202 and len(sent) == 1 and sent[0][0] == 4242 and (job_dir / "kill_requested").is_file()
    assert "already_requested" not in payload
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 202 and payload["already_requested"] is True and len(sent) == 1


def test_detached_kill_of_a_process_that_is_already_gone_says_so_and_leaves_no_marker(rig):
    job_dir = _detached_job(rig)

    def gone(pid, sig):
        raise ProcessLookupError("gone")

    rig.mp.setattr(wh.os, "killpg", gone)
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 409 and payload["error"] == "process is already gone" and not (job_dir / "kill_requested").exists()


def test_detached_kill_audit_reasons_for_a_failed_retry_and_a_repeat(rig):
    job_dir = _detached_job(rig)
    attempts = []

    def flaky(pid, sig):
        attempts.append(pid)
        if len(attempts) == 1:
            raise PermissionError("denied")

    rig.mp.setattr(wh.os, "killpg", flaky)
    body = {"action": "kill", "job_id": job_dir.name}
    results = [_api(rig, body)[0] for _ in range(3)]
    assert results == [503, 202, 202] and attempts == [4242, 4242]
    assert [(l["decision"], l["reason"]) for l in _audit_lines()] == [
        ("denied", "signal-failed"), ("allowed", ""), ("denied", "already-requested")]
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: (_ for _ in ()).throw(ProcessLookupError("gone")))
    (job_dir / "kill_requested").unlink()
    assert _api(rig, body)[0] == 409
    assert (_audit_lines()[-1]["decision"], _audit_lines()[-1]["reason"]) == ("denied", "already-gone")


GOOD_REPORT = {"command": "/cluster-down", "reason": "console-only", "provider": "hostinger", "channel_id": CHAN, "slack_user_id": ADMIN}


@pytest.mark.parametrize("bad", [
    {k: v for k, v in GOOD_REPORT.items() if k != "slack_user_id"},
    {k: v for k, v in GOOD_REPORT.items() if k != "channel_id"},
    {k: v for k, v in GOOD_REPORT.items() if k != "provider"},
    {**GOOD_REPORT, "slack_user_id": ""}, {**GOOD_REPORT, "channel_id": ""},
    {**GOOD_REPORT, "slack_user_id": "u-lower"}, {**GOOD_REPORT, "channel_id": "C" * 40},
    {**GOOD_REPORT, "slack_user_id": 5}, {**GOOD_REPORT, "channel_id": ["C"]},
    {**GOOD_REPORT, "action": "kill"}, {**GOOD_REPORT, "request_action": "up"}, {**GOOD_REPORT, "extra": CANARY},
    {**GOOD_REPORT, "thread_ts": "1.2"}, {**GOOD_REPORT, "response_url": "https://hooks.slack.test/r"},
])
def test_slack_refusal_route_wants_exactly_the_worker_fields_and_writes_no_line_otherwise(rig, bad):
    status, payload = _api(rig, bad, path="/api/v1/slack-refusal")
    assert status == 400 and CANARY not in json.dumps(payload)
    assert _audit_lines() == []
    status, _payload = _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal")
    assert status == 200 and len(_audit_lines()) == 1


def test_slack_refusal_line_is_built_from_the_validated_fields_only(rig):
    status, _payload = _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal", headers={
        "X-K3DM-Source-Command": "/cluster-down", "X-K3DM-Actor": "slack:john.doe:" + ADMIN})
    assert status == 200
    line = _audit_lines()[0]
    assert (line["action"], line["provider"], line["slack_user_id"], line["channel_id"]) == ("cluster-down", "hostinger", ADMIN, CHAN)
    assert line["request_action"] == ""


def test_slack_refusal_route_has_its_own_rate_bucket_and_leaves_the_api_bucket_alone(rig):
    buckets = []
    rig.mp.setattr(wh, "_rate_limited", lambda bucket: buckets.append(bucket) or False)
    assert _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal")[0] == 200
    assert buckets == ["slack-refusal"]
    buckets.clear()
    assert _api(rig, {"action": "up", "provider": "aws"})[0] == 202
    assert buckets == ["api"]


def test_a_burst_of_refusal_reports_does_not_rate_limit_the_next_api_call(rig):
    rig.mp.setattr(wh, "_rate_limited", policy._rate_limited)
    rig.mp.setattr(policy, "_rate_hits", {})
    rig.mp.setattr(policy, "_RATE_MAX_DEFAULT", 3)
    statuses = [_api(rig, GOOD_REPORT, path="/api/v1/slack-refusal")[0] for _ in range(6)]
    assert statuses == [200, 200, 200, 429, 429, 429]
    assert len(_audit_lines()) == 3
    assert _api(rig, {"action": "up", "provider": "aws"})[0] == 202
    for _ in range(2):
        assert _api(rig, {"action": "up", "provider": "gcp"})[0] in (202, 409)
    assert _api(rig, {"action": "up", "provider": "gcp"})[0] == 429


def test_the_argocd_upgrade_refusal_report_is_accepted_and_audited(rig):
    report = {**GOOD_REPORT, "command": "/argocd-upgrade", "reason": "usage", "provider": ""}
    assert _api(rig, report, path="/api/v1/slack-refusal")[0] == 200
    assert _line_summary(_audit_lines()) == [("argocd-upgrade", "denied", "usage", "")]


SIGNAL_ERROR = PermissionError("denied")


def _running_job(rig, name="deadbeef"):
    job_dir = rig.jobs / name
    job_dir.mkdir(exist_ok=True)
    (job_dir / "status").write_text("running")
    rig.mp.setitem(wh._running_procs, name, 987654)
    return job_dir


def _kill_paths(rig, job_dir):
    return {
        "events": lambda: _handle(rig, f"kill {job_dir.name}"),
        "api": lambda: _api(rig, {"action": "kill", "job_id": job_dir.name}),
    }


@pytest.mark.parametrize("dry", [True, "true", "false", 1, 0, None, "", [True], {"a": 1}, "dry-run", [], 0.0])
@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": "deadbeef"}),
    ("/api/v1/cluster-resume", {"provider": "aws"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg"}),
])
def test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade(rig, path, body, dry):
    job_dir = _running_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    before = _listing(rig)
    lines_before = len(_audit_lines())
    status, payload = _api(rig, {**body, "dry_run": dry}, path=path)
    assert status == 400 and "dry_run" in payload["error"]
    assert signals == [] and rig.started == [] and _listing(rig) == before
    lines = _audit_lines()
    assert len(lines) == lines_before + 1
    assert (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "invalid-request")
    assert not (job_dir / "kill_requested").exists()


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": "deadbeef"}),
    ("/api/v1/cluster-resume", {"provider": "aws"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg"}),
])
def test_api_dry_run_false_or_absent_is_the_positive_control_on_kill_resume_and_upgrade(rig, path, body):
    _running_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    for extra in ({}, {"dry_run": False}):
        status, _payload = _api(rig, {**body, **extra}, path=path)
        assert status in (200, 202), (path, extra)
    assert _audit_lines()[-1]["decision"] == "allowed"


RESUME_BAD = ["cluster-resume aws hostinger", "cluster-resume aws dry-run", "cluster-resume dry aws", "cluster-resume aws gcp",
              "cluster-resume aws aws", "cluster-resume hostinger", "cluster-resume aws " + chr(0xA0) + "gcp",
              "cluster-resume aws --trust-vault-ca", "cluster-resume"]


@pytest.mark.parametrize("text", RESUME_BAD)
def test_events_cluster_resume_takes_exactly_one_provider_and_audits_every_refusal(rig, text):
    _handle(rig, text)
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    lines = _audit_lines()
    assert len(lines) == 1 and (lines[0]["decision"], lines[0]["reason"]) == ("denied", "usage")
    assert lines[0]["action"] == "cluster-resume"


@pytest.mark.parametrize("text", ["cluster-resume aws", "cluster-resume GCP", "/cluster-resume az", "resume aws"])
def test_events_cluster_resume_with_one_provider_still_queues_as_the_positive_control(rig, text):
    _handle(rig, text if text.startswith(("cluster", "/")) else "/" + text)
    targets = [item for item in rig.started if item[0] is wh._run_cluster_resume]
    assert len(targets) == 1 and targets[0][1][1] == text.split()[-1].lower()
    assert _line_summary(_audit_lines())[0][:3] == ("cluster-resume", "allowed", "")


@pytest.mark.parametrize("name", ["DRY_RUN", "K3DM_DEPLOY_DRY_RUN"])
@pytest.mark.parametrize("value", ["1", "yes", "true", "2", " 1"])
def test_either_inherited_preview_variable_stops_every_job_that_runs_make_up_or_down(rig, name, value):
    seen = _fake_spawn(rig)
    rig.mp.setenv(name, value)
    for index, runner in enumerate((lambda j: lifecycle._run_cluster(j, "up", "aws"), lambda j: lifecycle._run_cluster(j, "down", "aws"),
                                    lambda j: lifecycle._run_cluster_resume(j, "aws"))):
        (rig.jobs / f"p{index}").mkdir()
        runner(f"p{index}")
        assert (rig.jobs / f"p{index}" / "status").read_text().strip() == "refused" and name in rig.notices[-1]
    (rig.jobs / "p9").mkdir()
    rig.mp.setattr(lifecycle, "_current_label", lambda _env: "other")
    lifecycle._run_upgrade("p9", "9.9.9", "acg")
    assert seen == [] and name in (rig.jobs / "p9" / "output").read_text()


@pytest.mark.parametrize("name", ["DRY_RUN", "K3DM_DEPLOY_DRY_RUN"])
@pytest.mark.parametrize("value", ["0", ""])
def test_an_inherited_preview_variable_set_to_zero_or_empty_is_not_a_preview(rig, name, value):
    seen = _fake_spawn(rig)
    rig.mp.setenv(name, value)
    (rig.jobs / "q1").mkdir()
    lifecycle._run_cluster("q1", "up", "aws")
    (rig.jobs / "q2").mkdir()
    lifecycle._run_cluster("q2", "down", "aws")
    assert len(seen) == 2 and all(name not in text for text in rig.notices)


def test_the_inherited_preview_guard_refuses_whatever_the_scripts_would_treat_as_a_preview():
    root = Path(__file__).resolve().parents[3]
    up = (root / "bin" / "cluster-up").read_text()
    down = (root / "bin" / "cluster-down").read_text()
    overrides = (root / "scripts" / "lib" / "system_overrides.sh").read_text()
    assert '"${K3DM_DEPLOY_DRY_RUN:-0}" == "1"' in up and '"${K3DM_DEPLOY_DRY_RUN:-0}" == "1"' in down
    assert '"${DRY_RUN:-0}" == "1"' in overrides and '"${K3DM_DEPLOY_DRY_RUN:-0}" == "1"' in overrides
    for name in ("DRY_RUN", "K3DM_DEPLOY_DRY_RUN"):
        for value in ("", "0", "1", "yes", "true", "2", " 1"):
            scripts_preview = value == "1"
            env = {name: value}
            guard = None
            with pytest.MonkeyPatch.context() as mp:
                mp.delenv("DRY_RUN", raising=False)
                mp.delenv("K3DM_DEPLOY_DRY_RUN", raising=False)
                mp.setenv(name, env[name])
                guard = lifecycle._inherited_preview_text()
            assert (guard is not None) or not scripts_preview, (name, value)
            assert (guard is None) == (value in ("", "0")), (name, value)


def test_a_failed_kill_signal_leaves_no_marker_and_a_retry_sends_again_even_after_a_restart(rig):
    for label in ("events", "api"):
        job_dir = _running_job(rig, "deadbeef" if label == "events" else "feedface")
        signals = []

        def flaky(pid, sig, signals=signals):
            signals.append(pid)
            if len(signals) == 1:
                raise SIGNAL_ERROR

        rig.mp.setattr(wh.os, "killpg", flaky)
        _kill_paths(rig, job_dir)[label]()
        assert signals == [987654] and not (job_dir / "kill_requested").exists(), label
        wh._running_procs.pop(job_dir.name, None)
        (job_dir / "status").write_text("detached")
        rig.mp.setattr(commands, "process_matches", lambda _job: ("ok", {"pid": 4242}))
        code, payload = wh._request_detached_kill(job_dir)
        assert code == 202 and "already_requested" not in payload and len(signals) == 2, label
        assert (job_dir / "kill_requested").is_file()


def test_a_failed_signal_does_not_remove_a_marker_that_an_earlier_kill_wrote(rig):
    job_dir = _running_job(rig)
    (job_dir / "kill_requested").write_text("1.0")
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: (_ for _ in ()).throw(SIGNAL_ERROR))
    _handle(rig, "kill deadbeef")
    assert (job_dir / "kill_requested").read_text() == "1.0"


@pytest.mark.parametrize("label", ["events", "api"])
def test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed(rig, label):
    job_dir = _running_job(rig)

    def exits_at_once(pid, sig):
        commands.set_status(job_dir, "failed")

    rig.mp.setattr(wh.os, "killpg", exits_at_once)
    _kill_paths(rig, job_dir)[label]()
    assert (job_dir / "status").read_text().strip() == "killed"
    assert (job_dir / "kill_requested").is_file()


@pytest.mark.parametrize("label", ["events", "api"])
def test_a_running_jobs_marker_that_cannot_be_written_does_not_stop_the_kill(rig, label):
    job_dir = _running_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    real = Path.write_text

    def refuse(self, *args, **kwargs):
        if self.name == "kill_requested":
            raise PermissionError("read-only")
        return real(self, *args, **kwargs)

    rig.mp.setattr(Path, "write_text", refuse)
    result = _kill_paths(rig, job_dir)[label]()
    assert signals == [987654]
    assert _audit_lines()[-1]["decision"] == "allowed"
    if label == "api":
        assert result[0] == 200


def test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill(rig, caplog):
    job_dir = _detached_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    real = Path.write_text

    def refuse(self, *args, **kwargs):
        if self.name == "kill_requested":
            raise PermissionError("read-only")
        return real(self, *args, **kwargs)

    rig.mp.setattr(Path, "write_text", refuse)
    with caplog.at_level("ERROR"):
        status, payload = _api(rig, {"action": "kill", "job_id": job_dir.name})
    assert status == 202 and signals == [4242] and "already_requested" not in payload
    assert _line_summary(_audit_lines()) == [("cluster-kill", "allowed", "", "")]
    assert any("kill_requested" in record.getMessage() for record in caplog.records)
    assert not (job_dir / "kill_requested").exists()
    _handle(rig, "kill " + job_dir.name)
    assert signals == [4242, 4242] and _audit_lines()[-1]["decision"] == "allowed"


SURROGATE = chr(0xD800)


@pytest.mark.parametrize("key", ["response_url", "channel_id", "thread_ts", "slack_user_id"])
@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "down", "provider": "aws"}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws"}),
    ("/api/v1/cluster-resume", {"provider": "aws"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg"}),
])
def test_text_fields_that_cannot_be_encoded_get_one_audited_400_before_any_job_directory_exists(rig, path, body, key):
    before = _listing(rig)
    lines_before = len(_audit_lines())
    status, payload = _api(rig, {**body, key: SURROGATE}, path=path)
    assert status == 400 and "must be strings" in payload["error"]
    lines = _audit_lines()
    assert len(lines) == lines_before + 1 and (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "invalid-request")
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": SURROGATE}),
    ("/api/v1/argocd-upgrade", {"chart_version": SURROGATE, "stage": "acg"}),
])
def test_a_job_id_or_chart_version_that_cannot_be_encoded_is_the_same_audited_400(rig, path, body):
    before = _listing(rig)
    status, _payload = _api(rig, body, path=path)
    assert status == 400 and _listing(rig) == before
    assert _line_summary(_audit_lines())[-1][1:3] == ("denied", "invalid-request")


def test_text_fields_with_ordinary_non_ascii_letters_are_still_accepted_as_the_positive_control(rig):
    status, _payload = _api(rig, {"action": "up", "provider": "aws", "response_url": "https://hooks.slack.test/" + chr(0xE9)})
    assert status == 202


NON_ASCII_TAILS = [chr(0x85), chr(0xA0), chr(0xFEFF), chr(0x2028), chr(0x200B), chr(0x1F), chr(0x1C)]


@pytest.mark.parametrize("space", NON_ASCII_TAILS)
@pytest.mark.parametrize("where", ["trailing", "leading"])
@pytest.mark.parametrize(("text", "notice"), [
    ("cluster-down aws", DOWN_UNAVAILABLE), ("cluster-up gcp", UP_USAGE), ("cluster-resume az", None),
])
def test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end(rig, text, notice, space, where):
    raw = text + space if where == "trailing" else space + text
    _events(rig, raw)
    assert [t for t in rig.started if t[0] in (wh._run_cluster, wh._run_cluster_resume)] == []
    assert _lifecycle_jobs(rig) == []
    lines = _audit_lines()
    if where == "leading" and space in (chr(0xFEFF), chr(0x200B)):
        assert lines == []
        return
    assert len(lines) == 1 and lines[0]["decision"] == "denied", (raw, lines)
    if notice:
        assert rig.notices == [notice]


@pytest.mark.parametrize("text", ["cluster-down aws\n", "cluster-down aws \t", " cluster-down aws", "cluster-down aws "])
def test_events_still_queue_a_lifecycle_command_with_ascii_space_at_either_end(rig, text):
    _events(rig, text)
    assert [t[1][1:] for t in rig.started if t[0] is wh._run_cluster] == [("down", "aws")]


def test_events_leave_the_text_of_every_other_command_stripped_as_before(rig):
    seen = []
    rig.mp.setattr(wh, "_run_thread_command_guarded", lambda job, text, *a, **k: seen.append(text))
    for raw in ("cluster-refresh aws" + chr(0xA0), "cluster-status" + chr(0x85), chr(0xA0) + "cluster-diagnose"):
        rig.started.clear()
        _events(rig, raw)
    assert seen == ["cluster-refresh aws", "cluster-status", "cluster-diagnose"]


def test_slack_refusal_route_refuses_a_client_supplied_source_command_key_before_the_server_adds_its_own(rig):
    for extra in ("extra", "/cluster-down", ""):
        status, _payload = _api(rig, {**GOOD_REPORT, "_source_command": extra}, path="/api/v1/slack-refusal")
        assert status == 400
    assert _audit_lines() == []
    status, _payload = _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal", headers={"X-K3DM-Source-Command": "/cluster-down"})
    assert status == 200 and len(_audit_lines()) == 1
````


### Edits to existing files

##### Edit P1: `scripts/lib/webhook/policy.py`

Old:

````python
import os
````

New:

````python
import os
import stat
````


##### Edit P2: `scripts/lib/webhook/policy.py`

Old:

````python
from webhook.config import AUDIT_DIR
from webhook.make_targets import MAKE_TARGETS
````

New:

````python
from webhook.audit_vocab import (
    action_label,
    actor_label,
    provider_label,
    request_action_label,
    slack_id_label,
    source_command_label,
    source_id_label,
)
from webhook.config import AUDIT_DIR
from webhook.log import get_logger
from webhook.make_targets import MAKE_TARGETS

_LOG = get_logger("webhook.policy")
````


##### Edit P3: `scripts/lib/webhook/policy.py`

Old:

````python
    "/api/v1/cleanup-stale-sandbox": {"name": "cleanup-stale-sandbox", "min_role": "admin"},
````

New:

````python
    "/api/v1/cleanup-stale-sandbox": {"name": "cleanup-stale-sandbox", "min_role": "admin"},
    "/api/v1/slack-refusal": {"name": "slack-refusal", "min_role": "reader"},
````


##### Edit P4: `scripts/lib/webhook/policy.py`

Old:

````python
        if action == "trust-vault-ca" or bool(body.get("trust_vault_ca")):
````

New:

````python
        if action == "trust-vault-ca" or (action == "up" and bool(body.get("trust_vault_ca"))):
````


##### Edit P5: `scripts/lib/webhook/policy.py`

Old:

````python
def _audit_remote_action(path, action_name, actor, role, allowed, body=None, reason=""):
    try:
        AUDIT_DIR.mkdir(parents=True, exist_ok=True)
````

New:

````python
def _audit_open(path):
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NONBLOCK | os.O_NOFOLLOW, 0o600)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise OSError("audit destination is not a regular file")
    try:
        os.fchmod(fd, 0o600)
    except OSError:
        _LOG.error("audit file mode not narrowed path=%s", path)
    return os.fdopen(fd, "a", encoding="utf-8")


def _audit_remote_action(path, action_name, actor, role, allowed, body=None, reason="", *,
                         slack_user_id="", channel_id="", source_id="", decision="",
                         provider="", provenance=None):
    try:
        body = body if isinstance(body, dict) else {}
        decision = decision if decision in ("allowed", "denied") else ("allowed" if allowed else "denied")
        AUDIT_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            os.chmod(AUDIT_DIR, 0o700)
        except OSError:
            _LOG.error("audit directory mode not narrowed path=%s", AUDIT_DIR)
````


##### Edit P6: `scripts/lib/webhook/policy.py`

Old:

````python
            "action": action_name,
            "actor": actor,
            "role": role if role in _ROLE_CAPABILITIES else _normalize_actor_role(role),
            "allowed": bool(allowed),
            "reason": reason,
            "provider": (body or {}).get("provider", ""),
            "request_action": (body or {}).get("action", ""),
            "source_command": (body or {}).get("_source_command", ""),
        }
        with open(AUDIT_DIR / "remote-operator.jsonl", "a", encoding="utf-8") as handle:
            handle.write(json.dumps(payload, separators=(",", ":")) + "\n")
    except OSError:
````

New:

````python
            "action": action_label(action_name),
            "actor": actor_label(actor),
            "role": role if role in _ROLE_CAPABILITIES else _normalize_actor_role(role),
            "allowed": decision == "allowed",
            "decision": decision,
            "reason": reason,
            "provider": provider_label(provider or body.get("provider", "")),
            "request_action": request_action_label(body.get("action", "")),
            "source_command": source_command_label(body.get("_source_command", "")),
            "slack_user_id": slack_id_label(slack_user_id or body.get("slack_user_id", "")),
            "channel_id": slack_id_label(channel_id or body.get("channel_id", "")),
            "source_id": source_id_label(source_id),
            "provenance": dict(provenance) if isinstance(provenance, dict) else {},
        }
        with _audit_open(AUDIT_DIR / "remote-operator.jsonl") as handle:
            handle.write(json.dumps(payload, separators=(",", ":")) + "\n")
    except Exception:
````


##### Edit L1: `scripts/lib/webhook/lifecycle.py`

Old:

````python
from webhook import commands
````

New:

````python
from webhook import commands
from webhook import console_only
````


##### Edit L2: `scripts/lib/webhook/lifecycle.py`

Old:

````python
            _write_log("Running make up...")
            pid = _posix_spawn_job(["make", "up"], _out_file, cwd=REPO_ROOT)
````

New:

````python
            if _inherited_preview_text():
                raise RuntimeError(_inherited_preview_text())
            _write_log("Running make up...")
            pid = _posix_spawn_job(["make", "up", "CLUSTER_PROVIDER=k3s-aws"], _out_file, cwd=REPO_ROOT,
                                   env=console_only.scrub_env(dict(os.environ)))
````


##### Edit L3: `scripts/lib/webhook/lifecycle.py`

Old:

````python
def _run_cluster(job_id, action, provider="aws", dry_run=False, trust_vault_ca=False):
````

New:

````python


def _inherited_preview_text():
    for name in ("DRY_RUN", "K3DM_DEPLOY_DRY_RUN"):
        if os.environ.get(name, "") not in ("", "0"):
            return f"{name} is set in the webhook's environment, so this command would run as a preview and still change the cluster; nothing ran. Unset {name} and restart the webhook."
    return None


def _run_cluster(job_id, action, provider="aws", trust_vault_ca=False):
    _refusal = console_only.cluster_refusal(action, provider, trust_vault_ca) or _inherited_preview_text()
    if _refusal is not None:
        commands.set_status(JOB_DIR / job_id, "refused")
        _notify_job(job_id, _refusal)
        return
    if action == "down":
        trust_vault_ca = False
````


##### Edit L4: `scripts/lib/webhook/lifecycle.py`

Old:

````python
        _dry_tag = " — DRY_RUN preview" if dry_run else ""
        summary = f"{emoji} *cluster-{action}* ({provider}) — {status} in {elapsed}m{_dry_tag} — job `{job_id}`"
````

New:

````python
        summary = f"{emoji} *cluster-{action}* ({provider}) — {status} in {elapsed}m — job `{job_id}`"
````


##### Edit L5: `scripts/lib/webhook/lifecycle.py`

Old:

````python
        if not dry_run and not trust_vault_ca:
````

New:

````python
        if not trust_vault_ca:
````


##### Edit L6: `scripts/lib/webhook/lifecycle.py`

Old:

````python
        elif _cluster_provider == "k3s-hostinger":
            cmd = ["make", "down", f"CLUSTER_PROVIDER={_cluster_provider}"]
        else:
            cmd = ["make", "down", "KEEP_LOCAL=1"]
        _write_log(f"DRY_RUN: would {' '.join(cmd)}" if dry_run else f"Running {' '.join(cmd)}...")
        _spawn_env = dict(os.environ)
        if dry_run:
            _spawn_env["DRY_RUN"] = "1"
````

New:

````python
        else:
            cmd = console_only.down_argv(provider)
        _write_log(f"Running {' '.join(cmd)}...")
        _spawn_env = dict(os.environ)
        if action == "down":
            _spawn_env = console_only.scrub_env(_spawn_env)
````


##### Edit L7: `scripts/lib/webhook/lifecycle.py`

Old:

````python
        if action == "up" and not dry_run and not trust_vault_ca:
````

New:

````python
        if action == "up" and not trust_vault_ca:
````


##### Edit L8: `scripts/lib/webhook/lifecycle.py`

Old:

````python
    """Re-run make up with K3DM_RESUME=1 to skip completed checkpoints."""
````

New:

````python
    """Re-run make up with K3DM_RESUME=1 to skip completed checkpoints."""
    _refusal = console_only.cluster_refusal("resume", provider) or _inherited_preview_text()
    if _refusal is not None:
        commands.set_status(JOB_DIR / job_id, "refused")
        _notify_job(job_id, _refusal)
        return
````


##### Edit B1: `bin/k3dm-webhook`

Old:

````python
from webhook import commands  # noqa: E402
````

New:

````python
from webhook import commands  # noqa: E402
from webhook import console_only  # noqa: E402
from webhook.audit_vocab import provenance_from_event  # noqa: E402
````


##### Edit B2: `bin/k3dm-webhook`

Old:

````python
    strictest_role,  # noqa: F401 -- re-exported; webhook_policy.py calls wh.strictest_role
````

New:

````python
    strictest_role,  # noqa: F401 -- re-exported; webhook_policy.py calls wh.strictest_role
    _THREAD_COMMAND_MIN_ROLE,
````


##### Edit B3: `bin/k3dm-webhook`

Old:

````python

_DRY_RUN_TOKENS = {"dry", "dry-run", "--dry-run", "dryrun"}
_PROVIDER_TOKENS = {"aws", "gcp", "az", "hostinger"}


def _parse_cluster_args(command):
    """Return (provider, dry_run) from a cluster-up/down Slack command.

    Provider and dry-run tokens may appear in any order after the command word.
    A missing provider is returned as None so mutating callers can refuse it.
    """
    parts = command.strip().split()[1:]
    dry_run = any(p.lower() in _DRY_RUN_TOKENS for p in parts)
    provider = next((p.lower() for p in parts if p.lower() in _PROVIDER_TOKENS), None)
    return provider, dry_run


````

New:

````python

````


##### Edit B4: `bin/k3dm-webhook`

Old:

````python
    _notify_job(job_id, text)

def _handle_thread_command(job_id, command, role="admin", channel_id="", user_id=""):
````

New:

````python
    _notify_job(job_id, text)

_AUDIT_CTX = threading.local()


def _audit_slack_attempt(action_name, role, user_id, decision, reason="", provider="", channel_id=""):
    ctx = getattr(_AUDIT_CTX, "value", None) or {}
    _audit_remote_action(
        "/slack/events", action_name, f"slack-thread:{user_id or role}", role, decision == "allowed",
        reason=reason, decision=decision, slack_user_id=user_id, channel_id=channel_id or ctx.get("channel_id", ""),
        source_id=ctx.get("source_id", ""), provider=provider, provenance=ctx.get("provenance"),
    )


def _handle_thread_command(job_id, command, role="admin", channel_id="", user_id=""):
````


##### Edit B5: `bin/k3dm-webhook`

Old:

````python
        _audit_remote_action(
            "/slack/events", f"thread-{cmd or 'unknown'}", actor, role, False,
            reason=f"requires {required}",
````

New:

````python
        _audit_slack_attempt(
            f"thread-{cmd if cmd in _THREAD_COMMAND_MIN_ROLE else 'other'}", role, user_id, "denied",
            f"requires {required}", channel_id=channel_id,
````


##### Edit B6: `bin/k3dm-webhook`

Old:

````python
        return
    delivery_job_id = job_id
````

New:

````python
        return
    def _audit(decision, name, reason="", provider=""):
        _audit_slack_attempt(name, role, user_id, decision, reason, provider, channel_id)

    delivery_job_id = job_id
````


##### Edit B7: `bin/k3dm-webhook`

Old:

````python
        if error:
            _notify_job(delivery_job_id, error)
````

New:

````python
        if error:
            if cmd == "kill":
                _audit("denied", "kill", "usage" if error.startswith("Usage") else "no-such-job")
            _notify_job(delivery_job_id, error)
````


##### Edit B8: `bin/k3dm-webhook`

Old:

````python
        if not version or stage not in {"acg", "infra"} or len(args) > 2 or (stage == "infra" and not confirm):
````

New:

````python
        if not version or stage not in {"acg", "infra"} or len(args) > 2 or (stage == "infra" and not confirm):
            _audit("denied", "argocd-upgrade", "usage")
````


##### Edit B9: `bin/k3dm-webhook`

Old:

````python
            _notify_job(job_id, "Usage: `argocd-upgrade <chart-version> [acg|infra] [confirm]` — infra requires `confirm`")
            return
        new_job_id = str(uuid.uuid4())[:8]
        new_job_dir = JOB_DIR / new_job_id
        new_job_dir.mkdir(parents=True, exist_ok=True)
        commands.set_status(new_job_dir, "queued")
        thread_ts = _thread_ts_for_job(job_id)
        if thread_ts:
            (new_job_dir / "thread_ts").write_text(thread_ts)
        if channel_id:
            (new_job_dir / "channel_id").write_text(channel_id)
````

New:

````python
            _notify_job(job_id, "Usage: `argocd-upgrade <chart-version> [acg|infra] [confirm]` — infra requires `confirm`")
            return
        new_job_id = str(uuid.uuid4())[:8]
        new_job_dir = JOB_DIR / new_job_id
        new_job_dir.mkdir(parents=True, exist_ok=True)
        commands.set_status(new_job_dir, "queued")
        _audit("allowed", "argocd-upgrade")
        thread_ts = _thread_ts_for_job(job_id)
        if thread_ts:
            (new_job_dir / "thread_ts").write_text(thread_ts)
        if channel_id:
            (new_job_dir / "channel_id").write_text(channel_id)
````


##### Edit B10: `bin/k3dm-webhook`

Old:

````python
            kill_marker = JOB_DIR / job_id / "kill_requested"
            kill_marker.write_text(str(time.time()))
            kill_marker.chmod(0o600)
            try:
                _pid = proc if isinstance(proc, int) else proc.pid
                os.killpg(_pid, signal.SIGTERM)
            except Exception:
                pass
````

New:

````python
            try:
                _signal_job(JOB_DIR / job_id, proc if isinstance(proc, int) else proc.pid)
            except Exception:
                _audit("denied", "kill", "signal-failed")
                _notify_job(job_id, f"Kill not sent: job `{job_id}` could not be signalled")
                return
            _audit("allowed", "kill")
````


##### Edit B11: `bin/k3dm-webhook`

Old:

````python
                code, payload = _request_detached_kill(job_dir)
                if code == 202:
````

New:

````python
                code, payload = _request_detached_kill(job_dir)
                _decision, _why = _detached_kill_audit(code, payload)
                _audit(_decision, "kill", _why)
                if code == 202:
````


##### Edit B12: `bin/k3dm-webhook`

Old:

````python
            else:
                _notify_job(job_id, f"
````

New:

````python
            else:
                _audit("denied", "kill", "no-such-job")
                _notify_job(job_id, f"
````


##### Edit B13: `bin/k3dm-webhook`

Old:

````python
        _resume_parts = command.strip().split()
        _resume_provider = _resume_parts[1].lower() if len(_resume_parts) > 1 else None
        if _resume_provider not in ("aws", "gcp", "az"):
````

New:

````python
        _resume_provider, _resume_seen = console_only.resume_provider(console_only.command_args(command))
        if _resume_provider is None:
            _audit("denied", "cluster-resume", "usage", _resume_seen)
````


##### Edit B14: `bin/k3dm-webhook`

Old:

````python
            _notify_job(job_id, "Name the cluster: `cluster-resume <aws|gcp|az>`")
            return
        running = _running_cluster_job()
        if running:
            _notify_job(job_id, f"
````

New:

````python
            _notify_job(job_id, "Name the cluster: `cluster-resume <aws|gcp|az>`")
            return
        running = _running_cluster_job()
        if running:
            _audit("denied", "cluster-resume", "job-running", _resume_provider)
            _notify_job(job_id, f"
````


##### Edit B15: `bin/k3dm-webhook`

Old:

````python
        commands.set_status(new_job_dir, "queued", action="cluster-resume", provider=_resume_provider, submitter_role=role)
````

New:

````python
        commands.set_status(new_job_dir, "queued", action="cluster-resume", provider=_resume_provider, submitter_role=role)
        _audit("allowed", "cluster-resume", "", _resume_provider)
````


##### Edit B16: `bin/k3dm-webhook`

Old:

````python
        _down_provider, _down_dry = _parse_cluster_args(command)
        if _down_provider not in _PROVIDER_TOKENS:
            _notify_job(job_id, "Name the cluster: `cluster-down <aws|gcp|az|hostinger>`")
````

New:

````python
        _down_kind, _down_provider = console_only.classify_down(console_only.command_args(command))
        if _down_kind != "ok":
            _audit("denied", "cluster-down", console_only.REASONS[_down_kind], _down_provider)
            _notify_job(job_id, console_only.refusal_text(_down_kind, _down_provider, "cluster-down"))
````


##### Edit B17: `bin/k3dm-webhook`

Old:

````python
            _notify_job(job_id, console_only.refusal_text(_down_kind, _down_provider, "cluster-down"))
            return
        running = _running_cluster_job()
        if running:
            _notify_job(job_id, f"
````

New:

````python
            _notify_job(job_id, console_only.refusal_text(_down_kind, _down_provider, "cluster-down"))
            return
        running = _running_cluster_job()
        if running:
            _audit("denied", "cluster-down", "job-running", _down_provider)
            _notify_job(job_id, f"
````


##### Edit B18: `bin/k3dm-webhook`

Old:

````python
        commands.set_status(new_job_dir, "queued", action="cluster-down", provider=_down_provider, submitter_role=role)
````

New:

````python
        commands.set_status(new_job_dir, "queued", action="cluster-down", provider=_down_provider, submitter_role=role)
        _audit("allowed", "cluster-down", "", _down_provider)
````


##### Edit B19: `bin/k3dm-webhook`

Old:

````python

            kwargs={"dry_run": _down_dry},
````

New:

````python

````


##### Edit B20: `bin/k3dm-webhook`

Old:

````python

        _down_tag = " — DRY_RUN preview" if _down_dry else ""
````

New:

````python

````


##### Edit B21: `bin/k3dm-webhook`

Old:

````python
{_down_tag} — lab sandbox only
````

New:

````python
 — ACG lab sandbox (Hostinger and the hub are not affected)
````


##### Edit B22: `bin/k3dm-webhook`

Old:

````python
        _up_provider, _up_dry = _parse_cluster_args(command)
        _trust_flag = _has_trust_vault_ca_flag(command)
        if _up_provider is None and not _trust_flag:
            _notify_job(job_id, "Name the cluster: `cluster-up <aws|gcp|az|hostinger>`")
````

New:

````python
        _up_kind, _up_provider = console_only.classify_up(console_only.command_args(command))
        _trust_flag = _up_kind == "trust"
        _up_where = (
            "Vault CA trust on the hub Mac only (no cluster is brought up)" if _trust_flag
            else f"ACG lab sandbox ({_up_provider})"
        )
        if _up_kind not in ("ok", "trust"):
            _audit("denied", "cluster-up", console_only.REASONS[_up_kind], _up_provider)
            _notify_job(job_id, console_only.refusal_text(_up_kind, _up_provider, "cluster-up"))
````


##### Edit B23: `bin/k3dm-webhook`

Old:

````python
        if running:
            _notify_job(job_id, f"
````

New:

````python
        if running:
            _audit("denied", "cluster-up", "job-running", _up_provider)
            _notify_job(job_id, f"
````


##### Edit B24: `bin/k3dm-webhook`

Old:

````python
        _up_provider = _up_provider or "hostinger"
````

New:

````python
        _up_provider = _up_provider or "trust-vault-ca"
````


##### Edit B25: `bin/k3dm-webhook`

Old:

````python
        commands.set_status(new_job_dir, "queued", action="cluster-up", provider=_up_provider, submitter_role=role)
````

New:

````python
        commands.set_status(new_job_dir, "queued", action="cluster-up", provider=_up_provider, submitter_role=role)
        _audit("allowed", "cluster-up", "", "" if _trust_flag else _up_provider)
````


##### Edit B26: `bin/k3dm-webhook`

Old:

````python
            kwargs={"dry_run": _up_dry, "trust_vault_ca": _has_trust_vault_ca_flag(command)},
````

New:

````python
            kwargs={"trust_vault_ca": _trust_flag},
````


##### Edit B27: `bin/k3dm-webhook`

Old:

````python

        _up_tag = " — DRY_RUN preview" if _up_dry else ""
````

New:

````python

````


##### Edit B28: `bin/k3dm-webhook`

Old:

````python
{_up_tag} — lab sandbox only
````

New:

````python
 — {_up_where}
````


##### Edit B29: `bin/k3dm-webhook`

Old:

````python
 [dry-run]`, `cluster-down <provider> [dry-run]
````

New:

````python
`, `cluster-down <provider>
````


##### Edit B30: `bin/k3dm-webhook`

Old:

````python
def _run_thread_command_guarded(job_id, command, role, channel_id, user_id=""):
    """Keep daemon worker exceptions correlated with the acknowledged Slack event."""
````

New:

````python
def _run_thread_command_guarded(job_id, command, role, channel_id, user_id="", audit_ctx=None):
    """Keep daemon worker exceptions correlated with the acknowledged Slack event."""
    _AUDIT_CTX.value = dict(audit_ctx or {})
````


##### Edit B31: `bin/k3dm-webhook`

Old:

````python
                                      f"handler_{type(exc).__name__}")
````

New:

````python
                                      f"handler_{type(exc).__name__}")
    finally:
        _AUDIT_CTX.value = {}
````


##### Edit B32: `bin/k3dm-webhook`

Old:

````python


def _request_detached_kill(job_dir):
````

New:

````python


def _detached_kill_audit(code, payload):
    if code == 202:
        return ("denied", "already-requested") if payload.get("already_requested") else ("allowed", "")
    return "denied", "already-gone" if payload.get("error") == "process is already gone" else "signal-failed"


def _signal_job(job_dir, pid):
    """SIGTERM a job group. The kill marker goes first (the runner of a running job reads it at exit) and is removed again if the signal fails."""
    marker = job_dir / "kill_requested"
    fresh = not marker.exists()
    if fresh:
        try:
            marker.write_text(str(time.time()))
            marker.chmod(0o600)
        except OSError:
            _LOG.error("kill_requested marker for job %s could not be written; a retry may signal again", job_dir.name)
    try:
        os.killpg(pid, signal.SIGTERM)
    except Exception:
        if fresh:
            marker.unlink(missing_ok=True)
        raise


def _request_detached_kill(job_dir):
````


##### Edit B33: `bin/k3dm-webhook`

Old:

````python
        if not requested.exists():
            requested.write_text(str(time.time()))
            requested.chmod(0o600)
            try:
                os.killpg(int(record["pid"]), signal.SIGTERM)
            except ProcessLookupError:
                pass
            except OSError:
                return 503, {"error": "could not signal detached process"}
````

New:

````python
        if requested.exists():
            return 202, {"status": "detached", "kill_requested": True, "already_requested": True, "job_id": job_dir.name}
        try:
            _signal_job(job_dir, int(record["pid"]))
        except ProcessLookupError:
            return 409, {"error": "process is already gone"}
        except OSError:
            return 503, {"error": "could not signal detached process"}
````


##### Edit B34: `bin/k3dm-webhook`

Old:

````python


# min_role is the floor that applies when no dynamic policy resolves.
````

New:

````python


_RESPONSE_AUDITED = ("argocd_upgrade", "cluster", "cluster_resume")


def _utf8_text(value):
    return isinstance(value, str) and value == value.encode("utf-8", "replace").decode("utf-8")


# min_role is the floor that applies when no dynamic policy resolves.
````


##### Edit B35: `bin/k3dm-webhook`

Old:

````python
    "/api/v1/cleanup-stale-sandbox": {"handler": "cleanup_stale_sandbox", "min_role": "admin", "action_name": "cleanup-stale-sandbox"},
````

New:

````python
    "/api/v1/cleanup-stale-sandbox": {"handler": "cleanup_stale_sandbox", "min_role": "admin", "action_name": "cleanup-stale-sandbox"},
    "/api/v1/slack-refusal": {"handler": "slack_refusal", "min_role": "reader", "action_name": "slack-refusal"},
````


##### Edit B36: `bin/k3dm-webhook`

Old:

````python
            ev_text = ev.get("text", "").strip()
````

New:

````python
            ev_raw = ev.get("text", "")
            ev_text = ev_raw.strip()
````


##### Edit B37: `bin/k3dm-webhook`

Old:

````python
                    _event_command = ev_text.lstrip("/").lower().split()[0]
````

New:

````python
                    _event_command = ev_text.lstrip("/").lower().split()[0]
                    if _event_command in (_THREAD_COMMANDS | _STANDALONE_CMDS) or (
                        ev_text.startswith("/") and _event_command in ("down", "up", "resume")
                    ):
                        _audit_remote_action(
                            "/slack/events", f"thread-{_event_command}", f"slack-thread:{ev_user}",
                            "reader", False, reason="unallowlisted", decision="denied",
                            slack_user_id=ev_user, channel_id=ev.get("channel", ""),
                            source_id=event_id, provenance=provenance_from_event(ev),
                        )
````


##### Edit B38: `bin/k3dm-webhook`

Old:

````python
                ev_channel_id = ev.get("channel", "")
````

New:

````python
                ev_channel_id = ev.get("channel", "")
                _audit_ctx = {"source_id": event_id, "provenance": provenance_from_event(ev),
                              "channel_id": ev_channel_id}
````


##### Edit B39: `bin/k3dm-webhook`

Old:

````python
                cmd = text.lstrip("/").lower().split()[0] if text else ""
````

New:

````python
                cmd = text.lstrip("/").lower().split()[0] if text else ""
                if cmd in ("cluster-down", "down", "cluster-up", "up", "cluster-resume", "resume"):
                    text = ev_raw
````


##### Edit B40: `bin/k3dm-webhook`

Old:

````python
                            args=(job_id, text, slack_role, ev_channel_id),
                            kwargs={"user_id": ev_user},
````

New:

````python
                            args=(job_id, text, slack_role, ev_channel_id),
                            kwargs={"user_id": ev_user, "audit_ctx": _audit_ctx},
````


##### Edit B41: `bin/k3dm-webhook`

Old:

````python
                            kwargs={"user_id": ev_user},
````

New:

````python
                            kwargs={"user_id": ev_user, "audit_ctx": _audit_ctx},
````


##### Edit B42: `bin/k3dm-webhook`

Old:

````python
                        kwargs={"user_id": ev_user},
````

New:

````python
                        kwargs={"user_id": ev_user, "audit_ctx": _audit_ctx},
````


##### Edit B43: `bin/k3dm-webhook`

Old:

````python
            self._json(400, {"error": "invalid api path"})
            return
        if _rate_limited("api"):
            self._json(429, {"error": "rate limited"})
````

New:

````python
            self._json(400, {"error": "invalid api path"})
            return
        if self.path != "/api/v1/slack-refusal" and _rate_limited("api"):
            self._json(429, {"error": "rate limited"})
````


##### Edit B44: `bin/k3dm-webhook`

Old:

````python
            return
        body["_source_command"] = _request_source_command(self.headers)
````

New:

````python
            return
        _client_keys = frozenset(body)
        body["_source_command"] = _request_source_command(self.headers)
````


##### Edit B45: `bin/k3dm-webhook`

Old:

````python
        _audit_remote_action(
            self.path,
            policy["name"],
            request_actor,
            request_role,
            True,
            body=body,
        )
````

New:

````python
        _audit_why = ""
        if route["handler"] in _RESPONSE_AUDITED:
            _reply = self._json

            def _json_audited(code, payload):
                reason = _audit_why or (
                    {400: "invalid-request", 404: "no-such-job", 409: "job-running"}.get(code, "signal-failed")
                    if code >= 300 else ""
                )
                _audit_remote_action(self.path, policy["name"], request_actor, request_role, not reason,
                                     body=body, reason=reason)
                _reply(code, payload)

            self._json = _json_audited
            if not all(_utf8_text(body.get(key, "")) for key in ("job_id", "response_url", "channel_id", "thread_ts", "chart_version", "slack_user_id")):
                self._json(400, {"error": "job_id, response_url, channel_id, thread_ts, chart_version and slack_user_id must be strings of valid UTF-8 text"})
                return
            if body.get("dry_run", False) is not False:
                self._json(400, {"error": "dry_run is not available from the API; run any preview from the operator's laptop console"})
                return
        elif route["handler"] != "slack_refusal":
            _audit_remote_action(
                self.path,
                policy["name"],
                request_actor,
                request_role,
                True,
                body=body,
            )
        if route["handler"] == "slack_refusal":
            if _rate_limited("slack-refusal"):
                self._json(429, {"error": "rate limited"})
                return
            report = {key: value for key, value in body.items() if key in _client_keys}
            if not console_only.worker_refusal_valid(report):
                self._json(400, {"error": "invalid refusal report"})
                return
            _audit_remote_action(
                "/slack/commands", report["command"].lstrip("/"), request_actor, request_role, False,
                body={"provider": report["provider"], "_source_command": body["_source_command"]}, reason=report["reason"],
                slack_user_id=report["slack_user_id"], channel_id=report["channel_id"],
            )
            self._json(200, {"ok": True})
            return
````


##### Edit B46: `bin/k3dm-webhook`

Old:

````python
                    job_dir = _safe_job_dir(job_id)
                    requested = job_dir / "kill_requested"
                    requested.write_text(str(time.time()))
                    requested.chmod(0o600)
                    try:
                        _pid = proc if isinstance(proc, int) else proc.pid
                        os.killpg(_pid, signal.SIGTERM)
                    except Exception:
                        pass
````

New:

````python
                    try:
                        _signal_job(_safe_job_dir(job_id), proc if isinstance(proc, int) else proc.pid)
                    except Exception:
                        self._json(500, {"error": "could not signal process", "job_id": job_id})
                        return
````


##### Edit B47: `bin/k3dm-webhook`

Old:

````python
                        code, payload = _request_detached_kill(job_dir)
````

New:

````python
                        code, payload = _request_detached_kill(job_dir)
                        _audit_why = _detached_kill_audit(code, payload)[1]
````


##### Edit B48: `bin/k3dm-webhook`

Old:

````python
            if not trust_vault_ca and provider not in ("aws", "gcp", "az", "hostinger"):
                self._json(400, {"error": "provider is required: one of aws, gcp, az, hostinger"})
                return
````

New:

````python
            _refusal = console_only.api_cluster_refusal(action, provider, trust_vault_ca)
            if _refusal is not None:
                _audit_why = _refusal[0]
                self._json(400, {"error": _refusal[1]})
                return
            if action == "down" and trust_vault_ca:
                self._json(400, {"error": "trust_vault_ca is for action=up only"})
                return
            provider = provider or "trust-vault-ca"
````


##### Edit W1: `workers/slack-relay/index.js`

Old:

````javascript
const ALL_PROVIDERS     = new Set(['aws', 'gcp', 'az', 'hostinger'])
````

New:

````javascript
const ALL_PROVIDERS     = new Set(['aws', 'gcp', 'az', 'hostinger'])
const SLACK_TEARDOWN_PROVIDERS = new Set(['aws', 'gcp', 'az'])
const DRY_RUN_TOKENS = new Set(['dry', 'dry-run', '--dry-run', 'dryrun'])
const DOWN_CONSOLE_WORDS = { 'hostinger': 'hostinger', 'k3s-hostinger': 'hostinger', 'hub': 'hub', 'k3d': 'hub' }
const UP_CONSOLE_WORDS = { 'hostinger': 'hostinger', 'k3s-hostinger': 'hostinger' }
const LIFECYCLE_TEXTS = Object.freeze({
  '/cluster-down': {
    usage: "Name the cluster: `/cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.",
    hostinger: "`/cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`.",
    hub: "`/cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub).",
    unavailable: "`/cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack.",
  },
  '/cluster-up': {
    usage: "Name the cluster: `/cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack.",
    hostinger: "`/cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`.",
  },
})
const REFUSAL_REASONS = Object.freeze({ console: 'console-only', unavailable: 'not-from-slack', preview: 'not-from-slack', usage: 'usage' })
const PREVIEW_TEXT = 'A dry-run word is not available from Slack: a preview of `up` still changes the cluster (`make up` goes on to the observability and platform-ops steps). Run any preview from the operator\'s laptop console.'
const NON_ASCII_SPACE_RE = /(?![ \t\n\r\v\f])[\s\p{Cc}\p{Cf}\p{Zs}\p{Zl}\p{Zp}]/u
const ASCII_SPACE_RE = /[ \t\n\r\v\f]+/
````


##### Edit W2: `workers/slack-relay/index.js`

Old:

````javascript
  return { provider: p }
````

New:

````javascript
  return { provider: p }
}

function hasOtherSpace(text) {
  return NON_ASCII_SPACE_RE.test(text)
}

function classifyLifecycle(text, up) {
  const lowered = (text || '').toLowerCase()
  if (hasOtherSpace(lowered)) return { kind: up ? 'usage' : 'unavailable' }
  const tokens = lowered.split(ASCII_SPACE_RE).filter(Boolean).map(t => PROVIDER_ALIASES[t] || t)
  const words = up ? UP_CONSOLE_WORDS : DOWN_CONSOLE_WORDS
  for (const t of tokens) if (words[t]) return { kind: 'console', value: words[t] }
  if (tokens.some(t => DRY_RUN_TOKENS.has(t))) return { kind: 'preview' }
  if (tokens.length === 1 && SLACK_TEARDOWN_PROVIDERS.has(tokens[0])) return { kind: 'ok', provider: tokens[0] }
  return { kind: tokens.length && !up ? 'unavailable' : 'usage' }
}

function reportRefusal(event, meta, command, reason, provider, channelId) {
  event.waitUntil(relay('/api/v1/slack-refusal', { command, reason, provider, channel_id: channelId }, meta))
}

function refuseLifecycle(event, meta, command, { kind, value }, channelId, threadTs) {
  const texts = LIFECYCLE_TEXTS[command]
  reportRefusal(event, meta, command, REFUSAL_REASONS[kind], kind === 'console' ? value : '', channelId)
  if (kind === 'preview') return jsonReply(PREVIEW_TEXT, threadTs, true)
  return jsonReply(kind === 'usage' ? `no cluster named\n${texts.usage}` : texts[kind === 'console' ? value : kind], threadTs, true)
````


##### Edit W3: `workers/slack-relay/index.js`

Old:

````javascript
  const text        = (p.get('text')      || '').trim()
````

New:

````javascript
  const text        = (p.get('text')      || '').trim()
  const rawText     = p.get('text')       || ''
````


##### Edit W4: `workers/slack-relay/index.js`

Old:

````javascript
  if (command === '/cluster-up') {
    const { provider, error } = resolveProviderStrict(text)
````

New:

````javascript
  if (command === '/cluster-up') {
    const upClass = classifyLifecycle(rawText, true)
    if (upClass.kind !== 'ok') return refuseLifecycle(event, meta, command, upClass, channelId, threadTs)
    const { provider, error } = resolveProviderStrict(upClass.provider)
````


##### Edit W5: `workers/slack-relay/index.js`

Old:

````javascript
  if (command === '/cluster-down') {
    const { provider, error } = resolveProviderStrict(text)
````

New:

````javascript
  if (command === '/cluster-down') {
    const downClass = classifyLifecycle(rawText, false)
    if (downClass.kind !== 'ok') return refuseLifecycle(event, meta, command, downClass, channelId, threadTs)
    const { provider, error } = resolveProviderStrict(downClass.provider)
````


##### Edit W6: `workers/slack-relay/index.js`

Old:

````javascript
    if (!VALID_PROVIDERS.has(provider)) {
````

New:

````javascript
    if (!VALID_PROVIDERS.has(provider)) {
      reportRefusal(event, meta, command, 'usage', '', channelId)
````


##### Edit W7: `workers/slack-relay/index.js`

Old:

````javascript
    if (!version) {
````

New:

````javascript
    if (!version) {
      reportRefusal(event, meta, command, 'usage', '', channelId)
````


##### Edit W8: `workers/slack-relay/index.js`

Old:

````javascript
      const usage = `${ARGOCD_UPGRADE_USAGE}\nStage must be acg or infra; infra also requires confirm.`
````

New:

````javascript
      const usage = `${ARGOCD_UPGRADE_USAGE}\nStage must be acg or infra; infra also requires confirm.`
      reportRefusal(event, meta, command, 'usage', '', channelId)
````


##### Edit W9: `workers/slack-relay/index.js`

Old:

````javascript
        { chart_version: version, stage, confirm, response_url: responseUrl }, meta)
````

New:

````javascript
        { chart_version: version, stage, confirm, response_url: responseUrl, channel_id: channelId }, meta)
````


##### Edit X1: `scripts/tests/bin/webhook_lifecycle.py`

Old:

````python
import os
````

New:

````python
import os
import subprocess
````


##### Edit X2: `scripts/tests/bin/webhook_lifecycle.py`

Old:

````python
            lifecycle._run_cluster("a1b2c3d6", "up", provider="not-a-provider", dry_run=True)
````

New:

````python
            lifecycle._run_cluster("a1b2c3d6", "up", provider="not-a-provider")
````


##### Edit X3: `scripts/tests/bin/webhook_lifecycle.py`

Old:

````python
        lifecycle._run_cluster("a1b2c3d7", "up", provider="aws", dry_run=True)
````

New:

````python
        lifecycle._run_cluster("a1b2c3d7", "up", provider="aws")
````


##### Edit X4: `scripts/tests/bin/webhook_lifecycle.py`

Old:

````python
        lifecycle._run_cluster(job_id, "up", dry_run=True)
````

New:

````python
        lifecycle._run_cluster(job_id, "up")
````


##### Edit X5: `scripts/tests/bin/webhook_lifecycle.py`

Old:

````python
            self.assertEqual(cmd, ["make", "down", "KEEP_LOCAL=1"])
````

New:

````python
            self.assertEqual(cmd, ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"])
````


##### Edit X6: `scripts/tests/bin/webhook_lifecycle.py`

Old:

````python
        self.assertIn("RuntimeError: make down KEEP_LOCAL=1 exited 1", terminal)
````

New:

````python
        self.assertIn("RuntimeError: make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-aws exited 1", terminal)
````


##### Edit X7: `scripts/tests/bin/webhook_lifecycle.py`

Old:

````python


if __name__ == "__main__":
````

New:

````python


HOSTINGER_DOWN = "`cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`."
HOSTINGER_UP = "`cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."
RESUME_TEXT = "`cluster-resume` from Slack accepts exactly one of `aws`, `gcp`, `az`; nothing ran."
CANARY = "CANARY-lemon-42"
SCRUBBED = (
    "CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE", "CONFIRM",
    "MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
    "K3DM_ALLOW_GUI_SECURITY_AGENT", "BASH_ENV", "ENV",
)


class SlackClusterPolicyTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        snapshot = dict(vars(lifecycle))

        def restore():
            for key in set(vars(lifecycle)) - set(snapshot):
                delattr(lifecycle, key)
            vars(lifecycle).update(snapshot)

        self.addCleanup(restore)
        self.hits = []
        self.notifications = []
        self.recorded = []
        self.checked = []
        self.cleaned = []
        self.threads = []
        lifecycle.JOB_DIR = Path(self.temp_dir.name)
        self.assertTrue(str(lifecycle.JOB_DIR).startswith(self.temp_dir.name))

        def make(label):
            def recorder(*args, **kwargs):
                self.hits.append(label)
                raise AssertionError("unstubbed spawner reached")
            recorder.guard_name = label
            return recorder

        self.make = make
        self.guarded = []
        for obj, name in ((lifecycle.os, "posix_spawn"), (subprocess, "Popen"), (subprocess, "run"),
                          (lifecycle, "write_failure_note")):
            patcher = patch.object(obj, name, make(f"{obj.__name__}.{name}"))
            patcher.start()
            self.addCleanup(patcher.stop)
            self.guarded.append((obj, name))
        ledger = patch.object(lifecycle.commands, "COMMAND_LEDGER", Path(self.temp_dir.name) / "commands.jsonl")
        ledger.start()
        self.addCleanup(ledger.stop)
        suite = self

        real_thread = threading.Thread

        class FakeThread(real_thread):
            def __init__(self, group=None, target=None, name=None, args=(), kwargs=None, *, daemon=None):
                if target is None:
                    real_thread.__init__(self, group, target, name, args, kwargs, daemon=daemon)
                else:
                    suite.threads.append((target, args, kwargs or {}))

            def start(self):
                return None

        fake = patch.object(lifecycle.threading, "Thread", FakeThread)
        fake.start()
        self.addCleanup(fake.stop)
        self.lock = threading.Lock()
        lifecycle.configure_runtime(
            lambda message: None,
            lambda job_id, text: self.notifications.append((job_id, text)),
            make("lifecycle._push_metrics"),
            lambda lines: "",
            make("lifecycle._analyze_failure"),
            lambda text: text,
            make("lifecycle._spawn_job"),
            {
                "current_label": lambda env: "", "cluster_name": lambda env: "cluster",
                "patch_label": lambda name, version: None, "running_procs": {},
                "running_procs_lock": threading.Lock(), "record_acg_state": lambda provider: self.recorded.append(provider),
                "run_post_provision_check": lambda job_id, provider: self.checked.append(provider),
                "running_cluster_job": lambda: None, "make_job_lock": self.lock,
                "publish_test_metrics": lambda *args: None,
            },
        )
        lifecycle._run_cleanup = lambda *args: self.cleaned.append(args)
        for name in ("_posix_spawn_job", "_spawn_job", "_push_metrics", "_analyze_failure"):
            self.guarded.append((lifecycle, name))
        self._assert_guard()

    def _assert_guard(self):
        for obj, name in self.guarded:
            self.assertTrue(hasattr(getattr(obj, name), "guard_name"), f"{name} is not a recorder")

    def _job(self, job_id):
        (lifecycle.JOB_DIR / job_id).mkdir()
        return lifecycle.JOB_DIR / job_id

    def _run_with_stub(self, job_id, action, provider, rc=0, **kwargs):
        return self._stubbed(job_id, lambda: lifecycle._run_cluster(job_id, action, provider, **kwargs), rc)

    def _stubbed(self, job_id, run, rc=0):
        self._assert_guard()
        self._job(job_id)
        spawned = []
        metrics = []

        def spawn(cmd, output_path, cwd=None, env=None):
            spawned.append((list(cmd), None if env is None else dict(env)))
            Path(output_path).write_text("")
            return 424242

        recorders = (lifecycle._posix_spawn_job, lifecycle._push_metrics, lifecycle._analyze_failure,
                     lifecycle.write_failure_note)
        lifecycle._posix_spawn_job = spawn
        lifecycle._push_metrics = lambda *args: metrics.append(args)
        lifecycle._analyze_failure = lambda lines: "analysis"
        lifecycle.write_failure_note = lambda *args, **kwargs: None
        try:
            with patch.object(lifecycle.os, "waitpid", lambda pid, options: (pid, rc << 8)), \
                    patch.object(lifecycle.os, "killpg", lambda pid, sig: None):
                run()
        finally:
            (lifecycle._posix_spawn_job, lifecycle._push_metrics, lifecycle._analyze_failure,
             lifecycle.write_failure_note) = recorders
        return spawned, metrics

    def test_spawner_guard_is_installed(self):
        self._assert_guard()
        for obj, name in self.guarded:
            with self.assertRaisesRegex(AssertionError, "unstubbed spawner reached"):
                getattr(obj, name)()
        self.assertEqual(len(self.hits), len(self.guarded))

    def test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action(self):
        cases = [("down", "hostinger"), ("down", "k3s-hostinger"), ("down", "hub"), ("down", "k3d"),
                 ("down", ""), ("down", CANARY), (CANARY, "aws"), ("up", "hostinger"), ("up", "k3s-hostinger"),
                 ("down", "AWS"), ("down", "aws dry-run")]
        for index, (action, provider) in enumerate(cases):
            job_id = f"a1b2c3{index:02x}"
            job_dir = self._job(job_id)
            before = len(self.notifications)
            lifecycle._run_cluster(job_id, action, provider)
            self.assertEqual(self.hits, [], (action, provider))
            self.assertEqual((job_dir / "status").read_text(), "refused", (action, provider))
            self.assertFalse((job_dir / "output").exists(), (action, provider))
            self.assertEqual(len(self.notifications), before + 1)
            text = self.notifications[-1][1]
            self.assertNotIn(CANARY, text)
            if (action, provider) == ("down", "hostinger"):
                self.assertEqual(text, HOSTINGER_DOWN)
            if (action, provider) == ("up", "hostinger"):
                self.assertEqual(text, HOSTINGER_UP)
        self.assertIn("Unsupported cluster action", self.notifications[6][1])
        self.assertEqual((self.recorded, self.checked, self.cleaned, self.threads), ([], [], [], []))

    def test_run_cluster_down_pins_each_acg_provider(self):
        for index, provider in enumerate(("aws", "gcp", "az")):
            spawned, metrics = self._run_with_stub(f"a1b2c4{index:02x}", "down", provider)
            self.assertEqual(len(spawned), 1)
            self.assertEqual(spawned[0][0], ["make", "down", "KEEP_LOCAL=1", f"CLUSTER_PROVIDER=k3s-{provider}"])
            self.assertNotIn("hostinger", " ".join(spawned[0][0]))
            self.assertEqual(len(metrics), 1)
            self.assertEqual(self.hits, [])

    def test_run_cluster_down_scrubs_inherited_environment(self):
        inherited = {name: "k3s-hostinger" for name in SCRUBBED}
        with patch.dict(os.environ, inherited, clear=False):
            os.environ.pop("DRY_RUN", None)
            wet, _ = self._run_with_stub("a1b2c502", "down", "aws")
        for name in SCRUBBED:
            self.assertNotIn(name, sorted(wet[0][1]))
        self.assertIn("PATH", sorted(wet[0][1]))
        self.assertNotIn("DRY_RUN", sorted(wet[0][1]))

    def test_run_cluster_and_resume_refuse_an_inherited_dry_run_without_spawning(self):
        for index, action in enumerate(("down", "up")):
            job_id = f"a1b2c51{index}"
            with patch.dict(os.environ, {"DRY_RUN": "1"}, clear=False):
                spawned, metrics = self._run_with_stub(job_id, action, "aws")
            self.assertEqual((spawned, metrics), ([], []))
            self.assertEqual((lifecycle.JOB_DIR / job_id / "status").read_text(), "refused")
            self.assertIn("DRY_RUN", self.notifications[-1][1])
            self.assertIn("nothing ran", self.notifications[-1][1])
        with patch.dict(os.environ, {"DRY_RUN": ""}, clear=False):
            spawned, _ = self._run_with_stub("a1b2c513", "down", "aws")
        self.assertEqual(len(spawned), 1)
        with patch.dict(os.environ, {"DRY_RUN": "1"}, clear=False):
            spawned, _ = self._stubbed("a1b2c514", lambda: lifecycle._run_cluster_resume("a1b2c514", "aws"))
        self.assertEqual(spawned, [])
        self.assertEqual((lifecycle.JOB_DIR / "a1b2c514" / "status").read_text(), "refused")

    def test_run_cluster_down_ignores_trust_vault_ca(self):
        with patch.dict(os.environ, {"K3DM_ALLOW_GUI_SECURITY_AGENT": "1", "CLUSTER_PROVIDER": "k3s-hostinger"}):
            spawned, metrics = self._run_with_stub("a1b2c601", "down", "aws", trust_vault_ca=True)
        self.assertEqual(spawned[0][0], ["make", "down", "KEEP_LOCAL=1", "CLUSTER_PROVIDER=k3s-aws"])
        self.assertNotIn("K3DM_ALLOW_GUI_SECURITY_AGENT", sorted(spawned[0][1]))
        self.assertNotIn("CLUSTER_PROVIDER", sorted(spawned[0][1]))
        self.assertEqual(len(metrics), 1)
        self._job("a1b2c602")
        lifecycle._run_cluster("a1b2c602", "down", "hostinger", trust_vault_ca=True)
        self.assertEqual(self.hits, [])

    def test_run_cluster_up_is_unchanged_for_acg_providers_and_trust_only(self):
        with patch.dict(os.environ, {"CLUSTER_PROVIDER": "k3s-inherited"}):
            spawned, _ = self._run_with_stub("a1b2c701", "up", "aws")
            trust, _ = self._run_with_stub("a1b2c702", "up", "trust-vault-ca", trust_vault_ca=True)
        self.assertEqual(spawned[0][0], ["make", "up", "CLUSTER_PROVIDER=k3s-aws"])
        self.assertEqual(spawned[0][1]["CLUSTER_PROVIDER"], "k3s-inherited")
        self.assertNotIn("DRY_RUN", sorted(spawned[0][1]))
        self.assertEqual(trust[0][0], ["./bin/cluster-up", "--trust-vault-ca"])
        self.assertEqual(trust[0][1]["K3DM_ALLOW_GUI_SECURITY_AGENT"], "1")
        started = [text for _job_id, text in self.notifications if "started" in text]
        self.assertTrue(any("(trust-vault-ca)" in text for text in started))
        self.assertTrue(all("hostinger" not in text.lower() for _job_id, text in self.notifications))

    def test_run_cluster_wet_up_still_records_state_runs_checks_and_cleans_up_on_failure(self):
        self._run_with_stub("a1b2c811", "up", "aws")
        self.assertEqual(self.recorded, ["aws"])
        self.assertEqual([item[0] is lifecycle._run_post_provision_check for item in self.threads], [True])
        self.threads.clear()
        self._run_with_stub("a1b2c812", "up", "aws", rc=1)
        self.assertEqual([item[0] is lifecycle._run_cleanup for item in self.threads], [True])
        self.assertEqual(self.threads[0][1], ("a1b2c812", "aws"))

    def test_run_upgrade_acg_pins_the_provider_and_scrubs_the_environment(self):
        inherited = {name: "k3s-hostinger" for name in SCRUBBED}
        with patch.dict(os.environ, inherited, clear=False):
            spawned, _ = self._stubbed("a1b2c901", lambda: lifecycle._run_upgrade("a1b2c901", "1.2.3", "acg"))
        self.assertEqual([argv for argv, _env in spawned], [["make", "up", "CLUSTER_PROVIDER=k3s-aws"]])
        for name in SCRUBBED:
            self.assertNotIn(name, sorted(spawned[0][1]))
        self.assertIn("PATH", sorted(spawned[0][1]))
        self.assertEqual((lifecycle.JOB_DIR / "a1b2c901" / "status").read_text(), "success")

    def test_run_upgrade_infra_spawns_nothing(self):
        spawned, _ = self._stubbed("a1b2c902", lambda: lifecycle._run_upgrade("a1b2c902", "1.2.3", "infra"))
        self.assertEqual(spawned, [])
        self.assertEqual((lifecycle.JOB_DIR / "a1b2c902" / "status").read_text(), "success")

    def test_run_cluster_resume_refuses_everything_but_one_acg_provider_first(self):
        for index, provider in enumerate(("hostinger", "k3s-hostinger", "hub", "", None, CANARY, "AWS")):
            job_id = f"a1b2ca{index:02x}"
            job_dir = self._job(job_id)
            before = len(self.notifications)
            lifecycle._run_cluster_resume(job_id, provider)
            self.assertEqual(self.hits, [], provider)
            self.assertEqual((job_dir / "status").read_text(), "refused")
            self.assertFalse((job_dir / "output").exists())
            self.assertEqual([text for _job, text in self.notifications[before:]], [RESUME_TEXT])
        self.assertEqual((self.recorded, self.checked, self.cleaned, self.threads), ([], [], [], []))

    def test_run_cluster_resume_still_pins_each_acg_provider(self):
        for index, provider in enumerate(("aws", "gcp", "az")):
            spawned, _ = self._stubbed(f"a1b2cb{index:02x}", lambda p=provider, i=index: lifecycle._run_cluster_resume(f"a1b2cb{i:02x}", p))
            self.assertEqual([argv for argv, _env in spawned],
                             [["make", "up", f"CLUSTER_PROVIDER=k3s-{provider}", "K3DM_RESUME=1"]])


if __name__ == "__main__":
````


##### Edit Y1: `scripts/tests/bin/webhook_policy.py`

Old:

````python
        allowed, allowed_audit = drive({"action": "other"}, "reader")
        self.assertEqual(len(allowed_audit.call_args_list), 1)
        self.assertTrue(allowed_audit.call_args.args[4])
        self.assertEqual(allowed.responses[0][0], 400)
````

New:

````python
        refused, refused_audit = drive({"action": "other"}, "reader")
        self.assertEqual(len(refused_audit.call_args_list), 1)
        self.assertFalse(refused_audit.call_args.args[4])
        self.assertEqual(refused.responses[0][0], 400)
````


##### Edit Y2: `scripts/tests/bin/webhook_policy.py`

Old:

````python
        self.assertTrue(no_dynamic_audit.call_args.args[4])
````

New:

````python
        self.assertFalse(no_dynamic_audit.call_args.args[4])
````


##### Edit R1: `workers/slack-relay/test/relay.test.mjs`

Old:

````javascript
      return response
````

New:

````javascript
      return response
    },
    async dispatchNow(request) {
      const ev = { request, waits: [], respondWith(promise) { this.resp = promise }, waitUntil(promise) { this.waits.push(promise) } }
      listener(ev)
      return { response: await ev.resp, waits: ev.waits }
````


##### Edit R2: `workers/slack-relay/test/relay.test.mjs`

Old:

````javascript
})

test('human Slack event callbacks are forwarded unchanged', async () => {
````

New:

````javascript
})

const REFUSAL_URL = 'https://webhook.test/api/v1/slack-refusal'
const TABLE = JSON.parse(readFileSync(new URL('./lifecycle-table.json', import.meta.url), 'utf8'))
for (const row of TABLE.rows) row.text = row.text.replace(/<U\+([0-9A-F]{4})>/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))

async function slash(worker, command, text, userId = 'UOP1') {
  const body = `command=${encodeURIComponent(command)}&text=${encodeURIComponent(text)}&user_id=${userId}&user_name=john.doe&channel_id=CTEST1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
  const response = await worker.dispatch(signed('/slack/commands', body))
  return (await response.json()).text
}

function refusalReports(worker) {
  return worker.fetches.filter(item => item.url === REFUSAL_URL).map(item => ({ body: JSON.parse(item.init.body), headers: item.init.headers }))
}

test('the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts', async () => {
  assert.ok(TABLE.rows.length >= 80)
  for (const row of TABLE.rows) {
    const worker = loadWorker()
    const reply = await slash(worker, row.command, row.text)
    const relayed = worker.fetches.filter(item => item.url === 'https://webhook.test/api/v1/cluster')
    const reports = refusalReports(worker)
    assert.equal(worker.fetches.length, 1, `${row.command} ${JSON.stringify(row.text)}`)
    let outcome
    if (relayed.length) {
      const payload = JSON.parse(relayed[0].init.body)
      assert.equal(payload.action, row.command === '/cluster-down' ? 'down' : 'up')
      outcome = `ok:${payload.provider}`
      assert.equal(reports.length, 0)
      assert.ok(!('dry_run' in payload))
    } else {
      assert.equal(reports.length, 1)
      const { reason, provider } = reports[0].body
      outcome = `refused:${reason}:${provider}`
      const key = reason === 'console-only' ? `console:${provider}` : (reason === 'usage' ? 'usage' : 'unavailable')
      const text = row.answer === 'preview' ? TABLE.preview_text : TABLE.texts[row.command][key]
      assert.equal(reply, key === 'usage' && row.answer !== 'preview' ? `no cluster named\n${text}` : text, `${row.command} ${JSON.stringify(row.text)}`)
    }
    assert.equal(outcome, row.js, `${row.command} ${JSON.stringify(row.text)}`)
  }
  assert.deepEqual(TABLE.rows.filter(row => row.js !== row.python).map(row => [row.command, row.text]),
    [['/cluster-down', 'azure'], ['/cluster-up', 'azure'], ['/cluster-up', '--trust-vault-ca']])
})

test('a refusal report carries only the fixed fields, the sender and the channel, never the typed text', async () => {
  const worker = loadWorker()
  await slash(worker, '/cluster-down', 'CANARY-lemon-42 hostinger', 'UREFUSED')
  assert.equal(worker.fetches.length, 1)
  const [{ body, headers }] = refusalReports(worker)
  assert.deepEqual(Object.keys(body).sort(), ['channel_id', 'command', 'provider', 'reason', 'slack_user_id'])
  assert.deepEqual(body, { command: '/cluster-down', reason: 'console-only', provider: 'hostinger', channel_id: 'CTEST1', slack_user_id: 'UREFUSED' })
  assert.ok(!JSON.stringify(worker.fetches[0]).includes('CANARY'))
  assert.equal(headers['X-K3DM-Source-Command'], '/cluster-down')
  assert.equal(headers['X-K3DM-Actor'], 'slack:john.doe:UREFUSED')
  const usage = loadWorker()
  await slash(usage, '/cluster-up', 'CANARY-lemon-42', 'UREFUSED')
  assert.deepEqual(refusalReports(usage)[0].body, { command: '/cluster-up', reason: 'usage', provider: '', channel_id: 'CTEST1', slack_user_id: 'UREFUSED' })
})

test('a refusal is still answered at once when the report cannot be delivered or an older webhook answers 404', async () => {
  for (const fetch of [async () => { throw new Error('webhook down') }, async () => new Response('{}', { status: 404 })]) {
    const worker = loadWorker({ fetch })
    assert.match(await slash(worker, '/cluster-down', 'hostinger'), /not available from Slack/)
    assert.match(await slash(worker, '/cluster-up', 'hostinger'), /not available from Slack/)
    assert.match(await slash(worker, '/cluster-resume', 'hostinger'), /Usage: \/cluster-resume/)
  }
})

test('cluster-resume refusals are reported; cluster-resume aws, cluster-refresh hostinger and cluster-status hostinger still relay', async () => {
  for (const text of ['hostinger', 'hub', '']) {
    const worker = loadWorker()
    assert.match(await slash(worker, '/cluster-resume', text), /Usage: \/cluster-resume/)
    assert.equal(worker.fetches.length, 1)
    assert.deepEqual(refusalReports(worker)[0].body, { command: '/cluster-resume', reason: 'usage', provider: '', channel_id: 'CTEST1', slack_user_id: 'UOP1' })
  }
  for (const [command, text, endpoint] of [
    ['/cluster-resume', 'aws', '/api/v1/cluster-resume'], ['/cluster-refresh', 'hostinger', '/api/v1/cluster-refresh'],
    ['/cluster-status', 'hostinger', '/api/v1/cluster-status'],
  ]) {
    const worker = loadWorker()
    await slash(worker, command, text)
    assert.deepEqual(worker.fetches.map(item => item.url), [`https://webhook.test${endpoint}`], command)
  }
})

test('a lifecycle refusal is answered at once while its report promise never settles', async () => {
  const hung = (url, init) => (String(url) === REFUSAL_URL ? new Promise(() => {}) : Promise.resolve(new Response('{}', { status: 200 })))
  for (const [command, text, pattern] of [
    ['/cluster-down', 'hostinger', /not available from Slack/], ['/cluster-up', 'aws dry-run', /dry-run word is not available/],
    ['/cluster-down', 'gcp dry', /dry-run word is not available/], ['/cluster-resume', 'hub', /Usage: \/cluster-resume/],
    ['/argocd-upgrade', '', /Usage: \/argocd-upgrade/],
  ]) {
    const worker = loadWorker({ fetch: hung })
    const body = `command=${encodeURIComponent(command)}&text=${encodeURIComponent(text)}&user_id=UOP1&channel_id=CTEST1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    const { response, waits } = await worker.dispatchNow(signed('/slack/commands', body))
    assert.match((await response.json()).text, pattern, command)
    assert.equal(waits.length, 1, 'the report is handed to waitUntil, not awaited')
    const settled = await Promise.race([Promise.all(waits).then(() => 'settled'), new Promise(resolve => setTimeout(() => resolve('pending'), 50))])
    assert.equal(settled, 'pending', 'positive control: the stub really never settles')
  }
})

test('no Worker request ever carries dry_run, and every dry word is refused with the console text', async () => {
  for (const command of ['/cluster-up', '/cluster-down']) {
    for (const text of ['aws dry', 'dry gcp', 'az --dry-run', 'aws dryrun', 'aws dry-run hostinger']) {
      const worker = loadWorker()
      const reply = await slash(worker, command, text)
      assert.ok(worker.fetches.every(item => !String(item.init.body).includes('dry_run')), `${command} ${text}`)
      assert.ok(worker.fetches.every(item => item.url === REFUSAL_URL), `${command} ${text}`)
      if (!text.includes('hostinger')) assert.equal(reply, TABLE.preview_text)
    }
  }
  const control = loadWorker()
  await slash(control, '/cluster-up', 'aws')
  assert.equal(control.fetches[0].url, 'https://webhook.test/api/v1/cluster')
})

test('argocd-upgrade refusals made by the Worker are reported and a valid upgrade carries the channel', async () => {
  for (const text of ['', '7.9.1 bogus', '7.9.1 infra', '7.9.1 acg extra confirm']) {
    const worker = loadWorker()
    await slash(worker, '/argocd-upgrade', text)
    assert.equal(worker.fetches.length, 1, text)
    assert.deepEqual(refusalReports(worker)[0].body, { command: '/argocd-upgrade', reason: 'usage', provider: '', channel_id: 'CTEST1', slack_user_id: 'UOP1' })
  }
  for (const text of ['7.9.1 acg', '7.9.1 infra confirm']) {
    const worker = loadWorker()
    await slash(worker, '/argocd-upgrade', text)
    assert.equal(worker.fetches.length, 1, text)
    assert.equal(worker.fetches[0].url, 'https://webhook.test/api/v1/argocd-upgrade')
    const body = JSON.parse(worker.fetches[0].init.body)
    assert.equal(body.channel_id, 'CTEST1')
    assert.equal(refusalReports(worker).length, 0)
  }
})

test('human Slack event callbacks are forwarded unchanged', async () => {
````


##### Edit R3: `workers/slack-relay/test/relay.test.mjs`

Old:

````javascript
    assert.match(await response.text(), /no cluster named/)
    assert.equal(worker.fetches.length, 0)
````

New:

````javascript
    assert.match(await response.text(), /no cluster named/)
    assert.deepEqual(worker.fetches.map(item => item.url), [REFUSAL_URL])
````


##### Edit R4: `workers/slack-relay/test/relay.test.mjs`

Old:

````javascript
  for (const [command, typo] of [['/cluster-down', 'hostigner'], ['/cluster-up', 'awz']]) {
````

New:

````javascript
  for (const [command, typo, expected] of [['/cluster-down', 'hostigner', /exactly one of `aws`, `gcp`, `az`/], ['/cluster-up', 'awz', /no cluster named/]]) {
````


##### Edit R5: `workers/slack-relay/test/relay.test.mjs`

Old:

````javascript
    assert.match(await response.text(), /unknown cluster/)
    assert.equal(worker.fetches.length, 0)
````

New:

````javascript
    assert.match(await response.text(), expected)
    assert.deepEqual(worker.fetches.map(item => item.url), [REFUSAL_URL])
````


##### Edit R6: `workers/slack-relay/test/relay.test.mjs`

Old:

````javascript
    ['/cluster-up', 'hostinger', 'up', 'hostinger'],
````

New:

````javascript
    ['/cluster-up', 'aws', 'up', 'aws'],
````


##### Edit R7: `workers/slack-relay/test/relay.test.mjs`

Old:

````javascript
    ['/cluster-up', '', /Example: \/cluster-up aws/],
````

New:

````javascript
    ['/cluster-up', '', /Name the cluster: `\/cluster-up <aws\|gcp\|az>`/],
````


##### Edit T1: `scripts/tests/plugins/slack_slash_commands.bats`

Old:

````bash
}

@test "cluster-refresh manifest documents its required provider argument" {
````

New:

````bash
}

@test "cluster-up and cluster-down manifest hints name only the three sandbox clusters" {
  run awk '/"command": "\/cluster-up"/{found=1; next} found && /"usage_hint"/{print; exit}' "${DOC}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'"usage_hint": "<aws|gcp|az>  e.g. aws"'* ]]
  run awk '/"command": "\/cluster-down"/{found=1; next} found && /"usage_hint"/{print; exit}' "${DOC}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'"usage_hint": "<aws|gcp|az>  e.g. aws"'* ]]
}

@test "cluster-refresh manifest documents its required provider argument" {
````


##### Edit T2: `scripts/tests/plugins/slack_slash_commands.bats`

Old:

````bash
  run grep -F -- '`/cluster-up <aws\|gcp\|az\|hostinger>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-up hostinger`' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-down <aws\|gcp\|az\|hostinger>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-down hostinger`' "${DOC}"
  [ "${status}" -eq 0 ]
````

New:

````bash
  run grep -F -- '`/cluster-up <aws\|gcp\|az>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-up aws`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make up CLUSTER_PROVIDER=k3s-hostinger' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-down <aws\|gcp\|az>`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- '`/cluster-down aws`' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make down CLUSTER_PROVIDER=k3s-hostinger' "${DOC}"
  [ "${status}" -eq 0 ]
  run grep -F -- 'make down CLUSTER_PROVIDER=k3d' "${DOC}"
  [ "${status}" -eq 0 ]

  run grep -F -- '`/cluster-up hostinger`' "${DOC}"
  [ "${status}" -ne 0 ]
  run grep -F -- '`/cluster-down hostinger`' "${DOC}"
  [ "${status}" -ne 0 ]
````


##### Edit U1: `scripts/tests/lib/webhook.bats`

Old:

````bash
@test "Slack cluster parser accepts tokens in any order and dry-run isolates execution" {
````

New:

````bash
@test "Slack cluster commands have no preview mode and an inherited DRY_RUN stops the job" {
````


##### Edit U2: `scripts/tests/lib/webhook.bats`

Old:

````bash
import importlib.util
import os
import tempfile
````

New:

````bash
import importlib.util
import inspect
import os
import tempfile
````


##### Edit U3: `scripts/tests/lib/webhook.bats`

Old:

````bash
assert webhook._parse_cluster_args("cluster-up --dry-run aws") == ("aws", True)
assert webhook._parse_cluster_args("cluster-down hostinger dry") == ("hostinger", True)
assert webhook._parse_cluster_args("cluster-up gcp") == ("gcp", False)
assert webhook._parse_cluster_args("cluster-down dryrun") == (None, True)

class Timer:
    daemon = False
    def __init__(self, *_args, **_kwargs):
        pass
    def start(self):
        pass
    def cancel(self):
        pass
````

New:

````bash
assert not hasattr(webhook, "_parse_cluster_args")
assert "dry_run" not in inspect.signature(webhook._run_cluster).parameters
````


##### Edit U4: `scripts/tests/lib/webhook.bats`

Old:

````bash
        if self.target:
            self.target(*self.args)

def exercise(dry_run):
````

New:

````bash
        pass

def exercise(dry_env):
````


##### Edit U5: `scripts/tests/lib/webhook.bats`

Old:

````bash
    life["_notify_job"] = lambda *_args: None
    life["_push_metrics"] = lambda *args: metrics.append(args)
    life["_record_acg_state"] = lambda *args: records.append(args)
    life["_run_post_provision_check"] = lambda *args: posts.append(args)
    webhook.threading.Timer = Timer
    webhook.threading.Thread = Thread
    life["_posix_spawn_job"] = lambda _cmd, _out, **kwargs: (envs.append(kwargs["env"]) or 123)
    webhook.os.waitpid = lambda *_args: (123, 0)
    webhook.os.killpg = lambda *_args: None
    life["REPO_ROOT"] = root
    life["_helpers"].update({
        "running_cluster_job": lambda: None,
        "running_procs": {},
        "running_procs_lock": webhook._running_procs_lock,
    })
    webhook._run_cluster(job, "up", "aws", dry_run=dry_run)
    assert (root / job / "status").read_text() == "success"

metrics, records, posts, envs = [], [], [], []
exercise(True)
assert envs[-1]["DRY_RUN"] == "1"
assert not records and not posts and not metrics
exercise(False)
assert "DRY_RUN" not in envs[-1]
assert records and posts and metrics
````

New:

````bash
    life["_notify_job"] = lambda *_args: notices.append(_args)
    life["_posix_spawn_job"] = lambda _cmd, _out, **kwargs: spawned.append(kwargs["env"]) or 123
    webhook.threading.Thread = Thread
    webhook.os.environ.pop("DRY_RUN", None)
    if dry_env is not None:
        webhook.os.environ["DRY_RUN"] = dry_env
    webhook._run_cluster(job, "down", "aws")
    return (root / job / "status").read_text()

spawned, notices = [], []
assert exercise("1") == "refused" and not spawned and "DRY_RUN" in notices[-1][1]
spawned.clear()
webhook.os.environ.pop("DRY_RUN", None)
````


##### Edit V1: `scripts/tests/bin/test_webhook_thread_dispatch.py`

Old:

````python
    wh._run_cluster(child_id, "up", "aws", dry_run=True)
````

New:

````python
    wh._run_cluster(child_id, "up", "aws")
````


##### Edit D11: `docs/architecture/cloudflare-slack-relay.md`

Old:

````markdown
- **Slash commands** — user types `/cluster-up` etc. in any channel; Slack sends a form POST to the Cloudflare Worker which verifies and forwards.
````

New:

````markdown
- **Slash commands** — user types `/cluster-up` etc. in any channel; Slack sends a form POST to the Cloudflare Worker which verifies and forwards. The Worker itself refuses `/cluster-down hostinger`, `/cluster-down hub`, `/cluster-up hostinger` and any `/cluster-resume` that is not exactly one of `aws`, `gcp`, `az` (ephemeral reply with the console command, nothing relayed). Each refusal is also reported, best effort and without waiting, to the webhook route `/api/v1/slack-refusal`, which can only write one denied audit line (command, reason code, provider word, channel and the Slack account); the typed text is never sent. If the report fails, the refusal reply is unchanged and no line is written. An older webhook answers 404 to the report and runs nothing, so either side may deploy first.
````


##### Edit D31: `docs/howto/makefile.md`

Old:

````markdown
Slack admin commands also support `cluster-up [provider] [dry-run]` and
`cluster-down [provider] [dry-run]`. Dry-run tokens (`dry`, `dry-run`, `--dry-run`,
or `dryrun`) may appear in any order and preview the lifecycle operation without
changing the sandbox.
````

New:

````markdown
Slack admin commands also support `cluster-up <aws|gcp|az>` and `cluster-down <aws|gcp|az>`;
Hostinger and the hub are console-only (`make up CLUSTER_PROVIDER=k3s-hostinger`,
`make down CLUSTER_PROVIDER=k3s-hostinger`, `make down CLUSTER_PROVIDER=k3d` for the hub only).
Slack has no preview mode: a dry-run word (`dry`, `dry-run`, `--dry-run`, `dryrun`) is refused with the
console command, because a preview of `up` still reaches `make observability` and `make platform-ops` and
changes the cluster. The HTTP API refuses any `dry_run` value other than `false`. If the webhook's own
environment carries `DRY_RUN` or `K3DM_DEPLOY_DRY_RUN` set to anything but empty or `0`, up, down, resume and the ACG upgrade refuse to start and say why.
````


##### Edit D41: `docs/howto/slack-slash-commands.md`

Old:

````markdown
### Confirming a mutating command

`confirm` is the only confirmation keyword on Slack. The HTTP API uses `"confirm": true`, and Make uses `CONFIRM=1`. `/cluster-up` and `/cluster-down` are out of scope: they run by default and take `dry-run`.
````

New:

````markdown
### Console-only clusters and the audit trail

Hostinger and the hub are operated from the operator's laptop console only. Slack refuses `cluster-down hostinger`, `cluster-down hub` and `cluster-up hostinger` on every path (Slack Events messages, the slash commands, the HTTP API) and replies with the console command. `cluster-refresh hostinger` and the ACG providers (`aws`, `gcp`, `az`) stay available from Slack. The allowed teardown providers are one constant, `SLACK_TEARDOWN_PROVIDERS` in `scripts/lib/webhook/console_only.py`; edit it deliberately if a real cloud account is ever attached to one of them.

Every Slack-originated `cluster-down`, `cluster-up`, `cluster-resume`, `kill` and `argocd-upgrade` attempt, allowed or refused, writes exactly one line, when the outcome is known, to `~/.local/share/k3d-manager/audit/remote-operator.jsonl` (directory `0700`, file `0600`) with the Slack account (user id) the command came from, the channel, the Slack event id, the decision (`allowed` only when a job was queued or a signal sent; otherwise `denied` with a reason such as `usage`, `console-only`, `not-from-slack`, `job-running`, `invalid-request`, `no-such-job`, `signal-failed`), the provider (a fixed vocabulary, never raw text) and presence-only provenance flags. The message text is never written. Slash-command refusals made by the Worker are reported to the webhook and recorded the same way. The HTTP API takes the Slack account from the Worker's headers: it names which Slack account the request claims, not a verified person. A failed audit write never blocks a command or a refusal. Two things are not recorded: a request the rate limiter refused (HTTP 429) has no line, and a top-level message such as `/down hub` from an allowlisted person is not a known command, so nothing runs and nothing is written.

### Confirming a mutating command

`confirm` is the only confirmation keyword on Slack. The HTTP API uses `"confirm": true`, and Make uses `CONFIRM=1`. `/cluster-up` and `/cluster-down` are out of scope: they run by default, and Slack refuses a dry-run word for them.
````


##### Edit D42: `docs/howto/slack-slash-commands.md`

Old:

````markdown
        "description": "Start the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az|hostinger>  e.g. hostinger",
````

New:

````markdown
        "description": "Start the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az>  e.g. aws",
````


##### Edit D43: `docs/howto/slack-slash-commands.md`

Old:

````markdown
        "description": "Stop the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az|hostinger>  e.g. hostinger",
````

New:

````markdown
        "description": "Stop the lab sandbox cluster",
        "usage_hint": "<aws|gcp|az>  e.g. aws",
````


##### Edit D44: `docs/howto/slack-slash-commands.md`

Old:

````markdown
| `/cluster-up <aws\|gcp\|az\|hostinger>` | Provision cluster | `/cluster-up hostinger` | Cluster is **required** — there is no default. Hostinger is the permanent app cluster; others are lab sandboxes |
| `/cluster-down <aws\|gcp\|az\|hostinger>` | Tear down cluster | `/cluster-down hostinger` | Cluster is **required** — there is no default. An unrecognized name is rejected, never resolved to a fallback |
````

New:

````markdown
| `/cluster-up <aws\|gcp\|az>` | Provision a lab sandbox | `/cluster-up aws` | Cluster is **required** — there is no default. Hostinger is never brought up from Slack: run `make up CLUSTER_PROVIDER=k3s-hostinger` from the operator's laptop console |
| `/cluster-down <aws\|gcp\|az>` | Tear down a lab sandbox | `/cluster-down aws` | Cluster is **required** — there is no default, and exactly one name is accepted. Hostinger and the hub are never torn down from Slack: run `make down CLUSTER_PROVIDER=k3s-hostinger` (Hostinger) or `make down CLUSTER_PROVIDER=k3d` (hub only) from the operator's laptop console |
````


##### Edit D51: `docs/howto/webhook-operations.md`

Old:

````markdown
`aws`, `gcp`, `az`, or `hostinger`; `/api/v1/cluster-resume` accepts `aws`,
`gcp`, or `az`; and `/api/v1/cluster-refresh` accepts all four. Read-only
status requests keep their defaults.
````

New:

````markdown
`aws`, `gcp`, or `az` (`action=up` or `down` for `hostinger` or `hub` is refused with
HTTP 400 and the console command; providers are exact values, with no case folding or splitting; `trust-vault-ca` needs no provider; `down` with `trust_vault_ca` is refused);
`dry_run` is refused with HTTP 400 unless it is `false`, on `/api/v1/cluster` (kill included), `/api/v1/cluster-resume` and `/api/v1/argocd-upgrade`; text fields (`job_id`, `response_url`, `channel_id`, `thread_ts`, `chart_version`, `slack_user_id`) must be strings that can be encoded as UTF-8, or the request gets an audited 400 before any job exists;
`/api/v1/slack-refusal` takes exactly the Worker's five fields (command, reason, provider, channel, Slack account; account and channel must look like Slack ids, anything else is a 400 with no line), has its own rate bucket, and writes one denied audit line;
`/api/v1/cluster-resume` accepts `aws`, `gcp`, or `az`; and
`/api/v1/cluster-refresh` accepts all four. Read-only status requests keep
their defaults.
````



### Tests (child 1: new tests, by name)

Each row is one test (a parametrised test is one row). Every new test is red on pre-fix code or on a named mutant (see Proof run and Acceptance), and green on the fix. Existing tests that change are listed under Files. Existing Worker tests R1 to R4 are edited in place.

| File | Test | What it checks |
|---|---|---|
| `scripts/tests/bin/test_webhook_console_only.py` | `test_spawner_guard_is_installed` | spawner guard is installed |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_classify_down_table` | classify down table |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_classify_up_table` | classify up table |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_refusal_texts_are_exact_and_never_echo_input` | refusal texts are exact and never echo input |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_trust_tokens_match_the_webhook_and_the_webhook_keeps_no_preview_parser` | trust tokens match the webhook and the webhook keeps no preview parser |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_teardown_provider_set_is_pinned_and_everything_else_is_refused` | teardown provider set is pinned and everything else is refused |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_cluster_refusal_covers_down_up_resume_and_unknown_actions` | cluster refusal covers down up resume and unknown actions |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_api_refusal_takes_exact_values_only_for_down_and_up` | api refusal takes exact values only for down and up |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_api_refusal_exact_cases_and_the_trust_only_exemption` | api refusal exact cases and the trust only exemption |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_down_argv_is_pinned_per_provider` | down argv is pinned per provider |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_scrub_env_removes_every_listed_key_and_keeps_others` | scrub env removes every listed key and keeps others |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_worker_refusal_report_is_valid_only_for_the_fixed_vocabulary` | worker refusal report is valid only for the fixed vocabulary |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_console_only_and_audit_vocab_modules_are_pure` | console only and audit vocab modules are pure |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_audit_vocab_maps_provider_action_and_source_command` | audit vocab maps provider action and source command |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_actor_and_action_labels_are_shape_checked` | actor and action labels are shape checked |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_provenance_is_presence_booleans` | provenance is presence booleans |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_the_shared_table_runs_against_the_python_module` | the shared table runs against the python module |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_every_dry_word_with_any_provider_is_refused_with_the_console_text` | every dry word with any provider is refused with the console text |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_command_text_with_any_non_ascii_space_or_control_character_is_refused_whole` | command text with any non ascii space or control character is refused whole |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_command_args_splits_on_ascii_whitespace_only_and_lowercases` | command args splits on ascii whitespace only and lowercases |
| `scripts/tests/bin/test_webhook_console_only.py` | `test_resume_provider_wants_exactly_one_sandbox_provider_and_names_a_console_word_for_the_audit` | resume provider wants exactly one sandbox provider and names a console word for the audit |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_spawner_guard_is_installed` | spawner guard is installed |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_top_level_slash_cluster_down_hostinger_is_refused` | events top level slash cluster down hostinger is refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_thread_replies_for_cluster_down_hostinger_are_refused` | events thread replies for cluster down hostinger are refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_handler_cluster_down_hostinger_is_refused` | handler cluster down hostinger is refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_slash_down_alias_under_a_job_is_refused` | events slash down alias under a job is refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_bare_down_alias_is_ignored` | events bare down alias is ignored |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_down_mixed_tokens_with_a_console_word_are_refused` | events cluster down mixed tokens with a console word are refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_down_with_other_words_gets_the_unavailable_text` | events cluster down with other words gets the unavailable text |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_down_hub_k3d_and_usage` | events cluster down hub k3d and usage |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_down_acg_providers_still_queue_their_own_provider` | events cluster down acg providers still queue their own provider |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_up_hostinger_is_refused` | events cluster up hostinger is refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_up_with_anything_but_one_cluster_gets_the_usage_text` | events cluster up with anything but one cluster gets the usage text |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_up_acg_and_trust_only_still_queue` | events cluster up acg and trust only still queue |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_role_refusal_precedes_the_console_refusal` | events role refusal precedes the console refusal |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_down_outside_the_set_returns_400_without_a_job` | api cluster down outside the set returns 400 without a job |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_down_refusal_text_and_reason` | api cluster down refusal text and reason |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_down_hostinger_by_trust_action_is_refused` | api cluster down hostinger by trust action is refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_down_with_trust_vault_ca_is_refused_whatever_the_provider` | api cluster down with trust vault ca is refused whatever the provider |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_down_cloud_runner_outside_aws_is_403` | api cluster down cloud runner outside aws is 403 |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_down_acg_providers_still_queue` | api cluster down acg providers still queue |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_up_hostinger_is_refused` | api cluster up hostinger is refused |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_up_takes_exact_providers_only` | api cluster up takes exact providers only |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_up_acg_and_trust_only_are_accepted` | api cluster up acg and trust only are accepted |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_dry_run_is_refused_unless_it_is_false_and_nothing_starts` | api dry run is refused unless it is false and nothing starts |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_kill_and_resume_and_upgrade_audit_every_outcome` | api cluster kill and resume and upgrade audit every outcome |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_cluster_audit_never_writes_allowed_for_a_refused_request` | api cluster audit never writes allowed for a refused request |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_route_writes_exactly_one_denied_line_and_nothing_else` | slack refusal route writes exactly one denied line and nothing else |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_route_accepts_each_worker_command_and_reason` | slack refusal route accepts each worker command and reason |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_route_rejects_anything_outside_the_vocabulary_without_a_line` | slack refusal route rejects anything outside the vocabulary without a line |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_route_is_rate_limited_and_policy_checked` | slack refusal route is rate limited and policy checked |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_every_make_up_or_down_argv_in_the_webhook_names_its_provider` | every make up or down argv in the webhook names its provider |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_k3dm_passthrough_has_no_teardown_target` | k3dm passthrough has no teardown target |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_k3dm_rejects_teardown_arguments_and_targets` | k3dm rejects teardown arguments and targets |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_thread_k3dm_down_never_starts_a_job` | thread k3dm down never starts a job |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_cleanup_stale_sandbox_spawns_only_its_local_script` | cleanup stale sandbox spawns only its local script |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_cloud_actions_down_is_aws_only` | cloud actions down is aws only |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_line_for_queued_cluster_down` | audit line for queued cluster down |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_line_for_console_only_refusals` | audit line for console only refusals |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_line_for_slash_down_alias_hostinger` | audit line for slash down alias hostinger |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_lines_for_other_refusals` | audit lines for other refusals |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_line_for_role_refusal` | audit line for role refusal |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_line_for_unallowlisted_sender` | audit line for unallowlisted sender |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_lines_for_allowed_cluster_up_resume_and_kill` | audit lines for allowed cluster up resume and kill |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_lines_for_refused_events_resume_and_kill` | audit lines for refused events resume and kill |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_lines_for_events_argocd_upgrade` | audit lines for events argocd upgrade |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_lines_for_the_api_route` | audit lines for the api route |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_lines_never_contain_text_or_raw_values` | audit lines never contain text or raw values |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_actor_and_action_keep_their_legitimate_values` | audit actor and action keep their legitimate values |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_source_command_vocabulary_keeps_direct_api_and_unknown` | audit source command vocabulary keeps direct api and unknown |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_exactly_one_line_per_attempt` | audit exactly one line per attempt |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_dir_and_file_are_owner_only` | audit dir and file are owner only |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_write_failure_never_blocks_a_refusal_or_an_allowed_command` | audit write failure never blocks a refusal or an allowed command |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_destination_that_is_not_a_regular_file_is_refused_without_blocking` | audit destination that is not a regular file is refused without blocking |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_symlink_destination_is_refused_and_the_target_is_not_written` | audit symlink destination is refused and the target is not written |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_line_keeps_the_old_keys` | audit line keeps the old keys |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_audit_context_is_cleared_after_each_command` | audit context is cleared after each command |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_every_dry_word_is_refused_with_the_console_text_and_nothing_starts` | events every dry word is refused with the console text and nothing starts |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_plain_cluster_commands_still_queue_as_the_positive_control` | events plain cluster commands still queue as the positive control |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_job_started_for_a_cluster_action_never_gets_a_preview_flag` | a job started for a cluster action never gets a preview flag |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_an_inherited_dry_run_variable_stops_up_and_down_before_anything_is_spawned` | an inherited dry run variable stops up and down before anything is spawned |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_an_inherited_dry_run_variable_stops_resume_and_the_acg_upgrade` | an inherited dry run variable stops resume and the acg upgrade |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_internal_hostinger_up_with_the_trust_flag_is_refused_and_trust_only_is_not` | internal hostinger up with the trust flag is refused and trust only is not |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_wrongly_typed_fields_get_one_audited_400_before_any_job_directory_exists` | wrongly typed fields get one audited 400 before any job directory exists |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_the_same_requests_with_string_fields_are_accepted_as_the_positive_control` | the same requests with string fields are accepted as the positive control |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_detached_kill_leaves_a_marker_only_when_the_signal_was_sent` | detached kill leaves a marker only when the signal was sent |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_detached_kill_of_a_process_that_is_already_gone_says_so_and_leaves_no_marker` | detached kill of a process that is already gone says so and leaves no marker |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_detached_kill_audit_reasons_for_a_failed_retry_and_a_repeat` | detached kill audit reasons for a failed retry and a repeat |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_route_wants_exactly_the_worker_fields_and_writes_no_line_otherwise` | slack refusal route wants exactly the worker fields and writes no line otherwise |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_line_is_built_from_the_validated_fields_only` | slack refusal line is built from the validated fields only |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_route_has_its_own_rate_bucket_and_leaves_the_api_bucket_alone` | slack refusal route has its own rate bucket and leaves the api bucket alone |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_burst_of_refusal_reports_does_not_rate_limit_the_next_api_call` | a burst of refusal reports does not rate limit the next api call |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_the_argocd_upgrade_refusal_report_is_accepted_and_audited` | the argocd upgrade refusal report is accepted and audited |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade` | api dry run other than false is one audited 400 on kill resume and upgrade |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_api_dry_run_false_or_absent_is_the_positive_control_on_kill_resume_and_upgrade` | api dry run false or absent is the positive control on kill resume and upgrade |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_resume_takes_exactly_one_provider_and_audits_every_refusal` | events cluster resume takes exactly one provider and audits every refusal |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_cluster_resume_with_one_provider_still_queues_as_the_positive_control` | events cluster resume with one provider still queues as the positive control |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_either_inherited_preview_variable_stops_every_job_that_runs_make_up_or_down` | either inherited preview variable stops every job that runs make up or down |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_an_inherited_preview_variable_set_to_zero_or_empty_is_not_a_preview` | an inherited preview variable set to zero or empty is not a preview |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_the_inherited_preview_guard_refuses_whatever_the_scripts_would_treat_as_a_preview` | the inherited preview guard refuses whatever the scripts would treat as a preview |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_failed_kill_signal_leaves_no_marker_and_a_retry_sends_again_even_after_a_restart` | a failed kill signal leaves no marker and a retry sends again even after a restart |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_failed_signal_does_not_remove_a_marker_that_an_earlier_kill_wrote` | a failed signal does not remove a marker that an earlier kill wrote |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed` | a job that exits during the kill signal is recorded as killed not failed |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_running_jobs_marker_that_cannot_be_written_does_not_stop_the_kill` | a running jobs marker that cannot be written does not stop the kill |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill` | a detached marker that cannot be written is still an allowed kill |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_text_fields_that_cannot_be_encoded_get_one_audited_400_before_any_job_directory_exists` | text fields that cannot be encoded get one audited 400 before any job directory exists |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_a_job_id_or_chart_version_that_cannot_be_encoded_is_the_same_audited_400` | a job id or chart version that cannot be encoded is the same audited 400 |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_text_fields_with_ordinary_non_ascii_letters_are_still_accepted_as_the_positive_control` | text fields with ordinary non ascii letters are still accepted as the positive control |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end` | events refuse a lifecycle command with a non ascii space or control character at either end |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_still_queue_a_lifecycle_command_with_ascii_space_at_either_end` | events still queue a lifecycle command with ascii space at either end |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_events_leave_the_text_of_every_other_command_stripped_as_before` | events leave the text of every other command stripped as before |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | `test_slack_refusal_route_refuses_a_client_supplied_source_command_key_before_the_server_adds_its_own` | slack refusal route refuses a client supplied source command key before the server adds its own |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_spawner_guard_is_installed` | spawner guard is installed |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action` | run cluster never spawns for non acg down or unknown action |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_down_pins_each_acg_provider` | run cluster down pins each acg provider |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_down_scrubs_inherited_environment` | run cluster down scrubs inherited environment |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_and_resume_refuse_an_inherited_dry_run_without_spawning` | run cluster and resume refuse an inherited dry run without spawning |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_down_ignores_trust_vault_ca` | run cluster down ignores trust vault ca |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_up_is_unchanged_for_acg_providers_and_trust_only` | run cluster up is unchanged for acg providers and trust only |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_wet_up_still_records_state_runs_checks_and_cleans_up_on_failure` | run cluster wet up still records state runs checks and cleans up on failure |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_upgrade_acg_pins_the_provider_and_scrubs_the_environment` | run upgrade acg pins the provider and scrubs the environment |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_upgrade_infra_spawns_nothing` | run upgrade infra spawns nothing |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_resume_refuses_everything_but_one_acg_provider_first` | run cluster resume refuses everything but one acg provider first |
| `scripts/tests/bin/webhook_lifecycle.py` | `test_run_cluster_resume_still_pins_each_acg_provider` | run cluster resume still pins each acg provider |
| `workers/slack-relay/test/relay.test.mjs` | `the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts` | the test of that name |
| `workers/slack-relay/test/relay.test.mjs` | `a refusal report carries only the fixed fields, the sender and the channel, never the typed text` | the test of that name |
| `workers/slack-relay/test/relay.test.mjs` | `a refusal is still answered at once when the report cannot be delivered or an older webhook answers 404` | the test of that name |
| `workers/slack-relay/test/relay.test.mjs` | `cluster-resume refusals are reported; cluster-resume aws, cluster-refresh hostinger and cluster-status hostinger still relay` | the test of that name |
| `workers/slack-relay/test/relay.test.mjs` | `a lifecycle refusal is answered at once while its report promise never settles` | the test of that name |
| `workers/slack-relay/test/relay.test.mjs` | `no Worker request ever carries dry_run, and every dry word is refused with the console text` | the test of that name |
| `workers/slack-relay/test/relay.test.mjs` | `argocd-upgrade refusals made by the Worker are reported and a valid upgrade carries the channel` | the test of that name |


### Mutants (rev 6)

Each mutant replaces the Old text, which matches exactly once in the file as left by the edits above, with the New text; the named tests were run against each mutated copy and every one went red. The table is what was run, not a completeness claim.

| Id | File | What the mutant does | Tests that went red | Result |
|---|---|---|---|---|
| M5-01 | `bin/k3dm-webhook` | Events cluster-down refuses only a missing cluster | `test_handler_cluster_down_hostinger_is_refused`<br>`test_events_cluster_down_with_other_words_gets_the_unavailable_text` | all red |
| M5-02 | `scripts/lib/webhook/console_only.py` | classify_down becomes a denylist | `test_classify_down_table`<br>`test_events_cluster_down_with_other_words_gets_the_unavailable_text` | all red |
| M5-03 | `scripts/lib/webhook/console_only.py` | the allowed set gains hostinger | `test_teardown_provider_set_is_pinned_and_everything_else_is_refused`<br>`test_down_argv_is_pinned_per_provider` | all red |
| M5-04 | `scripts/lib/webhook/lifecycle.py` | run_cluster down loses its provider pin | `test_run_cluster_down_pins_each_acg_provider`<br>`test_every_make_up_or_down_argv_in_the_webhook_names_its_provider` | all red |
| M5-05 | `scripts/lib/webhook/lifecycle.py` | run_cluster has no first-statement refusal | `test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action` | all red |
| M5-06 | `scripts/lib/webhook/lifecycle.py` | run_cluster_resume has no refusal | `test_run_cluster_resume_refuses_everything_but_one_acg_provider_first` | all red |
| M5-07 | `scripts/lib/webhook/lifecycle.py` | the ACG upgrade make up is unpinned and inherits the environment (Astra B1) | `test_run_upgrade_acg_pins_the_provider_and_scrubs_the_environment`<br>`test_every_make_up_or_down_argv_in_the_webhook_names_its_provider` | all red |
| M5-08 | `scripts/lib/webhook/lifecycle.py` | the ACG upgrade pins the provider but keeps the inherited environment | `test_run_upgrade_acg_pins_the_provider_and_scrubs_the_environment` | all red |
| M5-09 | `scripts/lib/webhook/lifecycle.py` | down no longer scrubs the inherited environment | `test_run_cluster_down_scrubs_inherited_environment`<br>`test_run_cluster_down_ignores_trust_vault_ca` | all red |
| M5-10 | `scripts/lib/webhook/console_only.py` | MAKEOVERRIDES leaves the scrub list | `test_scrub_env_removes_every_listed_key_and_keeps_others`<br>`test_run_cluster_down_scrubs_inherited_environment` | all red |
| M5-11 | `scripts/lib/webhook/console_only.py` | BASH_ENV and ENV leave the scrub list | `test_scrub_env_removes_every_listed_key_and_keeps_others`<br>`test_run_upgrade_acg_pins_the_provider_and_scrubs_the_environment` | all red |
| M5-13 | `scripts/lib/webhook/lifecycle.py` | down keeps trust_vault_ca | `test_run_cluster_down_ignores_trust_vault_ca` | all red |
| M5-14 | `bin/k3dm-webhook` | API accepts down with trust_vault_ca | `test_api_cluster_down_with_trust_vault_ca_is_refused_whatever_the_provider` | all red |
| M5-17 | `scripts/lib/webhook/console_only.py` | API lower-cases and splits providers | `test_api_cluster_down_outside_the_set_returns_400_without_a_job`<br>`test_api_cluster_up_takes_exact_providers_only`<br>`test_api_refusal_takes_exact_values_only_for_down_and_up` | all red |
| M5-18 | `scripts/lib/webhook/policy.py` | policy name maps down+trust to the trust policy | `test_api_cluster_down_with_trust_vault_ca_is_refused_whatever_the_provider` | all red |
| M5-19 | `bin/k3dm-webhook` | the refusal route also gets the generic allowed line | `test_slack_refusal_route_writes_exactly_one_denied_line_and_nothing_else` | all red |
| M5-20 | `bin/k3dm-webhook` | the API writes the old allowed-before-refusal line | `test_api_cluster_audit_never_writes_allowed_for_a_refused_request`<br>`test_audit_lines_for_the_api_route` | all red |
| M5-21 | `bin/k3dm-webhook` | resume and argocd-upgrade responses are not audited by outcome | `test_api_cluster_kill_and_resume_and_upgrade_audit_every_outcome` | all red |
| M5-22 | `bin/k3dm-webhook` | a detached kill that was not signalled is audited allowed | `test_audit_lines_for_refused_events_resume_and_kill` | all red |
| M5-23 | `bin/k3dm-webhook` | a failed signal on Events is swallowed and reported as sent | `test_audit_lines_for_refused_events_resume_and_kill` | all red |
| M5-24 | `bin/k3dm-webhook` | the unallowlisted /resume alias is not audited | `test_audit_line_for_unallowlisted_sender` | all red |
| M5-25 | `bin/k3dm-webhook` | an allowed cluster-resume leaves no line | `test_audit_lines_for_allowed_cluster_up_resume_and_kill` | all red |
| M5-26 | `bin/k3dm-webhook` | an allowed argocd-upgrade leaves no line | `test_audit_lines_for_events_argocd_upgrade` | all red |
| M5-27 | `bin/k3dm-webhook` | a job-running cluster-up refusal leaves no line | `test_audit_lines_for_other_refusals` | all red |
| M5-28 | `scripts/lib/webhook/policy.py` | actor goes unlabelled | `test_audit_lines_never_contain_text_or_raw_values` | all red |
| M5-29 | `scripts/lib/webhook/policy.py` | action goes unlabelled | `test_audit_lines_never_contain_text_or_raw_values` | all red |
| M5-30 | `scripts/lib/webhook/policy.py` | a non-OSError audit failure escapes | `test_audit_write_failure_never_blocks_a_refusal_or_an_allowed_command` | all red |
| M5-31 | `scripts/lib/webhook/policy.py` | the audit file is not checked to be regular | `test_audit_destination_that_is_not_a_regular_file_is_refused_without_blocking` | all red |
| M5-32 | `scripts/lib/webhook/policy.py` | the audit open can block on a FIFO | `test_audit_destination_that_is_not_a_regular_file_is_refused_without_blocking` | all red |
| M5-33 | `scripts/lib/webhook/policy.py` | an existing audit directory keeps a wide mode | `test_audit_dir_and_file_are_owner_only` | all red |
| M5-34 | `scripts/lib/webhook/console_only.py` | the report route accepts any provider word | `test_worker_refusal_report_is_valid_only_for_the_fixed_vocabulary` | all red |
| M5-35 | `bin/k3dm-webhook` | the report route is not rate limited | `test_slack_refusal_route_is_rate_limited_and_policy_checked` | all red |
| M5-37 | `workers/slack-relay/index.js` | the Worker relays refused text | `a refusal report carries only the fixed fields, the sender and the channel, never the typed text` | all red |
| M5-38 | `workers/slack-relay/index.js` | a Worker lifecycle refusal is not reported | `the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts` | all red |
| M5-39 | `workers/slack-relay/index.js` | the Worker no longer lets a console word win over other tokens | `the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts` | all red |
| M5-40 | `workers/slack-relay/index.js` | a Worker cluster-resume refusal is not reported | `cluster-resume refusals are reported; cluster-resume aws, cluster-refresh hostinger and cluster-status hostinger still relay` | all red |
| M5-42 | `bin/k3dm-webhook` | cluster-up with extra words is not refused | `test_events_cluster_up_with_anything_but_one_cluster_gets_the_usage_text` | all red |
| M5-43 | `bin/k3dm-webhook` | the trust-only notice and job name hostinger again | `test_events_cluster_up_acg_and_trust_only_still_queue` | all red |
| M5-45 | `scripts/lib/webhook/audit_vocab.py` | the actor label function is gone | `test_actor_and_action_labels_are_shape_checked` | all red |
| M5-47 | `scripts/lib/webhook/policy.py` | the audit open follows a symlink | `test_audit_symlink_destination_is_refused_and_the_target_is_not_written` | all red |
| M5-75 | `scripts/lib/webhook/console_only.py` | classify_down stops refusing dry words | `test_every_dry_word_with_any_provider_is_refused_with_the_console_text`<br>`test_classify_down_table`<br>`test_events_every_dry_word_is_refused_with_the_console_text_and_nothing_starts` | all red |
| M5-48 | `scripts/lib/webhook/console_only.py` | classify_up stops refusing dry words (trust-only plus dry reaches the trust spawn) | `test_every_dry_word_with_any_provider_is_refused_with_the_console_text`<br>`test_classify_up_table`<br>`test_events_every_dry_word_is_refused_with_the_console_text_and_nothing_starts` | all red |
| M5-50 | `scripts/lib/webhook/lifecycle.py` | up and down ignore an inherited DRY_RUN | `test_an_inherited_dry_run_variable_stops_up_and_down_before_anything_is_spawned`<br>`test_run_cluster_and_resume_refuse_an_inherited_dry_run_without_spawning` | all red |
| M5-51 | `scripts/lib/webhook/lifecycle.py` | resume ignores an inherited DRY_RUN | `test_an_inherited_dry_run_variable_stops_resume_and_the_acg_upgrade`<br>`test_run_cluster_and_resume_refuse_an_inherited_dry_run_without_spawning` | all red |
| M5-52 | `scripts/lib/webhook/lifecycle.py` | the ACG upgrade ignores an inherited DRY_RUN | `test_an_inherited_dry_run_variable_stops_resume_and_the_acg_upgrade` | all red |
| M5-53 | `scripts/lib/webhook/lifecycle.py` | an empty DRY_RUN refuses too | `test_an_inherited_preview_variable_set_to_zero_or_empty_is_not_a_preview`<br>`test_run_cluster_and_resume_refuse_an_inherited_dry_run_without_spawning` | all red |
| M5-54 | `scripts/lib/webhook/console_only.py` | Hostinger up with the trust flag is allowed again | `test_cluster_refusal_covers_down_up_resume_and_unknown_actions`<br>`test_internal_hostinger_up_with_the_trust_flag_is_refused_and_trust_only_is_not` | all red |
| M5-55 | `bin/k3dm-webhook` | no type check on the text fields | `test_wrongly_typed_fields_get_one_audited_400_before_any_job_directory_exists` | all red |
| M5-56 | `bin/k3dm-webhook` | thread_ts is not type checked | `test_wrongly_typed_fields_get_one_audited_400_before_any_job_directory_exists` | all red |
| M5-58 | `bin/k3dm-webhook` | a vanished process is treated as a sent signal | `test_detached_kill_of_a_process_that_is_already_gone_says_so_and_leaves_no_marker`<br>`test_detached_kill_audit_reasons_for_a_failed_retry_and_a_repeat` | all red |
| M5-59 | `bin/k3dm-webhook` | a repeated kill is audited as a second allowed signal | `test_detached_kill_audit_reasons_for_a_failed_retry_and_a_repeat` | all red |
| M5-60 | `bin/k3dm-webhook` | a repeated kill signals again | `test_detached_kill_leaves_a_marker_only_when_the_signal_was_sent`<br>`test_detached_kill_audit_reasons_for_a_failed_retry_and_a_repeat` | all red |
| M5-61 | `scripts/lib/webhook/console_only.py` | the report route accepts extra fields | `test_worker_refusal_report_is_valid_only_for_the_fixed_vocabulary`<br>`test_slack_refusal_route_wants_exactly_the_worker_fields_and_writes_no_line_otherwise` | all red |
| M5-62 | `scripts/lib/webhook/console_only.py` | the report route does not shape-check the Slack ids | `test_worker_refusal_report_is_valid_only_for_the_fixed_vocabulary`<br>`test_slack_refusal_route_wants_exactly_the_worker_fields_and_writes_no_line_otherwise` | all red |
| M5-63 | `bin/k3dm-webhook` | report route shares the general API bucket | `test_slack_refusal_route_has_its_own_rate_bucket_and_leaves_the_api_bucket_alone`<br>`test_a_burst_of_refusal_reports_does_not_rate_limit_the_next_api_call` | all red |
| M5-64 | `scripts/lib/webhook/console_only.py` | Python splits on any Unicode whitespace again | `test_command_text_with_any_non_ascii_space_or_control_character_is_refused_whole`<br>`test_the_shared_table_runs_against_the_python_module`<br>`test_events_cluster_down_with_other_words_gets_the_unavailable_text` | all red |
| M5-66 | `workers/slack-relay/index.js` | the Worker classifies the trimmed text | `the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts` | all red |
| M5-67 | `workers/slack-relay/index.js` | the Worker stops refusing dry words | `the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts`<br>`no Worker request ever carries dry_run, and every dry word is refused with the console text` | all red |
| M5-68 | `workers/slack-relay/index.js` | the report is not handed to waitUntil | `a lifecycle refusal is answered at once while its report promise never settles` | all red |
| M5-69 | `workers/slack-relay/index.js` | a valid upgrade carries no channel (Astra B3) | `argocd-upgrade refusals made by the Worker are reported and a valid upgrade carries the channel` | all red |
| M5-70 | `workers/slack-relay/index.js` | a missing chart version is not reported | `argocd-upgrade refusals made by the Worker are reported and a valid upgrade carries the channel` | all red |
| M5-71 | `workers/slack-relay/index.js` | a bad stage is not reported | `argocd-upgrade refusals made by the Worker are reported and a valid upgrade carries the channel` | all red |
| M5-72 | `scripts/lib/webhook/console_only.py` | the report route does not know /argocd-upgrade | `test_slack_refusal_route_accepts_each_worker_command_and_reason`<br>`test_the_argocd_upgrade_refusal_report_is_accepted_and_audited` | all red |
| M5-73 | `bin/k3dm-webhook` | Events cluster-down splits on any Unicode whitespace again | `test_events_cluster_down_with_other_words_gets_the_unavailable_text` | all red |
| M5-74 | `bin/k3dm-webhook` | Events cluster-up splits on any Unicode whitespace again | `test_events_cluster_up_with_anything_but_one_cluster_gets_the_usage_text` | all red |
| M5-76 | `bin/k3dm-webhook` | the shared dry_run check is gone | `test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade`<br>`test_api_dry_run_is_refused_unless_it_is_false_and_nothing_starts` | all red |
| M5-77 | `bin/k3dm-webhook` | the shared check lets dry_run true through | `test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade` | all red |
| M5-78 | `scripts/lib/webhook/console_only.py` | Events resume takes extra words after the provider | `test_events_cluster_resume_takes_exactly_one_provider_and_audits_every_refusal` | all red |
| M5-79 | `scripts/lib/webhook/lifecycle.py` | the guard forgets the K3DM_DEPLOY_DRY_RUN alias | `test_either_inherited_preview_variable_stops_every_job_that_runs_make_up_or_down`<br>`test_the_inherited_preview_guard_refuses_whatever_the_scripts_would_treat_as_a_preview` | all red |
| M5-80 | `scripts/lib/webhook/lifecycle.py` | the guard refuses the value 0 too | `test_an_inherited_preview_variable_set_to_zero_or_empty_is_not_a_preview`<br>`test_the_inherited_preview_guard_refuses_whatever_the_scripts_would_treat_as_a_preview` | all red |
| M5-81 | `bin/k3dm-webhook` | a failed signal leaves the kill marker | `test_a_failed_kill_signal_leaves_no_marker_and_a_retry_sends_again_even_after_a_restart` | all red |
| M5-82 | `bin/k3dm-webhook` | no kill marker is written | `test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed` | all red |
| M5-83 | `bin/k3dm-webhook` | the kill marker is written after the signal | `test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed` | all red |
| M5-84 | `bin/k3dm-webhook` | a failed signal removes a marker an earlier kill wrote | `test_a_failed_signal_does_not_remove_a_marker_that_an_earlier_kill_wrote` | all red |
| M5-85 | `bin/k3dm-webhook` | the text check accepts text that cannot be encoded | `test_text_fields_that_cannot_be_encoded_get_one_audited_400_before_any_job_directory_exists`<br>`test_a_job_id_or_chart_version_that_cannot_be_encoded_is_the_same_audited_400` | all red |
| M5-86 | `bin/k3dm-webhook` | a marker write error escapes the kill | `test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill`<br>`test_a_running_jobs_marker_that_cannot_be_written_does_not_stop_the_kill` | all red |
| M5-87 | `bin/k3dm-webhook` | a marker write error is not logged | `test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill` | all red |
| M5-88 | `bin/k3dm-webhook` | Events validate the stripped text again | `test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end` | all red |
| M5-89 | `bin/k3dm-webhook` | every Events command gets the unstripped text | `test_events_leave_the_text_of_every_other_command_stripped_as_before` | all red |
| M5-90 | `bin/k3dm-webhook` | the refusal route checks the keys after the server added its own | `test_slack_refusal_route_refuses_a_client_supplied_source_command_key_before_the_server_adds_its_own` | all red |
| M5-91 | `scripts/lib/webhook/console_only.py` | a resume refusal loses the console word in its audit line | `test_resume_provider_wants_exactly_one_sandbox_provider_and_names_a_console_word_for_the_audit` | all red |

##### M5-01: `bin/k3dm-webhook`

Old:

````python
        if _down_kind != "ok":
            _audit("denied", "cluster-down"
````
New:

````python
        if _down_kind == "usage":
            _audit("denied", "cluster-down"
````

##### M5-02: `scripts/lib/webhook/console_only.py`

Old:

````python
    if len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS:
        return ("ok", tokens[0])
    return ("unavailable", None)
````
New:

````python
    return ("ok", tokens[0])
````

##### M5-03: `scripts/lib/webhook/console_only.py`

Old:

````python
SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az"})
````
New:

````python
SLACK_TEARDOWN_PROVIDERS = frozenset({"aws", "gcp", "az", "hostinger"})
````

##### M5-04: `scripts/lib/webhook/lifecycle.py`

Old:

````python
            cmd = console_only.down_argv(provider)
````
New:

````python
            cmd = ["make", "down", "KEEP_LOCAL=1"]
````

##### M5-05: `scripts/lib/webhook/lifecycle.py`

Old:

````python
_refusal = console_only.cluster_refusal(action, provider, trust_vault_ca) or _inherited_preview_text()
````
New:

````python
_refusal = None
````

##### M5-06: `scripts/lib/webhook/lifecycle.py`

Old:

````python
_refusal = console_only.cluster_refusal("resume", provider) or _inherited_preview_text()
````
New:

````python
_refusal = None
````

##### M5-07: `scripts/lib/webhook/lifecycle.py`

Old:

````python
["make", "up", "CLUSTER_PROVIDER=k3s-aws"], _out_file, cwd=REPO_ROOT,
                                   env=console_only.scrub_env(dict(os.environ)))
````
New:

````python
["make", "up"], _out_file, cwd=REPO_ROOT)
````

##### M5-08: `scripts/lib/webhook/lifecycle.py`

Old:

````python
["make", "up", "CLUSTER_PROVIDER=k3s-aws"], _out_file, cwd=REPO_ROOT,
                                   env=console_only.scrub_env(dict(os.environ)))
````
New:

````python
["make", "up", "CLUSTER_PROVIDER=k3s-aws"], _out_file, cwd=REPO_ROOT)
````

##### M5-09: `scripts/lib/webhook/lifecycle.py`

Old:

````python
        if action == "down":
            _spawn_env = console_only.scrub_env(_spawn_env)

````
New:

````python

````

##### M5-10: `scripts/lib/webhook/console_only.py`

Old:

````python
"MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "MAKEOVERRIDES", "HUB_CLUSTER_NAME",
````
New:

````python
"MAKEFLAGS", "GNUMAKEFLAGS", "MAKEFILES", "HUB_CLUSTER_NAME",
````

##### M5-11: `scripts/lib/webhook/console_only.py`

Old:

````python
"K3DM_ALLOW_GUI_SECURITY_AGENT", "BASH_ENV", "ENV",
````
New:

````python
"K3DM_ALLOW_GUI_SECURITY_AGENT",
````

##### M5-13: `scripts/lib/webhook/lifecycle.py`

Old:

````python
    if action == "down":
        trust_vault_ca = False

````
New:

````python

````

##### M5-14: `bin/k3dm-webhook`

Old:

````python
if action == "down" and trust_vault_ca:
````
New:

````python
if False:
````

##### M5-17: `scripts/lib/webhook/console_only.py`

Old:

````python
    kind, value = (classify_down if action == "down" else classify_up)([provider] if isinstance(provider, str) else [])
````
New:

````python
    kind, value = (classify_down if action == "down" else classify_up)(provider.lower().split() if isinstance(provider, str) else [])
````

##### M5-18: `scripts/lib/webhook/policy.py`

Old:

````python
if action == "trust-vault-ca" or (action == "up" and bool(body.get("trust_vault_ca"))):
````
New:

````python
if action == "trust-vault-ca" or bool(body.get("trust_vault_ca")):
````

##### M5-19: `bin/k3dm-webhook`

Old:

````python
        elif route["handler"] != "slack_refusal":
````
New:

````python
        elif True:
````

##### M5-20: `bin/k3dm-webhook`

Old:

````python
        if route["handler"] in _RESPONSE_AUDITED:
````
New:

````python
        if False:
````

##### M5-21: `bin/k3dm-webhook`

Old:

````python
_RESPONSE_AUDITED = ("argocd_upgrade", "cluster", "cluster_resume")
````
New:

````python
_RESPONSE_AUDITED = ("cluster",)
````

##### M5-22: `bin/k3dm-webhook`

Old:

````python
                _decision, _why = _detached_kill_audit(code, payload)
                _audit(_decision, "kill", _why)
````
New:

````python
                _audit("allowed", "kill")
````

##### M5-23: `bin/k3dm-webhook`

Old:

````python
                _audit("denied", "kill", "signal-failed")
                _notify_job(job_id, f"Kill not sent: job `{job_id}` could not be signalled")
                return

````
New:

````python
                pass

````

##### M5-24: `bin/k3dm-webhook`

Old:

````python
ev_text.startswith("/") and _event_command in ("down", "up", "resume")
````
New:

````python
ev_text.startswith("/") and _event_command in ("down", "up")
````

##### M5-25: `bin/k3dm-webhook`

Old:

````python
        _audit("allowed", "cluster-resume", "", _resume_provider)

````
New:

````python

````

##### M5-26: `bin/k3dm-webhook`

Old:

````python
        _audit("allowed", "argocd-upgrade")

````
New:

````python

````

##### M5-27: `bin/k3dm-webhook`

Old:

````python
            _audit("denied", "cluster-up", "job-running", _up_provider)

````
New:

````python

````

##### M5-28: `scripts/lib/webhook/policy.py`

Old:

````python
            "actor": actor_label(actor),
````
New:

````python
            "actor": actor,
````

##### M5-29: `scripts/lib/webhook/policy.py`

Old:

````python
            "action": action_label(action_name),
````
New:

````python
            "action": action_name,
````

##### M5-30: `scripts/lib/webhook/policy.py`

Old:

````python
    except Exception:
        pass
````
New:

````python
    except OSError:
        pass
````

##### M5-31: `scripts/lib/webhook/policy.py`

Old:

````python
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise OSError("audit destination is not a regular file")

````
New:

````python

````

##### M5-32: `scripts/lib/webhook/policy.py`

Old:

````python
os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NONBLOCK
````
New:

````python
os.O_WRONLY | os.O_APPEND | os.O_CREAT
````

##### M5-33: `scripts/lib/webhook/policy.py`

Old:

````python
            os.chmod(AUDIT_DIR, 0o700)
````
New:

````python
            pass
````

##### M5-34: `scripts/lib/webhook/console_only.py`

Old:

````python
        and body["provider"] in ("", "hostinger", "hub")
````
New:

````python
        and isinstance(body["provider"], str)
````

##### M5-35: `bin/k3dm-webhook`

Old:

````python
            if _rate_limited("slack-refusal"):
````
New:

````python
            if False:
````

##### M5-37: `workers/slack-relay/index.js`

Old:

````javascript
  event.waitUntil(relay('/api/v1/slack-refusal', { command, reason, provider, channel_id: channelId }, meta))
````
New:

````javascript
  event.waitUntil(relay('/api/v1/slack-refusal', { command, reason, provider, channel_id: channelId, text: reason }, meta))
````

##### M5-38: `workers/slack-relay/index.js`

Old:

````javascript
  reportRefusal(event, meta, command, REFUSAL_REASONS[kind], kind === 'console' ? value : '', channelId)

````
New:

````javascript

````

##### M5-39: `workers/slack-relay/index.js`

Old:

````javascript
  for (const t of tokens) if (words[t]) return { kind: 'console', value: words[t] }

````
New:

````javascript

````

##### M5-40: `workers/slack-relay/index.js`

Old:

````javascript
      reportRefusal(event, meta, command, 'usage', '', channelId)
      return jsonReply(CLUSTER_RESUME_USAGE
````
New:

````javascript
      return jsonReply(CLUSTER_RESUME_USAGE
````

##### M5-42: `bin/k3dm-webhook`

Old:

````python
        if _up_kind not in ("ok", "trust"):
````
New:

````python
        if _up_kind not in ("ok", "trust", "usage"):
````

##### M5-43: `bin/k3dm-webhook`

Old:

````python
        _up_provider = _up_provider or "trust-vault-ca"
````
New:

````python
        _up_provider = _up_provider or "hostinger"
````

##### M5-45: `scripts/lib/webhook/audit_vocab.py`

Old:

````python
def actor_label(
````
New:

````python
def actor_label_unused(
````

##### M5-47: `scripts/lib/webhook/policy.py`

Old:

````python
os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NONBLOCK | os.O_NOFOLLOW
````
New:

````python
os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NONBLOCK
````

##### M5-75: `scripts/lib/webhook/console_only.py`

Old:

````python
    if any(token in DRY_RUN_TOKENS for token in tokens):
        return ("preview", None)
    if not tokens:
````
New:

````python
    if not tokens:
````

##### M5-48: `scripts/lib/webhook/console_only.py`

Old:

````python
    if any(token in DRY_RUN_TOKENS for token in tokens):
        return ("preview", None)
    if len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS:
````
New:

````python
    if len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS:
````

##### M5-50: `scripts/lib/webhook/lifecycle.py`

Old:

````python
_refusal = console_only.cluster_refusal(action, provider, trust_vault_ca) or _inherited_preview_text()
````
New:

````python
_refusal = console_only.cluster_refusal(action, provider, trust_vault_ca)
````

##### M5-51: `scripts/lib/webhook/lifecycle.py`

Old:

````python
_refusal = console_only.cluster_refusal("resume", provider) or _inherited_preview_text()
````
New:

````python
_refusal = console_only.cluster_refusal("resume", provider)
````

##### M5-52: `scripts/lib/webhook/lifecycle.py`

Old:

````python
            if _inherited_preview_text():
                raise RuntimeError(_inherited_preview_text())

````
New:

````python

````

##### M5-53: `scripts/lib/webhook/lifecycle.py`

Old:

````python
        if os.environ.get(name, "") not in ("", "0"):
````
New:

````python
        if name in os.environ:
````

##### M5-54: `scripts/lib/webhook/console_only.py`

Old:

````python
return refusal_text(kind, value, "cluster-up") if kind == "console" else None
````
New:

````python
return refusal_text(kind, value, "cluster-up") if kind == "console" and not trust_vault_ca else None
````

##### M5-55: `bin/k3dm-webhook`

Old:

````python
            if not all(_utf8_text(body.get(key, "")) for key in (
````
New:

````python
            if False and not all(_utf8_text(body.get(key, "")) for key in (
````

##### M5-56: `bin/k3dm-webhook`

Old:

````python
"channel_id", "thread_ts", "chart_version", "slack_user_id")):
````
New:

````python
"channel_id", "chart_version", "slack_user_id")):
````

##### M5-58: `bin/k3dm-webhook`

Old:

````python
        except ProcessLookupError:
            return 409, {"error": "process is already gone"}
        except OSError:
````
New:

````python
        except ProcessLookupError:
            pass
        except OSError:
````

##### M5-59: `bin/k3dm-webhook`

Old:

````python
return ("denied", "already-requested") if payload.get("already_requested") else ("allowed", "")
````
New:

````python
return ("allowed", "")
````

##### M5-60: `bin/k3dm-webhook`

Old:

````python
        if requested.exists():
            return 202, {"status": "detached", "kill_requested": True, "already_requested": True, "job_id": job_dir.name}

````
New:

````python

````

##### M5-61: `scripts/lib/webhook/console_only.py`

Old:

````python
        set(body) == WORKER_FIELDS
        and 
````
New:

````python
        WORKER_FIELDS <= set(body)
        and 
````

##### M5-62: `scripts/lib/webhook/console_only.py`

Old:

````python
and all(isinstance(body[k], str) and re.fullmatch(r"[A-Z0-9_-]{1,32}", body[k]) for k in ("channel_id", "slack_user_id"))
````
New:

````python
and all(isinstance(body[k], str) for k in ("channel_id", "slack_user_id"))
````

##### M5-63: `bin/k3dm-webhook`

Old:

````python
if self.path != "/api/v1/slack-refusal" and _rate_limited("api"):
````
New:

````python
if _rate_limited("api"):
````

##### M5-64: `scripts/lib/webhook/console_only.py`

Old:

````python
    if any(unicodedata.category(c) in ("Cc", "Cf", "Zs", "Zl", "Zp") and c not in " \t\n\r\x0b\x0c" for c in text):
        return None

````
New:

````python

````

##### M5-66: `workers/slack-relay/index.js`

Old:

````javascript
  const rawText     = p.get('text')       || ''

````
New:

````javascript
  const rawText     = text

````

##### M5-67: `workers/slack-relay/index.js`

Old:

````javascript
  if (tokens.some(t => DRY_RUN_TOKENS.has(t))) return { kind: 'preview' }

````
New:

````javascript

````

##### M5-68: `workers/slack-relay/index.js`

Old:

````javascript
  event.waitUntil(relay('/api/v1/slack-refusal', { command, reason, provider, channel_id: channelId }, meta))
````
New:

````javascript
  relay('/api/v1/slack-refusal', { command, reason, provider, channel_id: channelId }, meta)
````

##### M5-69: `workers/slack-relay/index.js`

Old:

````javascript
{ chart_version: version, stage, confirm, response_url: responseUrl, channel_id: channelId }
````
New:

````javascript
{ chart_version: version, stage, confirm, response_url: responseUrl }
````

##### M5-70: `workers/slack-relay/index.js`

Old:

````javascript
      reportRefusal(event, meta, command, 'usage', '', channelId)
      const threaded = threadOnlyReply(event, responseUrl, ARGOCD_UPGRADE_USAGE
````
New:

````javascript
      const threaded = threadOnlyReply(event, responseUrl, ARGOCD_UPGRADE_USAGE
````

##### M5-71: `workers/slack-relay/index.js`

Old:

````javascript
      reportRefusal(event, meta, command, 'usage', '', channelId)
      const threaded = threadOnlyReply(event, responseUrl, usage, threadTs)
````
New:

````javascript
      const threaded = threadOnlyReply(event, responseUrl, usage, threadTs)
````

##### M5-72: `scripts/lib/webhook/console_only.py`

Old:

````python
("/cluster-down", "/cluster-up", "/cluster-resume", "/argocd-upgrade")
````
New:

````python
("/cluster-down", "/cluster-up", "/cluster-resume")
````

##### M5-73: `bin/k3dm-webhook`

Old:

````python
console_only.classify_down(console_only.command_args(command))
````
New:

````python
console_only.classify_down(command.lower().split()[1:])
````

##### M5-74: `bin/k3dm-webhook`

Old:

````python
console_only.classify_up(console_only.command_args(command))
````
New:

````python
console_only.classify_up(command.lower().split()[1:])
````

##### M5-76: `bin/k3dm-webhook`

Old:

````python
            if body.get("dry_run", False) is not False:

````
New:

````python
            if False:

````

##### M5-77: `bin/k3dm-webhook`

Old:

````python
            if body.get("dry_run", False) is not False:

````
New:

````python
            if body.get("dry_run", False) not in (False, True):

````

##### M5-78: `scripts/lib/webhook/console_only.py`

Old:

````python
tokens and len(tokens) == 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS else (None, "")
````
New:

````python
tokens and len(tokens) >= 1 and tokens[0] in SLACK_TEARDOWN_PROVIDERS else (None, "")
````

##### M5-79: `scripts/lib/webhook/lifecycle.py`

Old:

````python
    for name in ("DRY_RUN", "K3DM_DEPLOY_DRY_RUN"):
````
New:

````python
    for name in ("DRY_RUN",):
````

##### M5-80: `scripts/lib/webhook/lifecycle.py`

Old:

````python
        if os.environ.get(name, "") not in ("", "0"):
````
New:

````python
        if os.environ.get(name, "") != "":
````

##### M5-81: `bin/k3dm-webhook`

Old:

````python
        if fresh:
            marker.unlink(missing_ok=True)
        raise
````
New:

````python
        raise
````

##### M5-82: `bin/k3dm-webhook`

Old:

````python
    fresh = not marker.exists()
````
New:

````python
    fresh = False
````

##### M5-83: `bin/k3dm-webhook`

Old:

````python
    if fresh:
        try:
            marker.write_text(str(time.time()))
            marker.chmod(0o600)
        except OSError:
            _LOG.error("kill_requested marker for job %s could not be written; a retry may signal again", job_dir.name)
    try:
        os.killpg(pid, signal.SIGTERM)
    except Exception:
        if fresh:
            marker.unlink(missing_ok=True)
        raise

````
New:

````python
    os.killpg(pid, signal.SIGTERM)
    if fresh:
        try:
            marker.write_text(str(time.time()))
            marker.chmod(0o600)
        except OSError:
            _LOG.error("kill_requested marker for job %s could not be written; a retry may signal again", job_dir.name)

````

##### M5-84: `bin/k3dm-webhook`

Old:

````python
        if fresh:
            marker.unlink(missing_ok=True)
````
New:

````python
        if True:
            marker.unlink(missing_ok=True)
````

##### M5-85: `bin/k3dm-webhook`

Old:

````python
    return isinstance(value, str) and value == value.encode("utf-8", "replace").decode("utf-8")
````
New:

````python
    return isinstance(value, str)
````

##### M5-86: `bin/k3dm-webhook`

Old:

````python
        except OSError:
            _LOG.error("kill_requested marker for job
````
New:

````python
        except KeyError:
            _LOG.error("kill_requested marker for job
````

##### M5-87: `bin/k3dm-webhook`

Old:

````python
            _LOG.error("kill_requested marker for job %s could not be written; a retry may signal again", job_dir.name)
````
New:

````python
            pass
````

##### M5-88: `bin/k3dm-webhook`

Old:

````python
                if cmd in ("cluster-down", "down", "cluster-up", "up", "cluster-resume", "resume"):
                    text = ev_raw

````
New:

````python

````

##### M5-89: `bin/k3dm-webhook`

Old:

````python
                if cmd in ("cluster-down", "down", "cluster-up", "up", "cluster-resume", "resume"):
````
New:

````python
                if cmd:
````

##### M5-90: `bin/k3dm-webhook`

Old:

````python
if key in _client_keys}
````
New:

````python
if key != "_source_command"}
````

##### M5-91: `scripts/lib/webhook/console_only.py`

Old:

````python
    if console:
        return None, console[0]
````
New:

````python
    if console:
        return None, ""
````


## Acceptance

```yaml
must:
  - id: M1
    text: "cluster-down for Hostinger or the hub never runs from Slack by any path: Events top-level, thread reply, orphan reply, slash-prefixed alias, mixed tokens, the Worker slash command, POST /api/v1/cluster (with or without trust_vault_ca) and _run_cluster. The refusal names the console command; nothing is spawned or queued."
  - id: M2
    text: "cluster-down aws, gcp and az stay allowed from Slack and each tears down exactly the provider named: make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-<provider>. The API takes providers as exact values."
  - id: M3
    text: "The listed variables (CLUSTER_PROVIDER, KEEP_LOCAL, DELETE_HUB, DISCARD_HUB_DATA, CLEANUP_STALE, CONFIRM, MAKEFLAGS, GNUMAKEFLAGS, MAKEFILES, MAKEOVERRIDES, HUB_CLUSTER_NAME, K3DM_ALLOW_GUI_SECURITY_AGENT, BASH_ENV, ENV) cannot change a Slack-started teardown or the ArgoCD ACG upgrade bring-up; other variables pass through. A non-empty DRY_RUN in the webhook's own environment makes up, down, resume and the ACG upgrade refuse to start (pinned by tests)."
  - id: M4
    text: "The Slack-allowed teardown providers are one named constant, pinned by a test; every provider outside it is refused with text that points to the operator's laptop console."
  - id: M5
    text: "cluster-up for Hostinger is refused from Slack (Events and API, with the console command in the text); cluster-up with any extra word is refused; the ArgoCD ACG upgrade and cluster-resume can only bring up aws, gcp, az (the upgrade only aws); cluster-up for aws, gcp, az, trust-only, and cluster-refresh hostinger still run."
  - id: M6
    text: "Every Slack-originated cluster-down, cluster-up, cluster-resume, kill and argocd-upgrade attempt on Events and on the API that reaches the command handling (not a request the rate limiter refused, not a top-level message that is not a known command) writes exactly one audit line when the outcome is known: denied with a reason for every refusal, allowed only when a job was queued or a signal sent; a role refusal, an unallowlisted sender's known command (including /resume) and each Worker refusal write one denied line. Each line carries the Slack account, channel, source id, path, decision, reason, provider (fixed vocabulary) and presence-only provenance booleans."
  - id: M7
    text: "The audit directory and file are owner-only and narrowed when they pre-exist; a destination that is not a regular file is refused without blocking; a failure to narrow or to write never blocks a refusal or an allowed command."
  - id: M8
    text: "A Worker refusal still replies at once and is also reported, best effort, to POST /api/v1/slack-refusal, which writes one denied line and nothing else; the typed text is never sent; an older webhook answers 404 and nothing runs."
  - id: M9
    text: "Slack and the API cannot start a preview: cluster-up and cluster-down with any dry-run word are refused with the console text (also with a trust-only flag), the API refuses any dry_run other than false with HTTP 400, the Worker refuses by itself and never sends dry_run, and no dry_run parameter or DRY_RUN tag remains in _run_cluster or the Events code."
  - id: M10
    text: "action=down with trust_vault_ca is refused with HTTP 400 and one denied line; the policy name, the audit line and the execution use the same resolved action. cluster_refusal('up', 'hostinger', True) is refused."
  - id: M11
    text: "A wrongly typed job_id, response_url, channel_id, thread_ts, chart_version or slack_user_id on the cluster, cluster-resume and argocd-upgrade API routes gets one audited 400 before any job directory exists."
  - id: M12
    text: "A detached kill leaves a marker only when the signal was sent; a failed signal leaves no marker and a retry sends again; a repeat after success sends nothing and is audited as already-requested, not as a second allowed signal; a vanished process answers 'already gone'."
  - id: M13
    text: "The Worker and Python split command text on ASCII whitespace only and refuse the whole text if it holds any other whitespace, control or format character; the shared table lists every such case and the exact rows where the Worker differs."
  - id: M14
    text: "The refusal route takes exactly the five Worker fields (checked on the keys the client sent) with shape-checked Slack ids, writes one line from the validated fields only, has its own rate bucket, and /argocd-upgrade refusals made by the Worker are reported."
  - id: M15
    text: "dry_run present with any value other than false is an audited 400 before anything starts, on /api/v1/cluster (kill included), /api/v1/cluster-resume and /api/v1/argocd-upgrade."
  - id: M16
    text: "Events cluster-resume accepts exactly one of aws, gcp, az through the same token parser as up and down; a Hostinger or hub word, a dry-run word, a second token or a non-ASCII space or control character refuses it, audited."
  - id: M17
    text: "DRY_RUN and K3DM_DEPLOY_DRY_RUN, set to anything but empty or 0, stop up, down, resume and the ACG upgrade before anything is spawned; empty and 0 do not."
  - id: M18
    text: "A failed kill signal (running or detached job) leaves no kill_requested marker, so a retry, also after a webhook restart, signals again; a job that exits during the signal is recorded killed; a marker that cannot be written is logged and the kill is still sent and audited allowed."
  - id: M19
    text: "A text field that cannot be encoded as UTF-8 gets one audited 400 before any job directory exists; Events refuse a lifecycle command with a non-ASCII space or control character at either end; the refusal route refuses a client-supplied _source_command key."
must_not:
  - id: N1
    text: "A Slack message must not start a lifecycle job (a job directory with an action file, a lifecycle worker thread or a child process) for cluster-down with a Hostinger or hub target, including with other tokens. The existing reply anchor and dispatch thread are allowed."
    red_on_pre_fix: "`test_events_top_level_slash_cluster_down_hostinger_is_refused`, `test_events_thread_replies_for_cluster_down_hostinger_are_refused`, `test_handler_cluster_down_hostinger_is_refused`, `test_events_slash_down_alias_under_a_job_is_refused`, `test_events_cluster_down_mixed_tokens_with_a_console_word_are_refused` fail on pre-fix code (hostinger is in _PROVIDER_TOKENS and the branch queues it)."
  - id: N2
    text: "POST /api/v1/cluster must not accept action=down for a provider outside the exact set, nor action=up for Hostinger, with or without trust_vault_ca, nor a lower-cased, trimmed or split spelling."
    red_on_pre_fix: "`test_api_cluster_down_outside_the_set_returns_400_without_a_job`, `test_api_cluster_down_hostinger_by_trust_action_is_refused`, `test_api_cluster_up_hostinger_is_refused`, `test_api_cluster_up_takes_exact_providers_only` fail (pre-fix the provider check is skipped under trust_vault_ca)."
  - id: N3
    text: "_run_cluster and _run_cluster_resume must not spawn anything for down outside the set, for up on Hostinger, for resume outside the set or for an unknown action, and must not run analysis or push metrics for it."
    red_on_pre_fix: "`test_run_cluster_never_spawns_for_non_acg_down_or_unknown_action`, `test_run_cluster_resume_refuses_everything_but_one_acg_provider_first` fail (pre-fix _run_cluster spawns Hostinger and any action but up is down; _run_cluster_resume spawns any provider). Runs only under the spawner guard."
  - id: N4
    text: "A Slack-started down or ArgoCD ACG upgrade must not take its provider, hub deletion or make behaviour from the webhook environment, and gcp or az must not tear down the default provider."
    red_on_pre_fix: "`test_run_cluster_down_pins_each_acg_provider`, `test_run_cluster_down_scrubs_inherited_environment`, `test_run_cluster_down_ignores_trust_vault_ca`, `test_run_upgrade_acg_pins_the_provider_and_scrubs_the_environment`, `test_every_make_up_or_down_argv_in_the_webhook_names_its_provider` fail (pre-fix argv is [make, down, KEEP_LOCAL=1] or [make, up] and the environment is copied whole)."
  - id: N5
    text: "The Worker must not relay /cluster-down for Hostinger or the hub, nor /cluster-up for Hostinger, and must not relay a lifecycle command with an unknown extra word."
    red_on_pre_fix: "`the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts`, `an unrecognized cluster name never silently retargets the command` fail (pre-fix ALL_PROVIDERS includes hostinger)."
  - id: N6
    text: "A refused attempt must not write an allowed audit line, and an attempt must not write two lines."
    red_on_pre_fix: "`test_audit_lines_for_the_api_route`, `test_audit_exactly_one_line_per_attempt`, `test_audit_line_for_queued_cluster_down`, `test_api_cluster_audit_never_writes_allowed_for_a_refused_request`, `test_audit_lines_for_refused_events_resume_and_kill` fail (pre-fix the API writes the allow line before any check and the Events path writes no line)."
  - id: N7
    text: "An audit line must not contain message text, command arguments, raw provider, action, actor or source-command values, the values of bot_id, app_id or client_msg_id, or a token."
    red_on_pre_fix: "`test_audit_lines_never_contain_text_or_raw_values` fails (pre-fix the line carries the raw provider, actor and source command)."
  - id: N8
    text: "No dry-run word, API dry_run value other than false, or Worker request may start a job or a preview, and a non-empty DRY_RUN in the webhook environment must not let up, down, resume or the ACG upgrade start."
    red_on_pre_fix: "`test_events_every_dry_word_is_refused_with_the_console_text_and_nothing_starts`, `test_api_dry_run_is_refused_unless_it_is_false_and_nothing_starts`, `test_an_inherited_dry_run_variable_stops_up_and_down_before_anything_is_spawned`, `test_an_inherited_dry_run_variable_stops_resume_and_the_acg_upgrade`, and the Worker tests `no Worker request ever carries dry_run, and every dry word is refused with the console text`, fail on pre-fix code (pre-fix a dry word queues the job with dry_run and the API honours dry_run)."
  - id: N9
    text: "The audit write must not block on a non-regular destination, must not raise into the caller, and the report route must not accept any body outside the fixed vocabularies or write more than one line."
    red_on_pre_fix: "`test_audit_destination_that_is_not_a_regular_file_is_refused_without_blocking`, `test_audit_write_failure_never_blocks_a_refusal_or_an_allowed_command`, `test_slack_refusal_route_rejects_anything_outside_the_vocabulary_without_a_line` fail (the report route and the audit_open check do not exist pre-fix)."
  - id: N10
    text: "A kill must not leave a kill marker when the signal failed, must not answer 202 without having sent a signal on a first or retried request, and a repeat must not be audited as allowed."
    red_on_pre_fix: "`test_detached_kill_leaves_a_marker_only_when_the_signal_was_sent`, `test_detached_kill_of_a_process_that_is_already_gone_says_so_and_leaves_no_marker`, `test_detached_kill_audit_reasons_for_a_failed_retry_and_a_repeat` fail on pre-fix code and on rev 4 (the helper is rev 4's order and pre-fix has no marker logic)."
  - id: N11
    text: "A request with a wrongly typed text field must not raise inside the handler, leave a job directory or go unaudited; the refusal route must not write a line for an unattributed, extra-field or mis-shaped report, and a burst of reports must not rate-limit the next API call."
    red_on_pre_fix: "`test_wrongly_typed_fields_get_one_audited_400_before_any_job_directory_exists`, `test_slack_refusal_route_wants_exactly_the_worker_fields_and_writes_no_line_otherwise`, `test_a_burst_of_refusal_reports_does_not_rate_limit_the_next_api_call` fail on pre-fix code (the route does not exist) and on rev 4."
  - id: N12
    text: "The API must not start or signal anything for a dry_run other than false, on kill, resume or upgrade; Events cluster-resume must not queue with a second token, a dry-run word or a Hostinger or hub word; an inherited K3DM_DEPLOY_DRY_RUN must not let a job start."
    red_on_pre_fix: "`test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade`, `test_events_cluster_resume_takes_exactly_one_provider_and_audits_every_refusal`, `test_either_inherited_preview_variable_stops_every_job_that_runs_make_up_or_down` fail on pre-fix code and on rev 5."
  - id: N13
    text: "A failed kill signal must not leave a kill marker; a job that exits during the signal must not be recorded failed; a marker write error must not escape or lose the audit line."
    red_on_pre_fix: "`test_a_failed_kill_signal_leaves_no_marker_and_a_retry_sends_again_even_after_a_restart`, `test_a_failed_signal_does_not_remove_a_marker_that_an_earlier_kill_wrote`, `test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill`, `test_a_running_jobs_marker_that_cannot_be_written_does_not_stop_the_kill` fail on rev 5; the exits-during-the-signal test passes on rev 5 and on the fix and is the guard against writing the marker after the signal (mutant M5-83)."
  - id: N14
    text: "A text field that cannot be encoded must not leave a job directory or go unaudited; a trailing or leading non-ASCII space must not let a lifecycle command through; a client-supplied _source_command must not reach a refusal line."
    red_on_pre_fix: "`test_text_fields_that_cannot_be_encoded_get_one_audited_400_before_any_job_directory_exists`, `test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end`, `test_slack_refusal_route_refuses_a_client_supplied_source_command_key_before_the_server_adds_its_own` fail on rev 5."
mutants:
  - rule: "every mutant listed under Mutants was applied to the prototype tree and the tests named under it went red; the list of red tests per mutant is what was run, not a completeness claim"
evidence:
  - id: E1
    proves: "Rule H, the pinned provider, the environment scrub, the dry-run rules and the audit lines, offline, under the spawner guard: the tests named under Tests, red on pre-fix (and on rev 5 where stated), green on the fix; every mutant red on its named tests."
    kind: offline
    intent: "You asked that Hostinger and the hub are never torn down from Slack, that Hostinger is never brought up from Slack, and that every Slack lifecycle attempt is recorded with which Slack account sent it. This proves, without touching any real system, that every Slack route to those commands refuses them and tells you the laptop console command, that gcp and az now tear down the provider you named, that the ArgoCD ACG upgrade can only bring up aws, and that exactly one audit line is written per attempt."
  - id: E2
    proves: "Child 1 live, after the promote and, for the Worker, after the merge to main: the operator (or Claude with the operator present) sends cluster-down gcp (a sandbox that is already torn down, or one the operator is content to lose) and shows the job log naming the pinned provider and the matching audit line (path, Slack account, provider, decision); sends cluster-down gcp dry-run and sees the preview refusal; then sends cluster-down hostinger and cluster-up hostinger as thread replies AND as slash commands, and sees the console refusals, no lifecycle job and denied audit lines for each (the slash lines arrive through the Worker's report). "
    kind: live
    intent: "Confirms on the real hub and real Slack that a teardown names the provider you typed, that a dry-run word is refused, that Hostinger is refused both ways, and that the audit file records which Slack account asked, without tearing anything down."
  - id: E3
    proves: "Child 1 live: the operator reads the owner-only audit file on the hub host (mode, then the lines from E2); Claude is shown the lines."
    kind: live
    intent: "Shows you, after one real sandbox teardown and refusals on both paths, which Slack account asked each time and that only your account can read the file."
interface:
  - "Events: POST /slack/events handled by _Handler.do_POST, then _run_thread_command_guarded(job_id, command, role, channel_id, user_id=, audit_ctx=), then _handle_thread_command(job_id, command, role, channel_id, user_id=) (signature unchanged)"
  - "API: POST /api/v1/cluster (kill included), /api/v1/cluster-resume, /api/v1/argocd-upgrade take dry_run only as false; refusal is HTTP 400 {error}"
  - "API: POST /api/v1/slack-refusal body exactly {command, reason, provider, channel_id, slack_user_id}; 200 {ok: true} or 400"
  - "Worker: POST /slack/commands (/cluster-down, /cluster-up, /cluster-resume, /argocd-upgrade)"
  - "scripts/lib/webhook/console_only.py: SLACK_TEARDOWN_PROVIDERS, command_args, resume_provider, classify_down, classify_up, refusal_text, cluster_refusal, api_cluster_refusal, down_argv, scrub_env, worker_refusal_valid"
  - "scripts/lib/webhook/audit_vocab.py: provider_label, request_action_label, source_command_label, slack_id_label, source_id_label, actor_label, action_label, provenance_from_event"
  - "scripts/lib/webhook/policy.py: _audit_remote_action(..., slack_user_id=, channel_id=, source_id=, decision=, provider=, provenance=)"
  - "lifecycle._run_cluster(job_id, action, provider, trust_vault_ca); lifecycle._run_cluster_resume(job_id, provider); bin/k3dm-webhook _signal_job(job_dir, pid)"
```

## Child 1 Contract readers

Found by grep at `6be73197`; each says what changes. A reader found after dispatch is a spec defect.

- `_handle_thread_command` (`bin/k3dm-webhook`): signature UNCHANGED. Callers: `_run_thread_command_guarded`; tests `test_webhook_thread_dispatch.py`, `test_webhook_make_lock_release.py`, `test_webhook_thread_actor.py`, `test_webhook_stale_cleanup.py`, `test_webhook_cluster_status_thread.py`; monkeypatched in `test_webhook_thread_broadcast.py` (exact kwargs `{"user_id": ...}` asserted; unchanged).
- `_run_thread_command_guarded`: gains `audit_ctx=None`; the three call sites in `do_POST` pass it; the only other caller is `test_webhook_stale_cleanup.py`.
- `_AUDIT_CTX`, `_audit_slack_attempt` (new, `bin/k3dm-webhook`): written by `_run_thread_command_guarded`, read by `_audit_slack_attempt`; no other reader.
- `_DRY_RUN_TOKENS`, `_PROVIDER_TOKENS`, `_parse_cluster_args`: DELETED (only the Events cluster branches and one bats test read them; the bats test is rewritten, see Files). `console_only.DRY_RUN_TOKENS` stays, as the refusal vocabulary, pinned by `test_trust_tokens_match_the_webhook_and_the_webhook_keeps_no_preview_parser`. `_has_trust_vault_ca_flag` stays (read by `webhook_make_targets.py`).
- `_run_cluster` callers: `bin/k3dm-webhook` Events cluster-down and cluster-up branches and the API cluster handler; tests `webhook_lifecycle.py`, `webhook_make_targets.py`, `test_webhook_thread_dispatch.py`, `webhook.bats` (stubs the spawner), `test_make_job_output.py` (text only). The `dry_run` keyword is gone; the API handler passes `trust_vault_ca=True` as a keyword only when true, so existing `args=(job_id, action, provider)` assertions are unchanged. `test_webhook_thread_dispatch.py` passed `dry_run=True` once to keep a unit test away from state recording; it now calls `_run_cluster` without it.
- `_run_cluster_resume` callers: Events cluster-resume branch and the API resume handler (both already validate; the new first-statement refusal is the second layer).
- `_run_upgrade` (`lifecycle.py`) callers: `_run_upgrade_thread_job` in `bin/k3dm-webhook` (from Events `argocd-upgrade` and the API route); stage `acg` now pins and scrubs.
- `_audit_remote_action`: writers `bin/k3dm-webhook` (role refusal, Events lifecycle lines, the API wrapper, the generic allow line, the report route), `scripts/lib/webhook/policy.py` (changes), imported in `bin/k3dm-webhook`. Readers of `remote-operator.jsonl`: none (grep over `bin/`, `scripts/`, `docs/howto`, `docs/architecture`, `Makefile` finds only the writer in `policy.py`). Tests that read the file: `webhook_policy.py`, `test_slack_dispatch_policy.py`, `test_webhook_cluster_status_thread.py`, `conftest.py`; tests that monkeypatch the function: `test_webhook_analyze_routing.py`, `test_webhook_thread_dispatch.py`, `webhook_make_targets.py`, `test_role_capabilities.py`, `test_webhook_thread_actor.py`, `test_cloud_bridge.py`, `test_webhook_notify_route.py`.
- `_ACTION_POLICY`, `_action_policy` (`policy.py`): new entry for `/api/v1/slack-refusal` (reader); the cluster branch now maps the trust flag to `cluster-trust-vault-ca` only for `action=trust-vault-ca` or `action=up`. Readers: `effective_policy`, `dispatch_route_policy`, `test_role_capabilities.py`, `webhook_policy.py`.
- `_POST_ROUTES` (`bin/k3dm-webhook`): new `/api/v1/slack-refusal` row. Readers: the route table in `docs/architecture/webhook-server.md` (regenerated by `docs-regen.py`), `webhook_policy.py` route-policy tests, `test_slack_dispatch_policy.py`.
- `_RESPONSE_AUDITED` (new): read by `do_POST` only.
- `/api/v1/cluster` writers that post `action=down` or `up`: the Worker (changes), the cloud bridge `scripts/lib/webhook/cloud_actions.py` (`sandbox-up`, `sandbox-down`, provider aws; unchanged, pinned by `test_cloud_actions_down_is_aws_only`), direct bearer holders (operator `curl`; refused for Hostinger too, see Open questions). Nobody posts `dry_run` any more: the new Worker never sends it, and the pre-fix Worker never did.
- Policy: `CLOUD_RUNNER_LIFECYCLE` unchanged.
- `console_only.WORKER_COMMANDS` gains `/argocd-upgrade` (read by `worker_refusal_valid` only), and `WORKER_FIELDS` is new.
- `_signal_job` (new, `bin/k3dm-webhook`): callers are the Events kill branch, the API kill branch and `_request_detached_kill`; it replaces three separate marker-and-signal sequences. `kill_requested` readers are listed under Facts (`commands.py:61`, the watcher, `_clear_stale_jobs`, `_request_detached_kill`); none reads it earlier than before, only the writer's order and the removal on failure changed.
- `console_only.resume_provider` (new): read by the Events `cluster-resume` branch and `test_webhook_console_only.py` only. `_inherited_preview_text` (`lifecycle.py`): read by `_run_cluster`, `_run_cluster_resume` and `_run_upgrade` stage `acg`; the two variable names are read by the scripts listed under Facts.
- `_utf8_text`, `_client_keys` (new, `bin/k3dm-webhook`): read by `do_POST` only. The Events text: `ev_raw` is passed on only for `cluster-down`, `cluster-up`, `cluster-resume` and their slash aliases; `_handle_thread_command` still strips for routing and role checks, and `console_only.command_args` reads the unstripped text.
- `_request_detached_kill` (`bin/k3dm-webhook`): callers are the Events `kill` branch and the API kill branch; its return shape gains the optional key `already_requested`; tests `test_webhook_detached.py` and the existing audit test substitute it (the rev 5 tests call the real helper).
- Worker: `ALLOWED_COMMANDS`, `ALL_PROVIDERS` (still used by `/cluster-refresh` and `/cluster-status`), `resolveProviderStrict` (now called with the class's provider); tests `relay.test.mjs` (R1 to R6 below), `lifecycle-table.json` (new, read by `relay.test.mjs` and `test_webhook_console_only.py`).
- Docs and doc tests: `docs/howto/slack-slash-commands.md`, `docs/howto/makefile.md`, `docs/howto/webhook-operations.md`, `docs/architecture/cloudflare-slack-relay.md`, `docs/architecture/webhook-server.md`; bats `slack_slash_commands.bats` (doc-example test and test 7).
- Deploy: the Worker deploys on push to `main` only; webhook-side changes are live after `make hub-deploy REF=<commit-ish>` (operator). The live Slack manifest usage hints (`/cluster-up` and `/cluster-down`) are edited by hand by the operator; the repo's doc is the reference (open question 8).

## Files

One full repo path per row; existing tests that change are named.

| Path | Kind | Role |
|---|---|---|
| `bin/k3dm-webhook` | changed | Events and API audit, refusal route, type checks, detached kill, dry-run removal, exact providers |
| `docs/architecture/cloudflare-slack-relay.md` | changed | docs |
| `docs/architecture/webhook-server.md` | changed | docs |
| `docs/howto/makefile.md` | changed | docs |
| `docs/howto/slack-slash-commands.md` | changed | docs |
| `docs/howto/webhook-operations.md` | changed | docs |
| `scripts/lib/webhook/audit_vocab.py` | new | audit labels (new) |
| `scripts/lib/webhook/console_only.py` | new | Slack lifecycle policy module (new) |
| `scripts/lib/webhook/lifecycle.py` | changed | first-statement refusals, pinned and scrubbed spawns, DRY_RUN refusal, dry_run removal |
| `scripts/lib/webhook/policy.py` | changed | audit writer, policy name, new route entry |
| `scripts/tests/bin/test_webhook_console_only.py` | new | tests |
| `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py` | new | tests |
| `scripts/tests/bin/test_webhook_thread_dispatch.py` | changed | tests |
| `scripts/tests/bin/webhook_lifecycle.py` | changed | tests |
| `scripts/tests/bin/webhook_policy.py` | changed | tests |
| `scripts/tests/lib/webhook.bats` | changed | tests |
| `scripts/tests/plugins/slack_slash_commands.bats` | changed | tests |
| `workers/slack-relay/index.js` | changed | Worker classification, ASCII token rule, refusal reports, no dry_run |
| `workers/slack-relay/test/lifecycle-table.json` | new | shared table (new) |
| `workers/slack-relay/test/relay.test.mjs` | changed | tests |


Existing tests that change, and why:

- `scripts/tests/bin/webhook_lifecycle.py`: the down argv now names its provider (`["make","down","KEEP_LOCAL=1","CLUSTER_PROVIDER=k3s-aws"]`) and the failure text shows that argv (both encoded the bug); three legacy tests that passed `dry_run=True` only to avoid side effects now call `_run_cluster` plainly; the `SlackClusterPolicyTests` class is added, with the dry-run tests replaced by the inherited-`DRY_RUN` refusal test.
- `scripts/tests/lib/webhook.bats`: the test "Slack cluster parser accepts tokens in any order and dry-run isolates execution" exercised the removed parser and the `dry_run` keyword; it becomes "Slack cluster commands have no preview mode and an inherited DRY_RUN stops the job".
- `scripts/tests/bin/test_webhook_thread_dispatch.py`: one call drops `dry_run=True`. Spec defect found at land: that call then ran the real `_record_acg_state` (`kubectl apply`). The test now replaces it and asserts that it is called only when the sandbox start succeeded. See `docs/bugs/2026-12-13-dispatch-land-tests-can-reach-a-real-cluster.md`.
- `scripts/tests/bin/webhook_policy.py::test_audit_is_written_exactly_once_per_request` (two assertions, Y1, Y2): they asserted that `{"action": "other"}` and a body with no dynamic policy write an allowed line for a request the handler then refuses with 400. They now assert the line is `denied` (the encoded bug, Astra B2 and Fable B2).
- `workers/slack-relay/test/relay.test.mjs` (R1 to R6): `/cluster-down hostigner` now gets the fixed unavailable text; `/cluster-up awz` gets the usage text; the explicit-cluster test uses `/cluster-up aws` where it used `hostinger`; a refusal now makes exactly one fetch (the report) where it used to make none; the long-help test expects the new `/cluster-up` usage wording.
- `scripts/tests/plugins/slack_slash_commands.bats`: T1 changes the doc-example assertions to three clusters plus the console commands and pins the new usage hints (docs changed). Test 8 of that file (the one the rev 4 text called test 7; the number moved when a test was added) is untouched and expected red until commit.
- `webhook_make_targets.py::test_trust_vault_ca_target_is_admin_only_and_dispatchable` runs `make -n trust-vault-ca`; under the stub `make` (exit 97) it errors identically on the base. It needs the real `make` and is not a regression; run it only where the operator allows.
- No other pytest suite needed a change (the webhook pytest set is green, see Proof run).

## Child 1 Rules

- Write the tests first and show them red on pre-fix code, then implement. Both steps only under the spawner guard. Never `export DRY_RUN` while running them.
- A test that can reach an unstubbed spawner is a spec defect; stop and report; do not run it. The new lifecycle tests are a separate `TestCase` with its own `setUp` because the existing `WebhookLifecycleTests` tests call `lifecycle.os.posix_spawn` directly.
- Run every test under `env -i` with a scratch HOME and a PATH that starts with a folder of stub commands (`make`, `ssh`, `kubectl`, `k3d`, `helm`, `cloudflared`, `security`, `osascript`, `pkill`) that log and exit 97. Never print or dump an environment and never assert on an environment dict: compare sorted key names. If a credential value appears in output, stop, do not repeat it and tell the operator the file.
- `set -euo pipefail` on any new bash; LF only; no inline comments in shell blocks; Python modules pure (no network, no Keychain, no `os` or `subprocess` in `console_only.py` and `audit_vocab.py`).
- Never run `make down`, `make -n down`, `bin/cluster-down` or anything that reaches a live system, in a test or by hand.
- Fixtures first assert their target (fake `JOB_DIR`, `policy.AUDIT_DIR` under `tmp_path`, recorder identity).
- bats under bash 5 and `/bin/bash` 3.2; `make lint-python` before landing Python. The Mac runs warm: one heavy test command at a time, each with `nice -n 15`.
- No realistic credential strings, no live hostnames, IPs or Slack ids; the only non-ASCII character in this spec is the em dash (test files build such characters with `chr()`).
- The allowed teardown set lives in one constant; widening or narrowing it is a deliberate, reviewed change (Approval 4).

## Child 1 What NOT to do

- Do not rely on `bot_id`, `app_id`, `client_msg_id` or any message field for a decision; they appear only in the audit as presence booleans.
- Do not add Hostinger or hub teardown behind an Approve card, a flag or a role: refusal only.
- Do not add a parameter to `_handle_thread_command`; use the thread-local.
- Do not change `_parse_cluster_args`, the role map, the Worker Events filter, `Makefile`, `bin/cluster-down` or `scripts/lib/providers/k3s-hostinger.sh`.
- Do not change `cluster-refresh`, `cluster-status`, reader targets or the behaviour of an allowed `cluster-resume`.
- Do not retype existing emoji lines; the dead Hostinger reply branches in the Worker `/cluster-up` and `/cluster-down` ternaries stay untouched (Open questions).
- Do not relay the refused command text to the report route, and do not add any other effect to it.
- Do not edit the git-diff guard test of `slack_slash_commands.bats`.
- Do not post to Slack, run the Worker, read the Keychain, deploy, commit to `main`, or dispatch before intent approval.

## Child 1 Definition of Done

All tests named under Tests written and red on pre-fix code where this spec says so, then green; the existing tests named under Files green; each mutant proven applied and red on the tests named under it; `make test-pytest`, `node --test workers/slack-relay/test/`, the bats files under bash 5 and `/bin/bash` 3.2 (the guard test red only while the work is uncommitted), and `make lint-python` green; `python3 scripts/docs-regen.py --check` clean; an independent verifier writes tests from the Acceptance block only (under the guard); memory-bank updated; Claude verifies the SHA with `git log` and CI. Live evidence E2 and E3 run by the operator or Claude, never Gemini, recorded in the parent doc with the commit.

## Proof run (scratch copy, 2026-12-13)

All runs: `env -i`, scratch HOME, PATH starting with a folder of stub commands (`make`, `ssh`, `kubectl`, `k3d`, `helm`, `cloudflared`, `security`, `osascript`, `pkill`) that log and exit 97, `nice -n 15`, one command at a time, in a local clone of `6be73197` with its push remote blanked. Nothing ran `make`, a cluster script, ssh, Slack or the network from the new tests; the stub log shows only the module-import `security` calls every webhook test file makes and the stubs the older suites call by design.

### 1. The doc's own blocks reproduce the prototype

```text
new files 5 edits 102
docs-regen rc 0
diff -r vs prototype: ''
mutant Old blocks matching exactly once: 81
```

### 2. New tests: red on rev 5, green on the fix

The test files were copied onto rev 5 (the rev 5 production code) and onto the unmodified base ("pre-fix"), and run there. By test name (a parametrised test is one name, red if any case is red).

| Tree | Python new files (pytest) | `SlackClusterPolicyTests` (unittest) | Worker (`node --test`) |
|---|---|---|---|
| pre-fix | 75 red of 91 that import (the console_only file does not import) | 7 red of 12 | 10 red of 69 |
| rev 5 | 14 red of 111 | 0 red of 12 | 0 red of 69 (no Worker file changed) |
| rev 6 fix | 0 red of 111 | 0 red of 12 | 0 red of 69 |

The tests added by rev 6, one row each:

| Test | On rev 5 | On pre-fix |
|---|---|---|
| `test_resume_provider_wants_exactly_one_sandbox_provider_and_names_a_console_word_for_the_audit` | red | not collected |
| `test_detached_kill_leaves_a_marker_only_when_the_signal_was_sent` | green (positive control or guard) | red |
| `test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade` | red | red |
| `test_api_dry_run_false_or_absent_is_the_positive_control_on_kill_resume_and_upgrade` | green (positive control or guard) | red |
| `test_events_cluster_resume_takes_exactly_one_provider_and_audits_every_refusal` | red | red |
| `test_events_cluster_resume_with_one_provider_still_queues_as_the_positive_control` | green (positive control or guard) | red |
| `test_either_inherited_preview_variable_stops_every_job_that_runs_make_up_or_down` | red | red |
| `test_an_inherited_preview_variable_set_to_zero_or_empty_is_not_a_preview` | red | green |
| `test_the_inherited_preview_guard_refuses_whatever_the_scripts_would_treat_as_a_preview` | red | red |
| `test_a_failed_kill_signal_leaves_no_marker_and_a_retry_sends_again_even_after_a_restart` | red | red |
| `test_a_failed_signal_does_not_remove_a_marker_that_an_earlier_kill_wrote` | red | red |
| `test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed` | green (positive control or guard) | green |
| `test_a_running_jobs_marker_that_cannot_be_written_does_not_stop_the_kill` | red | red |
| `test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill` | red | red |
| `test_text_fields_that_cannot_be_encoded_get_one_audited_400_before_any_job_directory_exists` | red | red |
| `test_a_job_id_or_chart_version_that_cannot_be_encoded_is_the_same_audited_400` | red | red |
| `test_text_fields_with_ordinary_non_ascii_letters_are_still_accepted_as_the_positive_control` | green (positive control or guard) | green |
| `test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end` | red | red |
| `test_events_still_queue_a_lifecycle_command_with_ascii_space_at_either_end` | green (positive control or guard) | green |
| `test_events_leave_the_text_of_every_other_command_stripped_as_before` | green (positive control or guard) | green |
| `test_slack_refusal_route_refuses_a_client_supplied_source_command_key_before_the_server_adds_its_own` | red | red |

Green on rev 5 by design: the positive controls, `test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed` (it passes on rev 5 and on the fix, and is red on mutants M5-82 and M5-83, so it stops the obvious wrong fix of writing the marker after the signal), `test_events_leave_the_text_of_every_other_command_stripped_as_before` and the renamed `test_detached_kill_leaves_a_marker_only_when_the_signal_was_sent`.

### 3. Mutants

81 mutants (table under Mutants), each applied to a copy of the prototype with its Old text matching exactly once, each named test run alone: every one went red. The 16 added by rev 6 are M5-76 to M5-91, one or more per ruling; M5-49 and M5-57 of rev 5 are dropped (the shared dry_run check moved; the helper now writes the marker first on every path, so M5-57's order cannot be told apart on the detached path); M5-14, M5-53 and M5-55 were re-based on the new code. The document's own mutant blocks were also checked: each Old block matches exactly once in the tree the edits produce.

### 4. Existing suites on the prototype

```text
webhook_lifecycle Ran 34 tests in 34.374s OK 
webhook_policy Ran 31 tests in 0.112s OK 
webhook_status Ran 13 tests in 0.013s OK 
webhook_request_hardening Ran 6 tests in 0.000s OK 
webhook_make_targets Ran 47 tests in 0.022s FAILED (errors=1)
pytest scripts/tests/bin/test_webhook_console_only.py + test_webhook_slack_lifecycle_policy.py: 420 passed
pytest scripts/tests/bin/test_webhook_*.py (all): 995 passed
node --test workers/slack-relay/test: 69 pass, 0 fail
ruff check scripts bin workers: All checks passed!
python3 scripts/docs-regen.py --check: clean
```

`webhook_make_targets.py::test_trust_vault_ca_target_is_admin_only_and_dispatchable` runs `make -n trust-vault-ca`; under the exit-97 stub `make` it errors identically on the unmodified base, so it is stub-induced, not a regression. The whole `scripts/tests/bin` directory was not re-run for rev 6 (rev 5's full-directory comparison, base against fix, showed the same 22 stub-induced failures on both).

### 5. bats, bash 5

`slack_slash_commands.bats` and `scripts/tests/lib/webhook.bats` (82 tests):

```text
bash 5.3: 1..82, 81 ok, not ok: not ok 8 the hostinger-status API stays while protected webhook files remain unchanged
```

The git-diff guard (test 8) is red only while the edits are uncommitted. The same tree committed in a scratch repository (no push), `slack_slash_commands.bats`, showed it green:

```text
1..12
ok 1 slack commands doc lists the cluster-status slash commands
ok 2 slack commands doc manifest matches the relay command set
ok 3 cluster-up and cluster-down manifest hints name only the three sandbox clusters
ok 4 cluster-refresh manifest documents its required provider argument
ok 5 slack commands doc gives a concrete example for each command
ok 6 slack commands doc fix mode names the real FIX_CONTEXT override
ok 7 slack relay allowlist includes cluster-status without hostinger-status
ok 8 the hostinger-status API stays while protected webhook files remain unchanged
ok 9 relay architecture allowlist omits hostinger-status and API route stays documented
ok 10 slack relay assigns remote-operator roles to cluster commands
ok 11 slack relay forwards remote-operator metadata headers
ok 12 slack relay parses cluster-diagnose payloads
```

No bats file changed in rev 6, so bash 3.2 was not re-run (rev 5 ran it).

### 6. The twelve Astra probes, before (rev 5) and after (rev 6)

Rebuilt from the review text as a pytest file over the same rig as the policy tests (fake threads, simulated signals, spawner guard); the "before" column is the rev 5 tree, the "after" column the fix.

| Probe | Before | After |
|---|---|---|
| 01 control (API down hostinger) | `{"status": 400, "jobs": 0, "audit": [["denied", "console-only"]]}` | `{"status": 400, "jobs": 0, "audit": [["denied", "console-only"]]}` |
| 02 events cluster-resume aws dry-run | `{"queued": 1, "jobs": 1, "audit": [["allowed", ""]]}` | `{"queued": 0, "jobs": 0, "audit": [["denied", "usage"]]}` |
| 03 API cluster-resume dry_run true | `{"status": 202, "jobs": 1, "audit": [["allowed", ""]]}` | `{"status": 400, "jobs": 0, "audit": [["denied", "invalid-request"]]}` |
| 04 API argocd-upgrade dry_run true | `{"status": 202, "started": 1, "audit": [["allowed", ""]]}` | `{"status": 400, "started": 0, "audit": [["denied", "invalid-request"]]}` |
| 05 API kill dry_run true | `{"status": 200, "signals": 1, "audit": [["allowed", ""]]}` | `{"status": 400, "signals": 0, "audit": [["denied", "invalid-request"]]}` |
| 06 refusal report plus _source_command | `{"status": 200, "audit": [["denied", "console-only"]]}` | `{"status": 400, "audit": []}` |
| 07 lone surrogate in response_url | `{"outcome": "UnicodeEncodeError", "jobs": 1, "audit": []}` | `{"outcome": 400, "jobs": 0, "audit": [["denied", "invalid-request"]]}` |
| 08 top-level /down hub (documented limit) | `{"started": 0, "audit": []}` | `{"started": 0, "audit": []}` |
| 09 rate-limited cluster request (documented limit) | `{"status": 429, "jobs": 0, "audit": []}` | `{"status": 429, "jobs": 0, "audit": []}` |
| 10 cluster-down aws plus U+0085 | `{"queued": 1, "audit": [["allowed", ""]]}` | `{"queued": 0, "audit": [["denied", "not-from-slack"]]}` |
| 11 marker write fails after the signal | `{"results": ["PermissionError", "PermissionError"], "signals": 2, "audit": []}` | `{"results": [202, 202], "signals": 2, "audit": [["allowed", ""], ["allowed", ""]]}` |
| 12 failed kill, restart, retry | `{"first": 500, "marker_after_failure": true, "retry": [202, true], "signals": 1, "audit": [["denied", "signal-failed"], ["denied", "already-requested"]]}` | `{"first": 500, "marker_after_failure": false, "retry": [202, false], "signals": 2, "audit": [["denied", "signal-failed"], ["allowed", ""]]}` |

Probes 08 and 09 are the two documented limits (ruling 9): nothing changes by design.

### 7. Fuzz (Fable's harness, adapted to rev 6; run on the tree the doc's blocks build)

Events 6005 cases, problems none; API 9000 cases (resume and upgrade now carry `dry_run` and lone-surrogate fields), problems none; refusal route 6000, problems none; Worker against Python end to end 12000, problems none. Flood: {'200': 60, '429': 140}, next API call 202. Control: with mutants M5-76 and M5-78 applied the same harness reports `DRY-ACCEPTED`, `DRY-QUEUED`, `PREVIEW-RAN` and `RESUME-EXTRA-TOKENS`. Worker against Python differences are all of the kind "the Worker accepts a spelling and the webhook refuses it": `/cluster-resume azure` and `/cluster-resume` with a leading non-breaking space relay `az` or `aws` while Events refuse; both land on a sandbox provider.

### 8. Production lines

```text
Production lines (bin/k3dm-webhook, scripts/lib/webhook, workers index.js; tests and docs excluded):
  rev 5: 423 net (tracked +286 -86, new files 223)
  rev 6: 450 net (tracked +321 -101, new files 230): +27 over rev 5, at the aim of 450.
  Per file against rev 5: bin/k3dm-webhook +34/-15 (_signal_job 16, shared dry_run check 3, _utf8_text 2, Events raw text 3, resume 3, refusal keys 2), lifecycle.py +1 net, console_only.py +7 (resume_provider).
Largest droppable pieces if the cap were lower:
  _signal_job helper and its marker logic, 17 lines (replaces three duplicated sequences; dropping it brings the duplication back)
  resume_provider and its audit label for console words, 4 lines
  the second dry_run error message (could reuse the type message), 2 lines
```

### 9. Not proven

- Nothing was run against Slack, Cloudflare, the hub or any cluster; E2 and E3 are live items for the operator.
- The Worker was run only in node's `vm` harness; no Worker file changed in rev 6, and the rev 5 mixed-version replay was not re-run (the rev 6 webhook is only stricter).
- The detached-kill race (a process exiting during the signal) is tested with a fake signal function and a status write inside it, not with a real process.
- Bash 3.2 bats was not re-run (no bats file changed); the full `scripts/tests/bin` directory was not re-run.
- A lowercase shape-valid free word in the `action` label still passes (documented limit).


## Child 1 Operator questions (answered 2026-12-13)

1. **Remove the preview from Slack.** Today `cluster-up aws dry-run` and `cluster-down aws dry-run` work from Slack, and the HTTP API takes `"dry_run": true`. This revision removes both: a dry-run word is refused with the console command, and the API refuses any `dry_run` that is not `false` (on cluster, kill, resume and the ACG upgrade). The reason: `make up` goes on to `make observability` and `make platform-ops` after the bring-up script's dry run, so a preview of `up` changes the cluster for real; and a webhook environment that carries `DRY_RUN` is refused rather than scrubbed. Recommend: yes, remove it. **Answer (operator, 2026-12-13, "approved" to the recommendation): yes, remove it.**
2. **Refusal records that can be lost.** A refusal the Worker makes is recorded only if its report reaches the webhook; if the webhook is down, the refusal is answered and not recorded. More than 60 reports in a window are also dropped, and a bearer-token holder can name any account in a report (no signing). New in rev 6, stated plainly: a request the rate limiter refuses has no audit line, and a top-level `/down hub` message is not a known command, so nothing runs and nothing is recorded. Recommend: accept; no `console.log` fallback. **Answer (operator, 2026-12-13, "approved" to the recommendation): accept.**
3. **Audit file without rotation or off-host copy, for now.** The file is local to the hub host, has no reader in the repo, no rotation, and is writable by the webhook's own user and by anything that runs as that user, including agents. Recommend: accept; rotation and an off-host copy belong to the zero-trust track. **Answer (operator, 2026-12-13, "approved" to the recommendation): accept; rotation and an off-host copy go to the zero-trust track.**
4. **Account-level identity.** On Events the line names the Slack account that posted; on the API it is the account the bearer-token holder put in the body. Is "which Slack account" enough for "identify who issues command"? Recommend: yes. **Answer (operator, 2026-12-13, "approved" to the recommendation): yes.**
5. **The API refuses Hostinger for every caller.** `cluster-up hostinger` and `cluster-down hostinger` or `hub` are refused over the API for everyone, including an operator `curl` with the bearer token. Recommend: keep; the console is the operator's path. **Answer (operator, 2026-12-13, "approved" to the recommendation): keep.**

## Child 1 Notes (decided here; not operator questions)

- Trust-only `cluster-up --trust-vault-ca` without a provider stays allowed (it does not touch Hostinger); `cluster-up aws --trust-vault-ca` is refused as usage; trust-only plus a dry word is refused.
- `{"action":"down","provider":"aws","trust_vault_ca":true}` was a teardown, not the trust command; it is refused with HTTP 400.
- A kill whose signal raises is reported as "Kill not sent" (Events) or HTTP 503 (API); a repeat kill after success is 202 and audited `denied` `already-requested`.
- The live Slack manifest usage hints for `/cluster-up` and `/cluster-down` still name `hostinger`; the operator edits them by hand at the E2 live check.
- The dead Hostinger branches in the Worker's reply ternaries stay (their lines hold emoji); remove later.
- `_run_cluster` for `up` and `_run_cluster_resume` pass the inherited environment (the provider is pinned on the command line); scrubbing `up` would drop variables bring-up needs. Left as is.
- Not in this child, to be filed by the coordinator: event text `/` alone raises `IndexError` in `do_POST` (pre-existing), and a trust-only API body with a non-string provider could raise after the allow line (now covered for the listed text fields by the type check, not for `provider`).
- Unknown-provider `up` still defaults to aws inside `_run_cluster` (pinned by an existing test).
- `make` and `bash` are resolved through the webhook's own PATH and shell start-up files; the launch environment is a trusted boundary (zero-trust track).
- Two rev 5 mutants are noted: M5-65 (the Worker regex without control characters) is equivalent in behaviour, because an unsplit token is still refused as an unknown cluster, so it is not listed; the guard against it is the rule, not a test.
- Rev 6 look for the same pattern as rulings 1 and 2 (a rule on up and down but not on resume, upgrade or kill), checked in `bin/k3dm-webhook`, `lifecycle.py` and `console_only.py`: `dry_run` (fixed, shared check); the provider and token parser (fixed for Events resume; the API resume already takes exact values); the inherited preview guard (up, down, resume and the ACG upgrade all go through `_inherited_preview_text`; the `/k3dm` make targets do not start up or down); the type and UTF-8 check (all three audited routes share it); the kill marker (one helper); the original-text rule (only the three lifecycle commands; it was not applied to Events `argocd-upgrade`, whose tokens `str.split` on any Unicode space, because ruling 7 forbids changing other commands: a trailing non-ASCII space is stripped and the upgrade proceeds, and it cannot reach Hostinger or run `make down`). Not changed and not a lifecycle route: `cleanup-stale-sandbox` writes `channel_id` and `thread_ts` to files without the UTF-8 check and the make target `e2e-sandbox-provision` has its own preview path; both are listed here for the coordinator.
- `DRY_RUN=0` and `K3DM_DEPLOY_DRY_RUN=0` are now allowed through the guard (rev 5 refused any non-empty value); the scripts treat only `1` as a preview, and the hub's own snapshot code sets both to `0`.
- The Worker and the webhook still differ, safely, on two resume spellings found by the fuzz: `/cluster-resume azure` and `/cluster-resume` with a leading non-breaking space relay `az` or `aws`, which the Events handler refuses; both land on a sandbox provider and the API takes only the exact provider the Worker sends.
- Mutants of rev 6: M5-57 (marker before the signal on the detached path) is dropped because the helper now writes the marker first on every path and the detached test cannot tell the orders apart; M5-49 is replaced by M5-76 and M5-77 (the shared check moved).

## Live check, 2026-12-13 (hub on `3c01b48d`, operator in Slack, Claude read-only on the hub)

E2 and E3 passed for the webhook half. Refused, no job started, one `denied` audit line each: `cluster-up hostiger` (typo, `usage`),
`cluster-up hostinger` and `cluster-down hostinger` in a thread, `/cluster-up hostinger` and `/cluster-down hostinger` (the old Worker still posts its
"Tearing down" text first, then the webhook's refusal), `cluster-up gcp dry-run` and `cluster-down gcp dry-run`. Then `cluster-down gcp` (operator:
"yes" to losing that sandbox) ran as `make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-gcp`, with one `allowed` line naming gcp, and stopped at
"GCP_PROJECT is not set": no sandbox is configured there. The hub's agents, nodes, applications and public sites were identical before and after.
The audit folder is now `0700` and the file `0600` (it was `0755` and `0644` before the update).
