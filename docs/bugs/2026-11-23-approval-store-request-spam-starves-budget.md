# Bug: approval store: same-uid request spam holds the pending slot and hourly budget; records never pruned

**Status:** OPEN — captured 2026-11-23; fix spec rev 1 written 2026-12-01 (Claude); Fable blind review pending; intents pending
**Priority:** P3
**Classified:** P2 by gemini-4-argon-medium, 2026-11-25 — same-uid request spam can exhaust the approval rate limit and leave final records unpruned, with local process termination or store cleanup as workarounds
**Triage:** carry → v1.47.0 — triage 2026-11-25, operator ("go with your recommendation"); was: next-minor → v1.47.0 candidate at the next /release-groom (operator, 2026-11-25); Argon blind classification, Claude verified
**Branch:** `k3d-manager-v1.47.0`
**Introduced by:** v1.45.0 plan 2a (approval store)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-01 (intents)
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run (vector store unavailable: cluster context missing); grep of docs/bugs for the key terms found no match
**Detected by:** v1.45.0 red-team gate, 2026-11-22, on `7dfb7238` — see [docs/issues/2026-11-23-v1.45.0-red-team.md](../issues/2026-11-23-v1.45.0-red-team.md)
**Severity:** denial of service on remote promotion; unbounded record growth.
**Findings:** Fable 7 (Low). Claude: plausible, P3.

## What is wrong

`scripts/lib/hub_approval.py:327-331`: one pending record, 3 per hour, 5 non-final. A same-uid process requesting every 15 minutes
keeps the operator's request `rate_limited`. Final records are never pruned; the daemon serves one client at a time.

## Fix direction

Approver-authenticated cancel of a pending record; prune final records by age; per-connection timeout.

## Fix spec — rev 1 (Claude, 2026-12-01)

**Approval:** operator 2026-12-01 — wave 2 ("Star wave 2"); the stuck-record part was chosen at the wave 1 approval
(2026-12-01, promote-mover open question 2: "Engine fix in wave 2 (Recommended)").
**Intent approved:** pending
**Repo / branch:** k3d-manager, task branch from `k3d-manager-v1.47.0` (base includes `371975de`, the promote-mover fix).
**Risk:** medium. It changes the root daemon's approval engine and adds one root-only action. No change to how a promote
moves `deploy/hub`, to TOTP, to the socket protocol or to the client.
Everything the worker needs is in this file.

### Threat model (settled before writing)

The socket admits only the operator uid (`k3dm-promote-daemon.py:296`), so the spammer is a process running as the
operator: in practice a buggy client loop (relay, alert hook, script) rather than an attacker. Malware as the operator is
already outside the authority's protection (`docs/howto/promote-authority.md:88`, "Runtime limits"). So the goal is
**recovery without root file surgery**, not blocking a hostile same-uid process: the operator can clear a held slot, a
cleared slot does not use up the hourly budget, closed records do not pile up, and a mover-final refusal closes its
engine record. A new socket operation would be reachable by the same spammer, so the cancel is **root-only**, run like
`reset-state` through `sudo`, never a socket op.

### Already fixed: per-connection timeout (no change)

`read_request` (`scripts/libexec/k3dm-promote-daemon.py:203-234`) already bounds a connection to 10 s with 5 s per
`recv`, and was the same at `7dfb7238` (the red-team commit). `test_stalled_client_does_not_block_next`
(`scripts/tests/bin/test_promote_daemon.py:362`) covers it. The serial daemon is documented in "Runtime limits". Nothing
to change; the bug's third fix direction is closed by this note.

### Change 1 — engine: a root cancel (`scripts/lib/hub_approval.py`)

- New public method `Engine.cancel(self, id)`, routed through `_call('cancel', id=id, actor='root')`. `_call` validates the
  id like the other id events (`_id`); no other arguments.
