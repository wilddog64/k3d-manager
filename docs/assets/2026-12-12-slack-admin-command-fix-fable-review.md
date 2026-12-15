# Blind review: Slack admin-command fix spec, rev 1 (Fable)

Reviewed at `932bffe1` on `k3d-manager-v1.50.0`. Read-only; nothing posted, run against a live system, or committed. Two local experiments with made-up inputs only (GNU Make 3.81 variable precedence; command-parsing differentials), in `/private/tmp/claude-501/s/637390814052/scratchpad/slack-admin-review/`.

## Verdicts

| Child | Verdict | Why |
|---|---|---|
| 1 (Rule H, ACG pin, wording) | **NOT READY** | The design is sound, but the test plan can run a real Hostinger teardown during the red-on-pre-fix proof; two red claims are false; the hub refusal text is undecided; the audit work is not assigned to a child. |
| 2 (Approve card, Events path) | **NOT READY** | The gate can be bypassed by a parsing differential and by alias forms the tests never exercise; the store key, role handling and `approved` plumbing are underspecified; three open questions it depends on are unanswered. |
| 3 (slash commands) | **NOT READY** (outline, as stated) | Do not skip it on a docs check; see S9. |
| 4 (agent commands) | Proposal only | The agent path cannot reach Hostinger or hub teardown today, with one caveat; see "Checked and found fine". |

No Slack-reachable path to Hostinger or hub teardown survives child 1 as designed, provided B1–B3 are fixed. The breaks I found are in the tests, the card gate and the audit, not in Rule H itself.

## BLOCKING — child 1

**B1. The red-on-pre-fix and mutant runs can execute a real `make down CLUSTER_PROVIDER=k3s-hostinger`.**
- Test 3 says "stubbed as in `test_webhook_thread_broadcast.py:101`". That fixture uses `_ImmediateThread` (`:40-48`), which runs the thread target synchronously, and it stubs `_handle_thread_command` away (`:110`).
- Tests 3–7 need the real handler. On pre-fix code, or under mutant M-a ("hostinger queued again"), the handler starts `_run_cluster(new, "down", "hostinger")` (`bin/k3dm-webhook:1206-1211`).
- That spawns `["make","down","CLUSTER_PROVIDER=k3s-hostinger"]` through `_posix_spawn_job` (`scripts/lib/webhook/lifecycle.py:380-381,390`).
- Test 10 says to stub `_spawn_job` "as `webhook_lifecycle.py:248`", but `_run_cluster` calls `_posix_spawn_job`, not `_spawn_job`. Existing tests stub both (`scripts/tests/bin/webhook_lifecycle.py:265-266`).
- Test 8 has the same exposure: the API handler starts the thread at `bin/k3dm-webhook:3028-3033`.
- The spec only requires the "stub spawner asserted first" for test 12. The verifier runs these on the operator's machine, which has the ssh key.
- Fix:
  - Mandate one autouse fixture in `test_webhook_console_only.py` (and the child 2 and audit files) that replaces `wh._run_cluster`, `wh._posix_spawn_job`, `lifecycle._posix_spawn_job`, `lifecycle._spawn_job` and `wh._spawn_capture_text` with recorders, and asserts they are installed before any call.
  - Handler tests use the non-starting `Thread` from `dispatch_env` (`test_webhook_thread_dispatch.py:60-66`), never `_ImmediateThread` with the real handler.
  - Lifecycle tests (10, 12) stub both spawner names.
  - Add to Rules: "a test that reaches an unstubbed spawner is a spec defect; stop."

**B2. N1's red-on-pre-fix claim is false for tests 5 and 7.**
- `down` is in neither `_THREAD_COMMANDS` nor `_STANDALONE_CMDS` (`bin/k3dm-webhook:807-819`). `down hostinger` is ignored at top level and returns silently at `:913` in a thread, so test 5 is green pre-fix.
- The alias path that does run today is `/down hostinger` as a thread reply under a known job: a leading `/` skips the `:913` check and reaches `:1189`. Confirmed by experiment.
- Test 7 (`cluster-down hub`, `k3d`): pre-fix `_parse_cluster_args` returns `None` and the handler posts "Name the cluster" (`:1191-1193`). No job starts, so it is red only if it asserts the refusal text, which the spec does not say.
- Fix:
  - Test 5 becomes `/down hostinger` under a known job, plus `/cluster-down hostinger` top-level.
  - Say whether bare `down hostinger` should now get a refusal (that needs the check above `:913`) or stay ignored.
  - Tests 7 and 20 state the exact asserted text.
  - Correct N1's `red_on_pre_fix` to tests 3, 4, 5 (new form) and 6; move 7 to "red on text only".

