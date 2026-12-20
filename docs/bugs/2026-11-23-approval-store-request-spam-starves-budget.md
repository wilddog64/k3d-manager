# Bug: approval store: same-uid request spam holds the pending slot and hourly budget; records never pruned

**Status:** LANDED — `02adf89c` on `k3d-manager-v1.47.0` (2026-12-01, dispatch `v1470-bug-approval-store`, Luna, 1 correction); offline-verified by Claude (pytest 324 passed, promote_authority.bats bash 5 16/16, lint-python clean; 13 tests red on base; 23/23 named mutants killed); live AS-E4 after hub-deploy and a daemon reinstall through verified-stage
**Priority:** P3
**Classified:** P2 by gemini-4-argon-medium, 2026-11-25 — same-uid request spam can exhaust the approval rate limit and leave final records unpruned, with local process termination or store cleanup as workarounds
**Triage:** carry → v1.47.0 — triage 2026-11-25, operator ("go with your recommendation"); was: next-minor → v1.47.0 candidate at the next /release-groom (operator, 2026-11-25); Argon blind classification, Claude verified
**Branch:** `k3d-manager-v1.47.0`
**Introduced by:** v1.45.0 plan 2a (approval store)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-01 (hub-deploy, then the root daemon copy reinstalled via k3dm-verified-stage, then AS-E4)
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run (vector store unavailable: cluster context missing); grep of docs/bugs for the key terms found no match
**Detected by:** v1.45.0 red-team gate, 2026-11-22, on `7dfb7238` — see [docs/issues/2026-11-23-v1.45.0-red-team.md](../issues/2026-11-23-v1.45.0-red-team.md)
**Severity:** denial of service on remote promotion; unbounded record growth.
**Findings:** Fable 7 (Low). Claude: plausible, P3.

## What is wrong

`scripts/lib/hub_approval.py:327-331`: one pending record, 3 per hour, 5 non-final. A same-uid process requesting every 15 minutes
keeps the operator's request `rate_limited`. Final records are never pruned; the daemon serves one client at a time.

## Fix direction

Approver-authenticated cancel of a pending record; prune final records by age; per-connection timeout.

## Fix spec — rev 3 (Claude, 2026-12-01)

**Approval:** operator 2026-12-01 — wave 2 ("Star wave 2"); the stuck-record part was chosen at the wave 1 approval
(2026-12-01, promote-mover open question 2: "Engine fix in wave 2 (Recommended)"); open questions 1-2 decided
2026-12-01 ("Go with your recommendations"); open question 3 decided 2026-12-01 ("(b)", confirmed "Both"), see
Operator decisions.
**Intent approved:** operator, 2026-12-01
**Repo / branch:** k3d-manager, task branch from `k3d-manager-v1.47.0` (base includes `371975de`, the promote-mover fix).
**Risk:** medium. It changes the root daemon's approval engine and adds one root-only action. No change to how a promote
moves `deploy/hub`, to TOTP, to the socket protocol or to the client.
**Dispatch order:** `docs/howto/promote-authority.md` is this spec's only doc; it shares no file with the wave 2 tag-push
spec (`docs/bugs/2026-11-25-hub-promote-tag-push-drops-connection-after-ref-moved.md`, which edits `hub-promote.md`).
Everything the worker needs is in this file.

### Threat model (settled before writing)

The socket admits only the operator uid (`k3dm-promote-daemon.py:296`), so the spammer is a process running as the
operator: in practice a buggy client loop (relay, alert hook, script) rather than an attacker. Malware as the operator is
already outside the authority's protection (`docs/howto/promote-authority.md:88-96`, "Runtime limits"). So the goal is
**recovery without root file surgery**, not blocking a hostile same-uid process: the operator can clear a held slot, a
cleared slot does not use up the hourly budget, closed records do not pile up, and a mover-final refusal closes its
engine record. A new socket operation would be reachable by the same spammer, so the cancel is **root-only**, never a
socket op. Root-only is enforced, not just documented: the state directory is root-owned 0700 and `_safe` requires
owner == euid (`hub_approval.py:110-116`), and the socket dispatches only names in `OPS` (`k3dm-promote-daemon.py:38`).
Only a root cancel can write reason `cancelled`, so the spammer cannot use the cancelled-budget skip.