- In `_decide`, event `cancel`: allowed only when `state` is `pending`, or `approved` with `push_at is None`. Otherwise
  `expire(r)` and refuse `not_pending`. If `expire(r)` fires, refuse `expired`. On success set `state='denied'`,
  `reason='cancelled'`, leave every other field unchanged, `save(r)`, return `{'id': id, 'state': 'denied'}`.
- A record with `push_at` set is the mover's (Change 3), never cancelled.
- Add `'cancelled'` to the reason vocabulary in `_valid_record` (`hub_approval.py:101`), so the record re-validates.
- The audit line is written as for every event (`event: 'cancel'`, `actor: 'root'`).

### Change 2 — engine: a cancelled request does not use the hourly budget, and old closed records are pruned

In `_decide`, `event == 'request'` (`hub_approval.py:322-331`):

- The hourly count (`sum(x['created'] > now - 3600 ...) >= 3`) skips records whose `reason == 'cancelled'`. The pending
  check, the same-sha check and the cap of 5 open records are unchanged (a cancelled record is FINAL, so it is not open).
- **Pruning.** After the existing `expire` pass, every record that is in `FINAL` and has `created < now - 30 * 86400` is
  deleted, **except** the record with the highest serial (the number after `p` in the id). Records not in `FINAL` are
  never deleted, whatever their age. Keeping the newest record keeps the `state_lost` check working
  (`_locked`, `hub_approval.py:258-266`: records present with `serial.json` missing means state was lost).
- Deletion happens under the existing lock, after the writes of the same call, with `os.unlink` on
  `<state_dir>/<id>.json`. Add a `deletes` list next to `writes` in `_locked`; a pruned record is not written and deleted
  in the same call. A failed unlink raises `OSError`, which `_call` already maps to `Unknown('io')`; the request is then
  not granted. Pruned ids are not added to the audit (the audit already holds their history).
- The hourly and open counts use the records left after pruning (pruned records are all older than 30 days and FINAL,
  so the counts do not change).
- A `show`, `begin_promote` or other call on a pruned id gets the existing `not_found` refusal.

### Change 3 — engine and mover: a mover-final refusal closes the engine record (`hub_approval.py`, `scripts/lib/promote_mover.py`)

Today three paths in `promote()` (`promote_mover.py:439-486`) tell the client the approval is final while the engine record
stays `approved`, and with `push_at` set `expire()` never closes it (`hub_approval.py:315-320`), so a new request for that
sha is refused `rate_limited` forever and the record counts toward the cap of 5:

1. recover mode: `mover.witness(...)` raises `Refused` (`:455-458`);
2. `mover.move(...)` raises `Refused` with `approval == "final"` (the R8 shape, `:477-478`; raised at `:384` and `:427`);
3. `mover.move(...)` raises `already_spent` or `witness_conflict` (`:479-480`).

- New engine method `Engine.close_final(self, id, code)` via `_call('close_final', id=id, code=code)`. `_call` refuses
  `bad_input` unless `code` is a str in `MOVERS | {'already_spent'}`. In `_decide`: allowed only when `state == 'approved'`
  (with or without `push_at`); otherwise `expire(r)` and refuse `not_approved`. On success set `state='refused'`,
  `reason=code`, `refusals += 1`, **keep** `push_at` and `attempt` (evidence of the attempt), `save(r)`, return
  `{'id': id, 'state': 'refused'}`. No expiry check: a record with `push_at` set must close even after `expires`.
- In `promote()`, in each of the three paths, call `engine.close_final(id, exc.code)` before raising. If it succeeds,
  raise the same refusal as today (same code, same message, approval `"final"`). If it raises `hub_approval.Refused` or
  `hub_approval.Unknown`, raise the original code and message with approval `"kept"` (the engine record is still open,
  so "kept" is the truth). Do not call `note_refusal` in these paths (unchanged).
