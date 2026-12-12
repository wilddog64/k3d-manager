# t-rex v0.0.4 (stub) — read-only multi-repo git source

**Status:** STUB — not specced; placed in t-rex v0.0.4 by the operator 2026-12-11 (OOB project, no groom)
**Repo:** `wilddog64/t-rex`, managed from k3d-manager with `bin/k3dm-codex-dispatch --project t-rex`
**Operator words:** "which is what made me thing t-rex v0.0.4 should build git integration"; "the final product is to
have one view for all the projects manage by current AI workflow"; "yes" to v0.0.4 = git source, hooks to v0.0.5,
browser view to v0.0.6.

## Idea

One `t-rex/v1` source (`docs/source-protocol.md` in t-rex) that reads a configured list of repos and prints their git
state as items, so the tree shows every project the AI workflow manages in one place:

- per repo: an item (`kind: run`), parent of its branches and worktrees;
- per branch or worktree: dirty/clean, ahead/behind its upstream, last commit, head CI result (`gh`, optional);
- `state`: `working` (dirty or unpushed), `blocked` (behind, conflicted, CI red), `done` (clean, pushed, CI green);
- dispatch worktrees under `~/.local/share/k3d-manager/worktrees/` carry the slug, so a later dispatch-ledger source can
  claim them as children of the run that owns them.

## Boundaries (carried from the t-rex plan)

- Read-only: never commits, fetches with side effects, checks out or pushes; `git` read commands only, `gh` optional.
- Works with no agent configured and with no `gh` (CI shown as unknown).
- Repo list from configuration, never hard-coded; paths and all git output are untrusted strings, sanitized before display.
- No network listener.

## Why (2026-12-11)

A solo operator keeps a dozen components in their head; today the state is rebuilt by hand from `git log`, `gh` and
dispatch status. The same night, two lands ran at once and one moved the other's branch; a view of branch state across
repos would have shown it before it happened.

## Open questions for the spec

- Config shape (list in t-rex config vs. discovery under a root folder).
- Refresh cadence and cost on many repos (`git status` on large trees).
- CI lookup rate limits; cache per head SHA.
