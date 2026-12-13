# The "waiting to promote" alert reads as if the release were ready

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** v1.44.0 (`deploy-hub-behind-alert`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-13
**Prior art:** `docs/bugs/2026-11-13-deploy-hub-behind-counts-docs-only-commits.md` — appended Recurrence (it covers fix option 2); `docs/bugs/2026-11-15-promote-waiting-alert-names-hub-promote-not-hub-deploy.md`, `docs/bugs/2026-11-17-promote-waiting-stuck-on-squash-merged-release-branch.md` — exact identifier grep, different root causes; similarity search not run

## What happened

Operator, 2026-12-13: "so then why promote reminder delivered earlier than what actually is". v1.50.0 still had open P1 work, yet the
reminder asked for a promote.

`K3dmPromoteWaiting` (`scripts/etc/prometheus/rules/repo-sync.yaml`) fires when `k3dm_repo_sync_promotable == 1` for 15 minutes. The
collector (`bin/k3dm-repo-sync`, `find_promotable`) sets that for a commit on the release branch that has green checks and that `deploy/hub` lacks.
It does not look at open P0/P1 bugs, running dispatches, owed live checks, or whether the commit changes anything the hub uses. A commit
that only edits documents triggers it too. The text "CI-green <sha> is waiting to promote" does not say any of this.

So the alert is correct as designed: a hub update is possible. It does not mean that the release is finished or that now is a good time.

## Fix options (for triage)

1. Text only: "A hub update is available (optional). This is not a release-ready signal", with the number of commits and open P0/P1 bugs.
2. Fire only when the commits change files the hub uses: consider reopening the closed P3 named under Prior art, which holds the proposed fix.
3. An operator hold ("not before <item>") that silences it until the named item lands, with an end date so that it cannot be forgotten.