- The authorization-error path (`:476`, the engine itself refused `authorize_push`) and the `bad_input` path are unchanged.
- No migration: the remote promote has never moved live, so no stuck record exists on the hub.

### Change 4 — the root action (`scripts/libexec/k3dm-promote-daemon.py`, `bin/k3dm-promote-authority`)

- Daemon `main()`: new action `cancel` taking the approval id as the positional argument (today `directory`). Validate it
  with `hub_approval.ID` before building the engine; a bad id exits non-zero with no state change. Build the engine as
  `serve` does (`secrets(...)`, `under(root, ROOT + "/state")`, `SystemClock`, `config["operator_ids"]`) and call
  `engine.cancel(id)`. Print one line to stdout: `cancelled <id>` on success, or `refused <code>` / `unknown <code>`
  (exit 1) on `Refused` / `Unknown`. Put the logic in a function `cancel(root, config, id, engine_factory, out)` so the
  tests call it without `main()`.
- `cancel` is **not** added to `OPS` (`:38-45`): the socket keeps refusing it as `bad_input`.
- `bin/k3dm-promote-authority`: new case `cancel)`: exactly one argument matching `^p[0-9]+-[0-9a-f]{8}$`, else `die`;
  then `priv "$py" -IS "$daemon" cancel "$1"; exit`. No console or tmux check (the operator must be able to clear a slot
  over SSH; `sudo` is the gate). Add `cancel` to the `die` list of expected actions (`:56`).

### Change 5 — docs

- `docs/howto/promote-authority.md` "Runtime limits": a held pending slot is cleared with
  `k3dm-promote-authority cancel <id>` (the id is in the `rate_limited` message and in `status`); a cancelled request
  does not count toward the 3-per-hour budget; closed records older than 30 days are pruned on the next request (the
  newest is always kept; the audit log keeps the history); a looping client must still be stopped, because a cancel does
  not stop it requesting again.
- `docs/howto/hub-promote.md`: in the refusal / troubleshooting part, `rate_limited` with a pending id → cancel as
  above; a final mover refusal now closes the approval record (`show` says `refused` with the reason).

### What NOT to Do

- Touch only the files in the Files table.
- No new socket operation; do not change `OPS`, `read_request`, `bin/k3dm-promote-client` or the wire format.
- Do not change TOTP, the relay signature, `approve`, `deny`, `authorize_push`, `commit_moved`, `finish_unmoved`,
  `note_refusal`, or how `move()` / `witness()` decide.
- Never delete a record that is not FINAL, or the newest record. Never prune from any event other than `request`.
- Do not change the hourly limit (3), the open cap (5), the 900 s expiry or the 30-day age.
- Do not edit the hub, the state directory or any installed file. No network in tests. Do not commit; Claude commits and
  lands.

### Files

| File | Change |
|---|---|
| `scripts/lib/hub_approval.py` | Changes 1-3: `cancel`, `close_final`, budget skip, pruning, `deletes` in `_locked`, `'cancelled'` reason |
| `scripts/lib/promote_mover.py` | Change 3: `close_final` in the three final paths of `promote()` |
| `scripts/libexec/k3dm-promote-daemon.py` | Change 4: `cancel` action and function |
| `bin/k3dm-promote-authority` | Change 4: `cancel)` case, `die` list |
| `scripts/tests/bin/test_hub_approval.py` | new tests (E1) |
| `scripts/tests/bin/test_promote_mover.py` | new tests (E1); edit the engine doubles at `:756`, `:843`, `:1136` (and the name loop at `:795` if a test needs it) to record `close_final`; edit `test_e7_m9_n8_unconfirmed_branch_push_shapes_never_write_tag_or_marker` (`:1083-1166`): it now expects `engine.calls == ["begin_promote", "authorize_push", "close_final"]` and reads the record with `inner.show(id)` (state `refused`, reason `deploy_moved`, `push_at` and `attempt` kept) instead of `begin_promote` |
| `scripts/tests/bin/test_promote_daemon.py` | new tests (E2) |
| `scripts/tests/bin/promote_authority.bats` | new tests (E2): `cancel` argument check |
| `docs/howto/promote-authority.md`, `docs/howto/hub-promote.md` | Change 5 |

