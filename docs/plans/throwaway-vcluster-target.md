# Spec — throwaway vCluster make target (k3d-manager)  — rev 3

**Status:** LANDED 2026-12-23, `9856d2b0`; E1 offline tested: 42 tests in bash 5 and 3.2, 14 of 14 breakages caught. Claude repaired one fault before the land: the
health check looked for the `vcluster` program on PATH, where it is not. E2 (live) waits for the machine and the time that the operator chooses.
**Release:** v1.51.1, an exception to "bug fixes only" (operator, 2026-12-23: "yes" to "Do you approve building both now in v1.51.1, with these tests?"; E1, E2)
**Spec file on commit:** `docs/plans/throwaway-vcluster-target.md` (no `vX.Y.Z-` prefix: the milestone
check counts prefixed files as plans and v1.52.0 is full; the Release line above records the target).
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** new.  **Introducing change reviewed:** 5.6 (round 2, READY WITH FIXES) + operator intents.

## Goal

Add two commands that bring up and tear down a single, reusable, throwaway vCluster on its own
disposable host k3d cluster, with no test substrate. Both idempotent and fail loudly. The throwaway
must never touch another cluster, the shared `~/.kube/config`, or the hub.

## Before you start

- Read `scripts/plugins/vcluster.sh` in full.
- bash 3.2 compatible; run tests under bash 5 and `/bin/bash` 3.2; non-final `[[ ]]` in bats end with `|| false`.

## Key facts about the existing code (why the design is what it is)

- `VCLUSTER_HOST_CONTEXT` is read in ONE place only — the reachability check (`vcluster.sh:206`).
  `vcluster create/list/delete/connect`, `helm`, and context-less `kubectl` carry **no `--context`**,
  so they act on whatever context `KUBECONFIG` makes active. Pinning the var alone is NOT safe.
- `_vcluster_reconcile_namespace` (`vcluster.sh:64`) **deletes every vCluster in the active cluster's
  namespace** except the one being made. On the wrong context, that is the hub's vClusters.
- `k3d cluster create` by default rewrites `~/.kube/config` and switches the active context.
- `vcluster_use` flattens into `~/.kube/config` and switches context — **never call it.**
- `vcluster_destroy` calls `_vcluster_deregister_from_hub` (reaches the hub) and an `_err`-exit
  prerequisite check — **do not use it for teardown.**
- `VCLUSTER_LOCAL_PORT` 11443 (e2e), 11444 (dev-hub) are taken; **11445 is free** (5.6 confirmed).
- `VCLUSTER_NAMESPACE` and `VCLUSTER_VALUES_FILE` can leak in from the caller's environment — pin both.

## Fixed names / ports (reserved; no other tool uses them)

- Host k3d cluster `throwaway-vc`  → context `k3d-throwaway-vc`.
- Host kubeconfig: `$VCLUSTER_KUBECONFIG_DIR/throwaway-vc-host.yaml` (mode 600).
- vCluster kubeconfig: `$VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml` (written by `vcluster_create`).
- Own local port: `11445`.  No name argument (fixed name, so `down` can never hit another cluster).

## Change (adds only; changes no existing function)

