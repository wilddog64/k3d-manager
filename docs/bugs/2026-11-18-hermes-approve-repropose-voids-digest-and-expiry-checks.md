# Hermes approval re-propose overwrites the pending proposal, so the digest and expiry checks never fire

**Status:** LANDED — `41b2b6dc` (v1.50.0)
**Priority:** P3 — defence-in-depth gap; seal safety holds through the precondition
**Triage:** patch → v1.47.1 (retargeted from v1.46.1, never cut — operator, grooming 2026-11-29) (operator, 2026-11-25: "go with patch release v1.46.1"); Argon blind classification, Claude verified
**Branch:** `k3d-manager-v1.47.1`
**Introduced by:** pre-existing (approval flow on `main`)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Classified:** P3 by gemini-4-argon-medium, 2026-11-22 (Defense-in-depth flaw where re-running a cycle before approval overwrites the pending proposal's digest and expiry timestamp while preconditions still hold.)
**Waiting on:** live check — since 2026-12-13
**Prior art:** docs/bugs/2026-11-18-hermes-resolve-during-approval-resample-skips-withdraw.md — read; same re-sample call, different defect. `make find-similar-docs` not run (vector store unreachable).
**Filed:** 2026-11-18

## Symptom

Both approve paths (`bin/k3dm-hermes:333` in `_drain_approvals`, `:1113` in CLI `approve`) call `_run_cycle(state)` before
`repairs.approve`. `_run_cycle` calls `propose()`, which writes `pending[action_id] = proposal` (`repairs.py:373`) with a
fresh `records_digest` and `expires_at`. `approve()`'s "sensor records changed since proposal" and "proposal expired"
checks (`repairs.py:~399`) therefore compare against a proposal made a moment ago. Fable's probe: changed vault pod data
→ bare `approve()` refused; after the re-propose, `executed`. `test_r7_digest_covers_vault_seal` guards a check that is
dead in the real flow.

## Fix sketch

In `propose()`, keep an existing non-expired pending entry (do not overwrite digest/expiry). Test: approve after a records
change through `_drain_approvals` → refused.

## Reconfirmed 2026-12-12

Astra's blind review of the false-"resolved" fix found it again; Claude confirmed it on the base code with stubbed sensors and a stubbed runner.
Through `_drain_approvals`, an approval ran (`executed`) when the proposal had expired 60 minutes earlier, when a different pod was drifted, and when the
Hermes code revision had changed. Still required today: an allowlisted approver, the current incident's nonce, the same command, and a fault that still holds.

Folded into `docs/bugs/2026-12-12-hermes-withdraws-repair-and-says-resolved-while-fault-remains.md` (rev 2, v1.50.0), because that fix keeps buttons alive
longer, which makes these checks matter more. Proposed priority now P2.

## Check — 2026-12-13 (Claude, read-only)

Both approve paths read the sensors on a copy of the state (`bin/k3dm-hermes:397`), so the stored offer, its digest and its expiry are the ones checked.
On the hub since `82c92514`. Live proof: the next real repair offer.
