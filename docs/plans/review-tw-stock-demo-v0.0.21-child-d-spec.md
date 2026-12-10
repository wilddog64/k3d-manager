# Blind review brief — tw-stock-demo v0.0.21 child D: demo host AppArmor profile (stacked-label signals)

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only (the tw-stock-demo code it changes is at `~/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21` @ `4794e81`, read only)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "yes, go ahead to write a fix spec for option a as v0.0.21 child" (Neon blind review is the standing step for a medium-risk spec)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/tw-stock-demo-v0.0.21-child-d-demo-host-apparmor-stacked-signal.md` (rev 1). On Ubuntu 26.04 with
`kernel.apparmor_restrict_unprivileged_unconfined=1`, container processes get the stacked label
`cri-containerd.apparmor.d//&unconfined`, and the profile from the containerd bundled with k3s v1.37.3 (v2.3.7-k3s1)
denies signals to that peer, so Postgres never starts. The spec loads a pinned localhost profile equal to the fixed
upstream template (k3s-io/containerd v2.3.8-k3s1, PR #14487), runs every demo-host stock-demo pod under it through
overlay patches, and adds bootstrap install/check steps. Diagnosis and evidence:
`docs/bugs/2026-12-09-tw-stock-demo-demo-host-postgres-apparmor-signal-denied.md`. Risk: medium (root-installed kernel
policy on a customer-facing host). Context: child A/B/C specs (`docs/plans/tw-stock-demo-v0.0.21-child-*.md`) and the
landed code in tw-stock-demo `deploy/demo-host/`, `deploy/*.yaml`, root `kustomization.yaml`, `tests/test_demo_host.py`.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.21-child-d-demo-host-apparmor-stacked-signal.md` | read only (review this) |
| `docs/bugs/2026-12-09-tw-stock-demo-demo-host-postgres-apparmor-signal-denied.md`, `docs/assets/2026-12-10-stock-demo-default.apparmor` | read only (context) |
| tw-stock-demo `deploy/demo-host/*`, `deploy/*.yaml`, `kustomization.yaml`, `tests/test_demo_host.py` | read only (context) |

## Questions

1. **Security equivalence:** is the profile exactly as strict as the upstream fixed default (no widening), and is the
   stacked-peer rule the minimal fix? Anything in the rendering (abi, includes, daemon label, duplicate
   `peer=unconfined`) wrong for this host? Is Localhost + stacked label (proof P6, pending) the right thing to prove?
2. **Fail closed:** can any pod start under the old denying default or Unconfined (missing profile, failed parser,
   reboot ordering, a workload the patches miss, the restore Job, future workloads)? Is the loaded-line check sound?
3. **Hub and blast radius:** does anything the hub renders change? Does bootstrap touch other AppArmor profiles? Is the
   re-run/rollback story right?
4. **Tests and Acceptance:** do the new tests run the code (not grep it); is each `must_not` guarded by a named mutant;
   are the two edits to existing tests really env-only and enough; are intents true to the checks; is the E2 journal
   check meaningful (control included); Files and Contract readers complete; bash 3.2 compatibility.
5. **Exit:** is the removal condition precise and checkable?

## Output

Findings tagged `BLOCKING | SHOULD FIX | NIT` with section and a one-line fix; verdict `READY`, `READY WITH FIXES` or
`NEEDS REWORK`.
