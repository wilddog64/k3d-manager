# `make hub-rollback` stops with "promotion tag … is not available" because it reads `FETCH_HEAD` after a separate fetch

**Status:** OPEN — captured 2026-12-19 from the operator's run on m5; fix not specced
**Priority:** P2 (proposed) — the undo for a bad hub update can fail; it stops before changing anything, so the workaround is to run it again
**Introduced by:** `aa1196ed` (v1.43.15; first commit with the line, by `git log -S`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-19
**Prior art:** `ls docs/bugs/*hub-rollback*` — `2026-11-11-hub-rollback-confirmation-hides-dropped-commits.md`, different problem (by title); similarity search unavailable (no embeddings credential in this session)

## Seen (m5, 2026-12-19)

    * tag hub-promote/20261108T134641Z -> FETCH_HEAD
    fatal: Not a valid object name FETCH_HEAD
    [hub-promote] ERROR: promotion tag refs/tags/hub-promote/20261108T134641Z is not available

The tag exists on origin (`6ec88938`). `deploy/hub` stayed at `6a78b8db`.

## Cause

`bin/k3dm-hub-promote:360`, in `rollback`, loops over every promotion tag and runs `git fetch <tag>` and then
`git cat-file -p FETCH_HEAD`. `FETCH_HEAD` is one file per worktree that a fetch rewrites, so a second fetch in the same
checkout between the two commands leaves it empty or pointing elsewhere.

Likely second fetch, **not proven**: repo-sync on m5 (`bin/k3dm-repo-sync:281-286` fetches `deploy/hub` in the hub
checkout). The loop has 98 tags today, so the chance grows with every promotion. If the other fetch leaves a valid
commit there, the read succeeds with the wrong object and the old/new SHA check stops it.

## Fix direction

Fetch all `hub-promote/*` tags once, into a private ref namespace, and read each by its own ref; never read
`FETCH_HEAD`. Test: a stub git that empties `FETCH_HEAD` after each fetch must not break the rollback plan (red on the
current code), with a missing tag still refused.
