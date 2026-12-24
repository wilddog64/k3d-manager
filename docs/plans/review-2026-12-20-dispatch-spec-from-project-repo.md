# Neon review brief: dispatch reads a spec from the project's own repository, rev 1

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15

Review `docs/plans/dispatch-spec-from-project-repo.md` blind, as a spec reviewer. You have read-only access to this
repository. Do not change any file. Give file:line evidence from the repository for:

1. Every fact in "Facts" against `bin/k3dm-codex-dispatch`, `bin/k3dm-dispatch-metrics`, `scripts/lib/trex_steps.py`,
   `scripts/lib/urgent_bugs.py`.
2. "Contract readers": is a reader or writer of `run/spec`, `run/spec-base` or the ledger field `spec` missing, or does a
   listed one act differently with `PROJECT:PATH`? Include `resume`, `status`, `prune`, `abandon`, `close`, the overlap
   check of a later dispatch, the prior-art lookup and shell quoting of the colon.
3. Can a worker still start from a wrong, unpushed or unapproved document? Look at the order of the checks, the fetch,
   links, file modes, paths with `..`, and a branch that moves between the fetch and the worktree.
4. Does a k3d-manager dispatch, or a project dispatch with a k3d-manager spec, change in any way?
5. Each `must_not`: does a named test go red without the protection, and on the named mutant? Can T1 to T8 run with the
   existing fixtures, on macOS bash 3.2 and on the Linux CI runner?
6. Anything a worker would have to guess.

## Files

- `docs/plans/dispatch-spec-from-project-repo.md`

## Answer

Answer with **Verdict: READY**, **READY WITH FIXES** or **NOT READY**, then blocking and non-blocking findings, each with a fix.
