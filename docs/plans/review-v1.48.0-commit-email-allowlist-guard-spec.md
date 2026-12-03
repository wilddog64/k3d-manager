# Blind spec review brief — commit-email allowlist guard (rev 1)

**Status:** review brief, 2026-12-03
**Parent:** v148-commit-email-guard
**Spec under review:** `docs/plans/v1.48.0-commit-email-allowlist-guard.md` (this repo)
**Repos:** k3d-manager (this worktree, read only)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "Be sure you have fable/argon reviewed and send me intents" (approves running this review; the spec's intent lines still need the operator)
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| `docs/plans/v1.48.0-commit-email-allowlist-guard.md` | none (read only) |

## Questions

1. Do the two hook checks actually stop a disallowed identity from reaching GitHub? Paths that bypass them: `git commit-tree`, rebase/cherry-pick/am (no pre-commit), merges, `git push` of tags, pushes from other machines or cloud sessions, `--no-verify` (forbidden by policy). Is pre-push the right backstop and is its new-commit range right (new branch, force-push, multiple refs, `--remotes=<remote>` when the remote name is not origin)?
2. Will it break anything that commits or pushes in this repo today: the six hook-running tests, `bin/k3dm-codex-dispatch land`, subtree pulls, promote tags, `deploy/hub`, `cloud-requests`, worker worktrees, CI? Cite file:line.
3. Is the allowlist format safe (anchored regexes read from a tracked file in a bash hook; bash 3.2 compatibility; ReDoS not a concern)? Is the committer/author split right?
4. Are N1-N3 red on the pre-change hooks / named mutants? Does the spec keep the former employer out of every file, including tests and messages?

Answer with a verdict (READY / NEEDS FIXES), then numbered findings ranked by severity, each with file:line, the
problem, and a concrete fix. Do not edit anything.
