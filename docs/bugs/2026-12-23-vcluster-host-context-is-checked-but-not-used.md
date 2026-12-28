# `VCLUSTER_HOST_CONTEXT` is checked, but the vCluster commands use the active context

**Status:** OPEN — captured 2026-12-23
**Priority:** P2 (proposed; today's two callers also force the active context, but a wrong context deletes vClusters on another cluster)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Wrong active context can delete vClusters on another cluster; current callers guard it, so workaround exists today."
**Branch:** `k3d-manager-v1.52.0`
**Triage:** carry → v1.52.0 — operator, groom 2026-12-27 ("yes" to "into v1.52.0, grouped by file")
**Introduced by:** `0c9b2707` (v1.7.1, 2026-06-19)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** spec — since 2026-12-27
**Prior art:** none by slug in `docs/bugs/` and `docs/issues/`; `make find-similar-docs` was not available (login Keychain locked). `docs/bugs/2026-10-02-vcluster-reconcile-parses-list-table-as-names.md` has the same function, other fault.

## What happens

`_vcluster_check_prerequisites` (`scripts/plugins/vcluster.sh:206`) checks that `VCLUSTER_HOST_CONTEXT` answers. No later command uses it:
`vcluster create`, `list`, `delete` and `connect`, `helm`, and `_kubectl` in the wait step all go to the active context. If the two differ, the
check passes for one cluster and the work happens on the other. `_vcluster_reconcile_namespace` then deletes each other vCluster in the namespace there.

`docs/guides/vcluster-e2e-harness.md:32` and `:161` describe the variable as the host cluster.

## Who is safe today

`scripts/plugins/dev_hub.sh:46-52` stops if the active context differs. `bin/cluster-preflight:325` switches the active context first.
A direct `vcluster_create` or `vcluster_destroy` with the variable set is not safe.

## Fix (sketch)

Pass the resolved host context to each call (`--context` for the vCluster CLI and kubectl, `--kube-context` for helm). Test with an active
context that is not the host context: no call may reach it.
