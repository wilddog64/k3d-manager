# Review: e2e 429 fix specs A and B (blind spec review, read-only)

**Status:** REVIEW BRIEF — 2026-11-29 · reviewers: Fable, Neon, Carbon (independent, blind)
**Intent approved:** operator, 2026-11-29
**Intent approval words:** "Yes, approve and start" (answer to: add Intent approved and start both reviews now?)
**Role:** review — change no files; your last message is the review.

## What to review

1. `docs/plans/v1.47.0-e2e-429-a-order-rate-limit-e2e-only.md` — k3d-manager: e2e-only `RATE_LIMIT_PER_SECOND` /
   `RATE_LIMIT_BURST` on the e2e order Deployment, plus a bats test.
2. `docs/plans/v1.47.0-e2e-429-b-cancel-tests-assert-business-error.md` — shopping-cart-e2e-tests repo: the two
   "should not cancel" Playwright tests assert `HTTP 400 INVALID_STATE` instead of catching any error.

Parent bug (context only): `docs/bugs/2026-11-25-e2e-order-cancel-flow-hits-order-rate-limit-429.md`.
Repo rules: `docs/process/rules.md` (Acceptance block, Contract readers, Test controls, Prove external behaviour) and
`CLAUDE.md`.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.47.0-e2e-429-a-order-rate-limit-e2e-only.md` | read only (spec A) |
| `docs/plans/v1.47.0-e2e-429-b-cancel-tests-assert-business-error.md` | read only (spec B) |
| `docs/bugs/2026-11-25-e2e-order-cancel-flow-hits-order-rate-limit-429.md` | read only (context) |
| `scripts/etc/e2e/order.yaml` | read only |
| `scripts/etc/e2e/kustomization.yaml` | read only |
| `scripts/plugins/e2e.sh` | read only |

## Check, by reading the actual files (do not trust the specs' claims)

- k3d-manager: `scripts/etc/e2e/order.yaml`, `scripts/etc/e2e/kustomization.yaml`, `scripts/plugins/e2e.sh`
  (substrate apply, image pruner), existing tests under `scripts/tests/plugins/e2e*.bats`.
- e2e-tests repo (local clone, read-only): `~/src/gitrepo/personal/shopping-carts/shopping-cart-e2e-tests`
  `tests/flows/order-management.spec.ts`, `tests/helpers/api-client.ts`, `playwright.config.ts`, `package.json`.
- Order service at the pinned tag (read-only): `gh api repos/wilddog64/shopping-cart-order/contents/<path>?ref=56033880a16e77ad5df0752eac8ad1c00c4a258a`
  for `go/internal/config/config.go`, `go/cmd/server/main.go`, `go/internal/httpx/middleware.go`,
  `go/internal/order/service.go`, `go/internal/order/handler.go`.

Questions:
1. Are the external-behaviour claims true at the pinned tag (env names, 400 `INVALID_STATE` for cancel of SHIPPED and
   COMPLETED, the client's error message format)?
2. Is 1000/1000 a sound e2e value? Does anything else in the suite rely on the limiter firing (a test that expects 429)?
3. Contract readers: anything else that reads `order.yaml`, the e2e overlay, or these two tests that the specs missed?
4. Is every `must_not` red on pre-fix code (or against its named mutant)? Is each evidence item runnable as written,
   offline where it says offline, and does it prove what it claims? Is B-E1's "scratch check" concrete enough?
5. Is the order of landing safe: A promoted and B's image published independently — can either alone leave e2e worse?
6. Anything a docs-and-test worker (Flash) could get wrong.

## Report

Findings with severity (blocker / should-fix / nit), file:line, and the concrete fix; then a verdict per spec
(READY / NEEDS FIXES). Under 500 words.
