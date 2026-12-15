# Review brief — security public exposure, shopping-cart PRs (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** Neon (`gemini-4-neon-high`), blind: judge the diffs against the specs, not against any verdict
**Parent:** [`v1.50.0-security-public-exposure.md`](v1.50.0-security-public-exposure.md)
**Intent approved:** operator, 2026-12-11
Approval given in session ("approved").

## Task

Review three pull requests read-only (`gh pr diff <n> -R <repo>`, `gh pr view`); do not comment on GitHub, do not
check out, do not push. For each, report BLOCKING / SHOULD / NIT findings with file:line and a verdict
(APPROVE / APPROVE WITH FIXES / REQUEST CHANGES):

| PR | Spec |
|---|---|
| `wilddog64/shopping-cart-infra#116` | `docs/plans/v1.50.0-security-public-exposure-b1-infra.md` |
| `wilddog64/shopping-cart-order#112` | `docs/plans/v1.50.0-security-public-exposure-b2-order.md` |
| `wilddog64/shopping-cart-product-catalog#71` | `docs/plans/v1.50.0-security-public-exposure-b3-catalog.md` |

Check: every Change in the spec is done and nothing else; the ClusterIP Services, selectors and ports are untouched;
Keycloak health stays on; the new tests would fail on `main` and pass on the branch; nothing re-exposes a port; the
infra Makefile `apps-test` targets the container port each app's `k8s/base/deployment.yaml` declares; no secret or
address is introduced. Note anything the live steps in each spec's E2 would miss.

## Files

| File | Use |
|---|---|
| `docs/plans/v1.50.0-security-public-exposure-b1-infra.md` | spec for #116 |
| `docs/plans/v1.50.0-security-public-exposure-b2-order.md` | spec for #112 |
| `docs/plans/v1.50.0-security-public-exposure-b3-catalog.md` | spec for #71 |

## What NOT to Do

- Do NOT post reviews or comments on GitHub; do NOT edit, commit or push anything in any repo.
