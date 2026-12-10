# Blind review brief — tw-stock-demo v0.0.21 children F and G: demo-host Grafana browser path

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only (the tw-stock-demo code they change is at `~/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21` @ `3a7c723`, read only)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "can you spec out the proposal changes and have Fable/Neon review then send me an intents?" (blind review requested by the operator; intents follow the reviews)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## Round 2 (rev 2, 2026-12-10)

Both specs are now rev 2. Round 1 (Fable + Neon) found blocking issues that rev 2 says it fixed (see each spec's
Review history). Review rev 2 blind as before: confirm each fix holds against the code, and look for anything new the
rework introduced (F: `deploy.sh browser-check` + install-remote phase 3 call, inline-Python scan rule, cert warm-up;
G: split manifests, connector applied only with the Secret, token file mount, edge-range egress, scope exception).

## What to review

Two specs, reviewed independently:

1. `docs/plans/tw-stock-demo-v0.0.21-child-f-demo-host-grafana-https-gzip.md` (risk medium): Grafana gzip
   (`GF_SERVER_ENABLE_GZIP`) and Tailscale Serve HTTPS (HTTP/2) on the tailnet, proxying to the Grafana NodePort that
   k3s binds to the VM's tailnet IP only. Proofs P1–P5 are captured in the spec (docker probe, tailscale v1.106.4 source).
2. `docs/plans/tw-stock-demo-v0.0.21-child-g-demo-host-cloudflare-tunnel-access.md` (risk high, security track):
   cloudflared (remotely managed tunnel) in a new restricted namespace behind Cloudflare Access (two emails), token via
   a terminal-only bootstrap prompt.

Context: the demo host is a customer-facing Ubuntu 26.04 VM in Taiwan running k3s; the operator is in the US (164 ms
direct tailnet round trip; the VM is idle). Children A–E specs (`docs/plans/tw-stock-demo-v0.0.21-child-*.md`) and the
landed code in tw-stock-demo `deploy/demo-host/` and `tests/test_demo_host*.py`.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.21-child-f-demo-host-grafana-https-gzip.md` | read only (review this) |
| `docs/plans/tw-stock-demo-v0.0.21-child-g-demo-host-cloudflare-tunnel-access.md` | read only (review this) |
| `docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md` … `child-e-*.md` | read only (context) |
| tw-stock-demo `deploy/demo-host/*`, `tests/test_demo_host*.py` | read only (context) |

## Questions (per spec)

1. **Security:** can either change expose Grafana or any port to the internet or to tailnet members beyond the policy
   (F: Funnel, Serve listening scope, ufw interaction; G: Access bypass, origin reachable directly, egress breadth,
   token leakage paths incl. `/proc`, process args, kubectl, events, logs)? Is fail-closed behaviour right?
2. **Correctness against the real tools:** Tailscale Serve config/JSON shape and CLI at 1.106.4, `CertDomains`,
   `curl --http2 --resolve` + `%header{}` on Ubuntu 26.04, Grafana behind a proxy (CSRF/origin, cookies), cloudflared
   flags/env/metrics at 2026.12.0, PodSecurity restricted + Localhost AppArmor, NetworkPolicy semantics under k3s.
3. **Tests and Acceptance:** do the tests run the code (not grep it); every `must_not` red on pre-fix or a named mutant;
   existing-test edits truly stub-only and complete (grep `install_host`/`check_cluster` callers); intents true to checks;
   Files and Contract readers complete; bash 3.2.
4. **Scope:** is anything missing that the operator will hit on first use, or anything that should be cut?

## Output

Per spec: findings tagged `BLOCKING | SHOULD FIX | NIT` with section and a one-line fix; verdict `READY`,
`READY WITH FIXES` or `NEEDS REWORK`.
