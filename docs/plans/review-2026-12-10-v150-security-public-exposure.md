# Blind review brief — security public exposure (v1.50.0, security track)

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "let's focus on security first. once review complete and intents approved then dispatch it"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files; contact no live host

## What to review

The parent `docs/plans/v1.50.0-security-public-exposure.md` and its children
`docs/plans/v1.50.0-security-public-exposure-a-k3dm.md` and
`docs/plans/v1.50.0-security-public-exposure-b-shopping-cart.md`, against the files they name and the two bug docs.

Check especially:
- Coverage: does the plan close every exposure in the parent's table? Anything left open (kubelet 10250, API server
  6443, node-exporter 9100 rely on the provider firewall alone; is that stated and acceptable)? Is containment first?
- Child a: the cloudflared deny regexes against the proven matching behaviour (first match wins, decoded path, query
  ignored); bypasses (case, encoding, double slashes, dot segments, trailing segments, `;` parameters, HEAD vs GET);
  renderer and every reader of `scripts/etc/cloudflared/config.yml`; Grafana `hide_version` claim; ACG values change
  and every consumer of the three NodePorts and of anonymous ACG Grafana; the exposure check (false pass from inside
  the network, IPv6, address leakage, test hermeticity on 127.0.0.1, a machine whose port 22 is open locally).
- Child b: cross-repo dispatch feasibility, ArgoCD prune, Keycloak health kept, docs.
- Both: each `must_not` red on pre-fix and on its named mutant; every test can fail; positive controls; gaps in Files,
  Regression tests, Contract readers, What NOT to Do; anything a worker cannot do from the child spec alone; honest,
  plain intents.
- Publication: the repo is public; is anything in these docs more revealing than necessary?

## Output

Verdict per spec: READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with
file:line evidence.

## Files

Read only: `docs/plans/v1.50.0-security-public-exposure.md`, `docs/plans/v1.50.0-security-public-exposure-a-k3dm.md`,
`docs/plans/v1.50.0-security-public-exposure-b-shopping-cart.md`,
`docs/bugs/2026-12-10-hostinger-monitoring-and-nodeports-open-on-public-ipv4.md`,
`docs/bugs/2026-12-10-hub-grafana-metrics-public-unauthenticated.md`, and the files they name.