### Contract readers

The approval record (`<state>/<id>.json`: `state`, `reason`, presence of the file) and the engine method set. Grep of
`scripts/`, `bin/` for `hub_approval`, `reason`, `.json` record reads, `begin_promote`, 2026-12-01:

- **writer:** `scripts/lib/hub_approval.py` `_locked` / `_replace` — edited (adds `deletes`).
- **reader:** `hub_approval.py` `_valid_record` (`:88-104`) — edited (`'cancelled'`); `show` (`:176-188`) — unchanged,
  returns `reason` as stored; `_refusal_approval` (`:190-197`) — unchanged (a deleted record reads as `final`).
- **reader:** `scripts/libexec/k3dm-promote-daemon.py` `status()` (`:170-194`) globs `p*.json` and calls `show` for each —
  unchanged; pruned files simply drop out.
- **reader:** `bin/k3dm-promote-client` `KEYS["show"]` — unchanged (no new field; `reason` already passes through).
- **reader:** `bin/k3dm-hub-promote:370,387` reads `approval` kept/final — unchanged meaning; Change 3 makes "final" true
  in the engine too, and "kept" on a failed close.
- **caller:** `scripts/lib/promote_mover.py` `promote()` — edited (calls `close_final`).
- **tests:** `test_hub_approval.py`, `test_promote_mover.py` (engine doubles, `:1083-1166`), `test_promote_daemon.py`,
  `promote_authority.bats`. `verified_stage.bats` mentions `hub_approval` only as an installed path — unchanged.

### Acceptance

