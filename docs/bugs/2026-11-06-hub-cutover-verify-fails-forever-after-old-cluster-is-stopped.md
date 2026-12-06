# Bug: `make hub-cutover-forwards` can never pass once the old hub's cluster is stopped

**Status:** LIVE-VERIFIED — 2026-12-06 by Claude: the deleted-cluster recurrence is fixed live on the M5 (`3aaba009`, promoted `b767b895`). Earlier: VERIFIED 2026-11-07 for the stopped case.
**Priority:** P2
**Severity:** medium. The tunnel fix `8e5f8831` cannot be rolled out, so the M4's dispatch and test metrics and shipped logs stay off the M5. Worse, after three minutes the failure tells the operator to run `make hub-cutover-rollback` against a healthy hub.
**Approval:** Filing: Claude, 2026-11-06, told the operator when reporting the failed rollout. Dispatch: operator, 2026-11-06 ("please dispatch P2 and P3 to Luna").
**Filed:** 2026-11-06
**Detected by:** Operator, running the tunnel fix rollout on the M5, 2026-11-06
**Affected:** `bin/hub-cutover` (`verify_cutover`)
**Branch:** `k3d-manager-v1.43.14`
**Related:** `docs/bugs/2026-11-06-hub-forward-tunnels-lose-auth-after-old-hub-reboot.md` (the rollout this blocks); `docs/bugs/2026-11-06-hub-cutover-verify-ignores-old-host-in-report.md`

## Observed failure

On the M5, 2026-11-06 06:04 PST, `make hub-cutover-forwards HUB_OLD_HOST=m4-air.local`:

- `The connection to the server 127.0.0.1:55730 was refused`, then `hub-cutover: verify attempt 1/18 failed; retrying in 10s`.
- The M5's own API is `127.0.0.1:53245` and healthy: nodes Ready, `argocd.3ai-talk.org` and `frontend.3ai-talk.org` return 200.

## Root cause

`verify_cutover` requires the old hub's controller to read 0 replicas, through `remote_kubectl`:

`[[ "$(remote_kubectl get "$CONTROLLER" -o 'jsonpath={.spec.replicas}')" == 0 ]] || return 1`

That needs the old cluster's API. Captured over ssh from the M5 to `m4-air.local`, 2026-11-06 06:05 PST:

- `kubectl --context k3d-k3d-cluster -n cicd get deploy` rc 1; the context's server is `https://127.0.0.1:55730`, with no listener.
- `docker ps -q --filter name=k3d-k3d-cluster-server --filter status=running` prints nothing, rc 0.
- `docker ps -a --format '{{.Names}} {{.State}}' --filter name=k3d-k3d-cluster-server` prints `k3d-k3d-cluster-serverlb exited` and `k3d-k3d-cluster-server-0 exited`.

The check exists to prove the old controller cannot act. A stopped cluster proves that more strongly, and it is the normal state after a cutover, but the check reads it as failure. `make hub-cutover-forwards` depends on `hub-cutover-verify`, and the report guard refuses `verify-failed`, so the forwards step is unreachable. The earlier `forwards-pass` on 2026-10-31 ran while that cluster was still up.

## Fix

In `bin/hub-cutover`, replace that one line with a helper used by `verify_cutover`:

1. If `remote_kubectl get "$CONTROLLER"` succeeds, its value must be 0, as today. A non-zero replica count fails, whatever the containers report.
2. If it fails, ask the old host through `old_ssh`, with the same PATH prefix `remote_kubectl` uses: `docker ps -a` and `docker ps` with `--filter "name=^${CONTEXT}-"` and `--filter status=running`. Pass only when both docker commands succeed, at least one container of that cluster exists, and none is running. Print `hub-cutover: old cluster on <host> is stopped; old controller cannot act`.
3. Every other case fails: ssh fails, docker fails or is absent, no such container exists, or a container is running while the API refuses. Fail closed: a running cluster with an unreachable API is not proof of anything.

`--rollback`, the cutover path and the `forwards` guard are unchanged. Do not start the old cluster, and do not edit the report by hand.

## Files

- `bin/hub-cutover`
- `scripts/tests/bin/hub_cutover.bats`

## Acceptance

