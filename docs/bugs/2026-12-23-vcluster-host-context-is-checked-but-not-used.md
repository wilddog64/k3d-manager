# `VCLUSTER_HOST_CONTEXT` is checked, but the vCluster commands use the active context

**Status:** LANDED — `95ab5f5e` on `k3d-manager-v1.52.1`, 2026-12-29 (Luna; verified by Claude: red on the code before, 12 of 12 planted errors caught)
**Fix commit:** 95ab5f5e
**Priority:** P2 (proposed; today's two callers also force the active context, but a wrong context deletes vClusters on another cluster)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Wrong active context can delete vClusters on another cluster; current callers guard it, so workaround exists today."
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Introduced by:** `0c9b2707` (v1.7.1, 2026-06-19)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Intent approved:** standing approval, 2026-12-29
**Intent approval words:** all four points hold: one commit undoes it; no live system is touched by the build; no new choice about access, secrets, money or data loss; it repairs this recorded bug
**Prior art:** none by slug in `docs/bugs/` and `docs/issues/`; `make find-similar-docs` was not available (login Keychain locked). `docs/bugs/2026-10-02-vcluster-reconcile-parses-list-table-as-names.md` has the same function, other fault.

## What happens

`_vcluster_check_prerequisites` (`scripts/plugins/vcluster.sh:283`) checks that `VCLUSTER_HOST_CONTEXT` answers. No later command uses it:
`vcluster create`, `list`, `delete` and `connect`, `helm`, and `_kubectl` in the wait step all go to the active context. If the two differ, the
check passes for one cluster and the work happens on the other. `_vcluster_reconcile_namespace` then deletes each other vCluster in the namespace there.

`docs/guides/vcluster-e2e-harness.md:32` and `:161` describe the variable as the host cluster.

## Who is safe today

`scripts/plugins/dev_hub.sh:46-52` stops if the active context differs. `bin/cluster-preflight:325` switches the active context first,
but switches it again at `:564` and `:577` to the hub; its cleanup (`:93`) then deletes with the wrong active context. So this caller is **not** safe either.
A direct `vcluster_create` or `vcluster_destroy` with the variable set is not safe.

## Proof of the outside behaviour (2026-12-29, m4, m5 and m2, read-only)

vCluster 0.32.1, the pinned one in `~/.local/share/lib-foundation/vcluster/0.32.1/`: `create`, `list`, `delete` and `connect` each have `--context string  The kubernetes config context to use`.
Source at the tag `v0.32.1`: `pkg/cli/flags/flags.go:37`, a global flag. helm has `--kube-context`, kubectl `--context`.

## Change (`scripts/plugins/vcluster.sh`)

1. `_vcluster_check_prerequisites` stores the context that it has just checked in `_VCLUSTER_HOST_CONTEXT` (empty at the start, beside `_VCLUSTER_BIN`; emptied at the beginning of each check and set only when `get nodes` worked).
2. `_vcluster_host_context`: prints `VCLUSTER_HOST_CONTEXT`, else the stored one, else the active context; empty is an error. Only for the calls from outside that skip the check (`_vcluster_refresh_connection`, `_vcluster_export_kubeconfig` in `dev_hub.sh` and `e2e.sh`).
   `_vcluster_refresh_connection`, `_vcluster_export_kubeconfig` and `_vcluster_reconcile_namespace` ask for it **first**, before `docker rm`, a deletion or a `|| true`, and return an error when it is empty.
3. Three small helpers, and no other direct call to the host cluster in this file:
   - `_vcluster_cli`: the program with the given words, then `--context <host>` at the end;
   - `_vcluster_host_kubectl`: `_kubectl … -- --context <host> …`;
   - `_vcluster_host_helm`: `helm … --kube-context <host>` at the end.
   They take the options of `_run_command` (`--no-exit`, `--quiet`) in front. An empty list of options is expanded as `${pre[@]+"${pre[@]}"}`: the plain form of `_kubectl` ends under bash 3.2 with `set -u`.
4. They replace: `create` (:131), `list` (:147, :279, :386), `delete` (:152, :183), `helm uninstall` (:154, :185), the two `kubectl` calls in `_vcluster_wait_ready` (:304, :312), `connect` (:324, :350).
5. Unchanged: `vcluster_up` before `vcluster_create` (own kubeconfig file), `_vcluster_deregister_from_hub` (goes to the hub on purpose), `vcluster_use`, `docker`.
6. The dry run of `create` and `destroy` names the host context.

## Files

| File | Change |
|---|---|
| `scripts/plugins/vcluster.sh` | as above |
| `scripts/tests/plugins/vcluster.bats` | new tests; one old exact line (:431) gets the context |
| `scripts/tests/plugins/vcluster_reconcile_namespace.bats` | the setup names a host context; old exact lines get it |
| `scripts/tests/plugins/dev_hub.bats` | only if an exact line needs the context |
| `scripts/tests/plugins/e2e.bats` | only if an exact line needs the context |
| `docs/guides/vcluster-e2e-harness.md` | one sentence: all calls go to this context |

The changelog line is written by Claude at the landing, so that builds can run side by side.

## Contract readers

`VCLUSTER_HOST_CONTEXT`: writers `bin/cluster-preflight:66,93,534`, `scripts/plugins/dev_hub.sh:35`, `vcluster_up`. Reader: only `vcluster.sh`. The writers do not change; their guards on the active context stay.

## Tests

Stand-ins for `kubectl`, `helm` and `vcluster` write each call to a log, each argument on its own line. "Names" means the exact pair: `--context right-cluster` for vcluster and kubectl, `--kube-context right-cluster` for helm. All tests also under `/bin/bash` 3.2. The active context is `wrong-cluster`, `VCLUSTER_HOST_CONTEXT` is `right-cluster`.

1. For `vcluster_create` (with an orphan in the list), `vcluster_destroy`, `vcluster_list`, `_vcluster_refresh_connection`, `_vcluster_export_kubeconfig`: **each** logged call to the three programs, but for `config current-context` and the calls of `_vcluster_deregister_from_hub`, names `right-cluster`; none has no context. At least one call each is there (control). `_vcluster_wait_ready` is the real one, not the empty one of the old setup: `get pod` and `wait` are both in the log.
2. The same with a `delete` that fails, once for an orphan in `vcluster_create` and once in `vcluster_destroy`: each `helm uninstall` names it.
3. Without the variable: all calls name the active context as it was at the check, also when it changes afterwards.
4. No variable, nothing stored and no active context: error and no call that changes something, `docker rm` included; for the public functions and for the three that skip the check. After a check that worked and one that failed, the old context is not used.
5. A context with a space or `;`: arrives as one argument. 6. The dry run of `create` and `destroy` names the host context.

## Acceptance

```yaml
must:
  - every call of the plugin to the host cluster names the context that was checked
must_not:
  - with a different active context, anything is made, read or deleted there
  - a vCluster is deleted when no host context is known
evidence:
  - id: VH-E1
    kind: offline
    proves: all must and must_not, by tests 1 to 6; test 1 is red on the code before
    intent: Making or deleting a test cluster always works on the cluster you named, never on another one that happens to be active.
interface:
  - none new
```
