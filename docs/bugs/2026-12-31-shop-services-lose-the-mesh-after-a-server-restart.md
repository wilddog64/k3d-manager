# A refresh of Hostinger takes the shop out of the mesh (first seen as "after a server restart")

**Status:** LIVE-VERIFIED — `218b0ed3`, 2027-01-01: a real refresh of Hostinger kept the mesh label, and the shop works without a restart by hand (SM-E1 and SM-E2 passed). `deploy_keycloak` is tested offline only.
**Fix commit:** 218b0ed3
**Live evidence:** 2027-01-01 · run sm-e2-hostinger-refresh-20270101 · env ubuntu-hostinger · scenario one-refresh-keeps-the-mesh-label-and-the-shop · commit b3370802 · proves fix
**Priority:** P2: the shop's products, orders and basket failed for about 11 hours; workaround: after each refresh of Hostinger, restart the three services
**Introduced by:** `1b97c7cc` (2026-03-31) wrote the namespace apply; it does harm since Argo CD manages this namespace with the mesh label
**Introducing change reviewed:** unknown
**Should have been caught by:** offline test
**Branch:** `k3d-manager-v1.52.2`
**Intent approval words:** "yes" to "Do you approve the checks SM-E1 and SM-E2, so that Luna can build the repair for the shop?"; the question showed the code of the checks
**Intent approved:** operator, 2027-01-01
**Triage:** patch → v1.52.2 — operator, 2027-01-01 ("ok, let's release v1.52.1, and get v1.52.2 started" to "Do you want these four bugs in v1.52.2?")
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

## Other places with the same pattern (`kubectl diff`, read only, 2027-01-01)

| Place | Namespace | What an apply would delete today |
|---|---|---|
| `scripts/plugins/shopping_cart.sh:475` | `shopping-cart-apps` on Hostinger | the mesh label, three Argo CD marks and labels: **this bug** |
| the same | `shopping-cart-payment`, `shopping-cart-data` | nothing |
| `scripts/plugins/keycloak.sh:111` | `identity` on the hub | the Argo CD mark and four labels: **repaired here too** |
| `shopping_cart.sh:622`, `observability.sh:26` | `secrets`, `monitoring`, hub and Hostinger | nothing |
| `eso.sh:231` | `shopping-cart-data` by default | nothing |
| `dev_hub.sh:269`, `bin/hub-up:64-65` | a throwaway hub, a drill cluster | not checked; both are new clusters |

The last three rows stay as they are: no harm today, and several tests pin their calls.

## Change

1. `scripts/plugins/shopping_cart.sh`, new private function before `shopping_cart_create_ghcr_pull_secret`:

```bash
function _shopping_cart_ensure_app_namespace() {
  local ctx="$1" ns="$2" found
  found="$(kubectl get namespace "$ns" --context "$ctx" --ignore-not-found -o name)" || return 1
  [[ -z "$found" ]] || return 0
  kubectl create namespace "$ns" --context "$ctx" >/dev/null
}
```

   In the loop, the three lines `kubectl create namespace "$ns" ... | kubectl apply ...` become `_shopping_cart_ensure_app_namespace "${_ctx}" "$ns" || return 1`. The `kubectl label` calls, the secret and the service account stay as they are.
2. `scripts/plugins/keycloak.sh:111`, the one line becomes:

```bash
   local _keycloak_ns_found
   _keycloak_ns_found="$(_kubectl get namespace "$KEYCLOAK_NAMESPACE" --ignore-not-found -o name)" || return 1
   if [[ -z "$_keycloak_ns_found" ]]; then
      _kubectl create namespace "$KEYCLOAK_NAMESPACE" >/dev/null || return 1
   fi
```

## Tests

The stand-in for `kubectl` keeps its namespaces in files below `$BATS_TEST_TMPDIR` and refuses to run with another folder. An `apply` of a `kind: Namespace` text writes exactly the labels of that text, as the real one did on 2027-01-01 (`kubectl diff`, client v1.37.4, `ubuntu-hostinger`).

| Test | File | Red when |
|---|---|---|
| T1 all three namespaces exist, `shopping-cart-apps` with `istio.io/dataplane-mode: ambient` and an Argo CD mark: both still there, the two labels set, three secrets applied | `shopping_cart_ghcr_pull_secret.bats` | the code before |
| T2 none exists: each is created once, in the context that was given (positive control for T1) | the same | the create is removed; the context is dropped |
| T3 the question for the namespace fails: the function ends with an error, and nothing is created, labelled or applied | the same | the error is taken as "missing" |
| T4 `deploy_keycloak` with an existing `identity` that has an Argo CD mark: still there; stop the run at `_helm repo add` with a stand-in that fails | `keycloak.bats` | the code before |
| T5 the same with no `identity`: created once (positive control for T4) | the same | the create is removed |

