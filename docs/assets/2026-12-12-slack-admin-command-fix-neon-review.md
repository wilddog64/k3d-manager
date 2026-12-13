# Neon review: Slack admin-command fix, rev 2

**Reviewer:** Neon (gemini-4-neon-medium), blind, read-only. **Date:** 2026-12-12. **Verdict:** child 1 READY WITH FIXES, child 2 NOT READY. File links flattened to text, host name shortened; otherwise as received.

### Verdicts

- **Child 1:** **READY WITH FIXES** (4 BLOCKING, 3 SHOULD, 1 NIT)
- **Child 2:** **NOT READY** (5 BLOCKING, 3 SHOULD, 1 NIT)

---

### Child 1 Findings

#### BLOCKING

1. **Stale `git diff` guard in slack_slash_commands.bats breaks Child 1's bats gate in an uncommitted worktree.**
   - `slack_slash_commands.bats:141-143` asserts `git diff --name-only -- bin/k3dm-webhook scripts/lib/webhook/policy.py ...` is empty. Child 1 modifies both `bin/k3dm-webhook` and `scripts/lib/webhook/policy.py`, and dispatched workers leave changes uncommitted in the working tree. Running the bats gate required by Child 1's Definition of Done will fail here.
   - **Concrete fix:** Explicitly address `slack_slash_commands.bats:132-144` in T58 (remove or narrow the stale `git diff` assertion in the spec, with operator approval per test-weakening rules) so Luna is not blocked on an out-of-spec test failure.

2. **Spawner guard in webhook_lifecycle.py conflicts with 13 existing tests.**
   - Spec line 108 requires `webhook_lifecycle.py`'s `setUp` to replace `os.posix_spawn` (and `lifecycle._posix_spawn_job`, `lifecycle._spawn_job`, `lifecycle._analyze_failure`, `lifecycle._push_metrics`) with recorders that raise `AssertionError("unstubbed spawner reached")`.
   - In `scripts/tests/bin/webhook_lifecycle.py`, `WebhookLifecycleTests._spawn_job` (`:105`) and 12 other existing tests (`:153, :183, :200, :260, :292, :313, :342, :359, :379, :397, :498`) call `lifecycle.os.posix_spawn("/usr/bin/true", ...)` / `"/usr/bin/false"` directly. Replacing `os.posix_spawn` in `WebhookLifecycleTests.setUp` crashes all of them.
   - **Concrete fix:** Place T30–T35 in a separate `unittest.TestCase` subclass in `webhook_lifecycle.py` (with its own `setUp`/`addCleanup` installing the raising recorders and using fake `os.waitpid`/`os.killpg` in T32–T35), leaving `WebhookLifecycleTests.setUp` intact.

3. **API route audit lines omit `slack_user_id` and `channel_id`, leaving M5 unfulfilled on `/api/v1/cluster`.**
   - `workers/slack-relay/index.js:324, 454` sends `slack_user_id` and `channel_id` in the JSON body to `POST /api/v1/cluster`.
   - Spec line 181 specifies body fallback only for `provider`, and line 480 says `:2868 and :2879 (the vocabulary applies; behaviour kept)` without passing `slack_user_id` or `channel_id`. As written, relayed `/cluster-down` API calls will log empty `slack_user_id` and `channel_id`, contradicting M5 ("Every Slack-originated cluster-down attempt (Events including a non-allowlisted sender, and the API route) writes exactly one audit line ... with sender id, channel"), and T44 does not assert them.
   - **Concrete fix:** In `policy._audit_remote_action` (or at `bin/k3dm-webhook:2868`, the new Step 2, and `:2879`), fall back to validated `body.get("slack_user_id")` and `body.get("channel_id")` (matched against strict ID patterns such as `^[A-Z0-9_-]{1,32}$`, else `""` / `"other"`, so raw untrusted text cannot leak into the audit per N7), and assert both fields in T44 and T45.

