# Slack slash-only spec rev 1: blind reviews by Neon and Helium (2026-12-19)

Same brief, neither saw the other. All findings folded into rev 2. Local links removed.

| | Neon (medium) | Helium (medium) |
|---|---|---|
| Time | 240 s | 66 s |
| New input / output tokens | 154,731 / 27,557 | 136,595 / 11,909 |
| Findings | 7 (2 blocking) | 5 (0 blocking) |
| Found by both | 5 | 5 |
| Only here | space before the slash could slip through; test 1 wrong for short forms; provenance check lost; list copied instead of read | none |

## Neon

**Verdict:** READY WITH FIXES

1. **blocker** — [2026-12-19-slack-admin-commands-only-as-slash-commands.md] vs. [k3dm-webhook] and [k3dm-webhook]
   - **Problem:** For `cluster-down`, `down`, `cluster-up`, `up`, `cluster-resume`, and `resume`, `do_POST` (`bin/k3dm-webhook:2865-2866`) passes unstripped `ev_raw` as `command` to `_run_thread_command_guarded`. In a job thread, `" /down aws"` or `"\u00a0/down aws"` arrives with leading whitespace before `/`. The spec says *"No leading `/` and `cmd` not in `_THREAD_COMMANDS`: false"* without specifying `.strip()`. If implemented as `not command.startswith("/")`, `" /down aws"` returns `False` from `_refuse_typed_admin_command`, enters `_handle_thread_command`, passes `:914` (`command.strip().startswith("/")` is `True`), and executes `cluster-down aws` as admin.
   - **Fix:** Specify `not command.strip().startswith("/")` verbatim (matching `bin/k3dm-webhook:914`), and add `" /down aws"` and `"\u00a0/down aws"` (in `thread` mode) to Test 2 (`test_shape_of_the_message_does_not_matter`).

2. **blocker** — [2026-12-19-slack-admin-commands-only-as-slash-commands.md] vs. [k3dm-webhook], [k3dm-webhook], [k3dm-webhook]
   - **Problem:** Test 1 asserts that every `admin` row of `_THREAD_COMMAND_MIN_ROLE`, with and without `/`, across `top-level`, `thread`, and `orphan` modes produces one reply and one `slash-only` audit line (except short forms without `/`). However, `up`, `down`, and `resume` are not in `_STANDALONE_CMDS` (`bin/k3dm-webhook:803-808`). In `top-level` and `orphan` modes (`:2878`, `:2895`), `/up`, `/down`, and `/resume` never create an anchor and never call `_run_thread_command_guarded`, so they produce zero replies and zero audit lines (also documented at [slack-slash-commands.md]). Test 1 will fail on those 6 cases.
   - **Fix:** Update Test 1's expectation so that `(cmd in _STANDALONE_CMDS)` in all three modes (with and without `/`) and `(cmd not in _STANDALONE_CMDS)` with `/` in `thread` mode expect one reply and one `slash-only` audit line, while `(cmd not in _STANDALONE_CMDS)` without `/` in any mode and with `/` in `top`/`orphan` modes expect silence, no anchor, no audit line, and nothing started.

3. **should** — [2026-12-19-slack-admin-commands-only-as-slash-commands.md] vs. [k3dm-webhook], [k3dm-webhook], [k3dm-webhook]
   - **Problem:** `_notify_job` reads `channel_id` from `JOB_DIR / job_id / "channel_id"` (`:1469-1470`), and `_find_job_by_thread_ts` (`:752-755`) can match a job directory that has no `channel_id` file. Previously `_handle_thread_command:916-917` persisted `channel_id` before calling `_notify_job`. Because `_refuse_typed_admin_command` returns before `_handle_thread_command`, the refusal reply will not deliver via `bot_thread` on a job thread whose directory lacks `channel_id`.
   - **Fix:** In Change 1, have `_refuse_typed_admin_command` write `channel_id` to `JOB_DIR / job_id / "channel_id"` when `channel_id` is non-empty and `(JOB_DIR / job_id).is_dir()` before calling `_notify_job`.

