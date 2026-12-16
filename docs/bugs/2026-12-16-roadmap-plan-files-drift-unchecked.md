# Release plan files drift from the roadmap unchecked: moved plans keep their old prefix, orphan specs go unnoticed

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-16
**Prior art:** `docs/bugs/2026-11-19-plan-dashboard-counts-child-specs-as-plans.md` (not scored) — read, different defect (child specs counted as plans); `docs/bugs/2026-11-07-forecast-milestones-drift-and-folded-releases.md` (not scored) — read, different defect (milestones JSON vs roadmap headings; notes it ignores plan file names); `make find-similar-docs` not run (m4)

## What happened

2026-12-16, on m4, branch `k3d-manager-v1.51.0` (`02e20779`): Claude counted release plans by `docs/plans/vX.Y.Z-*.md`
file names and told the operator v1.52.0 held 7 plans, then 6. `docs/roadmap.md` ("Candidate milestone — v1.52.0":
"Full at 5 of 5 plans") lists 5. The operator nearly moved a plan on the wrong number.

- `docs/plans/v1.52.0-engineering-work-tracking.md`: moved to v1.53.0 on 2026-12-14 (roadmap), file prefix unchanged.
- `docs/plans/v1.52.0-gemini-operational-contract-verifier.md`: in **no** roadmap section and no backlog position (orphan).
- `docs/plans/v1.50.0-node-tunnel-fault-drill.md`: in v1.53.0 per the roadmap, still `v1.50.0-`.
- `docs/plans/v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md`: a bug-fix spec counted as a plan by the plans metric
  (`bin/k3dm-vectordb-metrics`), same morning.

Nothing checks that every `docs/plans/vX.Y.Z-*.md` file is named in that release's roadmap section (or is a child or fix
spec of one), nor that every roadmap plan has a file.

## Fix options (for triage)

1. A check run by `make test-pytest` and pre-commit: each plan file maps to a roadmap entry of the same release (by
   link), or declares `**Parent plan:**` / a bug-fix `**Release:**` line; each roadmap plan link resolves. Fails on
   orphans and stale prefixes.
2. Rename moved plan files as part of every move (`git mv`, links updated), enforced by option 1.
3. The plans metric reads release membership from the roadmap links, not file prefixes.
