# Codex /ask commands bypass the wrapper, so they leave no audit record

**Status:** OPEN — captured, triaged 2026-12-13 (security standing track)
**Priority:** P2 (proposed; security finding, never below P2; Neon classifies)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Security audit logging gap for codex commands, bounded by the OS sandbox and read-only kubeconfig."
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** investigation — since 2026-12-07 (prove `codex exec --json` event output on the deployed codex version)
**Prior art:** docs/bugs/2026-12-07-ask-allowed-commands-not-audited.md (read) — same gap for the claude agent; its fix
spec (`docs/plans/v1.49.0-fix-ask-command-audit-log.md`) logs every command the wrapper sees, but codex never calls the
wrapper. Operator split codex out on 2026-12-07 ("Separate bug now (Recommended)").
**Category:** security, OWASP A09 (security logging and monitoring failures); zero-trust track

## What happened

Only the claude /ask agent runs its shell through `bin/k3dm-ask-bash` (the `.ask-sandbox/bash` SHELL and PATH override,
`scripts/lib/webhook/agent.py:996-1004`). Codex runs `codex exec ... "<prompt>"` directly
(`agent.py:1046-1055`), under its own macOS `sandbox-exec` profile when the OS sandbox is on (P1, 73614c69). The wrapper
never sees codex's commands, so the per-job command log added for claude records nothing for a codex ask. Gemini runs no
tools (its prompt forbids them, `agent.py:404`), so it has nothing to log.

Blast radius is bounded by P1 (read-only hub-only kubeconfig, write-deny sandbox profile); the gap is that codex's reads
cannot be reconstructed after an indirect prompt injection.

## Fix options (for triage)

1. Run codex with `--json` (JSONL events on stdout) and have `agent.py` extract command-execution events into the same
   `ask-commands.log` format (time, kind `allowed`, redacted command, 500-char cap). Needs proof first: capture the event
   shape from the deployed codex version (read-only, host, date, version) per `docs/process/rules.md#prove-external-behaviour`.
2. Route codex's shell through the wrapper too (codex's `shell` tool configuration, if the deployed version supports a
   custom shell path). Needs the same proof, and the wrapper's path rules would then apply to codex as well.