4. **should** — [2026-12-19-slack-admin-commands-only-as-slash-commands.md] vs. [test_webhook_slack_lifecycle_policy.py], [test_webhook_slack_lifecycle_policy.py], [test_webhook_slack_lifecycle_policy.py], [test_webhook_slack_lifecycle_policy.py]
   - **Problem:** Four gaps in the existing-test migration plan:
     - `test_audit_line_for_queued_cluster_down` (`:654-672`) is the only test asserting the populated `provenance` dict (`:670`) and `source_id` from `/slack/events`. Switching it to `_handle` drops both checks unless the added `_events` refusal check explicitly asserts `source_id` and `provenance` on the `slash-only` line.
     - `test_audit_lines_never_contain_text_or_raw_values` (`:850`) asserts `line["action"] in ("cluster", "cluster-down", "cluster-up", "cluster-kill", "other", "thread-other")`. Keeping `_events` with `extra={...}` (needed so raw `PROV_A`/`PROV_B`/`PROV_M` non-leakage is still tested) writes `action == "thread-cluster-down"`, which fails `:850`.
     - `test_audit_context_is_cleared_after_each_command` (`:981-989`, omitted from the spec) passes `"cluster-down"` to `_run_thread_command_guarded` after monkeypatching `_handle_thread_command`; with the gate in place, the monkeypatch becomes dead code and the test only passes accidentally via `_refuse_typed_admin_command`.
     - In `test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end` (`:1491-1503`), leading `0xFEFF`/`0x200B` are silently ignored by `_events` (`lines == []`), not refused with a reply.
   - **Fix:** Specify in "Existing tests that change": (a) assert `source_id` and `provenance` on the `_events` refusal line in `test_audit_line_for_queued_cluster_down`; (b) add `"thread-cluster-down"` to `:850` while keeping the `_events` call in `test_audit_lines_never_contain_text_or_raw_values`; (c) switch `:985,987` in `test_audit_context_is_cleared_after_each_command` to a non-admin command (e.g. `"cluster-status"`) so the monkeypatched `_handle_thread_command` executes; (d) keep the `lines == []` branch for leading `0xFEFF`/`0x200B` in the `_events` check of `:1491-1503`.

5. **should** — [2026-12-19-slack-admin-commands-only-as-slash-commands.md] and [2026-12-19-slack-admin-commands-only-as-slash-commands.md]
   - **Problem:** `SO-N2` (*"an admin command added later is not covered"*) is only tested against `S-c` (a fixed list missing `argocd-upgrade`). Parametrising Test 1 over the current `_THREAD_COMMAND_MIN_ROLE` would still pass if the gate hardcoded a complete copy of all 9 current admin command names instead of reading `_THREAD_COMMAND_MIN_ROLE`.
   - **Fix:** Add a case in Test 1 that monkeypatches a synthetic `"future-admin-cmd": "admin"` entry into `_THREAD_COMMAND_MIN_ROLE` and asserts `_events` (e.g. `"/future-admin-cmd"` in `thread` mode) refuses it with `slash-only` without calling `_handle_thread_command`.

6. **nit** — [2026-12-19-slack-admin-commands-only-as-slash-commands.md] vs. [k3dm-webhook]
   - **Problem:** Copying `:912` verbatim (`command.strip().lstrip("/").lower().split()[0] if command.strip() else ""`) raises `IndexError` on `"/"` or `"/// "` if `_refuse_typed_admin_command` or `_run_thread_command_guarded` is called directly.
   - **Fix:** Compute `parts = command.strip().lstrip("/").lower().split(); cmd = parts[0] if parts else ""`.

7. **nit** — [2026-12-19-slack-admin-commands-only-as-slash-commands.md] vs. [slack-slash-commands.md]
   - **Problem:** Change 3 only mentions updating the thread-reply section of `docs/howto/slack-slash-commands.md`, leaving `:81` claiming Slack Events messages refuse `cluster-down hostinger`/`hub` and `cluster-up hostinger` *"with the console command"* and `:83` omitting `slash-only` from the documented `denied` audit reasons.
   - **Fix:** Include `docs/howto/slack-slash-commands.md:81-83` in Change 3 so the Events refusal behavior and `slash-only` audit reason stay accurate.

---

**Files changed:** None (read-only blind review; working tree clean).

## Helium

**Verdict:** READY WITH FIXES

