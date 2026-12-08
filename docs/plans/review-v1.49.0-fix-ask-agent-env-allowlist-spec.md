# Blind review brief — v1.49.0 /ask agent children: allowlisted environment (spec rev 2)

**Status:** REVIEW BRIEF — 2026-12-08 · reviewer: Neon high (blind; security fix to the webhook's AI child spawning)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "P1, own small spec now" (spec work; this review precedes the spec's own intent approval)
**Role:** review — change no files, make no network request to any outside host; your last message is the review.

## What to review

The spec `docs/plans/v1.49.0-fix-ask-agent-env-allowlist.md` against the current code.

## Files

| File | Why |
|---|---|
| `docs/plans/v1.49.0-fix-ask-agent-env-allowlist.md` | the spec under review |
| `docs/bugs/2026-12-08-ask-agents-inherit-webhook-slack-bot-token-in-env.md` | the P1 bug |
| `scripts/lib/webhook/agent.py` | the four env sites and `_call_gemini` |
| `scripts/lib/webhook/config.py`, `bin/k3dm-webhook-setup` | where the secrets come from |
| `scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py`, `scripts/tests/bin/test_webhook_ai_fallback.py`, `scripts/tests/lib/webhook.bats` | existing tests that read a child's env |

## Round 2

Rev 2 applies all 8 round-1 findings: explicit allowlist (no `K3DM_` prefix), broader secret regex as a second
filter with its own test, per-agent extras (`CLAUDE_CONFIG_DIR` claude only, `CODEX_HOME` unsandboxed codex only),
names-only E2, `REPO_ROOT` isolated, unlisted-variable canaries, AGENTS.md-consistent DoD, Files and readers updated.
Check each fix, and look for anything the rewrite broke.

## Questions

1. Security: does `_agent_env()` keep anything that is a secret or a capability (a socket, a credential path, a
   token-bearing URL) on the hub or a dev Mac? Is the secret-name regex a sound second filter for `K3DM_*`, and could
   it drop a non-secret `K3DM_*` an agent needs? Are there AI-child spawn sites the spec misses (grep beyond
   `agent.py`: Hermes, ask-docs, `bin/`)?
2. Does any agent CLI (claude, codex, agy, gemini) need a variable the allowlist drops to authenticate or run on the
   hub (proxy settings, `XDG_*`, `NODE_*`, `SSL_CERT_FILE`, locale)? Cite where it is read, if you can find it.
3. Tests: are the four tests deterministic and do they actually exercise each site (would reverting each site go red)?
   Is each `must_not` red on pre-fix code or a named mutant? Is the E2 live check safe (it asks the agent to run
   `printenv` for a name; with the fix the value is absent; is there any path where the value would be printed into
   Slack if the fix is not live yet)?
4. Anything missing from Files or Contract readers?

Also check generally: file:line citations are accurate at the current head.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
