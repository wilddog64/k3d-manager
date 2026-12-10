# tw-stock-demo demo host: the site's public address answers on TCP 443, though the VM listens on 443 only on tailscale0

**Status:** OPEN
**Priority:** P2 (unknown exposure at the host's network edge; the VM itself is not listening publicly)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-10
**Prior art:** none above threshold (exact-slug glob; find-similar-docs not run: Keychain rc 36 in this shell)

## Finding (Claude, m4, 2026-12-10 ~04:50Z)

From m4 over the internet, the demo host site's public address (the "Origin IP" Cloudflare shows for the connector)
accepts TCP 443: `nc -z` succeeds and `curl -k https://<public-ip>/` returns `302` with no Server header, while
`openssl s_client` could not decode a certificate. TCP 7844 is closed. On the VM, `ss -tln sport = :443` lists only
`<tailnet-ip>%tailscale0:443` and `[<tailnet-ipv6>]%tailscale0:443` (child F's Serve listener), so the answer does not
come from the VM's own sockets.

## Hypotheses (ranked, untested)

1. The site router (or another device behind it) serves its own HTTPS admin page or a port forward on 443.
2. Something on m4's path (VPN, captive proxy) intercepts outbound 443 to that address; a probe from a second network would differ.
3. A NAT forward to the VM that ufw/netstack drops differently by source (least likely: no public listener exists).

## Next probe

Child C E3 public probe (`PUBLIC_ADDR=<addr>`) from a non-m4 vantage point, outside market hours; plus the operator
asking the host owner what the router exposes. Read-only; no change to the router without the owner.
