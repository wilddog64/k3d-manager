# Neon blind re-review of promote 3a rev 3 (2026-12-15, gemini-4-neon-medium, review-promote-3a-rev3-neon)

**Verdict: READY WITH FIXES**

All rev 2 findings (BLOCKING 1–5, SHOULD 1–6, NIT 1–4) are properly folded into rev 3, and the security properties hold. One small blocking bug in child a's `git log` format flag breaks multi-commit `evaluate` replies, plus two buildability clarifications in child b and one stale header in the parent.

---

### Findings

#### BLOCKING

1. **`git log --format=%H%x09%s%x00` puts a leading `\n` on records 2–5, breaking multi-commit `evaluate` replies**
   - **Location:** [v1.51.0-remote-promote-3a-child-a-evaluate-op.md](../../docs/plans/v1.51.0-remote-promote-3a-child-a-evaluate-op.md) (lines 39-41)
   - **Evidence:** `git log` appends `\n` after each commit's `--format` string by default. Verified against this repo (`git log -n 2 --format=%H%x09%s%x00`):
     ```text
     '2083c8c6...56c70\t<subj1>\x00\n70090787...5f5d2\t<subj2>\x00\n'
     ```
     Splitting on `"\x00"` leaves a leading `\n` on every record after the first (`'\n7009078...'`), so `sha[:7]` becomes `"\n<6 hex>"`. That fails `bin/k3dm-promote-client`'s `[0-9a-f]{7} ` check in `valid` (child a section 3, lines 62–63), turning every multi-commit `evaluate` (including test 5's 6-commit case) into `protocol` (exit 75).
   - **Fix:** Use `git log -z --first-parent -n 5 --format=%H%x09%s <old>..<sha>` (verified: `-z` separates commits with `\x00` and no `\n`), split on `"\x00"`, and skip the trailing empty string. Optionally use `-z --format=%s` for `subject` at line 37 as well.

#### SHOULD

2. **Poll watch expiry (`expires + 600`) can be bypassed by failed or `not_found` `show` calls**
   - **Location:** [v1.51.0-remote-promote-3a-child-b-bridge-card.md](../../docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md) (lines 167-187)
   - **Evidence:** Line 174 says exit 2/75, timeout, malformed reply, or `not_found` is treated as "no answer: keep the entry and retry next tick", while line 187 lists `expires + 600` *after* `show` and the `data["state"]` branches. If a worker implements "no answer → `continue`" before checking `expires + 600`, an entry whose record was reset (`not_found`) or whose daemon is unreachable will never expire (contrast [k3dm-cloud-bridge](../../bin/k3dm-cloud-bridge) (lines 717-725), which checks expiry before polling).
   - **Fix:** State explicitly in section 6 that `now > entry["expires"] + 600` triggers `"promote watch expired; ask the operator"` either before `show` (matching the job-watch loop) or whenever `show` does not return a final state (including `not_found`, exit 2/75, timeout, and malformed replies).

3. **Card-not-delivered entry removal timing is ambiguous between same-tick and next-tick**
   - **Location:** [v1.51.0-remote-promote-3a-child-b-bridge-card.md](../../docs/plans/v1.51.0-remote-promote-3a-child-b-bridge-card.md) (lines 76-78), lines 115-118, lines 297-298
   - **Evidence:** Section 4 (lines 76–78) routes the not-delivered `_response(...)` through the existing tail ([k3dm-cloud-bridge](../../bin/k3dm-cloud-bridge) (lines 843-850)), which does not touch `promote-watch.json`, leaving the `"unposted"` entry on disk until the *next* tick's cleanup step 1 removes it. Test 10 (lines 297–298) asserts "entry removed only after the response commit" without saying whether that happens in the same tick or the next tick.
   - **Fix:** Either have `handle_promote_request` commit the not-delivered error through `_store_outbox` → `_write_commit` → `_remove_outbox`, remove the entry and save, and return `(ref, None)` (still crash-safe via cleanup step 1, and clean in one tick), or state explicitly in section 4 and test 10 that removal occurs on the next tick's cleanup step 1.

#### NIT

4. **Stale "still open" header lines in the parent spec**
   - **Location:** [v1.51.0-remote-promote-3a-cloud-request-card.md](../../docs/plans/v1.51.0-remote-promote-3a-cloud-request-card.md) (lines 5-6), lines 20-21, lines 34-35
   - **Evidence:** Those lines still say Q3a, Q3b, and Q6r are "still open", contradicting lines 156, 163, and 171 of the same file (and child b lines 12–13) where all three are recorded as ANSWERED on 2026-12-15.
   - **Fix:** Update the status/waiting-on/do-not-dispatch lines in the parent to match child b lines 12–13.

---

### Checked and Found Fine