**B3. The hub refusal text is an open question inside a child meant for dispatch.**
- `CONSOLE_COMMANDS["hub"]` is "<see Open question 1>". The refusal for `k3d`, `k3s-oci`, `""` and `None` is unspecified (test 1 says "text or None as expected").
- Facts for the operator's decision: `make down CLUSTER_PROVIDER=k3d` deletes only the hub (`bin/cluster-down:66-68` forces `_keep_hub=0`; the provider case falls to "skipping remote teardown"). `make down DELETE_HUB=1` also tears down the default ACG provider (`Makefile:293-303`).
- `teardown_refusal` fails closed on empty, but the table row "no provider → usage text" needs the opposite. State the order: empty → usage; console-only word → console refusal; anything else → a generic "not available from Slack".
- The Worker row contradicts itself: "everything else returns the console refusal" versus "unknown values keep their current text". Test 20 expects `k3s-hostinger` to get the console text. Define the exact set.

**B4. The audit requirement is not buildable as written and is not assigned to children.**
- Tests 45–58, M8, M9 and N9 are outside the Acceptance YAML ("append when finalised") and carry no child number. A child 1 worker cannot tell whether tests 48, 49, 56, 57 and 58 and the `_audit_remote_action` extension are theirs.
- `_handle_thread_command(job_id, command, role, channel_id, user_id)` (`bin/k3dm-webhook:909`) receives neither `event_id` nor the event, so `source_id` and `provenance` cannot be written there. A thread reply under a known job has no anchor `event_id` file either. The signature change and its callers (`:2783-2826`, `:1354`) are not in Interface or Contract readers.
- API Rule H refusal: the generic "allowed" audit line is written before the handler runs (`bin/k3dm-webhook:~2868-2876`). A refused hostinger down would log `allowed: true` and then `denied`, breaking "exactly one line". Fix: do the Rule H check before the allow-audit.
- The "second click → `already-decided`" row is unobservable. The Worker returns before any `put` for an already-decided id (`workers/slack-relay/index.js:296-298`), and for unlisted users or missing re-auth (`:283-291`). Those wrong-user clicks leave no record anywhere. Fix: one Worker `console.log` JSON line (user id, card id, reason) per refused `a` click, and redefine `already-decided` as "same KV item seen by a later drain".
- Tests must monkeypatch `policy.AUDIT_DIR`. It is imported by name (`scripts/lib/webhook/policy.py:9`) and has no environment override (`config.py:33`). Patching `config.AUDIT_DIR` would let test 56 chmod the real audit directory.
- The `provider` field on refusal lines must come from a fixed vocabulary, not the message token, or N9 is violated.

## BLOCKING — child 2

**B5. The spec does not require the gate to parse commands exactly as the handler does.**
- The handler takes the command word with `strip().lstrip("/").lower().split()[0]` (`:911`), `k3dm` with `shlex.split` (`:962-978`), and cleanup with `_parts[1].lower()` (`:1216-1217`).
- Experiment: `k3dm "sync-apps"` and `k3dm fix-delete-pod APP=x NS=y "confirm"` give a different target or confirm flag under a naive `.split()` than under the handler's `shlex`. A gate that treats an unknown target as RUN would let these run uncarded.
- Fix: `needs_card` and the handler share one parse function. Unknown or unparseable input fails closed to "no card, nothing runs". Add a differential test over quoting, case, leading `/`, NBSP and a quoted `confirm`.

**B6. Alias and slash-prefixed forms are untested.**
- `/down aws`, `/up hostinger` and `/resume aws` as thread replies reach `:1189`, `:1230` and `:1164` (aliases in `policy.py:92-98`).
- Tests 25 and 31–33 list none of them, so mutant M-j would not catch a gate that misses aliases.
- Add them to tests 25 and 32, plus `/cluster-up hostinger` top-level.

**B7. `request_id` and `admit` are unspecified.**
- `cloud_approval.admit` returns the existing record when `request_id` is already pending (`cloud_approval.py:125-127`) and hard-codes `c1-` (`:137`).
- If the worker keys on the thread's `job_id`, a second, different command in the same thread would be answered with the first command's card.
- Fix: `request_id` is a fresh random id (or the `event_id`) per message; add a test "two different commands in one thread → two cards with different text".

**B8. "Pass `approved` through" at the Events call sites contradicts Mechanism step 1.**
- Contract readers says `:2787`, `:2804`, `:2822` and the guarded wrapper pass `approved` through; step 1 says only the drain passes `approved=True`.
- Fix: `_run_thread_command_guarded` gets no `approved` parameter; the drain calls the handler through its own wrapper. Add a test that an event body field such as `"approved": true` has no effect.

