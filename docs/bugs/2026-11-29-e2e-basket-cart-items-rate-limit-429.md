# e2e flows hit the basket service rate limit (HTTP 429 on /api/v1/cart/items); tests pass only on retry

**Status:** OPEN — captured, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P2 (Claude proposed P2; Fable P3, higher stands until the operator decides) — 2 tests flaky per run; they pass on Playwr)
**Triage:** deferred to the P3 backlog, batched by file at a later groom — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** unplaced (P3 backlog)
**Classified:** P3 by Fable (blind, doc only), 2026-11-29 — test-only: two e2e tests flaky on basket 429s, pass on retry, no production impact.
**Introduced by:** pre-existing (exposed once the order limit was lifted for e2e by `c0c046af`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-05
**Prior art:** `docs/bugs/2026-11-25-e2e-order-cancel-flow-hits-order-rate-limit-429.md` (keyword) — read, same class (e2e traffic over a production rate limit), different service; its fix A changed order only (`scripts/etc/e2e/order.yaml`); `make find-similar-docs` not run
**Component:** `scripts/etc/e2e/basket.yaml` (no RATE_LIMIT override; only `order.yaml` has one)
**Filed:** 2026-11-29, Claude, during A-E3 of the order 429 fix

## What happened

m5 (hub), 2026-11-29 19:36 PST, `make e2e` run `1796009699-15077`. Claude streamed `job/e2e-run-1796009699-15077` in the
run's vCluster to `~/.k3dm/e2e/a-e3-1796009699-15077.log` (4386 lines). Result: 97 passed, **2 flaky**, 3 skipped, 0
failed. All 8 `RATE_LIMIT_EXCEEDED` lines are basket:

    Error: HTTP 429 http://basket.shopping-cart-apps.svc:8083/api/v1/cart/items: {"error":{"code":"RATE_LIMIT_EXCEEDED","message":"Too many requests. Please try again later."},"success":false}

One affected test: `tests/flows/order-management.spec.ts:302` "Order Status Queries › should show mixed order statuses".
Order had no 429s (env 1000/1000 confirmed in the same vCluster).

The summary keeps only each test's final attempt, so the flakiness is invisible in `~/.k3dm/e2e/<run>.json`.

## Fix options (for triage)

1. Same as order fix A: an e2e-only RATE_LIMIT override in `scripts/etc/e2e/basket.yaml` (production unchanged), after
   confirming basket's env var names from its source at the deployed tag.
2. Audit every service overlay for a rate limiter at once (product-catalog, payment) so the next one is not found by a
   flaky run.