**Residual risk accepted with open question 3 (b).** A looping same-uid client that requests and never gets approved now
never meets the hourly budget: each of its requests expires unapproved after 900 s and stops counting, so it can request
every 15 minutes indefinitely (about 4 per hour instead of 3, then a wait). What still bounds it: only one `pending`
record at a time (`hub_approval.py:327-328`), so it holds at most one slot and gets `rate_limited` while its own request
is pending; no request does anything without an approver's TOTP and the Worker's signature; the same-sha and
open-record cap of 5 (`:330`) are unchanged; and a root cancel frees the slot, after which the loop can re-request at
once (it still has to be stopped, Change 5). For the operator the change is neutral to slightly better: before, such a
loop held the slot for 45 minutes and then the budget blocked everyone for 15; now the slot is always the blocker and a
cancel can always clear it. Threat model: `docs/howto/promote-authority.md` "Runtime limits" (`:88-100`) does not list
the hourly budget as a control (grep `hour|budget|rate_limit` in `promote-authority.md` and `hub-promote.md`: no
match), so nothing it claims is weakened; same-uid malware is already outside its protection (`:90`). One draft design does
rely on the hourly budget: `docs/plans/v1.51.0-remote-promote-3a-cloud-request-card.md` item 14 (`:177`, "Budgets are the
engine's") and Q3 (`:418-422`) make the engine's 3-per-hour the only cap on cloud-session approval cards. 3a is DRAFT
and not landed; after this change a cloud session's unapproved requests are capped only by one pending (about 4 per
hour), so Q3 is re-decided when 3a is reviewed.

Because the installers and wrappers source `scripts/lib/system.sh` from the working tree (`bin/k3dm-promote-authority:5`,
`docs/howto/promote-authority.md:98-100`), and the cancel is used exactly when a same-uid process misbehaves, the cancel
is run through **`k3dm-verified-stage run <commit> k3dm-promote-authority cancel <id>`**, like every other sudo operation
of the authority. `_vs_run` already accepts it: `k3dm-promote-authority` is an allowed tool and there is no verb
allowlist (`bin/k3dm-verified-stage:171`); `_vs_run_validate` only constrains path arguments (`:157-165`), so an id
passes; `SSH_CONNECTION` is passed through (`docs/howto/verified-stage.md:121`). No change to verified-stage.

### Already fixed: per-connection timeout (no change)

`read_request` (`scripts/libexec/k3dm-promote-daemon.py:203-234`) already bounds a connection to 10 s with 5 s per
`recv`, and was the same at `7dfb7238` (the red-team commit). `test_stalled_client_does_not_block_next`
(`scripts/tests/bin/test_promote_daemon.py:362`) covers it. The serial daemon is documented in "Runtime limits". Nothing
to change; the bug's third fix direction is closed by this note.

### Proofs of the current behaviour (Claude, m4-air, macOS 26.5.2, Python 3 (Homebrew), 2026-12-01T19:10Z)

A scratch copy of `scripts/lib/hub_approval.py` at `b557f382` with a fake clock (repo untouched):

- **Writes land before a late error.** `_locked` writes the audit line, then the records (`hub_approval.py:297-305`), and
  `_call` maps any later `OSError` to `Unknown('io')` (`:248-249`). Wrapping `_locked` to raise `OSError` after it
  returned (where a rev-1 post-write unlink would fail): the client got `Unknown io`, yet the new record was on disk as
  `pending`, `serial.next` was 2, and the next request was refused `rate_limited pending approval p1-…`. So a prune
  failure must never fail the request (Change 2).
- **Expired spam still blocks.** Requests at t0, t0+901 s, t0+1802 s; at t0+2703 s all three are `expired`, there is no
  pending record, and a fourth request is refused with the bare message `rate_limited` (no id). At t0+3601 s it is
  granted. A looping client every 15 minutes therefore blocks for the last 15 minutes of each hour with nothing a
  pending-only cancel can clear (open question 3, decided (b): Change 2 stops counting them).
- **Rev 3 counting rule, before and after** (Claude, m4-air, Python 3.13.6, 2026-12-01T19:16Z, scratch copies of
  `hub_approval.py` at `90b7183d` under the session scratchpad; repo untouched). Three requests at t0, t0+901, t0+1802,
  fourth request at t0+2703:
  - never approved, base: `refused rate_limited` (records `expired`, approver `None` ×3);
  - never approved, with the rev 3 rule: `granted p4-…`;
  - each approved 30 s after its request (TOTP + signature) and left to expire unpushed, base and rev 3 alike:
    `refused rate_limited` (records `expired`, approver `U0123ABCD` ×3). An approved record keeps counting.

### Change 1 — engine: a root cancel (`scripts/lib/hub_approval.py`)

- New public method `Engine.cancel(self, id)`, routed through `_call('cancel', id=id, actor='root')`. `_call` validates the
  id like the other id events (`_id`); no other arguments.
- In `_decide`, event `cancel`: first run `expire(r)` (the normal expiry). Then it is allowed only when:
  - `state == 'pending'`; or
  - `state == 'approved'` and `push_at is None`.
  Otherwise refuse `not_pending` (the record is unchanged apart from an expiry write). On success set `state='denied'`,
  `reason='cancelled'`, leave every other field unchanged, `save(r)`, return `{'id': id, 'state': 'denied'}`. When
  `expire(r)` and the cancel both save, the later write in `writes` wins (same file).