**B9. Gate order versus role and validation.**
- `k3dm` skips the role check at `:918`; its per-target check is at `:989`, after where the gate sits. A reader's `k3dm sync-apps` would get a card, and the drain runs the stored command as `"admin"`, so an Approve escalates the requester. Fix: the gate runs after the target role check and the card shows the requester's role. Test: reader sends `k3dm sync-apps` → role refusal, no card.
- Placing the gate before the command ladder cards invalid commands, such as a missing provider or an already-running job. `test_mutating_cluster_thread_command_requires_provider_before_overlap` (`test_webhook_thread_dispatch.py:101-113`) then fails unless changed, yet the spec says it "keeps its meaning". Fix: validate first, card only valid commands, re-validate at execute.

**B10. Open questions 2, 9 and 10 are prerequisites.** These are the card lifetime against the in-channel re-auth, the webhook's drain URL and Keychain item (a deploy step with no named owner or check), and whether the clicker must be the requester. Without question 9 every CARD command answers "approval is not configured", which disables all Slack admin commands. Resolve them before dispatch, and add a `webhook-doctor` presence check to the Files table.

## SHOULD

- **S1. Make the token rule a real allowlist.** The scan refuses five known words, so `cluster-down aws <anything-else>` runs aws. Safer: after removing dry-run tokens, exactly one token remains and it is in the ACG set. Put it in `console_only.py` as a pure function.
- **S2. Pin `trust_vault_ca` combined with down.** Pre-fix, `{"action":"down","provider":"hostinger","trust_vault_ca":true}` runs the Hostinger teardown and is audited as `cluster-trust-vault-ca` (`policy.py:192-194`, `lifecycle.py:376-383`). `{"action":"down","trust_vault_ca":true}` with no provider skips the provider check (`bin/k3dm-webhook:2998-3000`) and runs aws. The new check must ignore the flag; add both cases to test 8.
- **S3. Extend the env scrub.** Experiment on GNU Make 3.81: the pinned `CLUSTER_PROVIDER` on the command line beats both the environment and `MAKEFLAGS`, but `DELETE_HUB=1` via `MAKEFLAGS`, or an `override` via `MAKEFILES`, survives the proposed scrub. Add `MAKEFLAGS`, `GNUMAKEFLAGS`, `MAKEFILES`, `MAKEOVERRIDES` and `HUB_CLUSTER_NAME`. Likelihood is low because the webhook is a LaunchAgent (`Makefile:751-758`).
- **S4. Refuse before the `try` in `_run_cluster`.** Raising inside it runs `_analyze_failure`, `write_failure_note` and `_push_metrics("down","hostinger","failed")` (`lifecycle.py:372-373,443-453`), which is an AI call and a false deployment metric for a command that never ran. Return early with a distinct status.
- **S5. Lock the store and save before execute.** The gate threads and the drain thread both load, modify and save `admin-approvals.json` with no lock. A lost update can resurrect a popped record; with a failed KV delete that is a replay. Require one process lock and the bridge's order: `decide`, `save`, then act (`bin/k3dm-cloud-bridge:747-749`). A failed save means no execute.
- **S6. Card rendering.**
  - `cloud_approval._safe` truncates to 120 characters (`cloud_approval.py:156-158`), which would hide the tail of a 300-character command and break M5.
  - The Approve confirm dialog text is cut at 300 (`scripts/lib/hermes/approvals.py:70-71`).
  - Require an untruncated renderer that escapes `&`, `<`, `>` and backticks.
  - Refuse CARD-class text containing anything outside printable ASCII (bidi and zero-width characters).
  - Add a test that the card's canonical form, re-parsed by the handler, yields the same job.
- **S7. Polling cost is unproven.** A 10-second poll for 600 seconds is 60 KV `list` calls per card, up to about 600 an hour at the card cap, on the namespace shared with Hermes and the cloud bridge (which uses 30 seconds, `cloud_approval.py:21`). I believe the Cloudflare free tier caps list operations per day, but could not check offline. Owed under "prove external behaviour"; otherwise use 30 seconds.
- **S8. Forged messages can lock the operator out.** Three forged CARD commands fill `MAX_PENDING` for 10 minutes, and ten an hour exhaust the cap, so the operator's own Slack commands get "too many requests". Add this to Residual risk; consider letting an admin's Deny free a slot at once, and auditing each refused admission.
- **S9. Do not skip child 3 on a docs check.** Slack is widely reported to have an undocumented `chat.command` method that lets a user token invoke slash commands; I could not verify it offline. Until child 3 lands, `/cluster-up hostinger`, `/argocd-upgrade … infra confirm` and `/k3dm fix-delete-pod … confirm` run with no card (`workers/slack-relay/index.js:436-451,596-611`).
- **S10. Intents overclaim.**
  - E2 says "an app posting as you cannot run admin commands". After child 2, `kill`, `cluster-refresh`, agent commands at admin role, and every slash command still run uncarded.
  - E1 says "every Slack route"; it should say "every Slack route to teardown".
  - M2 says gcp and az "still work". Today they run the default provider; after the pin they run the real GCP and Azure destroy for the first time. `bin/cluster-down:171-189` supports both, which answers open question 5 from code, but it is unproven live. Reword, or keep them refused until a live dry-run.
