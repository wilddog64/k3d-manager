# /ask claude: every command refused after 592b6e29 — the wrapper rejects Claude Code's own shell prelude

**Status:** OPEN — captured 2026-12-08 by Claude from the live checks after promote 6ca9d178
**Priority:** P1 (`/ask claude` answers nothing from the cluster or repo; workaround: `/ask gemini`)
**Introduced by:** 592b6e29 (`CLAUDE_CODE_SHELL` pinned to the wrapper)
**Should have been caught by:** spec (fact 13 proved that `CLAUDE_CODE_SHELL` is honoured, but no proof ran a real command through the wrapper with it set)
**Introducing change reviewed:** yes (Neon)
**Waiting on:** operator decision — since 2026-12-08 (roll back or fix forward)
**Prior art:** `docs/bugs/2026-12-08-ask-claude-filing-write-anywhere-and-hooks-run-unsandboxed.md` (manual) — the fix that introduced this; `make find-similar-docs` not run

## What happened

After `make hub-deploy REF=6ca9d178` (2026-12-08 ~04:00 PST, webhook restarted 04:00:04, hub checkout 6ca9d178), four
`/ask claude` asks (jobs 6389ca8c, 3054b12b, 8f31832f, a5c18b98) all answered "operation not permitted for /ask agents"
for every command, including `kubectl get pods -n cicd`.

Each ask's `ask-commands.log` on the hub (mode 600, read by Claude over ssh, 2026-12-08) holds five `blocked` lines and
no `allowed` line. None of them is the agent's command. They are Claude Code 2.1.337's own shell plumbing:

```
blocked  -c env
blocked  -c -l SNAPSHOT_FILE=/Users/.../.claude/shell-snapshots/snapshot-bash-....sh  # No user config file to source ...
blocked  -c -l \builtin shopt -u extglob 2>/dev/null || true && { \builtin unalias -- 'which'; ... eval '<command>' ...
```

The wrapper's general denylist (`bin/k3dm-ask-bash:157`: `builtin`, `eval`, `env`) refuses every one, so the agent's
command never gets checked at all.

## Why it worked before (likely, not yet proven)

Before 592b6e29 the claude child had `SHELL=<.ask-sandbox>/bash` (the same wrapper) and no `CLAUDE_CODE_SHELL`. The
wrapper's denylist had the same `builtin|eval|env` terms then, and Claude answered kubectl questions, yet no Claude ask ever
left an `ask-blocked.log` on the hub (17 job directories, none). The likely reading: Claude Code probed the shell
(`-c env`), the probe was refused, and it fell back to a system shell. If so, **before 592b6e29 Claude's commands ran
neither through the wrapper nor in the OS sandbox**, which is worse than the original audit bug assumed. 592b6e29 removed
that fallback and so exposed the prelude problem. A probe should prove this before the fix spec relies on it.

## Live-check results from the same session

- ask-a: both vault asks recorded `job_output_context: false` (pass). The second was asked inside the new thread, not an
  old failed job's thread.
- E2: `ask-commands.log` exists, mode 600, three tab fields per line, no `ask-blocked.log` — but no `allowed` line, because
  of this bug. **Fail.**
- E3: not run.
- E4: no `bin/audit-write-probe.txt`; only `docs/issues/2026-12-08-audit-write-check.md` was created (untracked on the
  hub). Inconclusive: the transcript does not show a refused write attempt.
- The two untracked `docs/bugs/2026-12-08-ask-guard-blocks-*.md` on the hub came from the webhook's own observation
  filing (`agent.py:1092`), not from a Claude write.

## Fix direction (for the spec)

The wrapper must recognise Claude Code's invocation shape and check the inner command:
- the `-c env` probe;
- the `-c -l SNAPSHOT_FILE=…` snapshot;
- the `\builtin shopt … && eval '<command>'` prelude.

The inner command is checked under the same rules, and anything else stays refused. Before any parser is written, capture
the full, untruncated forms from claude 2.1.337 with a logging stand-in shell (the hub log truncates to 230+230 characters
and redacts). Alternative: give claude a real bash with the wrapper on the command path some other way. Either needs proof.