- A record with `push_at` set is the mover's (Change 3) and is never cancelled; a FINAL record (including any expired
  record) is never cancelled. Expired never-approved records need no cancel: Change 2 stops counting them.
- Add `'cancelled'` to the reason vocabulary in `_valid_record` (`hub_approval.py:101`), so the record re-validates.
- The audit line is written as for every event, with `event: 'cancel'` and `actor: 'root'` (tested, AS-M9).

### Change 2 — engine: cancelled and expired-unapproved requests do not use the hourly budget; old closed records are pruned

In `_decide`, `event == 'request'` (`hub_approval.py:321-339`):

- The hourly count (`sum(x['created'] > now - 3600 for x in all_records) >= 3`, `hub_approval.py:330`) counts a record
  created in the last hour **unless** it is one of:
  - `reason == 'cancelled'` (a root cancel); or
  - `state == 'expired'` and `approver is None` (a request that expired without ever being approved). `approver` is set
    only by a successful `approve` (`:380`) and never cleared, so this is exactly "never approved"; `expire()` only
    fires with `push_at is None` (`:315-320`). A never-approved record with 1-4 failed signed codes
    (`failed_attempts` > 0, `:373`) that then expires is skipped too: do **not** add a `failed_attempts == 0` condition.
  Everything else still counts: `pending`, `approved`, `consumed`, `refused` (mover-final, Change 3, or an approve-time
  refusal), `denied` by an approver (not cancelled), and any `expired` record that was approved (an unpushed approval
  that lapsed, including via `finish_unmoved`, `:438-446`). Written as one predicate, e.g.
  `x['created'] > now - 3600 and x['reason'] != 'cancelled' and not (x['state'] == 'expired' and x['approver'] is None)`.
- The pending check (one `pending` record at a time, `:327-328`), the same-sha check and the cap of 5 open records
  (`:330`) are unchanged (cancelled and expired records are FINAL, so not open).
- **Prune candidates.** A record is deleted when **all** hold: it is in `FINAL`; `created < now - 30 * 86400`; it is not
  the record with the highest serial (the number after `p` in the id); and it is not a FINAL record with `push_at` set and
  `state != 'consumed'` (that is the only record tying an unwitnessed move to its approval, Change 3). Records not in
  `FINAL` are never deleted, whatever their age. Keeping the newest record keeps the `state_lost` checks working
  (`_locked`, `hub_approval.py:258-266`, and `status()`, `k3dm-promote-daemon.py:174`).
- **Only a granted request prunes.** `_decide` appends to a new `deletes` list only after every refusal check of the
  request has passed (immediately before building the new record), so a refused request (`rate_limited` or any other)
  deletes nothing.
- **Pruning is best-effort and never fails the request.** In `_locked`, after the writes and only when the outcome is not
  `Refused`: for each id in `deletes`, `os.unlink(<state_dir>/<id>.json)` inside `try/except OSError: pass` (a file that
  fails to delete stays and is retried on the next granted request); then, if anything was unlinked, fsync the directory
  as `_replace` does (`hub_approval.py:156-160`), also inside `try/except OSError: pass`. A pruned record is never also in
  `writes` in the same call.
- Pruned ids get no audit line. The audit log is not a full history: lines hold only `sha7` and the code
  (`hub_approval.py:166`) and the log is capped at two 1 MB files (`:164-165`), which is why records carrying push
  evidence are exempt.
- The hourly and open counts use the records left after the refusal checks (pruned records are all older than 30 days
  and FINAL, so the counts are the same either way).
- A `show`, `begin_promote` or other call on a pruned id gets the existing `not_found` refusal.
- A forward clock jump makes one request prune every eligible record; expiry already has the same exposure and a same-uid
  process cannot set the clock, so this is a doc line (Change 5), not code.

### Change 3 — engine and mover: a mover-final refusal closes the engine record (`hub_approval.py`, `scripts/lib/promote_mover.py`)

Today three paths in `promote()` (`promote_mover.py:439-486`) tell the client the approval is final while the engine record
stays `approved`, and with `push_at` set `expire()` never closes it (`hub_approval.py:315-320`), so a new request for that
sha is refused `rate_limited` forever and the record counts toward the cap of 5:

1. recover mode: `mover.witness(...)` raises `Refused` (`:455-458`; the R8 raise inside `witness()` is at `:427`);
2. `mover.move(...)` raises `Refused` with `approval == "final"` (the R8 shape, `:477-478`; raised at `:384`);
3. `mover.move(...)` raises `already_spent` or `witness_conflict` (`:479-480`).