4. **Rev 2 body contradicts the appended 2026-12-12 operator decision extending Rule H to `cluster-up hostinger`.**
   - Lines 853 and 859 record the operator's decision that `cluster-up hostinger` becomes console-only in Child 1 (`make up CLUSTER_PROVIDER=k3s-hostinger`), whereas Child 1 rev 2's table (line 171, 173, 175) and tests T18, T23, T35, T55 explicitly require `cluster-up hostinger` to stay accepted.
   - **Concrete fix:** Fold `cluster-up hostinger` refusal (Events, API, `_run_cluster`, Worker, docs, and updated T18/T23/T35/T55) into Child 1 rev 3 before dispatch.

#### SHOULD

1. **`audit_vocab.source_command_label` (spec line 162) maps `"direct-api"` to `"other"`.**
   - `bin/k3dm-webhook:373-375, 2858` sets `body["_source_command"] = "direct-api"` when `X-K3DM-Source-Command` is absent. Because `"direct-api"` is not in `ALLOWED_COMMANDS` (`workers/slack-relay/index.js:1`), direct API calls and forged/unknown header values become indistinguishable (`"other"`).
   - **Concrete fix:** Include `"direct-api"` (and `"unknown"` if desired, matching `index.js:322`) in `source_command_label`'s allowed vocabulary.

2. **T29 will not catch mutant M1-c if implemented literally as written.**
   - Spec line 229 says T29 checks that `workers/slack-relay/index.js` contains `new Set(['aws','gcp','az'])`, while M1-c (line 279, 378–380) mutates Python's `console_only.SLACK_TEARDOWN_PROVIDERS` and expects T29 to go red.
   - **Concrete fix:** State explicitly in T29 that it parses the JS set from `workers/slack-relay/index.js` and asserts equality with `console_only.SLACK_TEARDOWN_PROVIDERS`.

3. **Unallowlisted `/down` alias in a thread is not audited.**
   - `bin/k3dm-webhook:2762` checks `_event_command in (_THREAD_COMMANDS | _STANDALONE_CMDS)`. `"down"` is not in either set (`:807-819`), so an unallowlisted user sending `/down hostinger` in a thread gets dropped without an audit line (safe, nothing runs, but inconsistent with T11 for allowlisted users).
   - **Concrete fix:** If desired for completeness, include `"down"` (when slash-prefixed in a thread reply) in the unallowlisted audit condition, or document the exclusion.

#### NIT

- **Stale E2 prerequisite (spec line 455):** E2 still says `bin/cluster-down:170-188` was "not yet read for DRY_RUN", even though lines 66–76 of the same doc already record the proof (independently verified at `scripts/lib/providers/k3s-gcp.sh:247-295` and `scripts/lib/providers/k3s-az.sh:256-310`). Remove the stale parenthetical in rev 3.

---

### Child 2 Findings

#### BLOCKING

1. **Rev 2 body is not reconciled with the appended 2026-12-12 operator decisions (lines 820–860).**
   - Lifetime is still `600` (line 547, U15, U28) instead of operator-decided `300` (5 min, line 830).
   - Classification table (lines 528–540), tests (U3, U5, U6, U13), and E1/E2 still card `cluster-down`, `cluster-up`, `cluster-resume`, and `operator`-level `k3dm` targets instead of only `argocd-upgrade`, `cleanup-stale-sandbox confirm`, and `admin`-level `k3dm` targets (lines 854–855).
   - Open questions 1–7 (lines 739–747) are still marked open.
   - **Concrete fix:** Rewrite Child 2 as rev 3 applying all 7 operator decisions, updating the classification table, tests U3–U45, mutants M2-a–M2-z, and E1/E2 intents.

