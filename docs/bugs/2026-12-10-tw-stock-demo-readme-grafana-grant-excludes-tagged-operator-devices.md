# tw-stock-demo demo-host README: the Grafana grant names group:operator, but the operator's tagged Mac acts as tag:k3dm-mac and cannot reach Grafana

**Status:** LANDED — tw-stock-demo `deploy/demo-host/README.md`. Closed 2026-12-30: the README names the device rule; no tagged Mac has a grant today
**Priority:** P3 (docs; workaround: browse from a user-owned device, or the Cloudflare link from child G)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Documentation gap on tagged-device Tailscale identity; untagged devices and Cloudflare link work."
**Introduced by:** pre-existing (README tailnet-policy step since child A; tag:k3dm-mac from k3d-manager v1.46.0 break-glass policy)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** tw-stock-demo, next release — operator, groom 2026-12-13 ("go with your suggestion")
**Prior art:** none above threshold (exact-slug glob; find-similar-docs not run: embeddings credential unavailable, Keychain rc 36)

## Finding (Claude, m4, 2026-12-10)

`deploy/demo-host/README.md` (tw-stock-demo v0.0.21) step 2 says to grant `group:operator` access to `tag:kgi` on TCP
30300 and 443. A tagged device takes the tag's identity instead of its user's, and the operator's Mac `m4-air` carries
`tag:k3dm-mac`. The live policy grants `tag:k3dm-mac` → `tag:kgi` only `tcp:22`, and its tests deny 30300/443 on
purpose ("hub agents never reach Grafana"). Result from m4: TCP 22 open; 30300 and 443 never connect (curl connect
timeout 30 s ×3). The operator's earlier "slow" report from the Mac was this block. A user-owned iPad loaded the
dashboard over `https://<machine>.<tailnet DNS name>/` (child F E2).

## Fix direction

README: say the browsing device must be user-owned (not tagged), name `tag:k3dm-mac` machines as excluded by design,
and point to the Cloudflare link (child G) for tagged machines. Optional, operator's call: a host-alias grant for one
named Mac on 443 only.

## Exit condition

README states the device rule; operator has chosen whether any tagged Mac gets a narrow grant.