- New engine method `Engine.close_final(self, id, code)` via `_call('close_final', id=id, code=code)`. `_call` refuses
  `bad_input` unless `code` is a str in `MOVERS | {'already_spent'}`. In `_decide`: allowed only when `state == 'approved'`
  (with or without `push_at`); otherwise `expire(r)` and refuse `not_approved`. On success set `state='refused'`,
  `reason=code`, `refusals += 1`, **keep** `push_at` and `attempt` (evidence of the attempt), `save(r)`, return
  `{'id': id, 'state': 'refused'}`. No expiry check: a record with `push_at` set must close even after `expires`.
- In `promote()`, in each of the three paths, call `engine.close_final(id, exc.code)` before raising:
  - success: raise the same refusal as today (same code, same message, approval `"final"`);
  - `hub_approval.Refused` as `close_error`: raise the original code and message with approval `close_error.approval`
    (mirrors the `note_refusal` path at `:485-486`; e.g. a root cancel that landed first has already made the record
    FINAL, and `_locked` sets `approval='final'` on that refusal, `hub_approval.py:287-288`);
  - `hub_approval.Unknown`: raise the original code and message with approval `"kept"`.
  Do not call `note_refusal` in these paths (unchanged).
- The authorization-error path (`:476`, the engine itself refused `authorize_push`) and the `bad_input` path are unchanged.
- No migration: the remote promote has never moved live, so no stuck record exists on the hub.

### Change 4 — the root action (`scripts/libexec/k3dm-promote-daemon.py`, `bin/k3dm-promote-authority`)

- Daemon `main()` (`k3dm-promote-daemon.py:644-660`): add `cancel` to the action choices; it takes the approval id in
  the existing positional (today `directory`). Relax the guard at `:655-656` so the positional is required for `render`,
  `render-check` and `cancel` and refused for every other action. Validate the id with
  `re.fullmatch(hub_approval.ID, value)` (the pattern is unanchored, `hub_approval.py:12`) before building the engine; a
  bad id exits non-zero with no state change. Build the engine as `serve` does (`secrets(...)`,
  `under(root, ROOT + "/state")`, `SystemClock`, `config["operator_ids"]`) and call `engine.cancel(id)`. Print one line
  to stdout: `cancelled <id>` on success, or `refused <code>` / `unknown <code>` (exit 1) on `Refused` / `Unknown`. Put
  the logic in a function `cancel(root, config, id, engine_factory, out)` so the tests call it without `main()`.
- `cancel` is **not** added to `OPS` (`:38-45`): the socket keeps refusing it as `bad_input`.
- `bin/k3dm-promote-authority`: new case `cancel)`: require exactly one argument matching `^p[0-9]+-[0-9a-f]{8}$`
  (`[[ $# -eq 1 && $1 =~ ... ]]`), else `die`, before any `priv` call; then `priv "$py" -IS "$daemon" cancel "$1"; exit`.
  Add **no new shell variable** (`test_authority_installed_paths_and_plist`, `test_promote_daemon.py:329`, whitelists
  them). No console or tmux check (operator decision 1: cancel over SSH with sudo). Add `cancel` to the `die` list of
  expected actions (`:56`).

### Change 5 — docs (`docs/howto/promote-authority.md` only)

In "Runtime limits" (`:88-100`), a short paragraph:

- A held slot is cleared with `/usr/local/libexec/k3dm/k3dm-verified-stage run <commit> k3dm-promote-authority cancel <id>`
  (works over SSH; sudo is the gate). It clears a pending request or an approved request that has not started pushing.
- Where the id comes from: the `rate_limited` message when a request is pending (`pending approval <id>`), your own
  request's output, or a root listing of `/var/db/k3dm-promote/state` (`p*.json`). `status` does not show pending ids
  (it reports a count and hides them in the audit tail, `k3dm-promote-daemon.py:173,181-182`). A bare `rate_limited` with
  no id means the budget is held by an approved (or approved-then-expired), denied, refused or consumed record, or that
  an open record for the same sha or five open records exist (`hub_approval.py:330`, no message): list the state
  directory.
- A cancelled request, and a request that expired without being approved, do not count toward the 3-per-hour budget; a
  client that keeps requesting without approval is therefore throttled only by the one-pending-at-a-time rule.
- Closed records older than 30 days are pruned on the next granted request; the newest record, and closed records that
  carry push evidence and were never consumed, are kept. The audit log holds only recent history (two 1 MB files).