2. **Polling while tombstones exist (spec line 551) violates Cloudflare's Free-plan KV list quota and contradicts operator decision 7.**
   - Spec line 551 polls every 30 s "when the store has pending entries **or tombstones** to serve", with 1-hour tombstones (line 548). One card's tombstone causes 120 KV `list` calls; 9 cards/day exceeds Cloudflare's Free-plan 1,000 KV `list`/day limit shared across Hermes, cloud-bridge, dispatch-recover, and webhook.
   - Operator decision 7 (line 857) requires polling **only while a card is pending**, which in turn means a late click on an expired card when no other card is pending will not trigger a poll for U22.
   - **Concrete fix:** Poll strictly when `store.pending` is non-empty (matching `cloud_approval.due_for_drain` and operator decision 7), add the no-poll-when-idle test, and scope U22's late-click tombstone handling to a drain triggered while another card is pending (or explicitly document best-effort delivery).

3. **Four existing test suites call `_handle_thread_command` unapproved with CARD-class commands and are missing from Child 2 Files.**
   - test_webhook_stale_cleanup.py and L347-L355: calls `cleanup-stale-sandbox confirm` unapproved and asserts it queues/starts.
   - test_webhook_cluster_status_thread.py: calls `argocd-upgrade 7.9.1 infra confirm` unapproved and asserts `started`.
   - test_webhook_thread_dispatch.py: calls `k3dm e2e-replay RUNNER=m2` (`operator` target) unapproved; fails under rev 2's "not `reader`" rule (passes once narrowed to `admin` targets in rev 3).
   - test_webhook_thread_actor.py: calls `k3dm test-all confirm` unapproved; fails under rev 2 line 535 ("or the text has `confirm`").
   - **Concrete fix:** Add `test_webhook_stale_cleanup.py` and `test_webhook_cluster_status_thread.py` (and `test_webhook_thread_actor.py` if `confirm` remains a CARD trigger) to Child 2 Files with explicit `approved=True` updates where execution is tested.

4. **Global ASCII/backtick/300-char rejection in `parse_command` breaks existing reader and agent commands.**
   - Spec line 544 rejects any character outside printable ASCII (`0x20`–`0x7e`), any backtick, or length > 300.
   - `bin/k3dm-webhook:784` explicitly accepts backtick-wrapped job IDs for `logs`/`status`/`diagnosis`/`kill` (e.g., ``status `deadbeef` ``), and `ask`/`ask-docs`/`claude`/`codex`/`gemini` accept free-text questions over 300 chars with punctuation/backticks.
   - **Concrete fix:** Restrict the strict printable-ASCII / no-backtick / 300-char rejection to CARD-eligible commands (and unknown commands), leaving `ask`, `ask-docs`, `claude`, `codex`, `gemini`, and job-ID commands (`status`, `logs`, `diagnosis`, `kill`) on their existing parsers.

5. **Double or false `allowed` audit lines on approved execution.**
   - Spec line 552 writes an `allowed` audit line "just before the run" in the drain, before calling `_handle_approved_command(record)`.
   - Under rev 2, an approved `cluster-down` would write `allowed` in the drain AND a second `allowed` in the `cluster-down` handler branch (Child 1 line 190), violating U38 and Child 1 N6.
   - Even after rev 3 removes `cluster-down` from CARD, if an approved `k3dm` target hits the running-job overlap check (`bin/k3dm-webhook:992-999`) or fails re-validation at execute, writing `allowed` before `_handle_approved_command` records `allowed` for a command that did not run.
   - **Concrete fix:** Pass `card_id` and `clicker_id` via the `audit_ctx` thread-local into `_handle_approved_command` and write the single terminal `allowed` (or `denied` on overlap/re-validation failure) line after re-validation and overlap checks succeed.

#### SHOULD

