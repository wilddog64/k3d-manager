# `/ask codex` fails with 401 token_expired whenever the copied Codex login expires: the sandbox blocks the token refresh

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies at triage) — `/ask codex` is fully broken each time the access token expires; workaround: start Codex interactively on m5 (it refreshes `~/.codex/auth.json`), after which `/ask codex` works until the next expiry
**Introduced by:** `9ed8ced0` (v1.49.0, `/ask` hardening: Codex runs in a sandbox with egress limited to `chatgpt.com`)
**Should have been caught by:** live check (no probe covers an expired Codex token on the hub)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-16
**Prior art:** docs/bugs/2026-12-05-ask-claude-not-logged-in-on-hub.md (0.733) — read, different root cause (Claude CLI login lapsed; fixed by re-login); hub job 975281de, next hits 0.70 unrelated

## What happened

2026-12-16 ~18:35 PST, operator `/ask codex` in Slack during the ZT-E2 live check (hub m5-air, deploy/hub `ccf913ee`,
codex-cli 0.166.0) returned a wall of `codex_login::auth::manager: Failed to refresh token: … sending request for url
(https://auth.openai.com/oauth/token)` and `401 … token_expired` lines. The webhook log on m5
(`~/Library/Logs/k3dm-webhook.log`, read by Claude, read-only) has, at the same moment:

```
2026-12-17T02:35:17Z WARNING webhook.codex_egress DENY auth.openai.com:443
2026-12-17T02:35:17Z WARNING webhook.codex_egress DENY auth.openai.com:443
2026-12-17T02:35:18Z WARNING webhook.codex_egress DENY auth.openai.com:443
```

For each job, `_prepare_codex_home` copies `~/.codex/auth.json` into a throwaway sandbox home
(`scripts/lib/webhook/agent.py:255-285`), and the sandbox's proxy allows only `chatgpt.com`
(`scripts/lib/webhook/codex_egress.py:261`). Once the copied access token expires, Codex must refresh it at
`auth.openai.com`, the proxy denies that, and the job fails. `~/.codex/auth.json` on m5 was last written 2026-12-01
before the check; the operator then opened interactive Codex on m5 (no login prompt, unsandboxed), which refreshed the
file (mtime 2026-12-16 18:37). Presence and mtime checks only; no credential read.

## Fix options (for triage)

1. Allow `auth.openai.com:443` in the Codex egress proxy (security track: a wider egress allow-list; needs spec and
   review). Note: if OpenAI rotates refresh tokens, a refresh inside the throwaway copy would invalidate the token in
   `~/.codex/auth.json`, so the refreshed file would also need writing back safely.
2. Refresh on the host before the job (outside the sandbox), so the copy always holds a fresh access token.
3. Detect `token_expired` and reply with one clear line ("Codex login on the hub needs a refresh: start codex on m5"),
   plus a health probe/alert on the token's expiry.
