# Blind review brief — v1.49.0 plan 2 child A (basket flag via OpenFeature/flagd)

**Status:** REVIEW BRIEF round 1 — 2026-12-06 (spec rev 1) · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "go ahead to start plan 2 and plan 3" (covers writing and blind-reviewing the child specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-feature-flags-a-basket-flag.md` (the spec under review); The basket repo at ~/src/gitrepo/personal/shopping-carts/shopping-cart-basket, read at origin/main (git show origin/main:<path>): go.mod, internal/config/config.go, internal/handler/cart_handler.go, internal/handler/middleware.go, internal/service/cart_service.go, internal/repository/cart_repository.go, internal/model/cart.go, pkg/response/response.go, cmd/server/main.go, .golangci.yml, .clinerules, .github/copilot-instructions.md, .github/workflows/go-ci.yml. Upstream at the tags (read only if your environment allows; the spec quotes them): open-feature/go-sdk v1.20.0, go-sdk-contrib providers/flagd/v0.8.1; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. Is the byte-identical-when-off claim achievable and actually tested by T8 (gin JSON encoding, envelope, ToResponse value vs pointer)?
2. Does the global openfeature singleton make the tests order-dependent or racy (T1, T2, T5 under -race and parallel packages)? Is the T1 'no provider registered' check feasible with the v1.20.0 API?
3. Is T5 (unreachable loopback, New returns in 1 s, CartSummary with 2 s context returns default/ERROR) deterministic given the flagd RPC provider's connect/retry behaviour?
4. Bounded labels, histogram placement and the 401/500 no-evaluation rule: any gap? Any repo rule (.clinerules, copilot-instructions) the spec violates?
5. Is every must_not red on its named mutant; any vacuous test?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