```yaml
must:
  - id: M1
    text: "With the old API refusing connections and every old cluster container exited, make hub-cutover-verify's check passes and bin/hub-cutover --verify records pass."
  - id: M2
    text: "With the old API reachable and 0 replicas, verify still passes (no container check needed)."
  - id: M3
    text: "After M1, bin/hub-cutover --forwards is allowed to run."
must_not:
  - id: N1
    text: "With the old API reachable and replicas above 0, verify does not pass, even if the container check would say stopped."
  - id: N2
    text: "With the old API refusing and any old cluster container running, verify does not pass."
  - id: N3
    text: "With the old API refusing and no container of that cluster found, verify does not pass (a wrong context name cannot read as stopped)."
  - id: N4
    text: "With the old API refusing and docker failing or absent on the old host, verify does not pass."
  - id: N5
    text: "Verify starts, stops or scales nothing on the old host: no docker start, k3d or kubectl scale call."
evidence:
  - {id: E1, proves: [M1, M2, M3, N1, N2, N3, N4, N5], kind: offline, text: "BATS with HOME in BATS_TEST_TMPDIR (asserted first) and ssh, kubectl and docker stubs logging every call. Stub output taken from the captures above, with host and date in a comment. M1 red on the pre-fix commit; each must_not red by a mutant."}
  - {id: E2, proves: [M1, M3], kind: live, text: "Operator on the M5: make hub-cutover-forwards HUB_OLD_HOST=m4-air.local passes; then the tunnel fix's live E3 runs."}
interface:
  - "bin/hub-cutover [--verify|--forwards]"
  - "env: HOME, HUB_OLD_HOST, HUB_CUTOVER_STATE_DIR, HUB_CUTOVER_CONTEXT, PATH (ssh, kubectl, docker, make, curl, cloudflared, launchctl, jq stubs)"
```

## Live E2, 2026-11-06, M5

`make hub-cutover-forwards` run by the operator with the M4 cluster stopped. Printed `old cluster on m4-air.local is stopped; old controller cannot act`. Report rows: `pass` 14:54:12Z, `forwards-pass` 14:54:26Z. The same run printed `unknown` from Hermes and an untested webhook health, which it should not have accepted; filed as `docs/bugs/2026-11-06-hub-cutover-verify-accepts-hermes-unknown.md`.

## Recurrence — 2026-12-06: the old cluster is deleted

**Priority:** P2 (proposed; same urgency as the original: the forwards step cannot run, nothing is down)
**Introduced by:** `03f40c0a` (its N3 deliberately fails when no container exists)
**Should have been caught by:** spec (the 2026-11-06 fix did not consider the cluster being removed after the 7-day rollback window)
**Introducing change reviewed:** unknown
**Prior art:** this doc (identifier pass `verify_old_controller_stopped`, `hub-cutover-forwards`); `make find-similar-docs` on the hub returned nothing closer — appended Recurrence
**Fix spec:** [`v1.49.0-dispatch-prior-art-a0b1-hub-cutover-verify-deleted-old-cluster.md`](../plans/v1.49.0-dispatch-prior-art-a0b1-hub-cutover-verify-deleted-old-cluster.md) (enabling child of plan 3 A0b)

**What happened.** On the M5, 2026-12-06 ~12:10 PST, the operator ran `make hub-cutover-forwards` to roll out A0b (the m4
webhook forward, landed `f6e8b100`, promoted `6166e84f`). Every verify attempt printed
`error: context "k3d-k3d-cluster" does not exist`, then `hub-cutover: verify attempt N/18 failed`. The operator pressed
Ctrl-C before attempt 18, so no `verify-failed` row was written (the report's last row is still `forwards-pass`).

**Capture** (Claude, on m4-air.local, read-only, 2026-12-06T20:16:56Z; k3d v5.8.3, Docker 29.8.2 on OrbStack):
- `kubectl --context k3d-k3d-cluster -n cicd get statefulset/argocd-application-controller`:
  `error: context "k3d-k3d-cluster" does not exist`, rc 1.
- `kubectl config get-contexts -o name`: `ubuntu-hostinger`, `ubuntu-k3s` (rc 0).
- `k3d cluster list -o json`: `[]` (rc 0).
- `docker ps -a --format '{{.Names}}' --filter 'name=^k3d-k3d-cluster-'`: no output, rc 0.

**Cause.** `verify_old_controller_stopped` falls back to Docker when the old API fails, and requires at least one
container (`[[ -n "$containers" ]] || return 1`). That rule is right for a wrong context name, but a deleted cluster
looks the same from the old host. A deleted cluster proves even more strongly than a stopped one that the old controller
cannot act.

**Fix commit:** `3aaba009` (landed `3daa168b`, promoted `b767b895`)
**Live evidence:** 2026-12-06 · run operator-tmux-hub-cutover-forwards-deleted · env m5-m4 · scenario old-cluster-deleted-opt-in-verify-then-forwards · commit 3aaba009 · proves E2
Details: on the M5 at 22:08Z, `HUB_OLD_CLUSTER_DELETED=1 make hub-cutover-forwards` printed `old cluster on m4-air.local is deleted (HUB_OLD_CLUSTER_DELETED=1; no context, no k3d cluster, no containers); old controller cannot act`.
It wrote report rows `pass` (22:08:07Z) and `forwards-pass` (22:08:17Z). Claude's read-only checks of the A0b forward passed at 22:08:38Z.