## Contract readers

- `shopping_cart_create_ghcr_pull_secret`: called at `shopping_cart.sh:515` and `:1254`. `shopping_cart_provision_ghcr_pull_secret`: called at `scripts/lib/providers/k3s-hostinger.sh:1014` (an error becomes a warning, the refresh goes on, as today) and `bin/cluster-preflight:553` (an error stops the preflight, as today).
- Label `istio.io/dataplane-mode` on `shopping-cart-apps`: written by Argo CD only (`ubuntu-hostinger-shopping-cart-namespace`); read by istio and `bin/cluster-status:218-226`.
- `deploy_keycloak`: started by the operator only (`docs/howto/keycloak.md`).

Nothing here runs by itself or with other rights than today.

## Acceptance

```yaml
must:
  - a refresh leaves every label and annotation of an existing shop namespace in place
  - a shop namespace that is missing is created, in the context that was given
  - deploy_keycloak leaves the labels and annotations of an existing namespace in place, and creates a missing one
must_not:
  - an existing namespace gets an apply of an almost empty text
  - a failed question for the namespace counts as "the namespace is missing"
  - the pull token appears in the arguments of a command
evidence:
  - id: SM-E1
    kind: offline
    proves: all must and must_not, by tests T1 to T5 and the existing test for the token, under bash 5 and bash 3.2; T1 and T4 red on the code before, the others with the planted mistake of their row
    intent: A refresh no longer deletes the mesh label of the shop, and it still creates a shop namespace that is missing.
  - id: SM-E2
    kind: live
    proves: must 1 on Hostinger; labels and annotations of the three namespaces before and after one refresh, no "disabled from ambient mesh" in the log of istio-cni, products 200 and orders 401 from outside without a restart of the three services
    intent: After a real refresh of Hostinger, which you start, the shop still shows its products without any restart by hand.
interface:
  - shopping_cart_provision_ghcr_pull_secret with APP_CONTEXT
  - deploy_keycloak
```

If SM-E2 fails, the way back is that of 2026-12-31: `rollout restart` of the three services by the operator.

## Files

| File | Change |
|---|---|
| `scripts/plugins/shopping_cart.sh` | the new function and its call |
| `scripts/plugins/keycloak.sh` | the namespace line |
| `scripts/tests/plugins/shopping_cart_ghcr_pull_secret.bats` | T1 to T3 |
| `scripts/tests/plugins/keycloak.bats` | T4 and T5 |

## Rules for the worker

- Read both functions and both test files first. Bash 3.2 must be able to run it. LF line endings, no comments in the shell code, no other change.
- `shellcheck` on both plugins shows nothing new. Run both test files under bash 5, and again with a PATH whose first `bash` is `/bin/bash` 3.2; `BATS_SHELL` does not do this.
- An assertion `[[ ]]` that is not the last line of a test ends with `|| false`.
- Commit message: `fix(shopping-cart): a refresh keeps the labels of an existing namespace`. Report the commit.

## What not to do

- Do NOT touch a live cluster, `memory-bank/` or a file outside the table.
- Do NOT change the other places of the pattern.
- Do NOT create a pull request, and do NOT skip hooks (`--no-verify`).

## Not in this repair

A message that names the fault: a shop that fails for hours was only seen as "health report is late". The check of the shop after a refresh is the first example for the plan of automatic live checks (operator, 2027-01-01: "yes").

## Live check SM-E2 (2027-01-01, hub at `b3370802`, started by the operator, read by Claude)

- The refresh ran through the repaired step: the pull secret of `shopping-cart-apps` was written during it.
- All labels of the three namespaces are the same before and after, `istio.io/dataplane-mode=ambient` included. All annotations of `shopping-cart-apps` and `shopping-cart-payment` are the same. `shopping-cart-data` lost only `kubectl.kubernetes.io/last-applied-configuration`, the trace of our old apply; the last writer of that namespace is Argo CD, not our script.
- istio-cni: no "disabled from ambient mesh" since the start of the refresh; the same search finds 14 such lines from the days before, so the search works. ztunnel: no connection error.
- Products 200 and orders 401 from outside, for two minutes after the end; product-catalog, order-service and basket-service are the same pods as before.
- During the refresh the shop answered 502 twice, for about 10 seconds each. By the times, this is the refresh itself: it restarts the SSH tunnel, and later the frontend. This was so before the repair and is not part of it.
