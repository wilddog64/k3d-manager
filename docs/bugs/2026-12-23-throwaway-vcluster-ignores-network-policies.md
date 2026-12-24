# A NetworkPolicy inside the throwaway vCluster has no effect

**Status:** LANDED 2026-12-23, `2cbd84cb`; the live proof NP-E2 is still owed
**Priority:** P2 (security, so not parked below P2)
**Severity:** Medium
**Introduced by:** 9856d2b0
**Should have been caught by:** spec
**Introducing change reviewed:** yes
**Waiting on:** live check — since 2026-12-23
**Prior art:** exact-slug search only, no match; `make find-similar-docs` could not run (the Keychain is locked on the m4).

## Symptom

Reported by the security-checks session, 2026-12-23. A NetworkPolicy that you create inside the cluster of `make vcluster-up` is accepted, but it blocks nothing.

## Cause (read in the chart, not seen live)

`sync.toHost.networkPolicies.enabled` is `false` by default in the vCluster chart 0.32.1 (`helm show values`, 2026-12-23), and `scripts/etc/vcluster/values.yaml` does not set it. The policy never reaches the host cluster, which is the one that enforces it.

## Fix (proposal)

- Use a new file `scripts/etc/vcluster/values-throwaway.yaml` for `vcluster_up` (`scripts/plugins/vcluster.sh:64`), with the sync on. Do not change `values.yaml`: `vcluster_create` uses it for clusters on the hub (`scripts/plugins/vcluster.sh:354`).
- Proof must be live: with a default-deny policy a test pod cannot reach an address outside; without the policy, and on an allowed path, it can. That the object exists on the host is no proof.
- Do it before E2 of `docs/plans/throwaway-vcluster-target.md`, so one live run proves both.