1. **should** — `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py:833,850`
   - **Problem:** In `test_audit_lines_never_contain_text_or_raw_values`, the spec keeps the `_handle` call and adds an `_events` call for `cluster-down aws {CANARY}`. That `_events` call writes an audit line with `"action": "thread-cluster-down"`, which fails line 850's assertion: `assert line["action"] in ("cluster", "cluster-down", "cluster-up", "cluster-kill", "other", "thread-other")`.
   - **Fix:** In the spec's "Existing tests that change", explicitly add `"thread-cluster-down"` to the allowed tuple at line 850 (or assert the added `_events` line's fields separately).

2. **should** — `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py:981-990`
   - **Problem:** `test_audit_context_is_cleared_after_each_command` is listed under Contract readers (`:985,987`) but missing from "Existing tests that change". It passes `"cluster-down"` to `_run_thread_command_guarded`, so after the gate is added the monkeypatched `_handle_thread_command` on line 983 is never invoked; the test stays green only because the gate itself calls `_audit_slack_attempt`.
   - **Fix:** Add `test_audit_context_is_cleared_after_each_command` to "Existing tests that change" and switch `"cluster-down"` to a non-admin command such as `"cluster-status"`.

3. **should** — `bin/k3dm-webhook:912,2834,2866` (spec Change 1)
   - **Problem:** Copying `command.strip().lstrip("/").lower().split()[0] if command.strip() else ""` into `_refuse_typed_admin_command` preserves an `IndexError` when the message is `"/"`, `"///"`, or `"/ "` (`command.strip()` is truthy while `.lstrip("/").split()` is empty). In `do_POST` (`:2834`/`:2866`) it throws before reaching the gate; inside `_run_thread_command_guarded` it is caught as `handler_IndexError`.
   - **Fix:** Parse defensively in `_refuse_typed_admin_command` (`parts = command.strip().lstrip("/").lower().split(); cmd = parts[0] if parts else ""`) and note the same fix for `:912`, `:2834`, and `:2866` if handled in scope.

4. **nit** — `bin/k3dm-webhook:916-917,1470-1505`
   - **Problem:** `_refuse_typed_admin_command` calls `_notify_job` without writing `channel_id` to `JOB_DIR / job_id / "channel_id"`. New anchors write `channel_id` (`:2885,:2903`), but if an existing job thread lacks a persisted `channel_id`, `_handle_thread_command:916-917` previously wrote it; skipping that causes `_notify_job` (`:1495-1501`) to drop the refusal reply (`route="none"`).
   - **Fix:** Write `channel_id` to `JOB_DIR / job_id / "channel_id"` when non-empty before calling `_notify_job` in `_refuse_typed_admin_command`.

5. **nit** — `docs/howto/slack-slash-commands.md:81-83`
   - **Problem:** The "Console-only clusters and the audit trail" section states that Slack refuses `cluster-down hostinger`, `cluster-down hub`, and `cluster-up hostinger` on Slack Events messages and replies with the console command. After this change, Slack Events messages reply with the slash-only message instead.
   - **Fix:** Expand Change 3 to update lines 81-83 alongside the thread-reply section.

**Answers to brief questions:**
1. No path from `/slack/events` bypasses `_run_thread_command_guarded`; all three spawn sites (`:2873`, `:2890`, `:2908`) go through it, and `workers/slack-relay/index.js:446-468` forwards events verbatim.
2. Gate and handler derive `cmd` from the same expression on the same `command` string and use the same `_THREAD_COMMANDS` check; bare-slash `IndexError` is finding 3.
3. Non-admin commands (`status`, `cluster-status`, `cluster-refresh`, `kill`, `ask`, `ask-docs`, `claude`, `gemini`, `codex`) and plain words without `/` (`down`, `up`, `resume`) are unaffected. Note: all `k3dm` subcommands, including reader/operator ones like `k3dm help`, are blocked from messages because `_THREAD_COMMAND_MIN_ROLE["k3dm"] == "admin"` (consistent with the spec's test updates).
4. Findings 1 and 2 cover the test assertion break and the silently bypassed monkeypatch.
5. Each `must_not` is red on pre-fix code or its named mutant (S-a..S-f). No missing contract readers beyond finding 2.

**Files changed:** none (read-only blind review).
