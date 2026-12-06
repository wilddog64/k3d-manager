# shopping-cart-frontend CI signs its image but never attaches a vuln attestation

**Status:** OPEN — triaged operator, groom 2026-12-06
**Priority:** P3
**Classified:** P3 by Neon (gemini-4-neon-medium), 2026-12-06
**Triage:** carry → v1.50.0 (operator, groom 2026-12-06)
**Branch:** `k3d-manager-v1.50.0`
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-06
**Prior art:** none above threshold — exact slug glob `docs/bugs/*frontend*attest*`: no match; found by the cosign gate investigation in `docs/bugs/2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob.md`

## What happened

`cosign verify-attestation --type vuln --key <k3d-manager key> --insecure-ignore-tlog=true` on the running
`ghcr.io/wilddog64/shopping-cart-frontend@sha256:d3ee273d…` (Hostinger, 2026-12-05) → `Error: no matching
attestations`; its signature verifies. basket, order, payment and product-catalog have both. Frontend's
`.github/workflows/ci.yml:252-262` installs cosign and runs `cosign sign` only; the other four use the shared
`shopping-cart-infra/.github/workflows/build-push-deploy.yml`, which also attests.

## Fix direction

Add the Trivy scan + `cosign attest --type vuln` step to frontend CI (or move it onto the shared workflow), as a
shopping-cart-frontend spec (not a direct change).
