# The "waiting to promote" alert reads as if the release were ready

**Status:** OPEN — triaged, fix spec not written
**Priority:** P3 (proposed; Neon classifies)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Misleading alert wording; the alert works as designed for hub updates, not release readiness."
**Introduced by:** v1.44.0 (`deploy-hub-behind-alert`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** patch → v1.50.1 (operator, 2026-12-13: "go ahead to file this small bug, and find a good time to have it fix"; Claude chose the release)
**Branch:** k3d-manager-v1.50.1
**Waiting on:** dispatch — since 2026-12-13 (after v1.50.0 ships)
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

## Plan

Options 1 and 3 in v1.50.1; option 2 is decided when the spec is written. One batch with the two open bugs in the same collector, after checking
that they still reproduce: `docs/bugs/2026-11-17-promote-waiting-stuck-on-squash-merged-release-branch.md` (P2) and
`docs/bugs/2026-11-13-deploy-hub-behind-alert-r2-test-gaps-and-detached-head.md` (P3). Their old target releases have shipped, so the next triage
sets a new one. Not before v1.50.0: the alert is only misleading, and the collector runs on the hub.
