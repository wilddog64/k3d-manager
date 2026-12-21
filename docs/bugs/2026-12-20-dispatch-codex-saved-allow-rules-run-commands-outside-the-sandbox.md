# Dispatched Codex workers run many commands outside the sandbox, because saved allow rules apply to them

**Status:** OPEN — captured, not triaged
**Priority:** P1 (proposed; security: a sandboxed worker reaches Docker, the cluster, SSH and Keychain commands without a question)
**Introduced by:** unknown (`~/.codex/rules/default.rules` on m4, last changed 2026-10-26; the dispatch tool never excluded it)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-20
**Prior art:** none for the rules file (`grep -rlE 'execpolicy|default\.rules|--ignore-rules' docs/bugs docs/issues`: no hit); same class, other path: `docs/bugs/2026-12-08-ask-sandbox-reaches-docker-daemon-via-unix-socket.md` (read, different root cause). `make find-similar-docs`: no credential on m4
**Category:** security, OWASP A01 / A05; zero-trust track

## What happened

Dispatch `tsd-live-page-luna` (tw-stock-demo, 2026-12-20) ran `make test-sql`, which starts a Docker container, although its sandbox is `workspace-write` without network. Its session record shows no request for more rights.

Cause: Codex reads `~/.codex/rules/default.rules`. A command that matches an `allow` rule there runs outside the sandbox. The file has 3,064 allow rules, saved from interactive sessions, no deny rule. Some are whole programs or broad prefixes: `make`, `docker`, `docker run`, `kubectl`, `kubectl delete`, `kubectl exec`, `ssh`, `cp`, `git push`, `git reset`, `gh api`, `security find-generic-password`, `security add-generic-password`.

`bin/k3dm-codex-dispatch:430-441` starts and resumes Codex without `--ignore-rules`.

## Proof (m4-air, codex-cli 0.177.3, `gpt-6-luna`, 2026-12-20 19:25 PST)

A scratch repo with one make target, `docker version` (read only). Same prompt, `codex exec --sandbox workspace-write`:

| Flags | Result |
|---|---|
| as the dispatch tool runs it | `server 29.8.2`, exit 0 |
| `--ignore-rules` | `permission denied ... /Users/cliang/.orbstack/run/docker.sock`, exit 2 |
| `--ignore-rules -c 'approval_policy="never"'` | the same denial; the log says `approval: never` |

`codex execpolicy check --rules ~/.codex/rules/default.rules -- make test-sql` answers `allow` with the matched prefix `["make"]`.
`codex sandbox` (which does not read the rules) blocks Docker, network and a write to `$HOME`.
`codex exec resume` also has `--ignore-rules`.

Not checked: whether an earlier dispatch used these rules for anything harmful. `/ask codex` is not affected by this file: it has its own `CODEX_HOME` (`scripts/lib/webhook/agent.py:1272`).

Second, separate point: `~/.codex/config.toml` sets `approvals_reviewer = "auto_review"`, and dispatches run with `approval: on-request`. A worker could thus ask to leave the sandbox and get a yes from an automatic reviewer. No such request was seen in this session.

## Fix options (for triage)

1. The dispatch tool passes `--ignore-rules` and `approval_policy="never"` on start and resume. Effect: a worker cannot run database tests that need Docker; the verifier runs them, as the specs already say.
2. In addition, the operator removes the broad rules from `~/.codex/rules/default.rules`; interactive Codex sessions then ask again.
