# The Hostinger edge refresh writes ArgoCD and Keycloak forward scripts that exit at start

**Status:** LANDED — 2026-12-22, `5a969f1a`; offline tests pass, live check FZ-E2 not done (fix is not on the hub yet)
**Priority:** P2 (proposed; nothing is down now, but the next edge refresh stops two forwards; workaround: do not run it before the fix)
**Introduced by:** 945018ee (v1.36.0)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-22
**Triage:** v1.52.0, with the P1 frontend forward fix (same functions)
**Branch:** `k3d-manager-v1.52.0`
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