1. `scripts/plugins/vcluster.sh` — add `vcluster_up`, in this order:
   1. **Health probe.** "Up" only if ALL hold: k3d cluster `throwaway-vc` exists and its nodes are
      Ready (through the host kubeconfig); the vCluster `throwaway-vc` is in `vcluster list` with its
      pod Ready; both kubeconfig files exist. All hold → print the paths, exit 0 (idempotent). The
      k3d cluster exists but any part is missing → print "throwaway-vc exists but is not healthy; run
      make vcluster-down first", exit non-zero.
   2. **Port check first.** If port `11445` is in use, stop with a clear message — before creating
      anything, so a used port never leaves a cluster behind.
   3. `_run_command -- k3d cluster create throwaway-vc --no-lb --wait
      --kubeconfig-update-default=false --kubeconfig-switch-context=false`.
   4. Write the host kubeconfig: `_run_command -- k3d kubeconfig get throwaway-vc` →
      `throwaway-vc-host.yaml` via `_write_sensitive_file` (mode 600).
   5. Stop unless, in a subshell with `KUBECONFIG=<host file>` only, `kubectl config current-context`
      is `k3d-throwaway-vc`. If not, keep the cluster, print the `make vcluster-down` hint, exit non-zero.
   6. Create the vCluster scoped to the host, capturing the exit without `set -e` hiding it or being
      disabled inside the subshell:
      ```
      set +e
      ( set -e
        export KUBECONFIG="<host file>"
        export VCLUSTER_HOST_CONTEXT=k3d-throwaway-vc
        export VCLUSTER_NAMESPACE=vclusters
        export VCLUSTER_VALUES_FILE="${SCRIPT_DIR}/etc/vcluster/values.yaml"
        export VCLUSTER_LOCAL_PORT=11445
        vcluster_create throwaway-vc )
      rc=$?
      set -e
      ```
      If `rc != 0`: make no later call, keep the k3d cluster, print the `make vcluster-down` hint,
      exit non-zero.
   7. Print the two kubeconfig paths and the `kubectl --kubeconfig <vcluster file>` hint. Never write
      `~/.kube/config`; never call `vcluster_use`.
2. `scripts/plugins/vcluster.sh` — add `vcluster_down` (separate path; does not use `vcluster_destroy`):
   1. `_vcluster_remove_proxy throwaway-vc`.
   2. If a k3d cluster `throwaway-vc` exists, `_run_command -- k3d cluster delete throwaway-vc`
      (removes the vCluster with it). Runs even if step 1 failed.
   3. `rm -f` the host and vCluster kubeconfig files (ignore absent).
   4. Assert clean: `k3d cluster list` shows no `throwaway-vc` and both kubeconfig files are gone. A
      failed query (non-zero `k3d`) is "not clean": print what failed, exit non-zero.
   5. Never call `vcluster_destroy`, `_vcluster_deregister_from_hub`, or load the argocd plugin.
      Never delete any cluster but `throwaway-vc`. Nothing there → exit 0.
3. `Makefile` — thin wrappers, single direct recipe line each (no `$(MAKE)`, so `make -n` is
   harmless for a deleting target), with `.PHONY` and `## help`:
   - `vcluster-up:` → `./scripts/k3d-manager vcluster_up`
   - `vcluster-down:` → `./scripts/k3d-manager vcluster_down`

## Files

- `scripts/plugins/vcluster.sh` — add `vcluster_up`, `vcluster_down`. No existing function changes.
- `Makefile` — add `vcluster-up`, `vcluster-down` (+ `.PHONY`, help).
- `scripts/tests/plugins/vcluster.bats` — new tests (below).
- `docs/api/functions.md` — document `vcluster_up`, `vcluster_down`.

## Acceptance

