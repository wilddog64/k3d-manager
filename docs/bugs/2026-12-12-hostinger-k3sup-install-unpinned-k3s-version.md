# Hostinger k3s install is not pinned: a redeploy would install whatever "stable" is that day

**Status:** VERIFIED — 2026-12-24: fixed in v1.51.0 (`81f7ed64`, `k3s-hostinger.sh:99`), test green (`k3s_hostinger_tunnel_path.bats:26-29`); was OPEN, the header was not updated when c2 landed
**Priority:** P2 (proposed; security rule A08, pinned versions — a security finding is not parked below P2)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Unpinned k3s install risks unreviewed upgrades and channel-resolver outages on redeploy; supply-chain gap."
**Introduced by:** pre-existing (`_hostinger_k3sup_install`, never pinned)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** docs/bugs/archive/2026-08-20-pre-v1.26/2026-07-19-k3sup-pin-k3s-version-channel-resolver-outage.md (grep `k3s-version`) — read, same fix pinned only the ACG path (`shopping_cart.sh`)
**Fix spec:** [`v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md`](../plans/v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md) (Change item 1)

## What happened

While proving c2's P7 (2026-12-12), Claude read `scripts/lib/providers/k3s-hostinger.sh:90-96`: `k3sup install` has
no `--k3s-version` and no `--k3s-channel`. k3sup 0.13.14 on m5 (`k3sup install --help`) defaults to
`--k3s-channel stable`. The live node runs `v1.36.5+k3s1` (`kubectl --context ubuntu-hostinger get nodes`, read-only,
operator-approved). So any re-run of `deploy_cluster` upgrades k3s to the channel's current release, unreviewed, and
depends on the `update.k3s.io` channel resolver (the July outage). The ACG path has been pinned since v1.16.0.

## Fix (in c2)

Pin `--k3s-version "${HOSTINGER_K3S_VERSION:-v1.36.5+k3s1}"` on the same call, matching the deployed version.