- **S11. Mutant lists are not exact.**
  - M-c, M-d and M-e mutate the shared `cloud_approval.decide`, so `test_cloud_approval.py` also goes red.
  - M-j also reddens the control in test 38, plus tests 42, 45 and 55.
  - M-a also reddens test 48.
  - M-g also reddens the changed assertion at `webhook_lifecycle.py:305`.
  - Either list them or give `admin_approval` its own `decide`.
- **S12. A late click on an expired card is silent.** The Worker says "approved, runs within 15 seconds", the webhook drops it, and no notice or audit line follows because the record is gone. Keep a one-hour tombstone so the drain can post "expired; nothing ran" and write a `denied`/`expired-click` line.

## NIT

- Line drift: `_handle_thread_command` is at `:909`, not `:908`; the API provider check is at `:2998-3000`.
- The spec header says "draft, not dispatched" and "Intent approved: pending", while the brief says children 1 and 2 are dispatched. The audit approval is not yet added to **Approval:**.
- Test 23 pins the Worker's Events filter, but the Worker also drops `thread_broadcast` (`index.js:391`) while the webhook accepts it (`bin/k3dm-webhook:116-123`). Harmless, worth one line in the spec.
- The `cluster-up` notice for `--trust-vault-ca` defaults the provider to hostinger (`:1240`); say what test 19 expects for it.
- The spec says fix mode makes `make fix-*` write-capable for the agent, but the agent prompt says those targets fail (`scripts/lib/webhook/agent.py:972-973`). Reconcile before child 4.

## Checked and found fine

- **`k3dm` passthrough.** 33 targets (14 reader, 13 operator, 6 admin, matching the spec). No target or argument key can carry a teardown variable (`make_targets.py:24-58,79-104`). I read every non-reader recipe: none calls `down`, `destroy_cluster` or `bin/cluster-down`. `e2e-sandbox-provision` runs `make up CLUSTER_PROVIDER=k3s-aws` explicitly (`scripts/plugins/e2e.sh:175`). This answers open question 6.
- **Cloud requests.** `sandbox-down` is fixed to aws (`cloud_actions.py:23-24`), and the `cloud-runner` capability is `cluster-down@aws` only (`policy.py:35,168-169`).
- **`cluster-resume`.** aws, gcp and az only, on Events (`:1167`) and in the Worker.
- **`cleanup-stale-sandbox`.** The argv is exactly as the spec says (`:568-569`).
- **Failed `cluster-up`.** `_run_cleanup` only kills autossh and deletes the `ubuntu-k3s` context (`lifecycle.py:155-163`); no teardown.
- **The ACG pin.** `bin/cluster-down` reads `CLUSTER_PROVIDER` from the environment, and `k3d` there deletes the hub (`:43,66-68`). So an inherited `CLUSTER_PROVIDER=k3d` today turns `cluster-down aws` into a hub deletion, subject to the snapshot guard. The pinned argv closes this.
- **Approve card forgery.** Clicks are accepted only with a valid Slack signature, an allowlisted user and a consumed re-auth (`index.js:267-295`). The button carries only id and nonce. KV has one writer.
- **Other drains ignore `a` ids.** The Hermes default and dispatch patterns are `r` and `d` (`hermes/approvals.py:16-17,26-44`), and the bridge filters and deletes by `CLOUD_ACTION_ID_RE` (`bin/k3dm-cloud-bridge:745-751`). I did not open `bin/k3dm-hermes` or `bin/k3dm-dispatch-recover`.
- **Agent path (`claude`).** The fix-mode make rule is a regex that `make down … fix-list` would pass (`bin/k3dm-ask-bash:80-83`). The OS sandbox still blocks it: default deny, HOME unreadable (no ssh keys), network only to the localhost kube API (`:429-456`). This holds only while `K3DM_ASK_OS_SANDBOX` is not `0` on the hub; child 4 should pin that.

## Not checked

- The codex and gemini agent sandboxes.
- `bin/cleanup-stale-sandbox` internals.
- Whether the Hostinger `deploy_cluster` is safe to re-run (open question 4).
- Slack documentation and Cloudflare quotas (no network).
- The live launchd environment (open question 5, second half).
- `memory-bank/` and other reviewers' output, per the blind rule.
- The spec's cited line numbers in files I did not open: `bin/k3dm-hermes`, `bin/k3dm-dispatch-recover`, `test_webhook_detached.py`, the bats files and the docs.
