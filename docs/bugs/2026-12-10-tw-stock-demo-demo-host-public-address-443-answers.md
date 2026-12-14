# tw-stock-demo demo host: the site's public address answers on TCP 443, though the VM listens on 443 only on tailscale0

**Status:** VERIFIED — 2026-12-13 16:48 PST: 443, 80 and 3000 on the public address do not answer from outside; the exit condition is met (a rest risk is named at the end)
**Priority:** P2 (the host site's router admin page is reachable from the internet; the VM itself is not listening publicly)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** operator action, no release — operator, groom 2026-12-13 ("go with your suggestion")
**Prior art:** none above threshold (exact-slug glob; find-similar-docs not run: Keychain rc 36 in this shell)

## Finding (Claude, m4, 2026-12-10 ~04:50Z)

From m4 over the internet, the demo host site's public address (the "Origin IP" Cloudflare shows for the connector)
accepts TCP 443: `nc -z` succeeds and `curl -k https://<public-ip>/` returns `302` with no Server header, while
`openssl s_client` could not decode a certificate. TCP 7844 is closed. On the VM, `ss -tln sport = :443` lists only
`<tailnet-ip>%tailscale0:443` and `[<tailnet-ipv6>]%tailscale0:443` (child F's Serve listener), so the answer does not
come from the VM's own sockets.

## Diagnosis (Claude, m4, 2026-12-10 ~05:10Z, read-only)

Confirmed cause: the site router's own web admin page. `curl -skv https://<public-ip>/` from m4 (no Tailscale exit
node; route via en0 and the home gateway) negotiated TLS 1.2 with a self-signed certificate
`O=DrayTek Corp., OU=DrayTek Support, CN=Vigor Router` and answered `302 Location: /weblogin.htm` (the DrayTek Vigor
login page). Port 80 did not answer. So WAN-side management (HTTPS) is enabled on the DrayTek Vigor router in front of
the VM. It is not the VM, not k3s, not Tailscale Serve and not cloudflared.

Why it matters: DrayTek Vigor web interfaces have had critical, exploited vulnerabilities (Forescout "DRAY:BREAK",
2024), and a router admin page on the internet invites password guessing. A compromised router sits in the path of
the VM's traffic (tailnet and tunnel traffic stay encrypted end to end, but the LAN and the host's other devices do
not).

Effect on our checks: child C's E3 public probe (and child F's E2 line "443 closed on the public address") will see
443 open because of the router, not the VM. Read that probe as "the VM exposes nothing" only together with the VM's
own listener list (`ss -tln`: 443 on tailscale0 only).

## Fix (not ours: the host owner's router)

Operator asks the host owner (friend) to: turn off WAN-side management on the Vigor router (on Vigor firmware this is
typically System Maintenance → Management, "Allow management from the Internet"; unconfirmed for this model), or limit it
to an access list, update the router firmware
to the current release, and change the admin password if it was ever default or shared. No change by Claude to the
router or the VM.

## Exit condition

From an outside address, TCP 443 on the site's public address no longer answers (or answers only for an allowlisted
source); recorded as a read-only probe with date, then this doc moves to VERIFIED. The child C E3 probe then reads clean.

## Hypotheses considered

1. The site router (or another device behind it) serves its own HTTPS admin page or a port forward on 443.
2. Something on m4's path (VPN, captive proxy) intercepts outbound 443 to that address; a probe from a second network would differ.
3. A NAT forward to the VM that ufw/netstack drops differently by source (least likely: no public listener exists).

## Original next probe (superseded by the diagnosis)

Child C E3 public probe (`PUBLIC_ADDR=<addr>`) from a non-m4 vantage point, outside market hours; plus the operator
asking the host owner what the router exposes. Read-only; no change to the router without the owner.

## Update — 2026-12-13 (Claude, m4)

Operator, 2026-12-13: the host owner named ports 22 and 3000 as the open ones; 22 is closed now and replaced by Tailscale. The
purpose of 3000 is not known (the operator assumes vendor communication, unconfirmed). Neither is the router page on 443 found here.

Same day, 16:08 PST: the host owner says 443 was never allowed and their own port scan shows it closed. Rechecked once from m4 (en0, no VPN or exit node; address from `tailscale netcheck`
on the VM): TCP 443 accepts, TLS 1.2 with subject and issuer `O=DrayTek Corp., CN=Vigor Router`, `302 Location: /weblogin.htm`. Still open. A scan of the VM, of an inside address or from inside
the site would not show it, and router management is a separate setting from the port-forwarding list. Evidence and a phone test (mobile data, `https://<public address>/`) sent through the operator.

Same day, 16:25 PST, host owner: management from the internet is off, `http://` to the public address does not connect (that is port 80, not 443), 80 is used inside for the router page, 3000 was
opened for our web application, and they will ask the vendor. Their address is the one probed here. Not checked: on DrayTek routers the SSL VPN service can use 443 as well, so the page may come from
there with management off. Our site needs no open port: it is published by cloudflared from inside (`deploy/demo-host/README.md:55`), and `install-remote.sh:115` checks that 80, 443 and 3000 are
closed from outside. Suggested to the owner: ask the vendor about 443 (management and SSL VPN), and remove the 3000 forward.

## Outcome (2026-12-13)

The host owner saw the login page on `https://` too and could not log in with the admin account. Cause confirmed by them: the router's SSL VPN service. Their words: it cannot be turned off, only moved
to another WAN or port; they moved it to another port, closed 3000, and there is no newer firmware. Checked once from m4 at 16:48 PST: 443, 80 and 3000 time out (control request to another site
answered). The earlier diagnosis "WAN-side management is enabled" was wrong about the service, right about the device.

Rest risk, the owner's decision: the SSL VPN page still answers on another port, which a port scan finds. Suggested: move it to an unused WAN interface if the router has one. We did not look for the new
port. Not known: router model, and whether it still gets security updates.
