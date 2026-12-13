# Hermes says "resolved" and withdraws a repair while the fault is still there

**Status:** OPEN — fix spec rev 1 DRAFT, 2026-12-12 (Claude); proven offline on a prototype (12 new tests, 16 mutants); blind reviews, policy answers and intents pending
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.0 (operator, 2026-12-12)
**Branch:** `k3d-manager-v1.50.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium (changes what Hermes posts and which buttons stay valid; executes nothing new, every repair still needs a human press and passes the same `approve()` checks)
**Waiting on:** operator decision — since 2026-12-12 (policy questions 1-7 below)
**Prior art:** `docs/bugs/2026-11-18-hermes-resolve-during-approval-resample-skips-withdraw.md`, `docs/bugs/2026-11-08-hermes-resolved-message-names-no-sensors.md` (grep on "withdraw") — same area, different cause from their titles, not read in full; `make find-similar-docs` not run

## What happened

Reported by the operator 2026-12-12 ("there are two requests that I missed"). Read from the hub's Hermes log and state, read-only.

Two node-exporter pods kept a stale node address after the hub nodes came back. The `hostnet_drift` sensor was `degraded` with
the same 2 pods in every reading from 2026-12-10 20:09Z to 2026-12-12 about 12:02Z, 40 hours. Slack said:

| UTC | Slack | `hostnet_drift` | `ci` |
|---|---|---|---|
| 12-10 20:09 | nothing | degraded, 2 pods | healthy |
| 12-11 19:28 | incident, repair r8 offered | degraded, 2 pods | went red |
| 12-11 20:41 | "resolved ... without a repair. Withdrawn: r8 ... Nothing to approve" | **still degraded, 2 pods** | went green |
| 12-12 04:19 | incident, r8 offered | degraded, 2 pods | went red |
| 12-12 04:46 | "resolved ... Withdrawn: r8" | **still degraded, 2 pods** | went green |
| 12-12 05:01 | incident, r8 offered | degraded, 2 pods | went red |
| 12-12 12:01 | r8 approved and executed (rc 0), pods recreated 12:02 | healthy from 12:12 | red |

## Cause (code read at `2e2fe79e`)

- An incident needs two different degraded sensors (`scripts/lib/hermes/correlator.py`, `active = len(contributors) >= 2`). The drift alone
  opened nothing, so the repair was first offered 23 hours late, when an unrelated CI failure supplied the second sensor.
- When CI turned green, one sensor was left, so the incident "resolved". `bin/k3dm-hermes:280-290` then clears every pending repair and replaces
  the correlator's text, which would have said `Still degraded: hostnet_drift`, with "Nothing to approve".
- The two-sensor rule itself is documented (`docs/guides/hermes.md`, Correlation and reporting). A false "resolved" is not.

## Fix options (for triage)

1. On resolve, withdraw only repairs whose own condition no longer holds; keep the others open, and name in the message what is still degraded.
2. Offer an allowlisted repair as soon as its own sensor has been degraded past its debounce, without waiting for a second, unrelated sensor. This changes the documented
   two-sensor rule for repairs only; ordinary single-sensor problems stay silent.

## Operator decision (2026-12-12)

Claude asked: "Do you want me to write the fix spec for this Hermes bug with both changes, include it in v1.50.0, get it reviewed by Fable
and Astra, and send you the intents?" Operator: "approved. for such approval happen can we delivere a text message to me?"

This approves writing the spec with both fix options. It does not approve the evidence intents or a dispatch. The text message is a new
request; its policy choices (route, night hours, reminders) are asked before that part is specified.


## Fix spec (rev 1)

Both fixes are one change because they share one piece of state: whether the operator has been shown a repair, and under which button nonce.
Out of scope: text messages and iMessage (separate operator question). The one place a notification for a newly offered repair
belongs is `_mark_announced` in `bin/k3dm-hermes`: it returns the repairs shown for the first time, after the card is posted. Nothing is built there.

### Before You Start

Read `CLAUDE.md`, this whole doc, `bin/k3dm-hermes` (`_run_cycle`, `_drain_approvals`, `_poll_cycle`, CLI `approve`),
`scripts/lib/hermes/repairs.py` (`propose`, `approve`), `scripts/lib/hermes/correlator.py`, `scripts/lib/hermes/approvals.py`,
`workers/slack-relay/index.js:250-310` (read only; it does not change), `scripts/tests/hermes/test_hermes.py:1470-1520`, `test_approvals.py:160-215`.
Stay on `k3d-manager-v1.50.0`. Policy questions 1-4 must be answered and recorded verbatim before dispatch; the code below ships with `STANDALONE = r2, r8` and each answer only adds keys.

### Design decisions (each from the code, base `19a401b2`)

1. **A repair-only card posts once.** Today `propose()` rebuilds `pending[action_id]` on every poll (`repairs.py:349-373`, 30 minute TTL renewed while the condition holds)
   and a card is only built for an `incident` or `escalation` event (`bin/k3dm-hermes:297-304`), so a repair outside an incident is never shown.
   Each pending entry now carries `announced` and `nonce`; `propose()` copies both from the entry of the same action id while it has not expired.
   `_post_event` sets `announced` only after a post succeeded (a failed post is retried on the next poll). A new event kind `repair` is built when
   the correlator has no event this cycle and a proposal is not announced and its key is in `STANDALONE`. An entry that lapsed (past `expires_at`) and
   returns is a new offer: new nonce, `announced` false, posted again. The incident card still lists every current proposal as today (`:297-304`), with the same nonce
   as the earlier card; no second repair-only card follows it, because those entries are already announced.
2. **Nonce per proposal, not per incident.** `_drain_approvals` compared `item["nonce"]` with `state["incident_nonce"]` (`:329`), which is created on incident or escalation (`:274`)
   and removed on resolve (`:278`), so every button died with the incident. It now compares with the proposal's own nonce (`secrets.token_hex(8)`, 16 hex digits, the shape
   `approvals.py:18` and the relay `index.js:5` accept). The relay is unchanged: it only checks the shape and stores the value (`index.js:258-305`).
   A nonce lives as long as the proposal stays pending; a withdrawn proposal is removed from `pending_repairs`, so its buttons hit "unknown approval" and are dropped,
   and a later proposal with the same action id gets a new nonce, so an old button cannot approve it. `interactive_blocks` puts each proposal's own nonce in its buttons
   (`approvals.py:62-66`). Not weakened: expiry (`repairs.py:57`, `approve` `:399`), Hermes revision, deploy-ref (r9), precondition, command and records-digest checks, the
   attempt check (`:397`) and the approver allowlist and re-auth (relay) are untouched. One deliberate change: an escalation no longer invalidates earlier cards' buttons for a repair that is still pending (policy question 7).
3. **Resolve withdraws only what cleared.** New `repairs.fault_state(key, ...)` returns `holds` (precondition true), `unknown` (precondition false and a sensor in the repair's `reads` has no data)
   or `cleared` (precondition false, every `reads` sensor reported). New `repairs.reconcile` sorts pending entries: `holds` kept, `unknown` unconfirmed, `cleared` withdrawn and removed,
   anything past `expires_at` and not holding dropped without a message. At resolve (`_run_cycle`, replaces `:275-290`):
   - kept repairs are refreshed by `propose()` (new digest and expiry, same nonce) and shown on the resolved card with their buttons and the usual "Recommended" lines;
   - a no-data repair is **not** called cleared: it stays pending, is **not** renewed (its precondition is false, so `propose()` skips it), carries no buttons, and expires at its original `expires_at` (at most 30 minutes).
     The message says "Cannot confirm cleared", lists the sensors with no data (the correlator's own `No data:` line is kept), and does not say "Nothing to approve". A press on an old button
     is refused by `approve()` ("precondition no longer holds") unless the condition holds again on the re-check;
   - the text is the correlator's own text (which carries `Cleared:`, `Still degraded:`, `No data:`) plus the withdrawn, pending and unconfirmed lines. Only when every pending repair cleared is the old wording kept
     (tests at `test_hermes.py:1470-1505` pass unchanged), and it now also names what is still degraded: `Still degraded: <sensors> (nothing is offered for it).`
   - the correlator's resolved event gains `still_degraded` and `no_data` lists (additive).
   - r7 under this rule: Vault sealed (known) is `cleared` so it is withdrawn; Vault state unknown is `unknown`, so it is kept without buttons and cannot be approved. It is never offered with buttons while the seal is sealed or unknown.
4. **What "one attempt" means without an incident.** `approve()` still records the key in `repairs_attempted_this_incident` (`repairs.py:429`) and `propose()` still skips recorded keys (`:357`). The record now ends when the
   repair's fault is seen `cleared` (precondition false and every sensor it reads reporting): in `propose()` when no incident is active, and at resolve in `_run_cycle`. `unknown` and `holds` keep it. So a failed repair is
   not offered or run again while its fault stays (with or without an incident, and after an incident resolves, which used to clear the whole list, `:277`). When the fault clears and later returns it is a new episode and is offered again;
   nothing runs without a new human approval. During an active incident the old rule is unchanged (the list only changes at resolve).
5. **A standalone repair whose fault clears gets an honest closing message.** With no incident active, `_poll_cycle` reconciles each cycle; an announced repair that is now `cleared` (or lapsed) is removed and one `repair` event says:
   `Hermes repair closed at HH:MMZ: <id> (<name>). Its condition no longer holds on the latest readings (or the offer lapsed); nothing was run. Old buttons are refused.` A repair that was never shown is removed silently.
   Reconcile runs only from the poll (`withdraw_on_resolve=True`), never from an approval re-sample.
6. **Per repair, what changes when it can be offered alone** (preconditions at `repairs.py:108-251`, debounce in `sensors.py`):

   | Repair | Fault and own debounce | Alone today | Shipped in `STANDALONE` | Note |
   |---|---|---|---|---|
   | r1 restart webhook | `eso` and `data_layer` both `unknown` with "source unavailable", plus `repair_debounce.r1 > 1` (`:108`, `:335`) | never: unknown sensors never count toward an incident (`correlator.py:18`) | no, question 1 | the fault is `unknown`, not `degraded`; the webhook detector pages separately |
   | r2 kick port-forward | `reachability` single-service degraded (threshold 2, `sensors.py:535`), substrate healthy, one mapped host | needs a second sensor | yes | reversible, one LaunchAgent |
   | r3 refresh edge | `reachability` edge-down degraded and in two cycles of history (`:127`) | needs a second sensor | no, question 3 | an uplink or Wi-Fi loss can be what is wrong |
   | r4 rerun CI | `ci` degraded (threshold 1, `sensors.py:1113`) with timed_out, cancelled or stuck (`:134`) | needs a second sensor | no, question 2 | CI goes red often; rerun spends Actions minutes |
   | r5 quarantine ACG | `kine` degraded, `state.db` at least 8 GiB, stale registration (`:142`) | needs a second sensor | no, question 4 | pauses GitOps reconciliation |
   | r6 restart K3s | `kine` degraded and compaction stalled (`:185`) | needs a second sensor | no, question 4 | not reversible, brief API outage |
   | r7 signing restore | `eso` degraded, at most 2 not synced incl. cosign key, Vault healthy and unsealed, two cycles (`:195`) | needs a second sensor | no, question 3 | Vault guard unchanged; ESO lags right after an unseal |
   | r8 recycle drifted pods | `hostnet_drift` degraded (threshold 2 means degraded on the second reading, `sensors.py:866`), a DaemonSet pod (`:213`) | needs a second sensor (this bug) | yes | reversible |
   | r9 reapply ApplicationSets | `values_branch` degraded, stale refs (`:224`) | needs a second sensor | no, question 4 | not reversible; every app re-targets |
   | r10 delete superseded Jobs | `superseded_jobs` degraded (`:251`) | needs a second sensor | no, question 4 | not reversible; named Jobs only |

   A repair outside `STANDALONE` behaves exactly as today: pending silently, shown on an incident card, kept or withdrawn at resolve by rules 3 and 4.
7. **Approval re-sample and the related P3** (`docs/bugs/2026-11-18-hermes-resolve-during-approval-resample-skips-withdraw.md`). `_drain_approvals` (`:333`) and CLI `approve` (`:1189`, `:1192`) still call `_run_cycle` without
   `withdraw_on_resolve`, so a resolve seen there is still consumed, no resolved note is posted, and nothing is withdrawn there; `test_resolved_keeps_pending_on_approval_resample` stays as it is and passes (mutant M13). Status of that bug after this fix: **root cause unchanged** (the event is still consumed on a re-sample),
   **symptom reduced**: incident state is inactive afterwards, so the next poll reconciles and withdraws repairs that cleared with the honest closing message, and repairs that still hold keep working buttons (before, the incident nonce was removed at that resolve and every button died).
   Pinned by `test_resample_that_consumes_the_resolve_is_swept_on_the_next_poll`. Not fixed: the missing "resolved" note itself.

### Change 1: `scripts/lib/hermes/repairs.py`

Six edits. Apply each old block exactly once.

Replace exactly this (scripts/lib/hermes/repairs.py, edit 1):

```python
import os
import re
from datetime import datetime, timedelta, timezone
from pathlib import Path
```

with exactly this:

```python
import os
import re
import secrets
from datetime import datetime, timedelta, timezone
from pathlib import Path
```

Replace exactly this (scripts/lib/hermes/repairs.py, edit 2):

```python
R10_NAME = re.compile(r"[a-z0-9]([-a-z0-9]*[a-z0-9])?")
PROPOSAL_TTL = timedelta(minutes=30)
```

with exactly this:

```python
R10_NAME = re.compile(r"[a-z0-9]([-a-z0-9]*[a-z0-9])?")
PROPOSAL_TTL = timedelta(minutes=30)
STANDALONE = frozenset(("r2", "r8"))
```

Replace exactly this (scripts/lib/hermes/repairs.py, edit 3):

```python


