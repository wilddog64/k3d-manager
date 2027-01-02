# A refresh of Hostinger takes the shop out of the mesh (first seen as "after a server restart")

**Status:** OPEN — the shop works again since 2026-12-31 (three services restarted by the operator); the cause is proven since 2027-01-01 and not repaired: the next refresh breaks the shop again
**Priority:** P2: the shop's products, orders and basket failed for about 11 hours; workaround: after each refresh of Hostinger, restart the three services
**Introduced by:** `1b97c7cc` (2026-03-31) wrote the namespace apply; it does harm since Argo CD manages this namespace with the mesh label
**Introducing change reviewed:** unknown
**Should have been caught by:** offline test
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

## Cause: proven, 2027-01-01 (read only, `ubuntu-hostinger` through m5-air.local; istio 1.24.2, K3s v1.36.5, kubectl v1.37.4)

The server restart is not the cause. Our own refresh is.

1. After the restart of 2026-12-29 22:34Z all four shop programs were in the mesh: the log of `ztunnel` says `pod received, starting proxy` for each.
2. 2026-12-31 01:16:22Z, log of `istio-cni-node`: `Namespace shopping-cart-apps is disabled from ambient mesh`; its network rules are taken out of the running programs. 01:16:24Z: `is enabled in ambient mesh`. Only the frontend, which the refresh starts new at 01:16:30Z, is added again. The three old programs are not.
3. Who did it: the namespace's `managedFields` name `kubectl-label` at 01:16:22Z and `argocd-controller` at 01:16:24Z.
4. The code: `shopping_cart_create_ghcr_pull_secret` (`scripts/plugins/shopping_cart.sh:465`) sends `kubectl create namespace --dry-run=client -o yaml | kubectl apply`. Apply removes each label and annotation that the last applied text had and the new text has not. Argo CD wrote that last text, with `istio.io/dataplane-mode: ambient`. Then the function sets two labels by `kubectl label`.
5. Proof without a change: `kubectl diff` with the same text shows that `istio.io/dataplane-mode: ambient`, three Argo CD marks and the other labels would go, for `shopping-cart-apps`. For `shopping-cart-payment` and `shopping-cart-data` nothing would go.

**Who calls it on Hostinger:** `refresh_cluster` (`scripts/lib/providers/k3s-hostinger.sh:1014`), so `make refresh CLUSTER_PROVIDER=k3s-hostinger` and the Slack refresh (`scripts/lib/webhook/lifecycle.py:648`).

Not proven: why istio does not add the running programs again. The removal ended with an error (`failed to remove pod from mesh`), and the programs still carry the mark of being in. The repair does not depend on it.

## Repair, direction for the spec

1. Create a namespace only when it is missing, and never apply an almost empty text over one that exists. The two labels stay as they are.
2. The same pattern stands in `shopping_cart.sh:622`, `keycloak.sh:111`, `eso.sh:231`, `observability.sh:26`, `dev_hub.sh:269` and `bin/hub-up:64-65`. Check each with `kubectl diff` on its cluster; repair them through one helper.
3. Test: with a namespace that exists, no `apply` of a namespace is sent; with a missing one it is created. Red on the code of today.
4. Live: note labels and annotations of the three namespaces, refresh, compare; the shop's products and orders answer after it without a restart.
5. Not in this repair: a message that names the fault. A shop that fails for hours was only seen as "health report is late".