1. **Specify card-post failure rollback.** `_notify_job` (`bin/k3dm-webhook:1438`) does not accept `blocks`, so card posting uses `_post_slack_bot(..., blocks=blocks)` (`scripts/lib/webhook/render.py:54-63`). Specify that if `_post_slack_bot` returns `""`, the pending record is removed from the store and saved (not left occupying one of the 3 pending slots) and audited as `denied`.
2. **Re-check current requester role against `_slack_user_role(record.requested_by)` at execute.** Line 545 re-checks only the stored `role` string; checking `_slack_user_role(record.requested_by)` as well catches a requester removed or demoted from `SLACK_ROLE_MAP` across a webhook restart.
3. **Define the exact Worker refused-click reason vocabulary.** Line 550 specifies `{"event":"approval-click-refused","user_id":...,"card_id":...,"reason":<vocabulary>}` for `workers/slack-relay/index.js:268-290`, but does not list the exact string values for `!kv`, `!approverAllowed`, missing `reauth`, failed `reauth` delete, and `already-decided` needed by U43.

#### NIT

- **U31 `cloud_approval.py` file-hash assertion (line 588):** Pinning a literal SHA-256 of `scripts/lib/webhook/cloud_approval.py` in `test_admin_approval.py` couples unrelated future changes in `cloud_approval.py` to an admin-approval test; testing `CLOUD_ACTION_ID_RE` against `a`-prefixed IDs and running `test_cloud_approval.py` is sufficient.

---

### Checked and Found Fine

- **Command surface completeness:** Verified `_THREAD_COMMANDS` and `_STANDALONE_CMDS` (`bin/k3dm-webhook:807-819`), slash-prefixed aliases (`:911-914`), `_POST_ROUTES` (`:2664-2680`), `ALLOWED_COMMANDS` (`workers/slack-relay/index.js:1`), `MAKE_TARGETS` (`scripts/lib/webhook/make_targets.py:24-58`), and `ACTION_ALLOWLIST` / `CLOUD_RUNNER_LIFECYCLE` (`scripts/lib/webhook/cloud_actions.py:18-56`, `scripts/lib/webhook/policy.py:35`). No uncategorized Slack path or hidden teardown route was found.
- **No remaining path to Hostinger `destroy_cluster` or hub deletion (`--delete-hub`, `DELETE_HUB`, `DISCARD_HUB_DATA`, `KEEP_LOCAL=0`):** Verified across Events, `POST /api/v1/cluster` (including `action=trust-vault-ca` which maps to `up`, `:2966-2968`), `lifecycle._run_cluster`, Worker `/cluster-down`, `MAKE_TARGETS`, and `ACTION_ALLOWLIST`.
- **ACG provider pinning & Make/env interaction:** Verified `Makefile:31, 292-318` and `bin/cluster-down:43, 112-189`. Passing `KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-<provider>` on the `make` command line exports `CLUSTER_PROVIDER` to `bin/cluster-down` and satisfies `bin/require-unambiguous-provider`, while `DOWN_ENV_SCRUB` strips `CLUSTER_PROVIDER`, `KEEP_LOCAL`, `DELETE_HUB`, `DISCARD_HUB_DATA`, `CLEANUP_STALE`, `CONFIRM`, `MAKEFLAGS`, `GNUMAKEFLAGS`, `MAKEFILES`, `MAKEOVERRIDES`, and `HUB_CLUSTER_NAME`.
- **DRY_RUN safety on GCP and Azure:** Verified `scripts/lib/providers/k3s-gcp.sh:247-295` and `scripts/lib/providers/k3s-az.sh:256-310` guard all destructive actions with `_dry_guard` / `_dry_run_active`.
- **Approve card cryptographic & single-use properties:** 16-hex nonce, 0600 atomic store save before execution/KV delete, process-wide lock, admin role check on `approved_by`, and execution strictly from the stored record (never click payload) are sound.
- **Existing broadcast/parser compatibility:** Using a thread-local `audit_ctx` in `_run_thread_command_guarded` preserves `_handle_thread_command`'s call signature for `test_webhook_thread_broadcast.py:81`, and keeping `_parse_cluster_args` unchanged preserves `scripts/tests/lib/webhook.bats:449`.

---

### Files Changed

None (read-only review; `git status --short` is clean).
