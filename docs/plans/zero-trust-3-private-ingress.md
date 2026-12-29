# Zero trust step 3: operator pages only on Tailscale

**Status:** DRAFT, 2026-12-25 — decisions recorded, facts to collect before the spec
**Track:** security, standing (`docs/security/zero-trust.md`, step 3); no release slot
**Approval:** operator, 2026-12-14: "Yes" (plan this step first); 2026-12-25: "I wonder if we should move public grafana, argocd, alert manage to tailscale instead hosting on clouadflare", then "yes" to "Do you accept that Grafana, ArgoCD, Alertmanager and Prometheus open only on your devices with Tailscale?"
**Lead:** the security agent rates and reviews; Claude writes and verifies; Luna builds; the operator applies the Tailscale rules and approves each live step

## Goal

A page that only the operator needs has no public address.

| Page | Today | After |
|---|---|---|
| ArgoCD | Cloudflare tunnel | tailnet only |
| Grafana | Cloudflare tunnel | tailnet only |
| Alertmanager | Cloudflare tunnel | tailnet only |
| Prometheus | Cloudflare tunnel | tailnet only (first: [3a](zero-trust-3a-prometheus.md)) |
| shop frontend | Cloudflare tunnel | tailnet only (operator, 2026-12-28), after the four above |
| Keycloak | Cloudflare tunnel | the admin area tailnet only; the sign-in follows last, see "The shop" |
| webhook | Cloudflare tunnel | unchanged: Slack must reach it |

## The shop (operator, 2026-12-28)

Asked whether anyone else needs to open the shop: "only me but I think we can keep those test accounts even after we move to tailnet". So the frontend moves too, and the test accounts, the smoke user and their sign-in tests stay as they are.

Keycloak moves last, because machines use its public address too, not only the browser:

- The services of the shop on the Hostinger cluster take the issuer and the signing keys from it: `OAUTH2_ISSUER_URI`, `OAUTH2_JWK_SET_URI` in basket, order, payment (`k8s/base/configmap.yaml`) and product-catalog (`k8s/base/configmap.env`). Without it they refuse each sign-in.
- The address is built into the image of the frontend (`VITE_KEYCLOAK_URL`, `.github/workflows/ci.yml:15`, and the content policy in `nginx.conf:23`): a new address means a new image.
- The issuer in each token must be the same for browser and services, so all of them change in one step.

To decide with facts: does the Hostinger node join the tailnet (with a rule that it reaches only Keycloak), or do the services get the keys inside their cluster. Also to check: does Stripe call the payment service from outside.

## Names

Each page gets a name of its own, not the name of the Mac and a port: `argocd.<tailnet>.ts.net`, `grafana.<tailnet>.ts.net`, `alertmanager.<tailnet>.ts.net`, `prometheus.<tailnet>.ts.net`, and one for the Keycloak admin area. Tailscale calls this a Service: a name, an address and a port that a tagged host offers.

- The name stays when the hub moves to another machine. Links, bookmarks and sign-in redirects do not change again.
- The rule is for one page (`svc:argocd`), not for a whole Mac.
- Order that works: make the Service in the console, set the rule, offer it on the host, approve. A host that offers it before it exists does not show up.
- raptor gets its name first and proves the way. The first page of the hub follows only when that works, with the block for the KGI computer tested.
- The M5 has a tag and version 1.104.7, and no serve setup today (read-only look, 2026-12-25). A Service needs a tagged host and 1.86.0 or later.

## Order

One page at a time: open the tailnet address, move readers and links, test, then remove the public route. Each step can be undone by one commit and one deploy.

**Changed 2026-12-29** (operator: "can we base on the precedent to start now?"): Prometheus, Alertmanager, Grafana, ArgoCD, shop frontend, Keycloak. Prometheus has the fewest readers and no sign-in through Keycloak, and the tool to repair the hub does not move while the way is new.

| By | Step |
|---|---|
| 2027-01-10 | Prometheus moved |
| 2027-01-25 | Alertmanager, Grafana and ArgoCD moved |
| 2027-01-31 | Shop frontend moved; a date for Keycloak |

## Readers of the public names (grep, 2026-12-25; to be completed)

- `scripts/etc/cloudflared/config.yml`, `scripts/etc/cloudflared-config.yml.tmpl`: the routes
- `bin/cluster-status:432-481`, `bin/cluster-up:1636`
- `scripts/lib/webhook/smoke.py:318,338,347,422,446,586,599`, `scripts/lib/acceptance/live.py:37`
- `scripts/plugins/argocd.sh:68`, `scripts/plugins/hub_recovery.sh:204`, `scripts/etc/argocd/vars.sh:20`
- `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml:105-106`, `scripts/etc/observability/istio.yaml:23,52`
- `scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml:268`: a link in a message
- frontend and Keycloak (grep 2026-12-28): `scripts/lib/webhook/smoke.py:85,279,300,387,403,578-579`, `bin/cluster-up:1296,1637`, `bin/hub-cutover:247`, `Makefile:1364-1365`, `scripts/etc/argocd/vars.sh:55`, `scripts/etc/cloudflared/origins.tsv:2-4`, `scripts/plugins/keycloak.sh:68,491,870`, `scripts/plugins/e2e.sh:316`, `scripts/plugins/hub_recovery.sh:371`, `scripts/plugins/loadtest.sh:120`
- shopping-cart-infra: `identity/keycloak/realm-shopping-cart.json:319,327` (redirect addresses), `identity/keycloak/kustomization.yaml:17`, `networking/istio/gateway.yaml:21`, `networking/istio/frontend-virtualservice.yaml:12`, `argocd/config/argocd-cm.yaml:18`
- to find: other Keycloak redirect addresses, links in Slack messages and e-mails, the Worker, alert rules on public endpoints, bookmarks in documents

## Facts to prove first

1. How the hub gives a page to the tailnet with a valid certificate (`tailscale serve --service=svc:<page>` on the m5, one Service for each page), and that it survives a restart of the Mac.
2. That ArgoCD and Grafana work behind it, with the sign-in through Keycloak and its redirect.
3. What reads the public names from outside the tailnet: the Cloudflare Worker, GitHub, the Hostinger cluster, cloud sessions.
4. The way in when Tailscale is down: directly on the m5. It is tested, not assumed.
5. That the Tailscale plan has Services: **proven** with raptor, 2026-12-25. If there is a limit on their number is open.
6. A Mac reaches a Service that it offers itself: **proven** on the M4, 2026-12-25. But the M5 does not look up tailnet names: Tailscale DNS is off there on purpose (`docs/howto/tailscale-break-glass.md`), so the hub does not find `argocd.<tailnet>.ts.net` by name; by address it works. The checks that run on the hub need a direct way to the page, or the address. Decide this before the first page moves. Pods on the hub are not tried.
7. The tailnet rules: only the operator's devices reach these ports; the KGI computer does not.

## Decisions

- A device without Tailscale does not open these pages (operator, 2026-12-25).
- Each page that moves gets its own tailnet name, as raptor does (operator, 2026-12-25: "same for the services that we migrate to tailnet").
- Never `tailscale funnel`.
