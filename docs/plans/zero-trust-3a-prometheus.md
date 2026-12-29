# Zero trust step 3a: Prometheus only on the tailnet

**Status:** SPEC rev 1 (Claude), 2026-12-29 — not reviewed, intents not approved, nothing live changed
**Parent:** [`zero-trust-3-private-ingress.md`](zero-trust-3-private-ingress.md); security track, no release slot
**Asked by:** operator, 2026-12-29: "can we base on the precedent to start now?" (to: "Shall I start with Prometheus, in this new order and with these dates?"); the precedent is raptor's own tailnet name, 2026-12-25
**Intent approved:** open
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude; **Reviewer:** the security agent, then the two reviews of a security change
**Risk:** low: no person uses the page, the way back is one route

## Why this page first

- Simple password, no sign-in through Keycloak, so no redirect address changes.
- Fewest readers. The log of the login proxy on the hub (read 2026-12-29, current file and the one before it) has successful sign-ins for one path only, `/api/v1/status/buildinfo`: that is our own smoke test.
- ArgoCD, the tool to repair the hub, does not move while the way is new.

## Facts (read-only, 2026-12-29)

| Fact | Where |
|---|---|
| The login proxy listens on the hub at `127.0.0.1:19090` and answers 401 without a password, the same as the public name | `bin/prometheus-auth-proxy:143`; `curl` on the m5 |
| The m5 has Tailscale 1.104.7, a tag, no serve setup, and Tailscale DNS off | `tailscale serve status`, `tailscale debug prefs` |
| The webhook and Hermes run on the m5, so both reach the proxy directly | `launchctl list` on the m5 |
| The probe and Hermes take their list of pages from the tunnel configuration | `bin/public-endpoint-probe:47,113-119`; `scripts/lib/hermes/sensors.py:32,38-49` |

This answers open point 1 of the parent for this page: the checks of the hub ask `127.0.0.1:19090`, never the tailnet name.

## After the change

- `https://prometheus.<tailnet>.ts.net` opens on the operator's devices with Tailscale, with the same password as today. The login proxy stays: the network alone is not trusted.
- `prometheus.3ai-talk.org` does not answer any more.
- The smoke test and Hermes still notice when the proxy is down or lets somebody in without a password.

## Code (Luna)

1. `scripts/etc/cloudflared/config.yml`: the route of Prometheus goes. **Last commit of the build, landed alone**, so that everything else is on the hub first.
2. `scripts/etc/cloudflared/private-pages.tsv` (new): name, local address, expected code. First row: `prometheus`, `http://127.0.0.1:19090/-/ready`, `401`.
3. `bin/public-endpoint-probe --private PATH`: checks these rows too. A row is healthy only with its expected code, so 200 without a password is a fault. Private rows never count for `edge-down`; a failed one alone gives `single-service`. Without the option: as today. Only `http://127.0.0.1:<port>/` addresses are accepted, anything else: exit 3.
4. `scripts/lib/hermes/sensors.py`: passes `--private`, and knows the names of the file beside those of the tunnel. `scripts/lib/hermes/repairs.py:31-33`: the repair of the login proxy listens to the name `prometheus` too; the old name stays until the route is gone.
5. `scripts/lib/webhook/smoke.py:444,587`: both checks ask `http://127.0.0.1:19090`. The check "refuses without a password" stays.
6. Texts: `Makefile:1341` and `bin/k3dm-webhook:2254` show the new address. The name of the tailnet is read from the local settings and never written into this public repository; without it the text says "on the tailnet".
7. `scripts/etc/observability/istio.yaml`: the gateway entry and the VirtualService with the public name go. First prove that nothing uses them.
8. Tests that name the old address, and the three `show-service-passwords` fixtures.

## Contract readers of `prometheus.3ai-talk.org`

Grep 2026-12-29, without documents: `scripts/etc/cloudflared/config.yml:17`, `scripts/etc/observability/istio.yaml:17,32`, `scripts/lib/hermes/repairs.py:32`, `scripts/lib/webhook/smoke.py:444,587`, `Makefile:1341`, `bin/k3dm-webhook:2254`; tests: `scripts/tests/bin/test_smoke_prometheus_auth.py:59`, `scripts/tests/hermes/` (`offer_world.py`, `test_repairs.py`, `test_offer_snapshot.py`, `test_offer_fuzz.py`, `test_offer_attempts.py`), `scripts/tests/fixtures/show-service-passwords/*.out`.

**Planned reader:** [`v1.55.0-hostinger-offsite-hub-watch.md`](v1.55.0-hostinger-offsite-hub-watch.md) wants Hostinger to read `/federate` at the public name, and later the health page of ArgoCD. It is not built. It needs another signal before it is: for example Hermes sends its sign of life out, and Hostinger alerts when none comes.

## Live steps (each one with the operator)

1. Land and deploy the code without point 1. Both ways work.
2. Operator, Tailscale console: the service `prometheus` with `tcp:443`; then the rule from `group:operator` only (the Macs do not need it), with a test that `tag:kgi` is refused.
3. m5: `tailscale serve --service=svc:prometheus --https=443 127.0.0.1:19090`; the operator approves the host.
4. Look: phone and iPad open the page and sign in; a wrong password is refused; `kgi-vm` gets no connection; `tailscale funnel status` shows nothing.
5. Restart of the m5 at a moment the operator chooses: the page comes back by itself.
6. Land and deploy point 1. The public name answers 404 from the tunnel. Then the operator deletes its DNS record in Cloudflare.

**Way back:** before step 6 `tailscale serve drain svc:prometheus`; after it, revert the one commit of point 1 and deploy (and the DNS record, if it is gone).

**When Tailscale is down:** on the m5, `http://127.0.0.1:19090`, or from another Mac over ssh in the home network.

## Acceptance

```yaml
must:
  - the page opens on the operator's devices with Tailscale and asks for the password
  - the smoke test and Hermes report a login proxy that is down, or that answers without a password
must_not:
  - the public name gives an answer of Prometheus
  - a device outside the operator's group reaches the page
  - a failed private page is reported as a failure of the whole tunnel
  - the name of the tailnet stands in this repository
evidence:
  - id: ZP-E1
    kind: offline
    proves: must 2, must_not 3 and 4, with a proxy that is down, one that answers 200 without a password, and a healthy one
    intent: If the Prometheus login breaks after the move, you still get told, and it does not look like the whole tunnel is down.
  - id: ZP-E2
    kind: live
    proves: must 1, must_not 2
    intent: Prometheus opens on your phone and iPad with Tailscale and asks for the password; the KGI computer cannot reach it.
  - id: ZP-E3
    kind: live
    proves: must_not 1
    intent: The old public address of Prometheus shows nothing any more, and the status check of the platform stays green.
interface:
  - bin/public-endpoint-probe --private PATH
  - scripts/etc/cloudflared/private-pages.tsv
```

## Open for the review

- Is one rule for `group:operator` enough, or do the Macs (`tag:k3dm-mac`) need the page too? Proposal: no.
- Does the serve setup of a Service survive a restart of the m5 with Tailscale DNS off (live step 5)?