def _evidence(records, key):
    relevant = {"r1": ("eso", "data_layer"), "r2": ("reachability", "node_pressure", "data_layer"),
```

with exactly this:

```python


def fault_state(key, records, history, state):
    """holds: the repair's condition is true; unknown: a sensor it reads has no data; cleared: neither."""
    repair = REPAIRS[key]
    if repair["precondition"](records, history, state):
        return "holds"
    if any(_status(records, name) == "unknown" for name in repair["reads"]):
        return "unknown"
    return "cleared"


def reconcile(records, state):
    """Drop pending repairs whose fault is cleared or whose proposal lapsed; keep the rest."""
    history = state.get("correlation_history", [])
    pending = state.setdefault("pending_repairs", {})
    result = {"kept": [], "unconfirmed": [], "withdrawn": [], "expired": []}
    for action_id, proposal in list(pending.items()):
        key = proposal.get("key")
        found = fault_state(key, records, history, state) if key in REPAIRS else "cleared"
        if found == "holds":
            result["kept"].append(proposal)
        elif _expired(proposal):
            pending.pop(action_id)
            result["expired"].append(proposal)
        elif found == "unknown":
            result["unconfirmed"].append(proposal)
        else:
            pending.pop(action_id)
            result["withdrawn"].append(proposal)
    return result


def _evidence(records, key):
    relevant = {"r1": ("eso", "data_layer"), "r2": ("reachability", "node_pressure", "data_layer"),
```

Replace exactly this (scripts/lib/hermes/repairs.py, edit 4):

```python
    pending = state.setdefault("pending_repairs", {})
    attempted = state.setdefault("repairs_attempted_this_incident", [])
    proposals = []
    for key, repair in REPAIRS.items():
```

with exactly this:

```python
    pending = state.setdefault("pending_repairs", {})
    attempted = state.setdefault("repairs_attempted_this_incident", [])
    if not state.get("incident_active"):
        attempted[:] = [key for key in attempted
                        if fault_state(key, records, history, state) != "cleared"]
    proposals = []
    for key, repair in REPAIRS.items():
```

Replace exactly this (scripts/lib/hermes/repairs.py, edit 5):

```python
        proposed_at = timestamp()
        action_id = f"{key}-" + hashlib.sha1((key + command).encode()).hexdigest()[:8]
        proposal = {"action_id": action_id, "key": key, "name": repair["name"],
                    "command": command, "blast_radius": repair["blast_radius"],
```

with exactly this:

```python
        proposed_at = timestamp()
        action_id = f"{key}-" + hashlib.sha1((key + command).encode()).hexdigest()[:8]
        earlier = pending.get(action_id) or {}
        if not earlier.get("nonce") or _expired(earlier):
            earlier = {}
        proposal = {"action_id": action_id, "key": key, "name": repair["name"],
                    "command": command, "blast_radius": repair["blast_radius"],
```

Replace exactly this (scripts/lib/hermes/repairs.py, edit 6):

```python
                    "deploy_hub_revision": (_git_revision("refs/remotes/origin/deploy/hub")
                                             if key == "r9" else ""),
                    "evidence": _evidence(records, key)}
        pending[action_id] = proposal
        proposals.append(proposal)
```

with exactly this:

```python
                    "deploy_hub_revision": (_git_revision("refs/remotes/origin/deploy/hub")
                                             if key == "r9" else ""),
                    "evidence": _evidence(records, key),
                    "nonce": earlier.get("nonce") or secrets.token_hex(8),
                    "announced": bool(earlier.get("announced"))}
        pending[action_id] = proposal
        proposals.append(proposal)
```

### Change 2: `scripts/lib/hermes/correlator.py` (resolved event gains two lists)

Replace exactly this (scripts/lib/hermes/correlator.py, edit 1):

```python
            state["incident_active"] = False
            state["incident_sensors"] = []
            return {"kind": "resolved", "sensors": [], "text": text}
        return None
```

with exactly this:

```python
            state["incident_active"] = False
            state["incident_sensors"] = []
            return {"kind": "resolved", "sensors": [], "text": text,
                    "still_degraded": degraded_now, "no_data": no_data}
        return None
```

### Change 3: `scripts/lib/hermes/approvals.py` (each button carries its proposal's nonce)

Replace exactly this (scripts/lib/hermes/approvals.py, edit 1):

```python
    blocks = [{"type": "section", "text": {"type": "mrkdwn", "text": message[:2900]}}]
    for item in proposals:
        value = f"{item['action_id']}|{nonce}"
        detail = f"*{item['name']}* (`{item['action_id']}`)\nBlast radius: {item['blast_radius']}"
        if item.get("approve_when") and item.get("if_ignored"):
```

with exactly this:

```python
    blocks = [{"type": "section", "text": {"type": "mrkdwn", "text": message[:2900]}}]
    for item in proposals:
        value = f"{item['action_id']}|{item.get('nonce') or nonce}"
        detail = f"*{item['name']}* (`{item['action_id']}`)\nBlast radius: {item['blast_radius']}"
        if item.get("approve_when") and item.get("if_ignored"):
```

### Change 4: `bin/k3dm-hermes`

Replace exactly this (bin/k3dm-hermes, edit 1):

```python


def _run_cycle(state, status_runner=None, may_rotate=False, now=None, state_path=None,
               withdraw_on_resolve=False):
```

with exactly this:

```python


def _proposal_names(items):
    return ", ".join(f"{item['action_id']} ({item['name']})" for item in items)


def _repair_lines(proposals):
    return "\n".join(f"Approve with: bin/k3dm-hermes approve {item['action_id']} ({item['command']})\n"
                     f"Recommended: Approve — {item['approve_when']}. If you do nothing: {item['if_ignored']}."
                     for item in proposals)


def _resolved_text(event, attempted, kept, unconfirmed, withdrawn):
    still = event.get("still_degraded") or []
    if not kept and not unconfirmed:
        tail = "after repair " + ", ".join(attempted) if attempted else "without a repair"
        text = (f"Hermes incident resolved at {timestamp()[11:16]}Z {tail}. "
                f"Withdrawn: {_proposal_names(withdrawn)}.")
        if still:
            text += f" Still degraded: {', '.join(still)} (nothing is offered for it)."
        return text + " Nothing to approve; old buttons are refused."
    lines = [event["text"]]
    if withdrawn:
        lines.append(f"Withdrawn (condition cleared): {_proposal_names(withdrawn)}. Old buttons are refused.")
    if kept:
        lines.append("Still pending (its condition still holds):\n" + _repair_lines(kept))
    if unconfirmed:
        lines.append(f"Cannot confirm cleared (a sensor it reads has no data): {_proposal_names(unconfirmed)}. "
                     "Not renewed and not offered again; each is refused unless its condition holds on re-check, "
                     "and expires at " + ", ".join(sorted({item["expires_at"][11:16] + "Z" for item in unconfirmed})) + ".")
    return "\n".join(lines)


def _repair_event(records, fresh, closed):
    lines = []
    if closed:
        lines.append(f"Hermes repair closed at {timestamp()[11:16]}Z: {_proposal_names(closed)}. "
                     "Its condition no longer holds on the latest readings (or the offer lapsed); "
                     "nothing was run. Old buttons are refused.")
    if fresh:
        evidence = "; ".join(item["evidence"] for item in fresh if item.get("evidence"))
        lines.append("Hermes repair available, no incident open: "
                     f"{_proposal_names(fresh)}. {evidence}\n"
                     "Pending allowlisted repairs:\n" + _repair_lines(fresh))
    sensors = sorted({name for item in fresh for name in repairs.REPAIRS[item["key"]]["reads"]
                      if repairs._status(records, name) == "degraded"})
    event = {"kind": "repair", "sensors": sensors, "text": "\n".join(lines)}
    if fresh:
        event["proposals"] = fresh
    return event


def _mark_announced(state, event):
    """Mark the repairs a posted card showed; return those shown for the first time.

    A notification for a newly offered repair (text message) would be sent from the caller of this function.
    """
    shown = []
    for item in event.get("proposals", []):
        entry = state.get("pending_repairs", {}).get(item["action_id"])
        if entry is not None and not entry.get("announced"):
            entry["announced"] = True
            shown.append(entry)
    return shown


def _post_event(state, event, relay, drain_url):
    if drain_url and event.get("proposals"):
        blocks = interactive_blocks(event["text"], event["proposals"], event.get("nonce", ""))
        posted = post_interactive(relay, event["text"], blocks) or post_summary(relay, event["text"])
    else:
        posted = post_summary(relay, event["text"])
    if posted:
        _mark_announced(state, event)
    return posted


def _run_cycle(state, status_runner=None, may_rotate=False, now=None, state_path=None,
               withdraw_on_resolve=False):
```

Replace exactly this (bin/k3dm-hermes, edit 2):

```python
    if event and event["kind"] == "resolved":
        attempted = list(state.get("repairs_attempted_this_incident", []))
        state["repairs_attempted_this_incident"] = []
        state.pop("incident_nonce", None)
    withdrawn = []
    if event and event["kind"] == "resolved" and withdraw_on_resolve:
        withdrawn = [item for item in state.get("pending_repairs", {}).values()
                     if not repairs._expired(item)]
        state["pending_repairs"] = {}
        proposals = []
        if withdrawn:
            names = ", ".join(f"{item['action_id']} ({item['name']})" for item in withdrawn)
            tail = "after repair " + ", ".join(attempted) if attempted else "without a repair"
            event["text"] = (f"Hermes incident resolved at {timestamp()[11:16]}Z {tail}. "
                             f"Withdrawn: {names}. Nothing to approve; old buttons are refused.")
    else:
        proposals = repairs.propose(records, state)
    automatic = repairs.auto_remediate_kine(
```

with exactly this:

```python
    if event and event["kind"] == "resolved":
        attempted = list(state.get("repairs_attempted_this_incident", []))
        history = state.get("correlation_history", [])
        state["repairs_attempted_this_incident"] = [
            key for key in attempted if repairs.fault_state(key, records, history, state) != "cleared"]
        state.pop("incident_nonce", None)
    closed = []
    if event and event["kind"] == "resolved" and withdraw_on_resolve:
        result = repairs.reconcile(records, state)
        proposals = repairs.propose(records, state) if result["kept"] else []
        if result["withdrawn"] or result["kept"] or result["unconfirmed"]:
            event["text"] = _resolved_text(event, attempted, proposals, result["unconfirmed"],
                                           result["withdrawn"])
        if proposals:
            event["proposals"] = proposals
    else:
        if withdraw_on_resolve and not state.get("incident_active"):
            result = repairs.reconcile(records, state)
            closed = [item for item in result["withdrawn"] + result["expired"] if item.get("announced")]
        proposals = repairs.propose(records, state)
    automatic = repairs.auto_remediate_kine(
```

Replace exactly this (bin/k3dm-hermes, edit 3):

```python
        event["text"] += "\nAutomatic Kine guard: " + automatic["outcome"]
    if event and event["kind"] in ("incident", "escalation") and proposals:
        lines = [f"Approve with: bin/k3dm-hermes approve {item['action_id']} ({item['command']})\n"
                 f"Recommended: Approve — {item['approve_when']}. If you do nothing: {item['if_ignored']}."
                 for item in proposals]
        event["text"] += "\nPending allowlisted repairs:\n" + "\n".join(lines)
        event["proposals"] = proposals
        event["nonce"] = state.setdefault("incident_nonce", secrets.token_hex(8))
    return records, event
```

with exactly this:

```python
        event["text"] += "\nAutomatic Kine guard: " + automatic["outcome"]
    if event and event["kind"] in ("incident", "escalation") and proposals:
        event["text"] += "\nPending allowlisted repairs:\n" + _repair_lines(proposals)
        event["proposals"] = proposals
        event["nonce"] = state.setdefault("incident_nonce", secrets.token_hex(8))
    if event is None:
        fresh = [item for item in proposals if not item.get("announced") and item["key"] in repairs.STANDALONE]
        if fresh or closed:
            event = _repair_event(records, fresh, closed)
    return records, event
```

Replace exactly this (bin/k3dm-hermes, edit 4):

```python
        action_id = item["action_id"]
        proposal = state.get("pending_repairs", {}).get(action_id)
        if not proposal or item["nonce"] != state.get("incident_nonce"):
            delete_approval(drain_url, token, action_id)
            outcomes.append({"action_id": action_id, "outcome": "dropped: stale or unknown approval"})
```

with exactly this:

```python
        action_id = item["action_id"]
        proposal = state.get("pending_repairs", {}).get(action_id)
        if not proposal or item["nonce"] != proposal.get("nonce"):
            delete_approval(drain_url, token, action_id)
            outcomes.append({"action_id": action_id, "outcome": "dropped: stale or unknown approval"})
```

Replace exactly this (bin/k3dm-hermes, edit 5):

```python
        drain_url = ""
    if event:
        if drain_url and event.get("proposals"):
            blocks = interactive_blocks(event["text"], event["proposals"], event["nonce"])
            if not post_interactive(relay, event["text"], blocks):
                post_summary(relay, event["text"])
        else:
            post_summary(relay, event["text"])
    approvals = _drain_approvals(state, relay, drain_url)
    warn_days = int(os.environ.get("K3DM_HERMES_TOKEN_WARN_DAYS", "14"))
```

with exactly this:

```python
        drain_url = ""
    if event:
        _post_event(state, event, relay, drain_url)
    approvals = _drain_approvals(state, relay, drain_url)
    warn_days = int(os.environ.get("K3DM_HERMES_TOKEN_WARN_DAYS", "14"))
```

### Change 5: `scripts/tests/hermes/test_approvals.py` (two existing tests: the proposal now holds the nonce)

Replace exactly this (scripts/tests/hermes/test_approvals.py, edit 1):

```python
def test_drain_happy_path_approves_deletes_and_posts(monkeypatch):
    calls, item = [], valid_item()
    state = {"pending_repairs": {item["action_id"]: {"name": "repair"}}, "incident_nonce": item["nonce"]}
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
```

with exactly this:

```python
def test_drain_happy_path_approves_deletes_and_posts(monkeypatch):
    calls, item = [], valid_item()
    state = {"pending_repairs": {item["action_id"]: {"name": "repair", "nonce": item["nonce"]}}}
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
```

Replace exactly this (scripts/tests/hermes/test_approvals.py, edit 2):

```python
def test_drain_posts_refusal_reason(monkeypatch):
    calls, item = [], valid_item()
    state = {"pending_repairs": {item["action_id"]: {"name": "repair"}},
             "incident_nonce": item["nonce"]}
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
```

with exactly this:

```python
def test_drain_posts_refusal_reason(monkeypatch):
    calls, item = [], valid_item()
    state = {"pending_repairs": {item["action_id"]: {"name": "repair", "nonce": item["nonce"]}}}
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_args: "tok")
    monkeypatch.setattr(k3dm_hermes, "fetch_approvals", lambda *_args: [item])
```

`test_drain_stale_nonce_drops_and_deletes` (`:164`) is left as it is. It now drops because the proposal has no nonce; the positive control for a real mismatch is test 4 below.

### Change 6: new `scripts/tests/hermes/test_repair_visibility.py`, exactly this file

```python
import importlib.machinery
import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from hermes import approvals, repairs

loader = importlib.machinery.SourceFileLoader("k3dm_hermes_visibility", str(ROOT / "bin" / "k3dm-hermes"))
spec = importlib.util.spec_from_loader("k3dm_hermes_visibility", loader)
hermes = importlib.util.module_from_spec(spec)
loader.exec_module(hermes)

SENSORS = ("eso", "argocd", "values_branch", "reachability", "node_pressure", "data_layer",
           "hostnet_drift", "vault_seal", "superseded_jobs", "kine", "vectordb", "alert_delivery",
           "slack_app_config", "slack_relay_reachable", "ci", "app_health")
DRIFT = {"drifted": [{"namespace": "monitoring", "pod": "node-exporter-a", "owner_kind": "DaemonSet"}]}
CI_TIMED_OUT = {"repo": "owner/repo", "run_id": 7, "conclusion": "timed_out"}
CI_FAILED = {"repo": "owner/repo", "run_id": 7, "conclusion": "failure"}
UNSEALED = {"pods": [{"name": "vault-0", "sealed": False}]}
SEALED = {"pods": [{"name": "vault-0", "sealed": True}]}
ESO_BAD = "1/20 not synced: cosign-public-key"


class World:
    """Fixed sensor readings stand in for the real sensors; statuses are post-debounce."""

    def __init__(self, monkeypatch):
        self.readings = {}
        self.posts = []
        self.ok = True
        for name in SENSORS:
            monkeypatch.setattr(hermes, name, lambda *a, __n=name, **kw: self.record(__n))
        monkeypatch.setattr(hermes, "_keychain_secret", lambda *_: "")
        monkeypatch.setattr(repairs, "_keychain_secret", lambda *_: "stub-credential")
        monkeypatch.setattr(hermes, "_save_state", lambda *_: None)
        monkeypatch.setattr(hermes, "post_interactive",
                            lambda _r, text, blocks: self.post("interactive", text, blocks))
        monkeypatch.setattr(hermes, "post_summary", lambda _r, text: self.post("summary", text, None))
        monkeypatch.setattr(hermes, "_repair_runner", lambda argv, env, cwd: self.run(argv))
        self.runs = []
        self.run_rc = 0

    def record(self, name):
        status, evidence, data = self.readings.get(name, ("healthy", "ok", {}))
        return {"sensor": name, "status": status, "evidence": evidence,
                "sampled_at": "2026-12-12T00:00:00Z", "data": data}

    def post(self, kind, text, blocks):
        self.posts.append((kind, text, blocks))
        return self.ok

    def run(self, argv):
        self.runs.append(argv)
        return self.run_rc, "out"

    def set(self, name, status, evidence="x", data=None):
        self.readings[name] = (status, evidence, data if data is not None else {})

    def poll(self, state):
        _records, event = hermes._run_cycle(state, withdraw_on_resolve=True)
        if event:
            hermes._post_event(state, event, "relay", "https://drain")
        return event

    def polls(self, state, count):
        return [self.poll(state) for _ in range(count)]


def button_nonce(blocks, action_id):
    values = [element["value"] for block in blocks if block.get("block_id") == action_id
              for element in block["elements"]]
    assert values and len(set(values)) == 1
    return values[0].split("|")[1]


def drain(monkeypatch, state, action_id, nonce):
    item = {"action_id": action_id, "nonce": nonce, "approved_by": "UAPPROVER1"}
    deleted = []
    monkeypatch.setattr(hermes, "_keychain_secret", lambda *_: "tok")
    monkeypatch.setattr(hermes, "fetch_approvals", lambda *_: [item])
    monkeypatch.setattr(hermes, "delete_approval", lambda *_: deleted.append(action_id))
    monkeypatch.setattr(hermes, "post_summary", lambda *_: True)
    outcomes = hermes._drain_approvals(state, "relay", "https://drain")
    assert deleted == [action_id]
    return outcomes[0]["outcome"]


def test_single_sensor_repair_posts_once_and_others_stay_silent(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("ci", "degraded", "red", CI_TIMED_OUT)
    assert world.polls(state, 3) == [None, None, None]
    assert "r4" in {item["key"] for item in state["pending_repairs"].values()}
    assert world.posts == []
    world, state = World(monkeypatch), {}
    world.set("eso", "degraded", "bad")
    assert world.polls(state, 3) == [None, None, None] and world.posts == []
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    world.ok = False
    first = world.poll(state)
    assert first["kind"] == "repair" and [item["key"] for item in first["proposals"]] == ["r8"]
    again = world.poll(state)
    assert again and again["proposals"][0]["action_id"] == first["proposals"][0]["action_id"]
    world.ok = True
    assert world.poll(state)["kind"] == "repair"
    sent = len(world.posts)
    assert world.polls(state, 3) == [None, None, None]
    assert len(world.posts) == sent and world.posts[-1][0] == "interactive"


def test_incident_after_standalone_card_reuses_the_repair_without_a_second_card(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    card = world.poll(state)
    action_id = card["proposals"][0]["action_id"]
    nonce = button_nonce(world.posts[0][2], action_id)
    assert world.poll(state) is None
    world.set("ci", "degraded", "red", CI_FAILED)
    incident = world.poll(state)
    assert incident["kind"] == "incident"
    assert [item["action_id"] for item in incident["proposals"]] == [action_id]
    assert button_nonce(world.posts[1][2], action_id) == nonce
    assert world.polls(state, 2) == [None, None]
    assert len(world.posts) == 2


def test_replay_drift_alone_ci_red_ci_green_then_approve(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    card = world.poll(state)
    action_id = card["proposals"][0]["action_id"]
    nonce = button_nonce(world.posts[0][2], action_id)
    world.set("ci", "degraded", "red", CI_FAILED)
    assert world.poll(state)["kind"] == "incident"
    world.set("ci", "healthy")
    events = world.polls(state, 3)
    resolved = events[-1]
    assert events[:2] == [None, None] and resolved["kind"] == "resolved"
    assert "Still degraded: hostnet_drift" in resolved["text"]
    assert "Nothing to approve" not in resolved["text"]
    assert [item["action_id"] for item in resolved["proposals"]] == [action_id]
    assert action_id in state["pending_repairs"]
    assert button_nonce(world.posts[-1][2], action_id) == nonce
    assert drain(monkeypatch, state, action_id, nonce) == "executed"
    assert world.runs == [["bin/k3dm-hostnet-drift", "--fix"]]


def test_resolve_withdraws_only_the_repair_whose_fault_cleared(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    world.set("ci", "degraded", "timed out", CI_TIMED_OUT)
    incident = world.poll(state)
    keys = {item["key"]: item for item in incident["proposals"]}
    assert incident["kind"] == "incident" and set(keys) == {"r4", "r8"}
    r4_nonce = button_nonce(world.posts[0][2], keys["r4"]["action_id"])
    r8_nonce = button_nonce(world.posts[0][2], keys["r8"]["action_id"])
    world.set("ci", "healthy")
    resolved = world.polls(state, 3)[-1]
    assert resolved["kind"] == "resolved"
    assert f"Withdrawn (condition cleared): {keys['r4']['action_id']}" in resolved["text"]
    assert keys["r8"]["action_id"] in resolved["text"].split("Still pending")[1]
    assert set(state["pending_repairs"]) == {keys["r8"]["action_id"]}
    assert drain(monkeypatch, state, keys["r4"]["action_id"], r4_nonce).startswith("dropped")
    world.set("ci", "degraded", "timed out", CI_TIMED_OUT)
    world.polls(state, 2)
    new_r4 = state["pending_repairs"][keys["r4"]["action_id"]]["nonce"]
    assert new_r4 != r4_nonce
    assert drain(monkeypatch, state, keys["r4"]["action_id"], r4_nonce).startswith("dropped")
    assert drain(monkeypatch, state, keys["r8"]["action_id"], new_r4).startswith("dropped")
    state["incident_nonce"] = "0123456789abcdef"
    assert drain(monkeypatch, state, keys["r8"]["action_id"], "0123456789abcdef").startswith("dropped")
    assert drain(monkeypatch, state, keys["r8"]["action_id"], r8_nonce) == "executed"


def test_resolve_does_not_call_missing_data_cleared(monkeypatch):
    for reading, expect_withdrawn in (("unknown", False), ("healthy", True)):
        world, state = World(monkeypatch), {}
        world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
        world.set("ci", "degraded", "red", CI_FAILED)
        incident = world.poll(state)
        action_id = incident["proposals"][0]["action_id"]
        world.set("ci", "healthy")
        world.polls(state, 2)
        world.set("hostnet_drift", reading, "no data" if reading == "unknown" else "ok")
        resolved = world.poll(state)
        assert resolved["kind"] == "resolved"
        if expect_withdrawn:
            assert "Nothing to approve" in resolved["text"] and action_id not in state["pending_repairs"]
        else:
            assert "Cannot confirm cleared" in resolved["text"] and "Nothing to approve" not in resolved["text"]
            assert "No data: hostnet_drift" in resolved["text"]
            assert action_id in state["pending_repairs"] and "proposals" not in resolved
            assert world.posts[-1][0] == "summary"
            assert drain(monkeypatch, state, action_id,
                         state["pending_repairs"][action_id]["nonce"]) == "refused: precondition no longer holds"


def test_r7_is_never_offered_while_vault_is_sealed_or_unknown(monkeypatch):
    monkeypatch.setattr(repairs, "STANDALONE", frozenset(repairs.REPAIRS))
    for vault in (("degraded", SEALED), ("unknown", {}), ("healthy", {"pods": []})):
        world, state = World(monkeypatch), {}
        world.set("eso", "degraded", ESO_BAD)
        world.set("vault_seal", vault[0], "v", vault[1])
        events = world.polls(state, 4)
        shown = [item["key"] for event in events if event for item in event.get("proposals", [])]
        assert "r7" not in shown and not any(item["key"] == "r7" for item in state["pending_repairs"].values())
    world, state = World(monkeypatch), {}
    world.set("eso", "degraded", ESO_BAD)
    world.set("vault_seal", "healthy", "unsealed", UNSEALED)
    events = world.polls(state, 4)
    assert [item["key"] for event in events if event for item in event["proposals"]] == ["r7"]


def test_failed_repair_is_not_offered_again_after_resolve_while_fault_remains(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    action_id = world.poll(state)["proposals"][0]["action_id"]
    world.set("ci", "degraded", "red", CI_FAILED)
    world.poll(state)
    world.run_rc = 1
    assert drain(monkeypatch, state, action_id, state["pending_repairs"][action_id]["nonce"]) == "failed"
    world.set("ci", "healthy")
    resolved = world.polls(state, 3)[-1]
    assert resolved["kind"] == "resolved" and "proposals" not in resolved
    assert state["repairs_attempted_this_incident"] == ["r8"]
    assert world.polls(state, 3) == [None, None, None] and state["pending_repairs"] == {}
    world.set("hostnet_drift", "healthy", "ok")
    assert world.poll(state) is None and state["repairs_attempted_this_incident"] == []
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    assert world.poll(state)["proposals"][0]["key"] == "r8"


def test_standalone_failed_repair_is_not_offered_until_the_fault_clears(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    action_id = world.poll(state)["proposals"][0]["action_id"]
    world.run_rc = 1
    assert drain(monkeypatch, state, action_id, state["pending_repairs"][action_id]["nonce"]) == "failed"
    assert world.polls(state, 3) == [None, None, None] and state["pending_repairs"] == {}
    world.set("hostnet_drift", "unknown", "no data")
    assert world.poll(state) is None and state["repairs_attempted_this_incident"] == ["r8"]
    world.set("hostnet_drift", "healthy", "ok")
    assert world.poll(state) is None and state["repairs_attempted_this_incident"] == []
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    assert world.poll(state)["proposals"][0]["key"] == "r8"


def test_standalone_repair_closes_honestly_when_its_fault_clears(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    world.set("ci", "degraded", "timed out", CI_TIMED_OUT)
    world.poll(state)
    r4 = next(item for item in state["pending_repairs"].values() if item["key"] == "r4")
    r4["announced"] = False
    world.set("ci", "healthy")
    world.polls(state, 3)
    world.set("hostnet_drift", "healthy", "ok")
    state["pending_repairs"].update({r4["action_id"]: r4})
    closing = world.poll(state)
    assert closing["kind"] == "repair" and "proposals" not in closing
    assert "no longer holds" in closing["text"] and "nothing was run" in closing["text"]
    assert "resolved" not in closing["text"].lower() and r4["action_id"] not in closing["text"]
    assert state["pending_repairs"] == {}
    assert world.poll(state) is None


def test_resample_that_consumes_the_resolve_is_swept_on_the_next_poll(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    world.set("ci", "degraded", "red", CI_FAILED)
    incident = world.poll(state)
    action_id = incident["proposals"][0]["action_id"]
    nonce = state["pending_repairs"][action_id]["nonce"]
    world.set("ci", "healthy")
    world.polls(state, 2)
    _records, consumed = hermes._run_cycle(state)
    assert consumed["kind"] == "resolved" and action_id in state["pending_repairs"]
    assert state["incident_active"] is False
    assert drain(monkeypatch, state, action_id, nonce) == "executed"
    world.set("hostnet_drift", "healthy", "ok")
    state["pending_repairs"][action_id] = {**incident["proposals"][0]}
    state["repairs_attempted_this_incident"] = []
    swept = world.poll(state)
    assert swept["kind"] == "repair" and action_id in swept["text"] and state["pending_repairs"] == {}


def test_resolved_text_names_what_is_still_degraded_when_everything_is_withdrawn(monkeypatch):
    world, state = World(monkeypatch), {}
    world.set("hostnet_drift", "degraded", "2 pods", DRIFT)
    world.set("ci", "degraded", "timed out", CI_TIMED_OUT)
    incident = world.poll(state)
    r8 = next(item for item in incident["proposals"] if item["key"] == "r8")
    state["pending_repairs"].pop(r8["action_id"])
    state["repairs_attempted_this_incident"] = ["r8"]
    world.set("ci", "healthy")
    resolved = world.polls(state, 3)[-1]
    assert resolved["kind"] == "resolved" and "Withdrawn:" in resolved["text"]
    assert "Still degraded: hostnet_drift" in resolved["text"]
    assert "Nothing to approve; old buttons are refused." in resolved["text"]


def test_interactive_blocks_carry_each_proposals_own_nonce():
    proposals = [{"action_id": "r2-0123abcd", "name": "One", "blast_radius": "low", "nonce": "aaaaaaaaaaaaaaaa"},
                 {"action_id": "r8-89abcdef", "name": "Two", "blast_radius": "low", "nonce": "bbbbbbbbbbbbbbbb"},
                 {"action_id": "r3-00000000", "name": "Three", "blast_radius": "low"}]
    blocks = approvals.interactive_blocks("text", proposals, "cccccccccccccccc")
    assert button_nonce(blocks, "r2-0123abcd") == "aaaaaaaaaaaaaaaa"
    assert button_nonce(blocks, "r8-89abcdef") == "bbbbbbbbbbbbbbbb"
    assert button_nonce(blocks, "r3-00000000") == "cccccccccccccccc"
```

### Change 7: docs

- `docs/guides/hermes.md`: in "Slack approvals", replace `Each incident carries a random nonce, and\nbuttons from a previous incident are dropped.` with `Each pending repair carries its own random nonce for as long as it stays pending; buttons of a repair that was withdrawn or lapsed are dropped.`
  In "Correlation and reporting", after `Unknowns never count toward the two-signal threshold. Single-sensor flaps stay silent.` add: `A repair in the standalone list (r2, r8; see the repair table) is offered on its own once its sensor has been degraded past its debounce, with one card and no incident; it is not posted again, and it is closed with a short note if its fault clears first. Other repairs are shown only on an incident card.`
  Replace the **Withdrawn** bullet with: `**Resolved with repairs pending** — when an incident resolves, repairs whose condition no longer holds are withdrawn and listed (buttons refused); repairs whose condition still holds stay pending, are listed with their buttons, and the note says what is still degraded; a repair whose sensor has no data is not called cleared: it stays pending without buttons until it expires. The note says "Nothing to approve" only when nothing is left.`
- `CHANGELOG.md`, `[Unreleased] — v1.50.0`, `### Fixed`: `**Hermes no longer calls an incident resolved and withdraws a repair while its fault remains.** On resolve only repairs whose own condition cleared are withdrawn; the rest stay approvable and the note names what is still degraded. A repair for a node-exporter drift (and one port-forward kick) is now offered on its own, once, instead of waiting for an unrelated second failure.`

## Files

| File | Change |
|---|---|
| `scripts/lib/hermes/repairs.py` | change 1 (`STANDALONE`, `fault_state`, `reconcile`, per-proposal `nonce` and `announced`, attempt end) |
| `scripts/lib/hermes/correlator.py` | change 2 |
| `scripts/lib/hermes/approvals.py` | change 3 |
| `bin/k3dm-hermes` | change 4 (`_resolved_text`, `_repair_event`, `_mark_announced`, `_post_event`, `_run_cycle`, `_drain_approvals`, `_poll_cycle`) |
| `scripts/tests/hermes/test_approvals.py` | change 5: `test_drain_happy_path_approves_deletes_and_posts` and `test_drain_posts_refusal_reason` carry the nonce on the proposal instead of `state["incident_nonce"]`; the drain no longer reads `incident_nonce` |
| `scripts/tests/hermes/test_repair_visibility.py` | new, change 6 (12 tests) |
| `docs/guides/hermes.md`, `CHANGELOG.md` | change 7 |

Existing tests that must change: exactly the two above. Existing tests that pass unchanged and are relied on: `test_hermes.py` `test_resolved_lists_withdrawn_and_clears`, `test_resolved_text_has_utc_zone`, `test_resolved_text_names_attempted_repair`,
`test_resolved_without_pending_keeps_text`, `test_resolved_keeps_pending_on_approval_resample` (deliberate behaviour, pinned), `test_recommended_line_on_text_card`; `test_slack_sensors.py:618-620` (`_poll_cycle` still passes `withdraw_on_resolve=True`);
`test_approvals.py` `test_interactive_blocks_carry_nonce_and_bound_summary`, `test_drain_stale_nonce_drops_and_deletes`; `test_repairs.py` (all 53, `propose()` callers).
No file outside this table changes. `workers/slack-relay/index.js` and the hub are not touched.

## Contract readers

By grep of `incident_nonce|pending_repairs|repairs_attempted_this_incident|incident_active|interactive_blocks|"nonce"|\["kind"\]` in `bin scripts workers docs/guides Makefile`, 2026-12-12, base `19a401b2`.

- `incident_nonce` (state key): writers `bin/k3dm-hermes:274` (incident or escalation) and `:304`; remover `:278`. Reader `:329` changes (reads the proposal's nonce). It remains only as the fallback value passed to `interactive_blocks` for a proposal without a nonce (none after this change). No other reader.
- `pending_repairs[*]` gains `nonce` and `announced`: readers `repairs.py:389` (`approve`, ignores the new keys), `bin/k3dm-hermes:328` (drain; reads `nonce`), `:1143` (CLI `list`, prints them; the nonce is a button-binding value, not a credential), `:1188` (CLI approve, ignores them). Writers: `propose()` (changes), `approve()` pops (`:392`), `auto_remediate_kine` pops (`:447`), `_run_cycle` replaced the wholesale clear at `:283` with `reconcile`, `_mark_announced` (new writer of `announced`).
- `repairs_attempted_this_incident`: readers `repairs.py:397` (`approve`), `:439` (`auto_remediate_kine`), `:357` (`propose`); writers `:429`, `:451`, `bin/k3dm-hermes:277` (changes: keeps the keys whose fault is not cleared), and `propose()` (new: ends cleared attempts when no incident is active). `auto_remediate_kine` (r5, opt-in) keeps its once-per-attempt check and is not otherwise changed.
- `incident_active`: writers `correlator.py:23,57`; readers `bin/k3dm-hermes:592` (status payload) and `scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml:543` (metric): unchanged. New reader: `propose()` and `_run_cycle`.
- Correlator event dict: readers `_run_cycle`, `_poll_cycle` (`:1032-1039`, `:1099` prints it as JSON), `scripts/tests/hermes`. New `kind` value `repair`; no reader switches on the kind except `_run_cycle`'s `incident`/`escalation`/`resolved` checks, which ignore it. The resolved event gains `still_degraded`, `no_data`.
- `interactive_blocks(message, proposals, nonce)`: caller `bin/k3dm-hermes:1034` (now `event.get("nonce", "")`), tests. Signature unchanged.
- Slack relay `workers/slack-relay/index.js:258-305` (writer of the approval record, with the nonce from the button value): shape check only (`index.js:5`); the new nonces have the same shape. KV record expiry stays 3600 s (`:2`), longer than a proposal's 30 minutes; `approve()` refuses expired proposals regardless.
- Docs: `docs/guides/hermes.md:84-88`, `:300-326` (change 7). `docs/architecture/hermes-phase2-repair-scope.md` mentions `pending_repairs`; no wording there contradicts the change.

## Tests by name

New, in `scripts/tests/hermes/test_repair_visibility.py` (12; the harness feeds fixed post-debounce sensor readings through the real `_run_cycle`, correlator, `propose`, `reconcile`, `_post_event` and `_drain_approvals`; posts and the repair runner are stubs):

1. `test_single_sensor_repair_posts_once_and_others_stay_silent`: drift alone gives one `repair` card; a failed post is retried, then 3 quiet polls; control: CI timed out alone and ESO alone post nothing (r4 is pending but not announced).
2. `test_incident_after_standalone_card_reuses_the_repair_without_a_second_card`: later incident card shows the same action id with the same button nonce; 2 posts in total.
3. `test_replay_drift_alone_ci_red_ci_green_then_approve`: the real sequence (below).
4. `test_resolve_withdraws_only_the_repair_whose_fault_cleared`: r4 withdrawn and listed, r8 kept; old r4 button, a re-created r4 with the old nonce, r8 with another proposal's nonce, and r8 with the incident nonce are all dropped; r8 with its own nonce executes.
5. `test_resolve_does_not_call_missing_data_cleared`: sensor `unknown` means kept, "Cannot confirm cleared", no buttons, refused on approval; control: the same sensor `healthy` means withdrawn and "Nothing to approve".
6. `test_r7_is_never_offered_while_vault_is_sealed_or_unknown`: with every repair allowed alone, r7 never appears for sealed, unknown or pod-less Vault; control: unsealed Vault offers it.
7. `test_failed_repair_is_not_offered_again_after_resolve_while_fault_remains`: failed r8 during an incident; after resolve nothing is offered; after the sensor reads healthy, then degraded, it is offered again.
8. `test_standalone_failed_repair_is_not_offered_until_the_fault_clears`: same without an incident; no data keeps the attempt.
9. `test_standalone_repair_closes_honestly_when_its_fault_clears`: closing text says nothing was run and never says "resolved"; a never-shown repair is not named; no repeat.
10. `test_resample_that_consumes_the_resolve_is_swept_on_the_next_poll`: the P3 case (decision 7).
11. `test_resolved_text_names_what_is_still_degraded_when_everything_is_withdrawn`.
12. `test_interactive_blocks_carry_each_proposals_own_nonce`.

Replay (test 3): drift degraded alone gives a card (nonce N); CI goes red, incident opens, its card shows the repair with nonce N; CI green for three cycles (the correlator window), resolved card says `Still degraded: hostnet_drift`, no "Nothing to approve", lists the repair with its buttons (nonce N); a button press with N runs `bin/k3dm-hostnet-drift --fix` once through the real `approve()`.

## Mutants (prototype, each applied with a count-equals-1 check on the old text, the whole `scripts/tests/hermes` suite run, original restored)

| Id | Change | Named test | Red tests |
|---|---|---|---|
| M1 | `reconcile` never keeps a holding repair (old behaviour) | 3, 4 | 1, 2, 3, 4, 6, 9 |
| M2 | no data counts as cleared | 5 | 5, 8 |
| M3 | `announced` is never set true | 1 | 1, 2, 3, 6, 9, 10 |
| M4 | the nonce is not carried across polls | 2, 3 | 2, 3, 4, 10 |
| M5 | drain accepts any pending proposal's nonce | 4 | 4 |
| M6 | drain skips the nonce check | 4 | 4, existing `test_drain_stale_nonce_drops_and_deletes` |
| M7 | resolve clears every attempt (old behaviour) | 7 | 7 |
| M8 | attempts never end outside an incident | 8 | 7, 8 |
| M9 | r7 `vault_status == "healthy"` clause removed | existing r7 test | existing `test_r7_not_offered_when_vault_degraded_one_failing` only: the pod checks right after it still block, so test 6 stays green |
| M10 | `STANDALONE` gains r4 | 1 | 1 |
| M11 | closing notes dropped | 9 | 9, 10 |
| M12 | resolved text always the "Nothing to approve" form | 3, 5 | 3, 4, 5 |
| M13 | re-sample also withdraws (gate on `withdraw_on_resolve` removed) | existing `test_resolved_keeps_pending_on_approval_resample` | that test only |
| M14 | `Still degraded` clause dropped from the withdrawn-all text | 11 | 11 |
| M15 | `announced` not carried across polls | 1 | 1, 2, 3, 6 |
| M16 | all r7 Vault clauses removed (status and pod checks) | 6 | 6 |

M1-M15 were run against the full suite (504 tests); M16 against the new file only. Pre-fix code (the base commit plus only a `_post_event` helper so the tests can call it): 12 of 12 new tests red. Tests 6 and 12 are red there for a missing name (`STANDALONE`, per-item nonce), which proves little; their real checks are M16 and the per-item nonce assertions.
Prototype result: 504 passed (492 existing plus 12 new), `ruff check` clean on the touched Python files.

## Rules

`python3 -m pytest -q scripts/tests/hermes` (all green), then `make test-pytest` and `make lint-python`; no change to `workers/slack-relay`, no hub, Slack or cluster contact in any test (the existing hermetic guard in `scripts/tests/hermes/conftest.py` must stay at 0 hits); stubs: sensors, posts and the repair runner only, never `repairs.approve`; LF endings; no comments in new shell, none needed in Python beyond the one docstring.

## Definition of Done

- [ ] Policy questions 1-4 answered and recorded; `STANDALONE` holds r2, r8 plus exactly the keys the operator allowed, each added key with a test like test 1 using that repair's real precondition.
- [ ] Changes 1-7 made exactly; the whole Hermes suite passes; the 12 new tests pass.
- [ ] New tests run against the pre-fix code (with only a `_post_event` helper added): all red. Each mutant applied once, red as listed, restored.
- [ ] Report the output. Do not commit, push, open a PR, edit `memory-bank/`, skip hooks, or touch any file not listed.

## What NOT to Do

- Do not change `approve()`, `_expired`, the records digest, the revision or deploy-ref checks, the relay worker or the approver allowlist.
- Do not make the drain accept a nonce from anywhere but the proposal itself (no fallback to `incident_nonce`).
- Do not treat a sensor with no data as cleared; do not give an unconfirmed repair buttons or renew its expiry.
- Do not offer a repair outside `STANDALONE` on its own, and do not add keys to it before the operator answers.
- Do not change the two-sensor incident rule in `correlator.py` or `_vault_sealed`.
- Do not build the text-message notification; `_mark_announced` is its place.
- Do not stub `repairs.approve` in the new tests.

## Acceptance

```yaml
must:
  - id: M1
    text: When an incident resolves, only repairs whose own condition no longer holds are withdrawn; a repair whose condition still holds stays pending with working buttons and the message names what is still degraded.
  - id: M2
    text: A repair in the standalone list is offered once, by one card, when its own sensor is degraded past its debounce, with no incident open.
  - id: M3
    text: A kept or standalone repair's buttons work after the incident resolves, and run the repair once through the unchanged approve() checks.
  - id: M4
    text: A standalone repair whose fault clears first gets one closing message saying nothing was run.
  - id: M5
    text: A failed repair is not offered or run again while its fault stays, with or without an incident, and is offered again after the fault has cleared and returned.
must_not:
  - id: N1
    text: The message says resolved and "Nothing to approve" while a pending repair's fault still holds.   # red on pre-fix: tests 3, 4; mutants M1, M12
  - id: N2
    text: A repair whose sensor has no data is called cleared, withdrawn, given buttons or renewed.   # red on pre-fix: test 5; mutant M2
  - id: N3
    text: The same repair card is posted on every poll, or again when an incident later opens with that repair.   # mutants M3, M15, tests 1, 2
  - id: N4
    text: A button of a withdrawn or lapsed repair, or one carrying another proposal's nonce or the incident nonce, is accepted.   # mutants M5, M6, test 4
  - id: N5
    text: A repair that was attempted is offered again while its fault holds.   # red on pre-fix: tests 7, 8; mutants M7, M8
  - id: N6
    text: Repair r7 is offered or kept with buttons while Vault is sealed or its seal state is unknown.   # mutants M9 (existing test), M16 (test 6)
  - id: N7
    text: An ordinary single-sensor problem, or a repair outside the standalone list, posts a card.   # mutant M10, test 1
  - id: N8
    text: An approval re-sample withdraws pending repairs.   # mutant M13, existing test
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4, N5, N7]
    command: by Claude - scripts/tests/hermes in full under the system python, the 12 new tests against pre-fix code, mutants M1-M15
    intent: "On my Mac, Claude replays the exact Hermes sequence from 11 and 12 December with made-up readings: the drift problem shows up alone, CI goes red, CI goes green while the drift is still there, and then a person approves the repair. Before the fix the repair is withdrawn and Slack says nothing is left to approve. After the fix the repair is offered as soon as the drift is confirmed, shown once, still approvable after CI recovers, and the note says the drift is still degraded. It does not touch the real hub or Slack, so it shows the logic and not how the cards look."
  - id: E2
    kind: offline
    proves: [N6, M3]
    command: by Claude - test 6 and mutants M9 and M16
    intent: "Claude checks that the signing-key repair is never offered while Vault is sealed or its state cannot be read, even if every repair were allowed to be offered alone. It does not say whether the key repair should be offered alone; that is a question for you."
  - id: E3
    kind: live
    proves: [M2, M3, M4]
    command: by the operator's hub promote, then Claude read-only on the hub - Hermes log, state `pending_repairs` and the next real single-sensor repair, resolve or clear
    intent: "After the next hub update, the next time a real repair condition shows up alone (for example drifted node-exporter pods), Slack gets one card with buttons and no repeats, and if the condition clears by itself you get one closing note. Nobody causes a fault for this, so it can only be seen when one happens on its own, and it does not prove how a resolved card with kept buttons looks."
interface:
  - bin/k3dm-hermes (poll, approve and list unchanged; event kind repair added; resolved text as above)
  - scripts/lib/hermes/repairs.py (propose, reconcile, fault_state, approve; STANDALONE)
```

## Policy questions

Asked before the spec is finished (`docs/process/rules.md`, Policy questions). Code facts first, then a recommendation. Answers are recorded verbatim here. A "yes" only adds a key to `STANDALONE` (plus a test); a "no" changes nothing from today.

1. **r1 (restart webhook) offered alone?** Its fault is both webhook sensors `unknown` for more than one cycle (`repairs.py:108`), not `degraded`, so it never carried an incident, and the webhook detector already pages an unknown state (`pager.py:66-68`). The repair restarts one LaunchAgent. Recommendation: no, it adds a second alert for a condition that is already paged.
2. **r4 (rerun CI) offered alone?** `ci` degrades on the second red reading (`sensors.py:1113`, threshold 1); r4 needs `timed_out`, `cancelled` or `stuck`, and re-runs failed jobs with the Actions token. Recommendation: no. Red CI is visible where you work, a rerun spends Actions minutes, and it is the likeliest repair to fire often.
3. **r3 (edge refresh) and r7 (signing restore) offered alone?** r3 fires after the edge probe has been bad about four readings (`:127`), and a home uplink or Wi-Fi loss shows the same way and cannot be fixed by it; r7 fires on ESO alone when the cosign key is among at most two unsynced secrets and Vault is unsealed (`:195`), which can also be a short lag after an unseal. Both are reversible and the Vault guard holds either way. Recommendation: yes for r3 (it is the only lever for an edge outage and costs one press), yes for r7 (the card says what it will do and `approve()` re-checks), accepting an occasional card that clears by itself, which now ends with the closing note.
4. **r5, r6, r9, r10 (high blast radius or not reversible) offered alone?** r5 pauses GitOps; r6 restarts the control plane; r9 re-targets every app; r10 deletes named Jobs. Today they appear only on an incident card. A card is not execution: each still needs your press, `/hermes-auth`, and the unchanged re-checks (r9 also the deploy-ref pin). Recommendation: yes for all four, because the 2026-09-11 Kine stall and this drift both began with one sensor, and a card you can ignore is safer than silence.
5. **A repair whose sensor has no data when an incident resolves.** Keep it pending without buttons until it expires (at most 30 minutes) and say so (shipped), or withdraw it like a cleared one. Withdrawing is quieter but would again say "nothing to approve" without proof. Recommendation: keep.
6. **When does "one attempt" end?** Shipped: at the first reading where the repair's fault is cleared. A fault that clears and returns is offered again (needs a new press). Alternatives: require two clear readings in a row, or only at incident resolve. Recommendation: shipped rule; a clear reading already needs the sensor's own debounce to pass to degraded again.
7. **Buttons after the nonce change.** (a) The resolved card carries buttons for kept repairs (shipped; the earlier card may be scrolled away); (b) an escalation no longer kills the buttons of an earlier card for a repair that is still pending (shipped). Recommendation: accept both; the nonce still ties a button to one lifetime of one proposal.

## Known limits

- Not proven: behaviour on the real hub, the look of the new cards in Slack (blocks come from the unchanged `interactive_blocks`), the relay (unchanged, not run), `make test-pytest` and `make lint-python` as a whole (only `ruff check` on the touched Python files and `scripts/tests/hermes` were run).
- A fault that flaps (clears for one reading, returns past its debounce) is offered again each time; each offer needs a human press.
- A repair outside `STANDALONE` that becomes eligible while an incident is active, with no new incident event, is still not posted (as today); it appears on the next incident or escalation card or at resolve.
- The resolved note is still not posted when the resolve is consumed by an approval re-sample (P3, unchanged root cause).
- The legacy proposals in `state.json` at upgrade have no nonce; their old buttons are dropped, and the next poll offers them again with new nonces and one new card if they hold.
