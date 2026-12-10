# tw-stock-demo v0.0.22 (stub) — customer-owned hostname after the deal; keep our Cloudflare link for developer testing

**Status:** STUB — not specced, not scheduled (operator, 2026-12-10)
**Origin:** operator 2026-12-10, after child G went live: "when the business deal is signed, there could a chance my friend want to use his DNS in Taiwan. for now, it is probably ok to use cloudflare. after demo, we may need to consider to use his but leave cloudflare one for us. mainly, I can test it as hired developer"
**Depends on:** the business deal being signed; child G (`docs/plans/tw-stock-demo-v0.0.21-child-g-demo-host-cloudflare-tunnel-access.md`) live-verified

## Idea

- Until the demo ends, the friend uses the current Cloudflare link (our domain, Access with emailed codes, two named viewers).
- After a signed deal, the business may want its own hostname under the friend's Taiwan DNS. Serve the dashboard there for the business's users.
- Keep the current Cloudflare link as a separate path for the operator, who works as a hired developer, so developer testing does not depend on the customer's DNS or identity setup.

## Questions to settle before a spec

- Where the customer DNS zone is hosted, and who controls it (registrar, provider, who can add records).
- How the customer hostname reaches the VM: a second Cloudflare tunnel route on a customer zone moved onto or delegated to Cloudflare, a tunnel in the customer's own Cloudflare account, or another provider. Each changes who owns the Access policy and the token.
- Customer identity: emailed codes are fine for two people, not for a team. Does the business have an identity provider?
- Grafana users: one Grafana with two front doors, or separate orgs or instances for customer and developer.
- Least privilege for the developer path once real customer data exists (Taiwan personal-data law; see the FSC inquiry draft).
- The tailnet path (child F) stays operator-only either way.
