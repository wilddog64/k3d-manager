# The Hostinger edge refresh writes ArgoCD and Keycloak forward scripts that exit at start

**Status:** VERIFIED — 2026-12-22, `5a969f1a`; offline tests pass. Not live-verified: nothing on the hub runs these two scripts (see Correction)
**Priority:** P2 (proposed; the hub impact first written here was wrong, see Correction)
**Introduced by:** 945018ee (v1.36.0)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Triage:** v1.51.1, with the P1 frontend forward fix (same functions) (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Fix spec:** docs/bugs/2026-12-22-hub-frontend-forward-zombie-loop-never-restarts.md
**Prior art:** docs/bugs/2026-09-20-pf-wrapper-silent-wrong-context-and-address-blind-port-sweep.md — read, it added the two
variables to the template; this is the part it missed. Similarity search: not run (no embeddings key on m4).

## What happened

Claude, m4, 2026-12-22, at `5b356122`, while looking for the writer of the frontend loop:

- `scripts/etc/argocd/port-forward-wrapper.sh.tmpl:15-16` has `ADDRESS=${ADDRESS}` and `LOG_TAG=${LOG_TAG}` under `set -u`.
- `_hostinger_write_argocd_port_forward_wrapper` and `_hostinger_write_keycloak_port_forward_wrapper`
  (`scripts/lib/providers/k3s-hostinger.sh:377`, `:405`) fill the template with their own `envsubst` list, without those two.
- Both functions run in a scratch directory; the first 18 lines (variables only) of each result then run with an empty
  environment:

```
argocd.head.sh: line 15: ADDRESS: unbound variable    rc=1
kc.head.sh: line 15: ADDRESS: unbound variable        rc=1
```

- `origin/deploy/hub` (`d5a9ac4d`) has the same code.

## What it can do

`_hostinger_refresh_access_layer` writes both scripts (`:764-765`) and restarts their launchd agents. It runs from
`make refresh-edge CLUSTER_PROVIDER=k3s-hostinger`, from the full Hostinger refresh (`:1309`) and from Hermes repair R3
(`scripts/lib/hermes/repairs.py:206-209`), which is offered when all public hosts fail. After it, ports 8080 (ArgoCD) and
8880 (Keycloak) on the hub have no listener, and launchd starts the script again and again. Not known: if the hub has run
this refresh since v1.36.0.

The tests only grep the written files for text; none runs them.

## Correction (Claude, 2026-12-22)

This doc, the handoff and Claude's messages said that an edge refresh stops Argo CD and Keycloak on the hub. That was wrong
for this hub. Its launch agents run `~/.local/share/k3d-manager/k3s-aws/bin/{argocd,keycloak}-port-forward.sh` (from
December 1, with health checks). The refresh writes to `~/.local/share/k3d-manager/bin/`, which no launch agent there uses.
The scripts did exit at start, so the bug was real, but it had no effect on this hub. After the refresh of 2026-12-22 both
hosts answered 200, from the older scripts. Open: the refresh still writes two scripts that nothing on the hub runs.