- A looping client must still be stopped: a cancel does not stop it requesting again.
- A final mover refusal now closes the approval record (`show` says `refused` with the mover's code as reason).
- Rollback: an older installed `hub_approval.py` rejects reason `cancelled` as `integrity` (`hub_approval.py:101`) and a
  request reads every record (`:323-324`), so after rolling back below this change every request fails until
  `k3dm-promote-authority enrol --reset-state` (through verified-stage).
- A forward jump of the system clock prunes every eligible record at once (like expiry, it trusts the clock).

## What NOT to Do

- Touch only the files in the Files table. In particular do not edit `docs/howto/hub-promote.md` (the tag-push dispatch
  owns it) or `bin/k3dm-verified-stage`.
- No new socket operation; do not change `OPS`, `read_request`, `bin/k3dm-promote-client` or the wire format.
- Do not change TOTP, the relay signature, `approve`, `deny`, `authorize_push`, `commit_moved`, `finish_unmoved`,
  `note_refusal`, or how `move()` / `witness()` decide.
- Never delete a record that is not FINAL, the newest record, or a FINAL unconsumed record with `push_at` set. Never
  prune from any event other than a granted `request`. Never let a failed unlink fail the request.
- Do not change the hourly limit (3), the open cap (5), the 900 s expiry or the 30-day age.
- Do not add shell variables to `bin/k3dm-promote-authority`.
- Do not edit the hub, the state directory or any installed file. No network in tests. Do not commit; Claude commits and
  lands.

## Files

| File | Change |
|---|---|
| `scripts/lib/hub_approval.py` | Changes 1-3: `cancel`, `close_final`, budget skip, pruning (`deletes`, best-effort unlink, dir fsync), `'cancelled'` reason |
| `scripts/lib/promote_mover.py` | Change 3: `close_final` in the three final paths of `promote()` |
| `scripts/libexec/k3dm-promote-daemon.py` | Change 4: `cancel` action, guard relaxed, `cancel()` function |
| `bin/k3dm-promote-authority` | Change 4: `cancel)` case, `die` list |
| `scripts/tests/bin/test_hub_approval.py` | new tests (E1) |
| `scripts/tests/bin/test_promote_mover.py` | new tests (E1) and four existing tests that pin the stuck record, edited as below |
| `scripts/tests/bin/test_promote_daemon.py` | new tests (E2) |
| `scripts/tests/bin/promote_authority.bats` | new tests (E2): `cancel` argument check |
| `docs/howto/promote-authority.md` | Change 5 |

Existing tests in `scripts/tests/bin/test_promote_mover.py` that encode the pre-fix stuck record and must change (each is
also pre-fix-red evidence for AS-N3 once edited):

1. `test_e9_m10_n5_fresh_unconfirmed_push_final_is_not_noted` (`:1120-1165`): its `RecordingEngine` (`:1123-1140`)
   delegates unknown names through `__getattr__`, so add an explicit recording `close_final`. The asserts at `:1160-1163`
   become `engine.calls == ["begin_promote", "authorize_push", "close_final"]`, and the record is read with
   `inner.show(id)`: state `refused`, reason `deploy_moved`, `push_at` not None; `attempt` checked by reading the record
   file (it is not in `show`'s keys) or through a `close_final`-returned record, not through `begin_promote` (which now
   refuses `not_approved`).
2. `test_e9_m11_recover_exact_remote_tag_without_marker_is_final_witness_conflict` (`:629`): `:639`
   `state == "approved"` → `state == "refused"` and `reason == "witness_conflict"`; `push_at` still not None.
3. `test_e9_m16_recovery_at_authorized_sha_closes_approval` (`:655`): `:666` (`begin_promote(...)["record"]["attempt"]`)
   is replaced by a read that does not go through `begin_promote`; `:667` `state == "approved"` → `state == "refused"`,
   reason `deploy_moved`, `push_at` and `attempt` kept.
4. `test_e9_m10_fresh_refusal_is_noted_but_final_witness_is_not` (`:853`): `:877` `reason is None` →
   `reason == "already_spent"` and state `refused`.

`test_e7_m9_n8_unconfirmed_branch_push_shapes_never_write_tag_or_marker` (`:1083-1116`) calls `move()` directly with no
engine and needs no change. The engine doubles at `:756` (used with `move()` only) and `:843` (authorize-error path) need
no `close_final`.

## Contract readers

The approval record (`<state>/<id>.json`: `state`, `reason`, presence of the file), the engine method set and the
authority CLI. Grep of `scripts/`, `bin/`, `Makefile`, `docs/` for `hub_approval`, `reason`, record reads, `begin_promote`,
`k3dm-promote-authority`, 2026-12-01:

- **writer:** `scripts/lib/hub_approval.py` `_locked` / `_replace` — edited (adds best-effort `deletes`).
- **reader:** `hub_approval.py` `_valid_record` (`:88-104`) — edited (`'cancelled'`); `show` (`:176-188`) — unchanged,
  returns `reason` as stored; `_refusal_approval` (`:190-197`) — unchanged (a deleted record reads as `final`).
- **reader:** `scripts/libexec/k3dm-promote-daemon.py` `status()` (`:170-194`) globs `p*.json` and calls `show` for each —
  unchanged; pruned files drop out; its `state_lost` check (`:174`) keeps working because the newest record is kept.
- **reader:** `bin/k3dm-promote-client` `KEYS["show"]` — unchanged (no new field; `reason` already passes through).
- **reader:** `bin/k3dm-hub-promote:370,387` reads `approval` kept/final — unchanged meaning; Change 3 makes "final" true
  in the engine too, "kept" on an `Unknown` close, and the close error's own approval on a `Refused` close.
- **caller:** `scripts/lib/promote_mover.py` `promote()` — edited (calls `close_final`).
- **CLI path (unchanged):** `bin/k3dm-verified-stage:116,171` (tool allowlist, no verb allowlist) and `Makefile:2581-2589`
  (verified-stage targets) — they carry `cancel <id>` without change.
- **tests:** `test_hub_approval.py`, `test_promote_mover.py` (the four tests above), `test_promote_daemon.py`
  (`test_status_rotated_audit_and_effective_redaction` `:1271` stays green: status still hides pending ids;
  `test_authority_installed_paths_and_plist` `:329` stays green: no new shell variable), `promote_authority.bats`.
  `verified_stage.bats` mentions `hub_approval` only as an installed path — unchanged.

## Acceptance

```yaml
must:
  - id: AS-M1
    text: Engine.cancel(id) closes a pending record or an approved record with push_at null as state denied with reason cancelled; the record re-validates on the next read
  - id: AS-M2
    text: after cancelling the pending record a new request for a different sha is granted (not rate_limited); with three requests in the last hour that expired without approval (including one with 1-4 failed signed codes) a fourth is granted; a cancelled record or an expired never-approved record is not counted in the 3-per-hour budget, while an approved-then-expired, operator-denied, refused, consumed or approved record still is
  - id: AS-M3
    text: a granted request deletes FINAL records created more than 30 days ago, never a non-FINAL record of any age, never a FINAL record 29 days old, never the record with the highest serial, and never a FINAL unconsumed record with push_at set; a refused request deletes nothing; an unlink that raises OSError does not fail the request (granted, new record saved) and the file is deleted by the next granted request
  - id: AS-M4
    text: each of the three final paths in promote() calls close_final, and afterwards show(id) says state refused with the mover's code as reason, push_at and attempt kept; a new request for that sha is then granted
  - id: AS-M5
    text: if close_final raises Refused, promote() raises the original code and message with that Refused's approval; if it raises Unknown, with approval kept
  - id: AS-M6
    text: k3dm-promote-authority cancel <id> runs the daemon's cancel action under sudo and prints cancelled <id>; a malformed id is refused before sudo while a valid id reaches priv; the socket still answers an op "cancel" with bad_input
  - id: AS-M7
    text: Engine.cancel refuses not_pending, record unchanged, for a record with push_at set and for every FINAL record (expired approved or not, denied, refused, consumed)
  - id: AS-M8
    text: docs/howto/promote-authority.md says how to clear a held slot through verified-stage, where the id comes from, that a cancelled request and one that expired unapproved do not count toward the hourly budget (so a looping client is limited only by one pending at a time), which old records are pruned, the rollback hazard, and that a looping client must still be stopped
  - id: AS-M9
    text: a cancel writes one audit line with event cancel and actor root
must_not:
  - id: AS-N1
    text: once a request is pending, no engine operation available to root without the request's nonce frees the slot before its 900 s expiry, so the operator's request for another sha stays rate_limited (red on the base commit; there the test's cancel call fails with AttributeError, recorded as the expected red, and deny needs the nonce)
  - id: AS-N2
    text: a FINAL record older than 30 days survives a granted request (red on the base commit)
  - id: AS-N3
    text: after an R8 refusal (deploy_moved, approval final, push_at set) the engine record stays approved and a new request for that sha is refused rate_limited (red on the base commit; pinned today by the four existing tests listed under Files)
  - id: AS-N4
    text: three requests created within the last hour that expired without approval keep a fourth request rate_limited (red on the base commit, proved above at t0+2703 s)
evidence:
  - id: AS-E1
    proves: [AS-M1, AS-M2, AS-M3, AS-M4, AS-M5, AS-M7, AS-M9, AS-N1, AS-N2, AS-N3, AS-N4]
    kind: offline
    command: >-
      Claude on m4, clean env, PYTHONDONTWRITEBYTECODE=1: python3 -m pytest -q scripts/tests/bin/test_hub_approval.py
      scripts/tests/bin/test_promote_mover.py scripts/tests/bin/test_promote_daemon.py and make lint-python. The new
      tests and the four edited tests are red on the base commit. Mutants, each must fail a test: budget skip of
      cancelled removed; 30-day cut changed to 29; keep-newest guard removed; FINAL guard on pruning removed; push_at
      exemption on pruning removed; unlink OSError re-raised instead of swallowed; deletes executed on a refused request;
      pruning also run from a non-request event (deny); close_final keeps state approved; close_final clears push_at and
      attempt; each of the three close_final calls in promote() removed (three mutants); Refused close mapped to kept;
      Unknown close mapped to final; cancel allowed when push_at is set; cancel allowed on an expired record; expired
      never-approved records counted again (budget skip removed); approver check dropped from the skip (every expired
      record skipped, so the approved-then-expired case stops counting); state check dropped from the skip (any record
      with approver None skipped, so denied records stop counting; already killed by test_request_rate_limits,
      test_hub_approval.py:608-621); cancel audit event renamed
    intent: >-
      The tests fail if a cancel stops working or can close an approval that is already
      pushing, if a cancelled request or one that expired without approval still uses the hourly budget, if an
      approved request that lapsed stops counting, if cleanup deletes an open, recent, newest or push-evidence record or can make a request
      fail, or if a promote that ends "approval closed" leaves the record open and blocks the next request.
  - id: AS-E2
    proves: [AS-M6]
    kind: offline
    command: >-
      Claude on m4: the new test_promote_daemon.py tests run the cancel function against a real state directory in a
      temporary root (as test_reset_state_keeps_creds_and_mirror, :379, does) and send op cancel through the test socket
      (bad_input); mutant cancel added to OPS must fail. bats scripts/tests/bin/promote_authority.bats under bash 5 and
      bash 3.2 shows a malformed id refused with no sudo call (priv stub records nothing) and a valid id reaching the priv
      recorder; mutant id regex removed must fail
    intent: >-
      Only root, through the verified-stage runner at the console or over SSH, can cancel;
      the client socket that any program running as you can reach still cannot.
  - id: AS-E3
    proves: [AS-M8]
    kind: offline
    command: Claude reads the docs diff against Change 5
    intent: >-
      The docs say how to clear a stuck request and find its id, that a cancelled request or
      one that expired without approval does not cost the hourly budget (so a looping program is limited only by one
      pending request at a time), which old records are cleaned up, what a rollback needs, and that a looping program still has to
      be stopped.
  - id: AS-E4
    proves: [AS-M1, AS-M2, AS-M6]
    kind: live
    command: >-
      After merge, operator make hub-deploy, then k3dm-verified-stage stage <commit> and the promote-authority reinstall
      through verified-stage (already pending from promote-mover). Operator in the hub pane runs k3dm-promote-client
      request for the current deploy/hub sha and release branch (channel cli), then
      /usr/local/libexec/k3dm/k3dm-verified-stage run <commit> k3dm-promote-authority cancel <id>;
      k3dm-promote-client show --id <id> says denied, reason cancelled; a second request is granted, then cancelled the
      same way. Claude reads the output read-only. No promote is run. The two cancelled records stay (see the rollback
      line in Change 5)
    intent: >-
      On the hub, you can clear a pending promote request with one sudo command through the
      verified runner and immediately make a new one.
interface:
  - hub_approval.Engine.cancel(id) -> {'id', 'state': 'denied'}
  - hub_approval.Engine.close_final(id, code) -> {'id', 'state': 'refused'}; code in MOVERS | {'already_spent'}
  - record reason 'cancelled'
  - k3dm-promote-daemon.py cancel <id>; k3dm-promote-authority cancel <id> (run through k3dm-verified-stage run)
```

## Pre-fix red record (Claude, m4-air, 2026-12-01)

At the base (`k3d-manager-v1.47.0`, after `371975de`):

- AS-N1: `Engine` has no `cancel` (the new test fails with `AttributeError`, the expected red); `deny` requires the
  request's nonce (`hub_approval.py:384-395`), which root does not hold.
- AS-N2: `_decide` never deletes a record.
- AS-N4: base counts every record created in the last hour (`hub_approval.py:330`); scratch proof above (`refused
  rate_limited` at t0+2703 s with three never-approved expired records).
- AS-N3: `test_e9_m10_n5_fresh_unconfirmed_push_final_is_not_noted` asserts the record keeps `push_at` while still
  readable through `begin_promote` (`test_promote_mover.py:1160-1163`), `test_e9_m11_…` asserts `approved` (`:639`),
  `test_e9_m16_recovery_at_authorized_sha_closes_approval` asserts `approved` (`:667`), and
  `test_e9_m10_fresh_refusal_is_noted_but_final_witness_is_not` asserts `reason is None` (`:877`); `_decide`'s request
  refuses any non-FINAL record with the same sha (`hub_approval.py:330`). The edited assertions are red on base.
- Fable's prototype of rev 1 (scratch, 2026-12-01): baseline 309 passed; with Changes 1-3, exactly those four existing
  tests failed. Claude runs each new and edited test against the base at verify time and pastes the failures.

## Worker definition of done

The three pytest files green (report pass/skip counts and each skip reason), `bats scripts/tests/bin/promote_authority.bats`
green, `make lint-python` and `shellcheck -S warning bin/k3dm-promote-authority` clean. For AS-N1..N3 show each new or
edited test red on the base commit and green after. No network. Do not commit; list the changed files in your last
message.

### Operator decisions (2026-12-01, "Go with your recommendations")

1. Cancel without the console: **yes**, over SSH with sudo, run through `k3dm-verified-stage run` (Change 4, Change 5).
2. 30-day retention: **yes**, closed records pruned after 30 days, with the exemption for unconsumed records carrying
   push evidence (Change 2).

3. Expired spam in the hourly budget: **(b)**, operator 2026-12-01 ("(b)", then "Both" when asked which open question):
   expired never-approved records stop counting (Change 2); the cancel does not touch expired records (Change 1). Accepted
   downside under Threat model, "Residual risk".

### Open questions for the operator (answered above)

3. **Expired spam still fills the hourly budget (new, rev 2).** A looping client requesting every 15 minutes leaves three
   expired, never-approved records that keep every new request `rate_limited` for the last 15 minutes of each hour, with
   no id in the message (proof above). Options:
   - **(a) root cancel also closes an expired, never-approved record** as `reason='cancelled'`, so it stops counting —
     recommended, and written into Change 1 as the default: the counting rule stays as it is and only root can use it;
   - (b) stop counting expired never-approved records in the hourly budget — removes the gap without a cancel, but it
     also lets a looping client request every 15 minutes without ever hitting the budget;
   - (c) no change; document the wait of up to 15 minutes.
   If (b) or (c) is chosen, Claude removes the third clause of Change 1, its mutants and the AS-M1/AS-M2 wording before
   dispatch. (Done in rev 3.)

### Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

1. Blocker, wrong existing test named, three more missing: **Files lists all four** with new assertions; the
   `RecordingEngine` gets an explicit `close_final`; pre-fix record corrected.
2. Blocker, prune failure after writes: **reproduced** (Proofs); pruning is best-effort (OSError swallowed per unlink,
   retried next request), directory fsync, no deletes on a refused request; AS-M3 and two mutants.
3. Expired spam still exhausts the budget: **reproduced**; Change 1 third clause as default; open question 3
   (superseded in rev 3).
4. Pending id not in `status`: **Change 5** says where the id comes from.
5. Cancel run from the checkout under sudo: **verified-stage form** in Change 5 and AS-E4; threat model says why;
   verified-stage and Makefile listed as unchanged readers.
6. "kept" wrong on a Refused close: **use `close_error.approval`**; mutants for both mappings.
7. Pruning could delete push evidence: **exemption** for FINAL unconsumed records with `push_at`; audit-log sentence
   softened.
8. Acceptance gaps: N4 became **AS-M7**; N1 reworded (deny needs the nonce); **AS-M8** (docs) and **AS-M9** (audit line)
   added; mutants for `OPS`, `close_final` clearing evidence, non-request pruning, and the bats id regex with a valid-id
   control.
9. Overlap on `hub-promote.md`: **removed** from Files; that text moved to `promote-authority.md`.
10. Rollback hazard: **line in Change 5**.
11. Cites: `:427` attributed to `witness()`; double and assert line numbers corrected.
12. Daemon `main()`: **guard relaxed for cancel**, `re.fullmatch`.
13. Bash wrapper: **no new shell variable** (What NOT to Do).
14. Clock jump: **doc line**.
15. Status line: `Intent approved: pending` kept; the gate refuses until approval.

### Rev 2 → rev 3 (operator open question 3 (b), 2026-12-01)

- Change 1: third clause (root cancel of an expired never-approved record) **removed**; FINAL records are never cancelled.
- Change 2: hourly count skips expired never-approved records (`approver is None`) as well as cancelled ones; approved
  records that lapse still count. Proved before and after in a scratch copy (Proofs).
- Residual risk paragraph added under Threat model; Change 5 docs lines updated.
- Acceptance: AS-M1, AS-M2, AS-M7 reworded; **AS-N4** added (red on base); mutants for the new skip replace the
  cancel-expired mutants; AS-E1 intent updated.

### Fable re-review, rev 3 → rev 4 (APPROVE WITH NITS, 2026-12-01)

1. AS-M8 and the AS-E3 intent did not cover the new doc line: **both now say** cancelled and expired-unapproved
   requests do not count and a looping client is limited only by one pending at a time.
2. Residual risk omitted the 3a draft that relies on the budget: **sentence added** (3a item 14 `:177`, Q3 `:418-422`,
   verified).
3. Bare `rate_limited` sources incomplete: **Change 5 adds** the same-sha and five-open-records cases.
4. Stale rev 1 → rev 2 disposition: **marked superseded**.
5. Failed-code case: **named in Change 2** (no `failed_attempts == 0` condition) and in AS-M2's test.
6. "State check dropped" mutant: **listed** in AS-E1 (already killed by `test_request_rate_limits`).
