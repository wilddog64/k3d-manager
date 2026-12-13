# `/ask` Claude answer reasons from a stale failed job, guesses the wrong Vault namespace and suggests `kubectl exec`

**Status:** VERIFIED — fixed by `31a894e2`, `b03869c4`, `495308fd` (v1.50.0)
**Priority:** P2
**Classified:** P2 by Neon (gemini-4-neon-medium), 2026-12-06 — stale context, wrong namespace, unsafe suggestion; raised from P3 (operator accepted)
**Triage:** fix now → v1.49.0 (operator, groom 2026-12-06)
**Branch:** `k3d-manager-v1.49.0`
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-12-05-ask-claude-not-logged-in-on-hub.md` (same session, the fix that preceded this) — different root cause

## Evidence (Slack, 2026-12-05, first `/ask` after the m5 re-login)

`/ask what is the vault status on the hub?` → Claude replied that:

1. **Stale context:** it explained the *previous* job `e23ab9ae` ("the Claude CLI on the hub wasn't logged in") and told
   the operator to `/login` and accept trust — both already done; the reply was itself proof the login worked.
2. **Wrong namespace:** it targeted namespace `vault`; Vault runs as `secrets/vault-0` on both clusters (kubectl,
   2026-12-05).
3. **Blocked command:** its first kubectl call "against the vault namespace" was refused by `bin/k3dm-ask-bash`
   ("operation not permitted for /ask agents"). The exact command is not recorded (the sandbox's stderr is not kept in
   the job dir). Read-mode `kubectl get` is allowed, so either it tried a forbidden verb, or the unanchored pattern at
   `bin/k3dm-ask-bash:62` matched a substring of a read command (e.g. `--show-labels` contains `label`).
4. **Unsafe suggestion:** it offered `kubectl exec -n vault vault-0 -- vault status`. Our rule is no exec for Vault
   status; the read-only path is the API service proxy `.../services/vault:8200/proxy/v1/sys/seal-status`, or
   `diagnose-vault-status` (v1.49.0 plan 1).

## Fix direction (for triage)

- Give `/ask` the cluster facts it lacks: Vault namespace `secrets`, the seal-status proxy path, and that
  `diagnose-vault-status` exists (system prompt or a ctx block).
- Do not feed the previous failed job's output as current state unless the question is about that job.
- Record the sandbox's blocked command in the job dir so a refusal can be diagnosed; anchor the read-mode verb
  pattern to `kubectl <verb>` so substrings of read flags do not match.

## Check — 2026-12-13 (Claude, read-only)

The prompt names the Vault namespace and the read-only seal command, forbids `kubectl exec`, and adds job context only when asked
(`scripts/lib/webhook/agent.py:51`); refusals are recorded in the job folder. Live proof: ask `/ask what is the vault status on the hub?` once.

Live, 2026-12-13 (operator screenshot): the same question in Slack was answered from live data with the right namespace (`secrets`, pod `vault-0`), the seal
state and the watchdog job, with no old job mentioned and no `kubectl exec` suggested.
