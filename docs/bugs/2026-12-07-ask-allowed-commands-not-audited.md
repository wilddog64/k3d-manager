# /ask agents' allowed commands leave no audit record

**Status:** LIVE-VERIFIED — fix 592b6e29; live 2026-12-08 on hub 4c801d4d (Slack asks, logs read by Claude)
**Live evidence:** 2026-12-08 · run ac4d15b2,e8ef9c2c,0ed7e0c0 · env hub-m5-air-deploy/hub-4c801d4d · scenario slack-ask-pods+read-tool+filing-bin-probe · commit 4c801d4d · proves E2,E3,E4
**Fix commit:** 592b6e29
**Priority:** P2 (proposed; security finding, never below P2; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Fix spec scope (operator 2026-12-07):** one `ask-commands.log`; claude limited to `--tools` + `--strict-mcp-config` (built-in Read bypassed the wrapper, proven on m4 2.1.339); codex split to `docs/bugs/2026-12-07-codex-ask-commands-not-audited.md`; replay tool deferred.
**Prior art:** none above threshold — passes 1-2 (slug; `ask-blocked.log`, "audit log"/"allowed command" with `ask`) found no match; pass 3 not run (m4 index unavailable)
**Category:** security, OWASP A09 (security logging and monitoring failures); zero-trust track (`docs/security/zero-trust.md`)

## What happened

An /ask job directory records only the final answer (`scripts/lib/webhook/agent.py:655`, `job_dir / "output"`); the
agent prompts tell the model to keep commands out of that answer (`agent.py:697`, `:782`, `:960`). The sandbox wrapper
`bin/k3dm-ask-bash` keeps no record of the commands it allows. ask-b (`docs/plans/v1.49.0-fix-ask-claude-stale-context-b-wrapper.md`,
in flight 2026-12-07) adds `ask-blocked.log` for refusals only.

Consequence: if an agent is steered by untrusted text it reads (Slack thread context, job output, repository files:
indirect prompt injection), what it did with its allowed commands cannot be reconstructed afterwards. Blast radius is
bounded by P1 (73614c69: read-only, hub-only kubeconfig; macOS sandbox for codex), so the gap is unlogged reads, not
writes; that is why P2, not P1.

Prompted by: Uber engineering, "Securing AI agents" (2026-11-06): unified trace of agent actions and guardrail
decisions, redacted, with retention; recorded traffic replayed against candidate policies before enforcement.

## Fix options (for triage)

1. Wrapper records every command it runs, allowed or refused, in one per-job log (reuse ask-b's `_record_block`
   redaction, path checks and 500-char cap; a kind field `allowed` beside `blocked` / `out-of-scope` / `unavailable`),
   mode 0600, only for a real 8-hex non-symlink job dir. Retention follows the job dir's existing cleanup.
2. Enabling child (optional, same parent): `make ask-policy-replay` runs logged commands from the last N days through a
   candidate `bin/k3dm-ask-bash` offline and lists newly refused and newly allowed commands. Would have caught the
   `--show-labels` false block (ask-b part D) before it reached the hub.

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