1. **Rev 2 fixes verified:**
   - Child b BLOCKING 1 (`cancel` is `denied` with `reason == "cancelled"`, verified at [hub_approval.py](../../scripts/lib/hub_approval.py) (lines 420-426); `PROMOTE_REFUSAL_CODES` drift test against lines 16 & 101): fixed.
   - Child b BLOCKING 2 (`promote_state_error` stops `_recover_orphaned_claims` alongside `approval_store_error`): fixed.
   - Child b BLOCKING 3 (`notice_published` flag + per-tick retry of `.pending.json` with `except (RuntimeError, OSError)`): fixed.
   - Child b BLOCKING 4 (cleanup/poll/retry all in `process_tick`, `request_id in processed` skip, outbox-commit-remove order): fixed.
   - Child b BLOCKING 5 (both edits to `test_every_allowlisted_parameter_declares_its_own_pattern` at [test_cloud_bridge.py](../../scripts/tests/bin/test_cloud_bridge.py) (lines 673-679)): fixed.
   - Child a SHOULD 1 (test 12 `--sha` flag), SHOULD 2 (`_branches(deadline=None)`), SHOULD 3 (R3a-6), child b SHOULD 4 (strip→cut→escape order + `<2900` char `ahead` trimming), SHOULD 5 (handler contract, strict `promote-watch.json`/`show` validation, no `cwd`, distinct unknown-outcome error for `request`), SHOULD 6 (`E-P1` key/field-name check), NIT 1–4: all fixed or cleanly documented.
2. **Q1 — Cannot move `deploy/hub`:** `promote-request` is in `LOCAL_ACTIONS`, blocked in `_request_body`/`_call_webhook`, never falls through to `_run_request_tail`, and only calls `evaluate`/`request`/`show`. `Mover.evaluate` only fetches into the root mirror and runs read-only git/API policy checks; `_policy` extraction preserves [promote_mover.py](../../scripts/lib/promote_mover.py) (lines 312-327) order and refusals verbatim.
3. **Q2 — Cannot approve, deny, or cancel:** Only `evaluate`, `request`, and `show` are reachable from bridge code; `branch` comes from `evaluate`, `channel` is hardcoded `"cloud-session"`, `requested_by` is hardcoded `"claude-cloud"`, and `notify_routes.routable("promote-request")` is `False`.
4. **Q3 — Nonce and check isolation:** Neither appears in `.pending.json`, `responses/<rid>.json`, `promote-watch.json`, outbox, `claimed.txt`, logs, exceptions, or commit messages. `check` regex `^[0-9A-HJKMNP-TV-Z]{4}$` matches [hub_approval.py](../../scripts/lib/hub_approval.py) (line 64) Crockford Base32 exactly. R3a-5 accurately describes `_spawn_capture_text`'s temporary 0600 file ([proc.py](../../scripts/lib/webhook/proc.py) (lines 24-30)).
5. **Q4 — Starvation & rate limit:** One global limit (Q3a) is the only sound choice because `requested_by` and `request_id` are untrusted filer strings ([k3dm-cloud-bridge](../../bin/k3dm-cloud-bridge) (lines 46-48), [k3dm-cloud-request](../../bin/k3dm-cloud-request) (lines 121-127)). At 1800 s (Q3b), cloud sessions can hold the 900 s single slot at most 50% of the time (vs ~100% at 900 s, 25% at 3600 s). Counted and saved before `evaluate`; fails closed on corrupt state, failed save, and backwards clock.
6. **Q5 — Stall bounds:** Daemon 10 s deadline keeps an operator's `approve` (15 s client budget, [k3dm-promote-client](../../bin/k3dm-promote-client) (line 73)) safe; R3a-6 honestly documents the trade-off on slow GitHub walks. Bridge 25 s + 20 s worst case is acceptable under Q7.
7. **Q6 — Untrusted text (card side):** Strip control chars and backticks → cut to 120 → escape `&`, `<`, `>` prevents Slack markup/mention injection and split entities; `< 2900` trimming drops `ahead` lines cleanly.
8. **Q8 — Line citations:** Verified across `promote_mover.py`, `k3dm-promote-daemon.py`, `k3dm-promote-client`, `hub_approval.py`, `k3dm-cloud-bridge`, `k3dm-cloud-request`, `cloud_actions.py`, `cloud_approval.py`, `proc.py`, `slack.py`, `approvals.py`, `index.js`, `test_promote_mover.py`, `test_promote_daemon.py`, `test_cloud_bridge.py`, and the three doc files; all match the current tree.
9. **Q9 — Tests:** Every `must_not` (`A-N1..A-N5`, `B-N1..B-N7`) has a named test and mutant that goes red on pre-fix code or the mutant. Grepped `ACTION_ALLOWLIST`, `OPS`, `KEYS`, `_pending_approval`, and `APPROVAL_ID_RE` across `scripts/tests/`, `bin/`, and `scripts/lib/`: no other existing test (including `test_webhook_slack_lifecycle_policy.py:646` and `test_notify_routes.py:71`) is broken.
10. **Q10 — Intents & Q6r:** `A-E1`, `A-E2`, `B-E1`, `B-E2`, and `E-P1` honestly describe what each check proves. Private `STATE_DIR/promote-watch.json` (Q6r) is the right design and prevents cloud sessions from injecting arbitrary approval ids into the bridge's `show` poll.

---

### Changed Files
None (read-only review).

