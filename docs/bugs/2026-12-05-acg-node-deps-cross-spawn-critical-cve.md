# ACG Node tooling pins cross-spawn 7.0.6 and glob below their fixes: 1 critical, 2 high, 1 moderate Dependabot alert

**Status:** OPEN — captured 2026-12-05
**Priority:** P1 (operator, 2026-12-05: "go with P1 as you said") — pin-review rule: a critical/high CVE gets a patch release; exposure is local dev tooling (ACG Playwright/jest helpers on operator machines), not a cluster workload
**Introduced by:** pre-existing (advisories published; alerts opened 2026-12-05)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-05 (lib-foundation spec; blocks the k3d-manager v1.49.0 release PR as a P1)
**Branch:** lib-foundation (fix upstream first, then subtree-pull into k3d-manager)
**Prior art:** `lib-foundation/docs/bugs/2026-09-12-acg-npm-audit-brace-expansion-js-yaml.md` (same class, different packages, read); exact-slug glob `*cross-spawn*`, `*dependabot*`: no match for these advisories

## What happened

Seen in the k3d-manager push banner and listed read-only with `gh api .../dependabot/alerts?state=open` (2026-12-05):

| # | Severity | Package | Fixed in | Advisory |
|---|---|---|---|---|
| 18 | critical | npm/cross-spawn | 7.1.0 | GHSA-ghv9-86vm-4v8m |
| 19 | high | npm/cross-spawn | 7.1.0 | GHSA-m6qr-m48x-3xhh |
| 20 | high | npm/cross-spawn | 7.1.1 | GHSA-w3gc-668g-rf8f |
| 21 | medium | npm/glob | 14.0.6 | GHSA-c6wh-w8c3-cv3g |

All in `scripts/lib/foundation/scripts/lib/acg/package-lock.json` (the lib-foundation subtree). Upstream
`lib-foundation/scripts/lib/acg/package-lock.json:1499-1500` pins `node_modules/cross-spawn` `7.0.6`, so the source
is affected too. lib-foundation lists no open alerts (Dependabot alerts likely not enabled there; not checked).

## Fix direction

In lib-foundation: bump the transitive `cross-spawn` to ≥ 7.1.1 and `glob` to ≥ 14.0.6 (npm `overrides` if the direct
dependents lag), run the ACG jest suite, release, subtree-pull into k3d-manager. Check whether Dependabot alerts should
be enabled on lib-foundation.
