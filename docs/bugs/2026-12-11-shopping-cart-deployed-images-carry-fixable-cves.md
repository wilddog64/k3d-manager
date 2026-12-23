# shopping-cart: deployed app images carry fixable CVEs (catalog 9 HIGH) and the CVE promoter has not replaced them

**Status:** OPEN — found by Claude 2026-12-11 (read-only Trivy VulnerabilityReports on Hostinger) while triaging Dependabot PRs
**Priority:** P2 (proposed; Neon classifies; security track, so never below P2) — no CRITICAL; the HIGH findings are
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Automated CVE promoter stalls on non-zero candidates leaving fixable HIGH CVEs; manual promotion works around it."
denial of service in Python libraries of product-catalog, plus an HTTPS-proxy interception bug in urllib3 that applies
only when a proxy is used
**Introduced by:** unknown (images built before the upstream fixes; the promote-only-if-clean rule at `app-cve-scan.sh:929` keeps them)
**Should have been caught by:** deploy step (the hub `app-cve-scanner` CronJob is meant to promote or rebuild when a
deployed image has HIGH/CRITICAL findings)
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** scheduled run — since 2026-12-11 (promoter half live-verified 18:44Z: catalog 57→1, order 6→4, see `docs/assets/2026-12-11-cve-promoter-live-check.txt`; basket still 9, same-image candidate, rebuild in cooldown until ~2026-12-14; catalog's last finding CVE-2025-47273 needs an upstream base fix)
**Prior art:** not run (embeddings store unreachable: context `k3d-k3d-cluster` missing); `ls docs/bugs` for
cve/trivy/vuln found only v1.23.0 CVE pipeline fixes, none about a deployed image left unpromoted

## What happened

Trivy Operator reports in `shopping-cart-apps` and `shopping-cart-payment` on Hostinger, read 2026-12-11:

| Image | Base | CRITICAL | HIGH | Unrated | Fixable |
|---|---|---|---|---|---|
| product-catalog (digest `sha256:3e77ceae45ee…`) | debian 13.7 (`python:3.15-slim`) | 0 | 9 | 102 | 111 |
| order | alpine 3.24.2 | 0 | 0 | 12 | 12 |
| basket | alpine 3.24.4 | 0 | 0 | 9 | 9 |
| payment | alpine 3.24.4 | 0 | 0 | 3 | 3 |
| frontend | alpine 3.24.4 | 0 | 0 | 0 | 0 |

Catalog HIGH: `msgpack` 1.1.2 (CVE-2026-114613, GHSA-6v7p-g79w-8964; fixed 1.2.3), `pyasn1` 0.6.4 (CVE-2026-119194..119197;
fixed 0.6.5, pulled by `python-jose`), `setuptools` 70.3.0 (CVE-2025-47273; fixed 78.1.1), `urllib3` 2.7.0
(CVE-2026-97687, CVE-2026-97689; fixed 2.8.0). Unrated: `libpq5`, krb5 and openssl Debian packages.

Order's unrated findings include `musl` 1.2.6-r2 (CVE-2026-107891, code execution via integer overflow; fixed -r3),
`zlib` 1.3.2-r0 (CVE-2026-85091, heap overflow; fixed -r1), Go `stdlib` 1.27.2 (CVE-2026-111943, crypto/x509; fixed
1.27.3), openssl and busybox. Every alpine fix is in the **3.24** branch: a rebuild on `alpine:3.24` picks them up, and
the Dependabot alpine 3.25 PRs (order #113/#114, basket #61/#62) are not needed for these. `golang.org/x/net` (order
v0.60.0, basket v0.59.0; fixed 0.62.0) needs a `go.mod` bump.

Trivy leaves new CVEs at UNKNOWN until NVD scores them, so the unrated findings can turn HIGH or CRITICAL later.
`app-cve-scan.sh` maps an UNKNOWN to its CVSS score when one is present (lines 177-181, 218).

## Root cause

Hub job `app-cve-scan-29949660` (CronJob `app-cve-scan`, daily 01:00 PT; read 2026-12-11 via `ssh m5-air.local`; the
earlier `m5-air` failure was only a missing known_hosts entry for that name on m4) shows the scanner works: it counts
UNRATED findings by CVSS, sees the deployed images as vulnerable and dispatches rebuilds. Promotion then stops at
`scripts/etc/argocd/platform-ops/app-cve-scan.sh:929`, which promotes only when the candidate has **zero**
HIGH/CRITICAL findings:

| Service | Deployed | Candidate | Result |
|---|---|---|---|
| product-catalog | 89 | `sha-e876f0e…` **1** | no promote; rebuild in cooldown (dispatched 86700 s ago) |
| order | 11 | `sha-8891062…` 8 | no promote; rebuild in cooldown |
| basket | 9 | `sha-73d4965…` 9 (same tag as deployed) | rebuild dispatched |
| payment | 2 | `sha-3dcdc18…` 3 | rebuild dispatched |

So one remaining finding (catalog) keeps 89 in production. Each rebuild of an unchanged commit also cannot clear CVEs
that need a source change (order/basket `golang.org/x/net`, Go stdlib through the `golang:1.27-alpine` builder pin).
Open sub-question: basket's candidate tag equals the deployed tag, so a same-commit rebuild may never yield a new
candidate.

## Fix direction

1. Operator decision: promote a candidate that is strictly better than the deployed image (fewer findings and no
   finding the deployed image lacks), not only a clean one; spec + Acceptance for `app-cve-scan.sh`.
2. Rebuild catalog, order, basket and payment from main; bump `golang.org/x/net` to 0.62.0 in order and basket.
3. Promote through the existing pin path (`cve-pins/hub`), then confirm with fresh Trivy reports.
