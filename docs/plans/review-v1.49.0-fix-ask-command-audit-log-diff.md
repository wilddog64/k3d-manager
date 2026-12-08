# Blind review brief — v1.49.0 P1 /ask audit log and claude confinement (landed diff)

**Status:** REVIEW BRIEF — 2026-12-08 · reviewer: Neon high (blind; the change edits two security controls)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "approved" (the spec's E1-E4 intents; this review is the spec's Definition of Done step 3)
**Role:** review — change no files, make no network request; your last message is the review.

## What to review

Commit `592b6e29` (`git show 592b6e29`), against its spec `docs/plans/v1.49.0-fix-ask-command-audit-log.md` (rev 5a).

## Files

| File | Change |
|---|---|
| `bin/k3dm-ask-bash` | locale guard, `_record_command` (renamed), `ask-commands.log`, redaction, truncation, sandbox check before the `allowed` record |
| `scripts/lib/webhook/agent.py` | claude argv (`--tools`, `--allowedTools`, `--strict-mcp-config`, `--setting-sources`, `--model`, `--effort`), env keys, `CLAUDE_CODE_SHELL_PREFIX` pop |
| `scripts/tests/bin/ask_bash_scope.bats` | A1-A7, C1-C4 edits |
| `scripts/tests/bin/test_webhook_ask_claude_argv.py` | T1-T3 |

## Questions

1. Does the code do exactly what Parts W and T say, nothing more? Any path where a command runs without a record, a
   refused command is recorded `allowed`, or a check runs outside `LC_ALL=C`?
2. Can the restored locale or `CLAUDE_CODE_SHELL` handling be bypassed or leak (e.g. `LC_ALL` set to an odd value,
   `CLAUDE_CODE_SHELL` inherited, `CLAUDE_CODE_SHELL_PREFIX` reintroduced elsewhere)?
3. Do the tests assert what the Acceptance block says, and would each named mutant fail its test? Any test that passes
   vacuously (a skip that always fires, an assertion that cannot fail)?
4. bash 3.2 safety, quoting, `set -euo pipefail` interactions, shellcheck-level problems.
5. Anything in the diff outside the spec's `## Files` or `## What NOT to Do`.

Also check generally: file:line citations you make are accurate at `592b6e29`.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