```yaml
must:
  - id: M1
    text: vcluster_up creates host cluster throwaway-vc with --kubeconfig-update-default=false and --kubeconfig-switch-context=false, then creates the vCluster in a subshell whose KUBECONFIG is the host file and whose current-context is k3d-throwaway-vc.
  - id: M2
    text: ~/.kube/config is byte-identical before and after vcluster_up and before and after vcluster_down; vcluster_use is never called.
  - id: M3
    text: vcluster_down removes the proxy, deletes host cluster throwaway-vc, and removes both kubeconfig files; the k3d delete runs even when the vCluster is broken.
  - id: M4
    text: vcluster_up is idempotent; a fully healthy throwaway-vc (k3d nodes Ready, vCluster pod Ready, both kubeconfigs present) makes no duplicate create and exits 0; any missing part prints the make vcluster-down hint and exits non-zero.
  - id: M5
    text: vcluster_up checks local port 11445 before creating anything and stops with a clear message if it is in use.
  - id: M6
    text: when vcluster_create fails inside the subshell, vcluster_up makes no later call, prints the make vcluster-down hint, and exits non-zero (subshell failure is not hidden by set -e).
must_not:
  - id: N1
    text: any vcluster, helm, or kubectl call made by vcluster_up or vcluster_down acts on a context other than k3d-throwaway-vc; the test keeps a decoy hub context active and every such call must log KUBECONFIG set to the host file.
    red_on_current: n/a
  - id: N2
    text: vcluster_down deletes any k3d cluster whose name is not throwaway-vc (never k3d-cluster, e2e-runner, dr-drill).
    red_on_current: n/a
  - id: N3
    text: vcluster_down calls _vcluster_deregister_from_hub or loads the argocd plugin.
    red_on_current: n/a
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, M5, M6, N1, N2, N3]
    mode: offline
    command: "bats scripts/tests/plugins/vcluster.bats"
    intent: "Prove, with stubbed k3d/kubectl/vcluster/helm that log KUBECONFIG and context per call, that up builds only its own cluster and every vcluster/helm/kubectl call stays on k3d-throwaway-vc, down tears everything down and touches no other cluster, and neither reaches the hub nor the shared ~/.kube/config."
  - id: E2
    proves: [M1, M3, M4]
    mode: live
    command: "make vcluster-up ; kubectl --kubeconfig $VCLUSTER_KUBECONFIG_DIR/throwaway-vc.yaml get ns ; make vcluster-down"
    intent: "On a clean daemon, show the throwaway vCluster comes up, answers through its own kubeconfig, and tears down leaving nothing — run by the operator or Claude, never Gemini."
    open_question: "E2 creates a cluster on a shared machine. Operator to choose the machine and the time (5.6 point 9)."
interface: "make vcluster-up / make vcluster-down; plugin functions vcluster_up / vcluster_down"
```

**Intent approved:** operator, 2026-12-23

## Contract readers (grep with file:line before dispatch)

- `~/.kube/config` — must stay byte-identical (M2); writers avoided (`vcluster_use`, `k3d` defaults).
- `VCLUSTER_HOST_CONTEXT` (reader `vcluster.sh:206`) — set in the up subshell; the real guard is the
  KUBECONFIG subshell + current-context check.
- `VCLUSTER_LOCAL_PORT` (reader `_vcluster_export_kubeconfig`, ~`:244`) — set to 11445 in the subshell.
- `VCLUSTER_NAMESPACE`, `VCLUSTER_VALUES_FILE` — pinned in the subshell so caller env cannot leak in.
- `VCLUSTER_KUBECONFIG_DIR` (reader `_vcluster_kubeconfig_path`) — the two kubeconfig paths; may stay
  open for tests.

## Tests (new, in `scripts/tests/plugins/vcluster.bats`)

- Stubs for `k3d`, `kubectl`, `vcluster`, `helm` that **log `KUBECONFIG` and the context for each
  call**, from a real read-only capture (host + date in a comment). Fixture uses a scratch HOME and
  asserts first that the four tools resolve to the stubs.
- Red cases: a decoy "hub" context is active before `up`, and before `down`, and no vcluster/helm/
  kubectl call reaches it; `~/.kube/config` is byte-equal before and after both; `down` with a broken
  vCluster still deletes the k3d cluster; `down` with nothing there exits 0; `vcluster_create` fails
  in the stub → no later call, the hint is printed, exit != 0 (M6).
- Positive/negative pairs: `up` fully-healthy → exit 0 (control) vs half-made → non-zero (M4);
  port free → proceed (control) vs port in use → stop before any create (M5).
- Grep test: `vcluster_up`/`vcluster_down` contain no `vcluster_use`, no `playwright`, no argocd load.

## What NOT to do

- Do NOT name, describe, or hint at any downstream use. Generic throwaway vCluster only (public repo).
- Do NOT call `vcluster_use`; do NOT write `~/.kube/config`.
- Do NOT change `vcluster_create` / `vcluster_destroy` / `vcluster_use` / `_vcluster_deregister_from_hub`.
- Do NOT use `vcluster_destroy` or reach the hub in `down`.
- Do NOT delete any cluster but `throwaway-vc`.
- Do NOT put `$(MAKE)` in the recipes (keep `make -n` harmless).
- Do NOT edit `memory-bank/`, open a PR, or skip hooks.
