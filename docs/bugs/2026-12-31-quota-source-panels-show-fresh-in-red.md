# The panels "Claude quota source" and "Codex quota source" show "fresh" in red

**Status:** OPEN — captured 2026-12-31 (Claude), from a picture of the operator
**Priority:** P3 (proposed)
**Introduced by:** unknown
**Introducing change reviewed:** unknown
**Should have been caught by:** review
**Waiting on:** triage
**Severity:** wrong colour only; text and numbers are right
**Prior art:** none by name (`docs/bugs/*quota*`)

`scripts/etc/argocd/platform-ops/grafana-dashboard-agent-cost.yaml`: the query gives 0 for "no source", 1 for "fresh" and 2 for "stale". In these two panels red starts at 1, so "fresh" is red. The panel "agy quota source" is green for the same value.

Expected: 0 and 2 warn, 1 is green, in all three panels; a test holds colour and text together.
