# Blind review brief — v1.47.0 plan 2 child 0: one open dispatch per file, enforced in `start`

**Status:** review brief, 2026-11-28
**Parent:** v1470-slack-agent-dispatch
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.47.0`, read only
**Intent approved:** operator, 2026-11-28
**Intent approval words:** "then we should enforce one-per-file rule in code"
**Reviewer role:** blind, read-only; change no files

## What to review

`docs/plans/v1.47.0-slack-agent-dispatch-0-one-per-file.md` against `bin/k3dm-codex-dispatch` (`_dispatch_start`,
`_dispatch_spec_files`, `_dispatch_open`, run dir files `spec`/`base`), `Makefile` `codex-dispatch`,
`scripts/tests/bin/codex_dispatch_helpers.bash`, `docs/process/rules.md#dispatch-wip-limit`.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.47.0-slack-agent-dispatch-0-one-per-file.md` | read only |
| `bin/k3dm-codex-dispatch` | read only |

## Questions

1. Does the path extraction (read-only rows, non-path tokens, braces, globs) match how real specs in `docs/plans` and
   `docs/bugs` write `## Files`? Name real specs it would mis-handle (false block or miss).
2. Is "open" right (exited-not-landed counts; stale rows; other project; review/verify skipped)? Fail-closed on an
   unreadable spec: right, or will it block everything on old stale rows?
3. Is `git show <base>:<spec>` always available for open tasks (cross-repo `--project`, resumed tasks, linked tasks)?
4. Is every `must_not` red on pre-fix; are the tests enough; any missing contract reader of the ledger `start` event?

## Output

Verdict (APPROVE / NEEDS FIXES / REJECT), numbered findings with severity (blocker/should/nit), file:line, problem, fix.
