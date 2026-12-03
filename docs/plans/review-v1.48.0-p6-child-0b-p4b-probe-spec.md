# Blind spec review brief — plan 6 child 0b, k3dm-plan2-probe p4b (rev 1)

**Status:** review brief, 2026-12-03
**Parent:** v148-p6-0b-p4b-probe
**Spec under review:** `docs/plans/v1.47.0-slack-agent-dispatch-0b-p4b-probe.md` (this repo)
**Repos:** k3d-manager (this worktree, read only)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "Be sure you have fable/argon reviewed and send me intents" (approves running this review; the spec's intent lines still need the operator)
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| `docs/plans/v1.47.0-slack-agent-dispatch-0b-p4b-probe.md` | none (read only) |

## Questions

1. Does the p4b probe actually prove what plan 6 child A needs (parent spec `docs/plans/v1.47.0-slack-agent-dispatch-first-slice.md`, P4b row and Flow step 1)? Does `fetch --dry-run` exercise the same auth path as the real `git fetch origin <rel>` child A will run? Should it also cover `ls-tree` or a real fetch into a remote-tracking ref?
2. Is the launchd environment faithful to the webhook's (PATH, repo root, GIT_SSH_COMMAND, working directory, `ProcessType`, user session)? What would make the probe pass while the webhook later fails, or the reverse?
3. Safety: can anything leak (URL with an embedded credential, branch names, git stderr), write to the repo, or leave a launchd job behind? Is reading the plist with plutil safe?
4. Are N1-N3 genuinely red on the named mutants / pre-change script? Are the bats stubs able to prove M2 (the env actually reaches the runner)? Any reader or writer of the webhook plist missed (cite file:line)?

Answer with a verdict (READY / NEEDS FIXES), then numbered findings ranked by severity, each with file:line, the
problem, and a concrete fix. Say so plainly if a claim in the spec is wrong. Do not edit anything.
