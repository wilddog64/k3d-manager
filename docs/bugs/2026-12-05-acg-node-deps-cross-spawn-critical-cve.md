# ACG Node tooling pins cross-spawn 7.0.6 and glob below their fixes: 1 critical, 2 high, 1 moderate Dependabot alert

**Status:** VERIFIED — fixed by `a34af283` (lib-foundation v0.5.15)
**Priority:** P2
**Classified:** P3 by Neon (gemini-4-neon-medium), 2026-12-06 — Windows-only advisories on a dev-only path; doc P2 stands (operator)
**Triage:** fix now → v1.49.0 (fix landed `lf-v0515-cross-spawn`; live check owed; operator, groom 2026-12-06)
**Branch:** `k3d-manager-v1.49.0`
**Introduced by:** pre-existing (advisories published; alerts opened 2026-12-05)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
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

In lib-foundation: override the transitive `cross-spawn` to `^7.1.1` (proven: 7.1.2). Do **not** override `glob`: glob 14 breaks
`jest --coverage` under jest 29 (moderate accepted); spec `docs/plans/lib-foundation-v0.5.15-acg-cross-spawn-override.md`, run the ACG jest suite, release, subtree-pull into k3d-manager. Check whether Dependabot alerts should
be enabled on lib-foundation.

## Exposure (2026-12-05, after npm audit)

All three cross-spawn advisories are **Windows-only** (command/argument injection when spawning on Windows); the path is
dev-only (`jest → @jest/core → jest-changed-files → execa → cross-spawn`). We run on macOS and Linux only. Neon's
spec review (2026-12-05) judged P1 over-classified and cited `lib-foundation/docs/bugs/2026-09-12-acg-npm-audit-brace-expansion-js-yaml.md`
(two high dev-only jest CVEs rated P3). The operator's P1 call preceded this finding; re-asked 2026-12-05.

## Fix shipped (2026-12-05)

lib-foundation PR #101 merged (`a4a55f8e`, operator), tagged `v0.5.15`; subtree-pulled into `k3d-manager-v1.49.0` as
`a34af283` (subtree blob-for-blob equal to the tag; lock cross-spawn 7.1.2). Alerts #18-#20 (and #21 glob, accepted)
are raised on the default branch `main`, so E2 is read after the v1.49.0 release PR merges.

## Check — 2026-12-13 (Claude, read-only)

The lockfile has cross-spawn 7.1.2. GitHub marks alerts 18, 19 and 20 fixed (2026-12-10). Alert 21 (glob, medium) is still open and tracked separately.
