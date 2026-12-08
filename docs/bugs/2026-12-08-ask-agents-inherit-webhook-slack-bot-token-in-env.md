# /ask agents inherit the webhook's environment, including SLACK_BOT_TOKEN; `printenv` is allowed

**Status:** LANDED — `2341a5ce` on k3d-manager-v1.49.0 (2026-12-08): `_agent_env()` allowlist at all four AI-child sites, offline_tested (5 tests red pre-fix, 609 green, 13/13 mutants); spec `docs/plans/v1.49.0-fix-ask-agent-env-allowlist.md`
**Priority:** P1 (security; a steered /ask agent can print the Slack bot token into its context and answer, and, through the open shell-bypass/egress chain, send it off-box). Operator to confirm or raise to P0.
**Introduced by:** pre-existing (`env = {**os.environ, …}` for the /ask children; the token in the webhook plist's EnvironmentVariables)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-08 (E2 after the next promote and webhook restart)
**Prior art:** `docs/bugs/2026-12-07-ask-allowed-commands-not-audited.md` (manual) — its audit log is what showed no use; `make find-similar-docs` not run

## What

- `bin/k3dm-webhook-setup:96` carries `SLACK_BOT_TOKEN` (and the channel ids) from the old plist into the new one's
  `EnvironmentVariables`; `bin/k3dm-webhook-doctor:228` reports "configured" when it is there.
- Hub m5-air, 2026-12-08, presence only (no value read): `~/Library/LaunchAgents/com.k3d-manager.webhook.plist` has
  `SLACK_BOT_TOKEN` (True); `K3DM_SLACK_WEBHOOK_URL` absent.
- `scripts/lib/webhook/agent.py:1009-1010` builds the claude child's env as `{**os.environ, …}`. The codex and Gemini
  children are built the same way (to be confirmed per child in the fix spec).
- `bin/k3dm-ask-bash` lets `printenv`, `set` and `export -p` through (m4, today's wrapper, harmless variables
  only). `env` and `$NAME` expansion are refused; these are not.

## Was it used?

The hub's `/ask` audit logs (6 job logs, retention 7 days; the audit began 2026-12-08 with 592b6e29) show no
`printenv`, `set`, `export -p` or `declare -x`. Only six refused bare `env` calls (likely Claude Code probing its
shell). No sign of exposure; no rotation needed on this evidence.

## Fix direction

1. `agent.py`: build each /ask child's env from an allowlist (PATH, HOME, LANG, KUBECONFIG/K3DM_* the wrapper needs,
   the agent's own auth). At minimum, strip `SLACK_*`, `*TOKEN*`, `*SECRET*` and `*WEBHOOK_URL*`.
2. `bin/k3dm-ask-bash`: exec the sandboxed command with `env -i` plus the same allowlist, so a command never sees the
   parent's env even if (1) regresses.
3. Process info: same-UID `ps eww <pid>` can read another process's environment. Deny `process-info*` outside the
   sandbox, or refuse `ps e`, as part of the egress profile work.
4. Longer term: the webhook reads the bot token from Keychain at start instead of from its plist (the trust-inventory
   track).
