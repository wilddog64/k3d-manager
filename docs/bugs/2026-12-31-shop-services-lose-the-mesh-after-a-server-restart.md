# After a restart of the Hostinger server the shop services do not answer over the mesh

**Status:** OPEN — the shop works again since 2026-12-31 (three services restarted by the operator); the cause is not repaired
**Priority:** P2: the shop's products, orders and basket failed for about 11 hours; workaround: restart the three services
**Introduced by:** unknown
**Introducing change reviewed:** unknown
**Should have been caught by:** live check
**Triage:** patch → v1.52.2 — operator, 2027-01-01 ("ok, let's release v1.52.1, and get v1.52.2 started" to "Do you want these four bugs in v1.52.2?")
**Waiting on:** spec — since 2027-01-01
**Target:** the next bug-fix release after v1.52.1 (operator, 2026-12-31: "then we can leave for the next bug fix")
**Severity:** demo shop unusable, databases untouched
**Prior art:** `docs/bugs/2026-10-20-hostinger-multi-service-502-kubernetes-api-timeouts.md` (by name; another cause); the similarity search was unavailable (Keychain locked for the session)

## What was seen (m5-air.local and `ubuntu-hostinger`, read only, 2026-12-31)

- `https://frontend.3ai-talk.org/api/products` and `/api/orders`: 502 after 10 seconds; the page itself: 200.
- nginx of the frontend: `recv() failed (104: Connection reset by peer) while reading response header from upstream`, for the product and the order service.
- ztunnel: `connection failed: deadline has elapsed`, from the frontend to port 15008 of the product and the basket service, 40 times in 30 minutes.
- From the frontend, the product and basket addresses timed out. The health checks of the node to the same service were answered with 200.
- The services had last restarted 37 hours before, with the server (ztunnel 38 hours before). The frontend was new: `make refresh` restarts it (`_hostinger_refresh_frontend_dns`, `scripts/lib/providers/k3s-hostinger.sh`), on 2026-12-30.
- The health report was slow from the first run after that restart: 115 seconds instead of 16. So Hermes wrote "health report is late" to Slack.
- After `rollout restart` of product-catalog, order-service and basket-service: products 200 in 0.3 seconds, orders 401 as without a login, no new ztunnel errors in two minutes, health report 16 seconds.

## Cause: likely, not proven

The three services came back after the server restart without a working mesh listener on port 15008. The old frontend still reached them, perhaps because it had the same fault and spoke without the mesh. The restarted frontend was in the mesh and could not. The state of the old containers is gone, so this needs a planned restart of the server, or a test cluster, to prove.

## Two repairs to think about

1. After a server restart, or in `make refresh`, ask each shop service through the frontend and restart those that do not answer.
2. A message that names the fault: a shop that fails for hours was only seen as "health report is late".
