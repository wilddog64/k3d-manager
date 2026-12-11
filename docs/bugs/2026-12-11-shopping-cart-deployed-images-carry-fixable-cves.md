# shopping-cart: deployed app images carry fixable CVEs (catalog 9 HIGH) and the CVE promoter has not replaced them

**Status:** OPEN — found by Claude 2026-12-11 (read-only Trivy VulnerabilityReports on Hostinger) while triaging Dependabot PRs
**Priority:** P2 (proposed; Neon classifies; security track, so never below P2) — no CRITICAL; the HIGH findings are
denial of service in Python libraries of product-catalog, plus an HTTPS-proxy interception bug in urllib3 that applies
only when a proxy is used
**Introduced by:** unknown (images built before the upstream fixes; no rebuild since)
**Should have been caught by:** deploy step (the hub `app-cve-scanner` CronJob is meant to promote or rebuild when a
deployed image has HIGH/CRITICAL findings)
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-11 (why `app-cve-scanner` did not act; Claude's SSH read of the hub
failed host-key verification, not bypassed)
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

## Root cause (open)

`scripts/etc/argocd/platform-ops/app-cve-scan.sh` promotes a clean `sha-*` candidate, or requests a rebuild, when the
deployed image has HIGH/CRITICAL findings (cooldown `REBUILD_COOLDOWN_SECONDS` 259200). Catalog has had 9 HIGH
without a promotion. Unknown which step stops it: no clean candidate, the rebuild request, the cooldown state in
ConfigMap `app-cve-scan-rebuild-state`, the digest-only catalog image (no tag), or the job not running. Needs the hub
job log (`kubectl -n platform-ops logs` of the latest `app-cve-scanner` job, read-only).

## Fix direction

1. Read the hub scanner log and rebuild-state ConfigMap; fix the step that stops it (spec if code changes).
2. Rebuild catalog, order, basket and payment from main; bump `golang.org/x/net` to 0.62.0 in order and basket.
3. Promote through the existing pin path (`cve-pins/hub`), then confirm with fresh Trivy reports.