```yaml
must:
  - id: AS-M1
    text: Engine.cancel(id) closes a pending record, or an approved record with push_at null, as state denied with reason cancelled; the record re-validates on the next read
  - id: AS-M2
    text: after a cancel of the pending record, a new request for a different sha is granted (not rate_limited), and a cancelled record is not counted in the 3-per-hour budget; an operator-denied or expired record still is
  - id: AS-M3
    text: a request deletes FINAL records created more than 30 days ago, never a non-FINAL record of any age, never a FINAL record 29 days old, and never the record with the highest serial
  - id: AS-M4
    text: each of the three final paths in promote() calls close_final, and afterwards show(id) says state refused with the mover's code as reason, push_at and attempt kept; a new request for that sha is then granted
  - id: AS-M5
    text: if close_final raises, promote() raises the original code and message with approval kept
  - id: AS-M6
    text: k3dm-promote-authority cancel <id> runs the daemon's cancel action under sudo and prints cancelled <id>; a malformed id is refused before sudo; the socket still answers an op "cancel" with bad_input
must_not:
  - id: AS-N1
    text: a pending record can only leave the pending slot by expiry (no cancel exists) (red on the base commit)
  - id: AS-N2
    text: a FINAL record older than 30 days survives a request (red on the base commit)
  - id: AS-N3
    text: after an R8 refusal (deploy_moved, approval final, push_at set) the engine record stays approved and a new request for that sha is refused rate_limited (red on the base commit)
  - id: AS-N4
    text: Engine.cancel closes a record whose push_at is set (red on the base commit, which has no cancel; the new test asserts not_pending and the record unchanged)
evidence:
  - id: AS-E1
    proves: [AS-M1, AS-M2, AS-M3, AS-M4, AS-M5, AS-N1, AS-N2, AS-N3, AS-N4]
    kind: offline
    command: >-
      Claude on m4, clean env, PYTHONDONTWRITEBYTECODE=1: python3 -m pytest -q scripts/tests/bin/test_hub_approval.py
      scripts/tests/bin/test_promote_mover.py scripts/tests/bin/test_promote_daemon.py and make lint-python. The new
      tests are red on the base commit. Mutants, each must fail a test: the budget skip of cancelled removed; the 30-day
      cut changed to 29; the keep-newest guard removed; the FINAL guard on pruning removed; close_final keeps state
      approved; each of the three close_final calls in promote() removed (three mutants); the kept-on-close-failure
      branch made final; cancel allowed when push_at is set
    intent: >-
      Pending operator approval. The tests fail if a cancel stops working or can close an approval that is already
      pushing, if a cancelled request still uses the hourly budget, if pruning deletes an open, recent or newest
      record, or if a promote that ends "approval closed" leaves the record open and blocks the next request.
  - id: AS-E2
    proves: [AS-M6]
    kind: offline
    command: >-
      Claude on m4: the new test_promote_daemon.py tests run the cancel function against a real state directory in a
      temporary root (as test_reset_state_keeps_creds_and_mirror does) and send op cancel through the test socket
      (bad_input); bats scripts/tests/bin/promote_authority.bats under bash 5 and bash 3.2 shows a malformed id refused
      with no sudo call (priv stub records nothing)
    intent: >-
      Pending operator approval. Only root at the console or over SSH with sudo can cancel; the client socket that any
      program running as you can reach still cannot.
  - id: AS-E3
    proves: [AS-M6]
    kind: offline
    command: Claude reads the docs diff against Change 5
    intent: >-
      Pending operator approval. The docs say how to clear a stuck request, that it does not cost the hourly budget,
      that old records are cleaned up, and that a looping program still has to be stopped.
  - id: AS-E4
    proves: [AS-M1, AS-M2, AS-M6]
    kind: live
    command: >-
      After merge, operator make hub-deploy and the promote-authority reinstall (already pending from promote-mover):
      operator in the hub pane runs k3dm-promote-client request for the current deploy/hub sha and release branch
      (channel cli), then k3dm-promote-authority cancel <id>; k3dm-promote-client show --id <id> says denied, reason
      cancelled; a second request is granted, then cancelled the same way. Claude reads the output read-only. No promote
      is run
    intent: >-
      Pending operator approval. On the hub, you can clear a pending promote request with one sudo command and
      immediately make a new one.
interface:
  - hub_approval.Engine.cancel(id) -> {'id', 'state': 'denied'}
  - hub_approval.Engine.close_final(id, code) -> {'id', 'state': 'refused'}; code in MOVERS | {'already_spent'}
  - record reason 'cancelled'
  - k3dm-promote-daemon.py cancel <id>; k3dm-promote-authority cancel <id>
```

### Pre-fix red record (Claude, m4-air, 2026-12-01)

At the base (`k3d-manager-v1.47.0`, after `371975de`): `Engine` has no `cancel` or `close_final` (AS-N1, AS-N4 red: the
attribute does not exist); `_decide` never deletes a record (AS-N2 red); `test_e7_m9_n8_unconfirmed_branch_push_shapes_never_write_tag_or_marker`
asserts the record keeps `push_at` while still `approved` (`test_promote_mover.py:1158-1160`), and `_decide`'s request
refuses any non-FINAL record with the same sha (`hub_approval.py:330`), so AS-N3 is red by construction.

### Worker definition of done

The three pytest files green (report pass/skip counts and each skip reason), `bats scripts/tests/bin/promote_authority.bats`
green, `make lint-python` and `shellcheck -S warning bin/k3dm-promote-authority` clean. For AS-N1..N4 show each new test
red on the base commit and green after. No network. Do not commit; list the changed files in your last message.

### Open questions for the operator

1. **Cancel without the console.** Allow `k3dm-promote-authority cancel` over SSH with `sudo` (recommended: clearing a
   stuck slot is low risk and you are often remote), or require the physical console like `enrol`?
2. **30-day retention.** Prune closed records after 30 days (recommended; the audit log keeps the history), or longer?
