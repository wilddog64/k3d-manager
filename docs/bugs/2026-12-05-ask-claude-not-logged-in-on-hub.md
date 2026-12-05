# `/ask` fails on the hub: the Claude CLI is not logged in

**Status:** LIVE-VERIFIED 2026-12-05 — operator re-logged in Claude Code on m5 and accepted the workspace trust dialog; the next `/ask` was answered by Claude (no "Not logged in", no trust warning). Operator action, no code change.
**Verification type:** investigation
**Live investigation evidence:** 2026-12-05 · source operator-confirmation · reference webhook-job-ed7273a1 · env m5-air · scenario slack-ask-after-claude-relogin-and-trust · proves login-restored
**Priority:** P2 (proposed; Neon to classify) — `/ask` returns no answer; `/gemini` and `/codex` remain as workarounds
**Introduced by:** unknown (login lapsed on m5; not a code change)
**Should have been caught by:** live check (no health probe covers the hub's Claude CLI login)
**Introducing change reviewed:** no
**Prior art:** `docs/bugs/2026-10-08-ask-claude-prompt-parsed-as-cli-option.md` (slug/grep pass; `make find-similar-docs` not run) — read, different root cause

## Evidence (Slack #acg-automation, 2026-12-05 07:48 PT)

`/ask what is the vault status on the hub?` → "ask claude:" reply:

> Ignoring 2 permissions.allow entries from .claude/settings.json: this workspace has not been trusted. Run Claude Code
> interactively here once and accept the trust dialog, or set projects["/Users/cliang/src/gitrepo/personal/k3d-manager"].hasTrustDialogAccepted: true in /Users/cliang/.claude.json.
> Not logged in · Please run /login

`scripts/lib/webhook/agent.py:536-640`: `/ask` runs `claude -p … --allowedTools Bash --add-dir <repo>` under the
webhook's launchd session on m5.

## Two problems

1. **Not logged in** (the failure): the Claude CLI on m5 has no valid login. Fix: operator runs `claude` on m5 and `/login`.
2. **Workspace not trusted** (a warning, also costs behaviour): the repo's `.claude/settings.json` `permissions.allow`
   entries are ignored. Fix: run `claude` once in `~/src/gitrepo/personal/k3d-manager` on m5 and accept the trust dialog.

## Follow-up

The reply carried the CLI's error text, but job status may still read "success" (compare
`2026-10-06-ask-docs-model-failure-reported-as-success.md`); check the job record after the fix. Consider a health probe
(`claude -p "OK"` from the launchd context) so a lapsed login alerts before a user hits it.

## Verification (2026-12-05)

m5 `~/.claude.json`: `hasTrustDialogAccepted: true` for the repo, account record present (presence check only). Slack
`/ask what is the vault status on the hub?` then returned a Claude answer. Answer-quality problems seen in that reply
are captured separately: `docs/bugs/2026-12-05-ask-claude-answer-stale-context-wrong-namespace.md`.
