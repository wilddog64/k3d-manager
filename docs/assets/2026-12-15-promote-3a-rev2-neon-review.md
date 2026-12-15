## Verdict: NOT READY

Child a (`docs/plans/v1.51.0-remote-promote-3a-child-a-evaluate-op.md`) is close to ready (no blocking security defects; a few `SHOULD` / `NIT` items below). Child b (`docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md`) has **5 blocking defects** in state-machine mapping, crash/restart recovery, and test-suite compatibility that will cause wrong behaviour or build failures if dispatched as written.

---

## Findings

### BLOCKING

1. **Cancelled records have `state == "denied"`, not `state == "refused"` (child b section 6 & test 11).**
   - **Evidence:** [hub_approval.py:420-426](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/hub_approval.py#L420-L426) (`cancel` sets `r.update(state='denied', reason='cancelled')`) vs. [v1.51.0-remote-promote-3a-child-b-bridge-card.md:103-105](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L103-L105) and [:200-201](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L200-L201).
   - **Impact:** The engine never emits `state == "refused"` with `reason == "cancelled"`. A cancelled approval will be misreported as `"denied by the operator"`, and the `reason == "cancelled"` branch under `refused` is dead code. Test 11 (`test_poll_finals`) tests a combination the engine cannot produce.
   - **Fix:** Under `state == "denied"`, return `"cancelled by the operator"` when `reason == "cancelled"`, else `"denied by the operator"`. Under `state == "refused"`, return `f"refused: {reason}"` when `reason` is in the engine's fixed refusal codes (`hub_approval.py:16, 101`), else `"refused"`. Update test 11 to test `denied` + `reason="cancelled"`, `denied` + `reason=None`, and `refused` + `reason="not_green"`.

2. **Unreadable `promote-watch.json` does not suppress `_recover_orphaned_claims` (child b sections 3 & 6).**
   - **Evidence:** [bin/k3dm-cloud-bridge:703-705](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/bin/k3dm-cloud-bridge#L703-L705) guards `_recover_orphaned_claims` with `if not approval_store_error else (ref, 0)`, vs. [v1.51.0-remote-promote-3a-child-b-bridge-card.md:45-47](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L45-L47) and [:111-112](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L111-L112).
   - **Impact:** If `promote-watch.json` is corrupt/unreadable while `approvals.json` is healthy, the bridge cannot know which claimed `request_id`s are active promote watches. Running `_recover_orphaned_claims` without those ids will falsely declare every active watched promote request orphaned, commit `"bridge restarted before the request completed; outcome unknown — file a new request"` to `responses/<rid>.json`, and mark it processed.
   - **Fix:** Guard `_recover_orphaned_claims` with `if not approval_store_error and not promote_state_error else (ref, 0)` and add a test case in test 5 (`test_unreadable_promote_state_fails_closed`) proving an active claimed promote request is not orphaned when `promote-watch.json` is unreadable.

3. **No retry for `.pending.json` after a restart or git push failure following `post_interactive` (child b section 4).**
   - **Evidence:** [v1.51.0-remote-promote-3a-child-b-bridge-card.md:71-73](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L71-L73) vs. existing gated flow in [cloud_approval.py:37](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/webhook/cloud_approval.py#L37) and [bin/k3dm-cloud-bridge:772-784](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/bin/k3dm-cloud-bridge#L772-L784), [:833-838](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/bin/k3dm-cloud-bridge#L833-L838).
   - **Impact:** If `_write_commit(..., pending=True)` fails (for example, a `--force-with-lease` race with a cloud session pushing a new request) or the bridge restarts right after saving `"card": "posted"`, `.pending.json` is never written on subsequent ticks. `bin/k3dm-cloud-request --wait-final` never sees the pending notice, never extends its deadline, and times out while the operator's card is still live.
   - **Fix:** Add `"notice_published": False` to promote-watch entries, wrap the initial `_write_commit(..., pending=True)` in `try/except (RuntimeError, OSError)` (logging a warning on failure), set `"notice_published": True` and save on success, and retry unpublished notices on every tick alongside `:772-784` (before `if not changed: return`).

4. **Poll finalization and `"unposted"` cleanup are underspecified for crash-safety and duplicate commits (child b section 6).**
   - **Evidence:** [v1.51.0-remote-promote-3a-child-b-bridge-card.md:97-110](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L97-L110).
   - **Impact:**
     - If the bridge crashes after `_write_commit` pushes `responses/<rid>.json` (recording `rid` in `ledger/processed.txt`) and before saving the entry's removal from `promote-watch.json`, the next tick will poll `show` again and push a duplicate response commit unless `if entry["request_id"] in processed:` removes the entry first.
     - Saying `"unposted"` cleanup runs "On start" is ambiguous between `main()` and `process_tick()`: putting it in `main()` misses `process_tick()` unit tests (`test_restart_paths`) and misses in-process exceptions caught at [bin/k3dm-cloud-bridge:911](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/bin/k3dm-cloud-bridge#L911) (which do not restart `main()`).
     - Neither path specifies using `_store_outbox` / `_write_commit` / `_remove_outbox`, updating `ref`, adding `rid` to `processed`, or incrementing `processed_this_tick`.
   - **Fix:** Run `"unposted"` cleanup at the start of `process_tick` (before `_recover_orphaned_claims`), skip-and-remove any watched entry whose `request_id` is already in `processed`, and commit both `"unposted"` errors and final poll answers via `_store_outbox` → `_write_commit` → `_remove_outbox` (updating `ref`, `processed`, and `processed_this_tick`), removing the watch entry only after the commit succeeds.

5. **Existing test `test_every_allowlisted_parameter_declares_its_own_pattern` will still fail at line 678-679 (child b Files).**
   - **Evidence:** [test_cloud_bridge.py:672-679](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/tests/bin/test_cloud_bridge.py#L672-L679) vs. [v1.51.0-remote-promote-3a-child-b-bridge-card.md:148-149](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L148-L149).
   - **Impact:** Line 678 computes `expected = set() if action.startswith(("make-", "diagnose-")) else set(params)`. For `"promote-request"`, `path_template` is `""` (`placeholders == set()`), while `params` is `{"sha": SHA40_RE}` (`expected == {"sha"}`), so line 679 (`assert placeholders == expected`) fails even after changing line 673.
   - **Fix:** Update child b's Files section to specify that line 678 also excludes `LOCAL_ACTIONS` (i.e. `expected = set() if action.startswith(("make-", "diagnose-")) or action in bridge.LOCAL_ACTIONS else set(params)`).

---

### SHOULD

1. **`test_client_timeouts_and_empty_reply` needs `--sha` for the new `("evaluate", 15)` case (child a Files & test 12).**
   - **Evidence:** [test_promote_daemon.py:1371-1373](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/tests/bin/test_promote_daemon.py#L1371-L1373) only appends flags when `operation == "promote"`; without `--sha`, `client.parse` exits 2 and never reaches `exchange`.
   - **Fix:** Note in child a section "Files" / test 12 that `test_client_timeouts_and_empty_reply` also adds `elif operation == "evaluate": cmd += ["--sha", "a" * 40]`.

2. **Pass `deadline` into `Mover._branches()` and avoid `.splitlines()` on `git log` subjects (child a section 1).**
   - **Evidence:** [promote_mover.py:155-156](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/promote_mover.py#L155-L156) (`_branches` calls `self._git(...)` without `deadline`, defaulting to 60 s) and [v1.51.0-remote-promote-3a-child-a-evaluate-op.md:33](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-a-evaluate-op.md#L33).
   - **Impact:** `_branches` should accept `deadline=None` and pass it to `self._git` so every subprocess in `evaluate` obeys the 10 s deadline. Separately, if a commit subject contains a raw `\r` (`0x0d`), Python's `.splitlines()` splits one `git log` line into two; split on `"\n"` (or use `%x00` record delimiters) before stripping `< 0x20` and `0x7f`.

3. **Document `evaluate` 10 s deadline risk on deep `_green_walk` / squash-merge `_contains` (parent R3a-6 & Q3b).**
   - **Evidence:** [promote_mover.py:249-285](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/promote_mover.py#L249-L285), [:291-302](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/promote_mover.py#L291-L302), [:26-27](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/promote_mover.py#L26-L27).
   - **Impact:** Keeping `evaluate` at 10 s is right for protecting an operator's `approve` (whose client timeout is 15 s, [bin/k3dm-promote-client:73](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/bin/k3dm-promote-client#L73)), though `CurlApi.get` can overshoot by ~1 s (`timeout=timeout + 1`) and `read_request` has a separate 10 s window. However, `fetch` + `ls-remote` + squash-merge `_contains` or a multi-commit `_green_walk` can exceed 10 s on GitHub latency, and because `last_accepted` is recorded before `evaluate`, a `deadline` timeout burns the bridge's 30-minute interval. Mention this explicitly in R3a-6.

4. **In `promote_card.py`, strip control characters and truncate *before* HTML-escaping (child b section 5).**
   - **Evidence:** [v1.51.0-remote-promote-3a-child-b-bridge-card.md:91-93](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L91-L93) vs. [cloud_approval.py:153-155](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/webhook/cloud_approval.py#L153-L155).
   - **Impact:** Replacing `&`, `<`, `>` *before* slicing `[:120]` can split an entity (`&am`, `&l`) at character 120, and `promote_card` currently does not strip control chars (`< 0x20`, `0x7f`) or backticks if called directly.
   - **Fix:** In `promote_card`, strip `< 0x20` and `0x7f` (and backticks if placed inside code spans), truncate to 120 characters, *then* escape `&`, `<`, `>`.

5. **Specify `handle_promote_request` return contract, `promote-watch.json` schema validation, `show` reply validation, and `cwd=None` for `_spawn_capture_text` (child b sections 3, 4, 6).**
   - **Evidence:** [bin/k3dm-cloud-bridge:797-868](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/bin/k3dm-cloud-bridge#L797-L868), [proc.py:32-34](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/webhook/proc.py#L32-L34), [v1.51.0-remote-promote-3a-child-b-bridge-card.md:38-47](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L38-L47), [:51-66](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L51-L66), [:97-108](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L97-L108), [:193-194](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md#L193-L194).
   - **Impact:** A worker would otherwise have to guess:
     - how `handle_promote_request` avoids falling through to `_run_request_tail` at `:855` (and updates `ref` / `processed_this_tick` / `MAX_PER_TICK`);
     - that `_spawn_capture_text` must be called with `cwd=None` (default), because passing `cwd` wraps the command in `/bin/bash -c` (`proc.py:32-34`);
     - exact validation rules for `promote-watch.json` on load (finite non-bool `last_accepted`, valid field types/regexes for each entry) and for `show` JSON replies;
     - the exact error string expected by test 8 (`:194` says `"authority reply was not understood"-class answer` while section 4 `:58-59, 65` says `"promote authority unavailable; retry later"`).
   - **Fix:** State these four contracts explicitly in child b sections 3, 4, and 6.

6. **Live check E-P1's `grep -c <nonce>` cannot obtain `<nonce>` from visible outputs (parent Acceptance).**
   - **Evidence:** [v1.51.0-remote-promote-3a-cloud-request-card.md:133](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-cloud-request-card.md#L133).
   - **Impact:** Because the bridge never logs or writes `<nonce>` and the Slack card puts it only in the button `value` (not visible text), the operator running E-P1 will not have `<nonce>` to pass to `grep -c <nonce>`.
   - **Fix:** Change E-P1's check to inspect the exact keys of `responses/<rid>.pending.json` and `responses/<rid>.json` and confirm `git log -p origin/cloud-requests` contains no `nonce` field or `check` field.

---

### NIT

1. **Wrong line citation in parent Problem (`bin/k3dm-cloud-request:46-53`).**
   - [v1.51.0-remote-promote-3a-cloud-request-card.md:77-78](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/plans/v1.51.0-remote-promote-3a-cloud-request-card.md#L77-L78) cites `bin/k3dm-cloud-request:46-53` for `commit-tree`; lines 46-53 are `--arg` parsing, while `commit-tree` is at [bin/k3dm-cloud-request:86-90](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/bin/k3dm-cloud-request#L86-L90).
2. **`check` is a public deterministic hash, not a secret.**
   - [hub_approval.py:61-65](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/hub_approval.py#L61-L65) derives `check` solely from `SHA256("k3dm-promote-check:v1\n" + id + "\n" + sha)`, and [docs/howto/promote-authority.md:95](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/docs/howto/promote-authority.md#L95) calls it "the public check". Keeping it out of `.pending.json` per Q5 is fine, but calling it a "secret part" alongside `nonce` overstates its secrecy.
3. **Child a test 3 (`for-each-ref` outside `refs/k3dm/remote/`).**
   - [promote_mover.py:126](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-promote-3a-rev2-neon/scripts/lib/promote_mover.py#L126) fetches `+refs/tags/hub-promote/*:refs/k3dm/witness/*`, which is outside `refs/k3dm/remote/`. On a fresh `repo` fixture there are no witness tags so test 3 passes, but excluding `refs/k3dm/witness/` (or priming first) makes the assertion robust.
4. **Edge case if `old` is a patch-equivalent descendant of `sha` (`ahead_count == 0`).**
   - If `deploy/hub` ever held an empty/reverted commit on top of `sha`, `git cherry sha old` would pass `_contains` while `rev-list --first-parent --count <old>..<sha>` would return `0`, which child a section 3's `ahead_count >= max(1, len(ahead))` would reject as `protocol` (exit 75). Fails closed, so not a security issue.

---

## Checked and found fine

- **1. Cannot move `deploy/hub`:** Traced `requests/<id>.json` → `validate_request` → `handle_promote_request` → `evaluate` / `request` / `show`. Neither `Mover.move`, `promote`, `git push`, nor `bin/k3dm-hub-deploy` is reachable from bridge code or `evaluate`. Extracting `_policy` preserves `Mover.move`'s exact check order, refusal codes, messages, and `"kept"` values.
- **2. Cannot approve, deny, or cancel:** Bridge only invokes hardcoded `evaluate`, `request`, `show` ops; `cancel` is not on the socket (`k3dm-promote-daemon.py:38-45`); `branch` comes from `evaluate`, `channel` (`"cloud-session"`) and `requested_by` (`"claude-cloud"`) are hardcoded; `notify_route` is refused (`notify_routes.routable` is `False`); `gated` is `False`.
- **3. Nonce isolation & R3a-5:** Nonce stays out of `.pending.json`, `responses/<rid>.json`, `promote-watch.json`, outbox, claims, logs, and commit messages. R3a-5 accurately describes `_spawn_capture_text`'s `0600` temp file and merged stderr (`scripts/lib/webhook/proc.py:24-30`).
- **4. Starvation & Q3a/Q3b math:** Confirmed occupancy math against `hub_approval.py:346-359` (15 min → ~100%, 30 min → 50%, 60 min → 25%; `status` pending-count check does not reduce holding). Confirmed Q3a = A is the only sound option given the unsigned, self-asserted request format (`bin/k3dm-cloud-bridge:46-48`, `bin/k3dm-cloud-request:121-127`). Limit is saved before `evaluate` and fails closed on unreadable state (and on negative `now - last_accepted`).
- **6. Slack mention/link escaping:** Escaping `&`, `<`, `>` neutralizes `<!channel>`, `<!here>`, `<@U...>`, and `<url|label>`.
- **9. Other existing tests:** Grepped `ACTION_ALLOWLIST`, `OPS`, `KEYS`, `_pending_approval`, and `APPROVAL_ID_RE` across `scripts/tests/`. Confirmed `test_webhook_slack_lifecycle_policy.py:646`, `test_webhook_test_runs.py:76`, `test_notify_routes.py:71`, and all other tests in `test_cloud_bridge.py` (`:485, 1408, 1427, 1435, 1445, 1507, 1600, 1634, 1636`) remain green; `test_cloud_runner_actions_select_cloud_token_and_other_actions_select_reader` (`:1464-1504`) genuinely needs to skip `LOCAL_ACTIONS`. Every `must_not` (A-N1..A-N5, B-N1..B-N6) has a named test and mutant.
- **10. Intents & Q6r:** A-E1, A-E2, and B-E1 are honest. Q6r (private `STATE_DIR/promote-watch.json` instead of public `ledger/watching.txt`) is strongly preferable because a public watch ledger would let a cloud session inject an operator's `approval_id` for the bridge to `show` and publish.

---

## Gate & Completion Summary

- **Machine verified:** `m4-air.local` (`hostname && uname -n`)
- **Files changed:** None (read-only blind review).
- **Commands run:** `hostname && uname -n`; `nice -n 15 grep -rnE 'ACTION_ALLOWLIST|\bOPS\b|\bKEYS\b|_pending_approval|APPROVAL_ID_RE' scripts/tests/` (read-only; no tests modified, deleted, or weakened; no `.sh` files touched; no credentials or secrets introduced).
