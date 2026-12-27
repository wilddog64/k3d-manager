# Dispatch prune keeps every task after post-merge deletes the release branches

**Status:** LANDED — `51fa76a0`, `docs/plans/v1.51.2-batch-4b-5-dispatcher.md`, checked offline by Claude 2026-12-26; was: OPEN — captured 2026-12-14, not triaged
**Priority:** P2 (proposed by Claude 2026-12-14 ~20:45 PST, was P3: `start` also breaks, see second symptom; workaround: abandon or close the stale row by hand)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Blocks all new dispatches and breaks prune after release-branch deletion; manual abandon works around it."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-10-22-codex-dispatch-has-no-prune-for-stale-task-worktrees.md` (by name) — read, different root cause (that one added `prune`; this is its order against post-merge Step 8)

## Symptom

v1.50.0 post-merge, 2026-12-14: Step 8 (every fifth release) archived and deleted the remote release branches
`k3d-manager-v1.45.0` to `v1.50.0`. `bin/k3dm-codex-dispatch prune` then kept all 147 task worktrees with
`no release branch`, because it compares each task with `origin/k3d-manager-<version>`.

Second symptom, same night (~20:38 PST): `bin/k3dm-codex-dispatch start` for an unrelated new review refused with a
Python traceback, `git ls-tree -r --name-only origin/k3d-manager-v1.50.0` exit 128, then
`[codex-dispatch] ERROR: could not inspect open dispatch specs` (`bin/k3dm-codex-dispatch:1227`). The open-spec check
reads every open row's spec from its release branch; one open row (`review-tw-live-candle-neon`, a finished Neon review
started without a review role, so `close` refused it) still named v1.50.0. Every new dispatch was blocked until Claude
ran `abandon --yes` on that row. `status` printed the same `unknown revision` error for it.

Related gap: a review started without `--parent`/`--role review` cannot be closed and counts as owning its files under
the one-dispatch-per-file rule (`start` refused Luna's build because the finished Neon review of the same spec was
open); `link --parent <build> --role review` then `close --yes` cleared it.

## Workaround used

The same checks as prune (no unapplied commits by `git cherry`, no uncommitted changes, no running worker), run
against `archive/k3d-manager-<version>`, which Step 8 pushes at the deleted branch's exact tip: 130 worktrees and
branches removed, 1 kept (an open dispatch row), git refused none.

## Fix options (for triage)

- `prune` falls back to `archive/k3d-manager-<version>` when the remote release branch is gone.
- `/post-merge` runs `prune --yes` before Step 8 deletes release branches.
- The open-spec check (`:1227`) and `status` fall back to the archive tag, or skip a row whose branch is gone with a
  warning instead of refusing every start.
- Review starts get `--role review` by default when the spec is a `review-*` brief, so `close` works.
