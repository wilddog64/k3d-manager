# argocd-upgrade's `make up` is not tracked across a webhook restart

**Status:** LANDED — `a8d97fde`, v1.51.2 batch 6, checked offline by Claude 2026-12-26; was: OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (Neon 2026-12-05; was: P3 (proposed; Neon classifies))
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Webhook restart orphans the spawned upgrade and allows overlapping cluster operations; avoidable manually."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** none above threshold — not run (vector store unreachable: context `k3d-k3d-cluster` missing; exact-slug glob found nothing)

## What happened

Found by Fable and Neon reviewing v1.48.0 plan 2 rev 6 (2026-12-02). `_run_upgrade` with `stage == "acg"`
(`scripts/lib/webhook/lifecycle.py:263-266`) spawns `make up` with `_posix_spawn_job` (`setsid=True`) and waits on it,
but records no pid and writes no `<job>/action`. A webhook restart leaves that `make up` running (proved for `setsid`
children on m4, 2026-12-02, `bin/k3dm-plan2-launchd-probe`) while the job is marked `lost`, and `_running_cluster_job`
never saw it as a cluster job in the first place, so a cluster `up` can overlap it. Plan 2 Change 5 tracks
`_run_cluster`, `_run_cluster_resume` and `_run_make_target` only; this one is listed there as a known gap.

## Fix options (for triage)

- Call `commands.record_pid` after the spawn at `:265` and write `<job>/action` = `up` so it blocks and detaches like
  a cluster `up` (needs plan 2's Change 5 landed).
- Or refuse `argocd-upgrade` stage `acg` while a cluster job is active, and accept the restart gap.
