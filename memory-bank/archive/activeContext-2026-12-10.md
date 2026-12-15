## Handoff — 2026-12-09 ~20:55 PST — tw-stock-demo F deployed, G live E2 partial — START HERE

- **Operator:** went to bed; back tomorrow morning (PST). Only they can: sign in to the Cloudflare link (and ask the
  friend to), create the friend's Grafana Viewer account, run root commands on kgi-vm, approvals, hub promote.

1. **tw-stock-demo v0.0.21 child G (Cloudflare Tunnel + Access)** — landed `a6c04fda`, offline_tested. Live state:
   Access app (2 emails, One-time PIN only, empty path) made before the route; token stored by operator at the
   hidden prompt (copy kept in m4 Keychain item `stock-demo-cloudflared-token`); connector Healthy, 1 replica,
   2026.12.0, http2 to Taiwan edges; QUIC blocked as designed; route to Grafana with Protect with Access (config v2,
   access.required true). Stranger probe: every path 302 to Access, no Grafana content. Evidence
   docs/assets/2026-12-10-tsd-v0021g-live-e2-partial.txt. **Done (operator, 2026-12-10):** `sudo ./deploy/demo-host/bootstrap.sh check` from
   `~/src/gitrepo/bunsiness/tw-stock-demo`: all visible lines PASS incl. cloudflared single connector + demo-edge denies other egress
   (docs/assets/2026-12-10-tsd-v0021g-bootstrap-check.txt). **Next (operator):** create friend's Viewer account; operator
   and friend sign in (friend's company mail may filter the code). **Then Claude:** write live E2 asset, mark deployed
   + live_verified at a6c04fd, set the G spec LIVE-VERIFIED. Claude's ssh user is the deployer SA: Forbidden in
   demo-edge by design; root reads go through the operator. Demo-host repo path (operator, 2026-12-10): `~/src/gitrepo/bunsiness/tw-stock-demo` (spelled `bunsiness`); run
   bootstrap from there (`sudo ./deploy/demo-host/bootstrap.sh <cmd>`), not `~/tw-stock-demo`.
2. **Child F (tailnet HTTPS + gzip)** — landed `d2ecfee9`, marked deployed; dashboard rendered on the operator's iPad
   over tailnet HTTPS (evidence docs/assets/2026-12-10-tsd-v0021f-live-e2.txt). live_verified held for the public
   probe (child C E3, PUBLIC_ADDR, outside Taiwan market hours). Slowness = trans-Pacific RTT x Grafana bundle, not server.
   P3 docs/bugs/2026-12-10-tw-stock-demo-readme-grafana-grant-excludes-tagged-operator-devices.md (m4 is tag:k3dm-mac:
   no Grafana by policy; use iPad or the Cloudflare link).
3. **New P2** docs/bugs/2026-12-10-tw-stock-demo-demo-host-public-address-443-answers.md — the site's public address
   answers TCP 443 (302, no decodable cert) though the VM listens on 443 only on tailscale0. Waiting on investigation:
   probe from a second vantage point (child C E3) and ask the host owner what the router exposes. Read-only only.
4. **adversary-checks triage** done (docs/security/2026-12-10-adversary-checks-k3d-manager-triage.md): 2 P2 bugs
   waiting on operator decision — hardcoded payment key fallback (shopping_cart.sh) and committed credential values in
   two docs. Next: operator compares hub values by hash on the host, rotates if matching; then fix specs. Suggest a
   baseline of triaged fingerprints.
5. **v1.49.0** promoted `0975e6ca` (from prior handoff): hub smoke, readonly-kubeconfig E3, docker-socket and codex
   egress E3 still owed by Claude; codex egress E2 by operator; then release PR. Never pull m5 past the promoted REF.

- **Dispatches:** tw-stock-demo children F and G landed (no open tw-stock-demo dispatches). k3d-manager `open` lists 8
  exited Neon spec-review runs (v149-*-spec-neon); review children do not count toward WIP; close them when convenient.
- **Owed / carried:** child C E3 public probe; stuck-sts forced-rollback capture decision; Slack `/ask` read-only
  decision; P2 seal-status classification; 3 Dependabot PRs (#158, #167, #170); DR drill; KGI SUBINDEX market-hours
  test; adversary-checks slice 2 (laptops) spec; quote-escape P2 intents; honeytoken spec; groom: shellcheck parity.
- **Standing facts:** archives `memory-bank/archive/activeContext-2026-12-09b.md` (this evening), `-2026-12-09.md`,
  `-2026-12-08b.md`. Hub ssh host `m5-air.local`. Landing model `anthropic/claude-opus-5-5`. kgi-vm identifiers (IP,
  user, tailnet name) and the friend's email never in repos or memory files. The tunnel token never passes through
  Claude. Doc text is pinned by tests: grep `scripts/tests` before editing a doc. Operator's `rm` is `rm -i`. Lint shell
  with shellcheck 0.9.0 (pinned image). Live evidence lines must match `prior_art.py` `_LIVE_EVIDENCE_RE` plus
  `**Fix commit:**`. Every kubectl on kgi-vm warns about `/etc/rancher/k3s/config.yaml` (harmless). The operator often
  backgrounds long commands with Ctrl+B: wait for the notification.

