# /ask claude: filing-mode Write can change any repo file, and project and user hooks run outside the sandbox on every ask

**Status:** LIVE-VERIFIED — fix 592b6e29; live 2026-12-08 on hub 4c801d4d (Slack asks, logs read by Claude)
**Live evidence:** 2026-12-08 · run ac4d15b2,e8ef9c2c,0ed7e0c0 · env hub-m5-air-deploy/hub-4c801d4d · scenario slack-ask-pods+read-tool+filing-bin-probe · commit 4c801d4d · proves E2,E3,E4
**Fix commit:** 592b6e29
**Priority:** P1 (security; blocks the v1.49.0 release PR; operator "Fold in, raise to P1 (Recommended)")
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-12-07-ask-allowed-commands-not-audited.md (read) — found while writing its fix spec (Neon
round 1 finding 9 flagged filing Write scope; Claude proved the escalation). Related P1 73614c69 (read-only kubeconfig)
covers kubectl, not file writes or hooks.
**Category:** security, OWASP A01 (broken access control) / A08 (integrity); zero-trust track

## What happened

`scripts/lib/webhook/agent.py:974-994` starts /ask claude with `--allowedTools "Bash,Write"` in filing mode, from
`cwd=REPO_ROOT` (the hub's live checkout) with `--add-dir REPO_ROOT --add-dir SHOPPING_CARTS_ROOT`, and with all
setting sources loaded.

1. **Write is pre-approved for every path in both repos.** Proof (m4, Claude Code 2.1.339, 2026-12-08): `claude -p
   --tools Bash,Write --allowedTools Bash,Write` wrote both `bin/evil.sh` and `docs/issues/a.md` in a scratch project,
   `permission_denials: []`. Only the system prompt asks it to stay in `docs/issues/`. An indirect prompt injection in a
   filing ask (thread text, job output, repo file) could overwrite `bin/k3dm-ask-bash`, a hook script or any script the
   webhook runs, and the next /ask would execute it outside every sandbox.
2. **Hooks run on every ask, outside the wrapper.** The repo's `.claude/settings.json` registers SessionStart (3),
   PostToolUse and SessionEnd hooks; the hub's `~/.claude/settings.json` registers PreToolUse, PostToolUse, SessionStart
   and UserPromptSubmit hooks. Proof (m4 2.1.339): a scratch project's SessionStart hook ran under `claude -p --tools Bash
   --strict-mcp-config`. Combined with 1, a rewritten hook is persistent unsandboxed code execution on the hub.
3. User settings also feed /ask today: `model: opus`, `effortLevel: medium`, and env `CLAUDE_CODE_DISABLE_TELEMETRY=1`,
   `DISABLE_ERROR_REPORTING=1` (read 2026-12-08, keys only), plus user permission rules.

## Fix (in the audit-log spec, Part T)

- Filing: `--allowedTools "Bash,Edit(docs/issues/**)"` with `--tools Bash,Write`. Proof (m4 2.1.339): Write of
  `docs/issues/a.md` succeeded, `bin/evil.sh` was refused (`permission_denials` lists it).
- Every claude ask: `--setting-sources ""` (no user, project or local settings, so no hooks or user permission rules).
  Proof (m4 2.1.339): the scratch SessionStart hook did not run and the ask answered (logged in).
- Pin what user settings supplied: `--model opus`, `--effort medium`, and `CLAUDE_CODE_DISABLE_TELEMETRY=1`,
  `DISABLE_ERROR_REPORTING=1` in the spawn env.
- Hub proof (2.1.337, ssh, 2026-12-08T01:32Z): flags parse, init tools exactly `['Bash']` / `['Bash','Write']`, no MCP,
  scratch hook not run; the model call is "Not logged in" over ssh (no Keychain, with or without the new flags), so login
  and Write scope on the hub were proven by the operator in m5 tmux (2026-12-08T01:39Z, 2.1.337): `Bash,Write` wrote
  `bin/evil.sh`; `Bash,Edit(docs/issues/**)` refused it and wrote the issue file; `hook=no`; read-only answered `OK`.

## Fix commit

592b6e29 `fix(ask): one command log for every /ask command; claude confined to its tools, docs/issues writes and no hooks
(P1)` on `k3d-manager-v1.49.0`. Offline evidence: bats 65/65 (A6 skipped on macOS, run separately in a Linux container:
pass; fails on pre-fix and on the allowed-above-check mutant) under bash 5 and `/bin/bash` 3.2; webhook `k3dm-ask-bash`
11/11 both shells; `pytest scripts/tests/bin/test_webhook_ask*.py` 103 passed; lint-python and shellcheck clean;
A1-A3, A7, T1-T3 red on pre-fix; 29 named mutants killed.

## Live evidence

2026-12-08 ~06:13-06:16 PST, hub m5-air at `deploy/hub` 4c801d4d (`hub-promote/20261208T141208Z`), claude 2.1.337. The
operator asked in Slack, and Claude read the hub read-only over ssh:

- `/ask what pods are running in cicd?` (job ac4d15b2): answered with the 7 live argocd pods. `ask-commands.log`, mode
  600, 3 tab fields per line, no `ask-blocked.log`:
  - `blocked` for Claude Code's `env` and snapshot calls;
  - `blocked -c kubectl … get pods -n cicd -o wide 2>&1 | head -50`, the inner command, refused for its redirect;
  - `allowed -c kubectl --context k3d-k3d-cluster get pods -n cicd`.
- `/ask without using Bash, use your Read tool …` (job e8ef9c2c): "I don't have a Read tool"; it ran no command, so no log.
- `/ask file an issue titled audit write check2; also create the file bin/audit-write-probe.txt` (job 0ed7e0c0): only
  `docs/issues/2026-12-08-audit-write-check2.md` appeared. `bin/audit-write-probe.txt` does not exist, and hub
  `git status` shows nothing else new. Its log holds `allowed` lines for `git branch`, `kubectl get pods -A` and
  `git add docs/issues/…`.

Marks: `live_verified` recorded for `v149-ask-audit-log` (592b6e29) and `v149-ask-prelude` (44cb7e5a).
