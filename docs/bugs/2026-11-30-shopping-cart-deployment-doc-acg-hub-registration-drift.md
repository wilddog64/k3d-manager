# Shopping-cart deployment architecture doc says the ACG sandbox never registers to the hub; Tier 2 e2e requires it to

**Status:** OPEN — captured, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P3 (proposed; Argon classifies))
**Triage:** deferred to the P3 backlog, batched by file at a later groom — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** unplaced (P3 backlog)
**Introduced by:** unknown (doc last updated 2026-08-14; the code that registers the sandbox with the hub came later)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-05
**Classified:** P3 by Fable (standing in for Argon, quota out), 2026-11-30 — documentation-only drift, nothing broken at runtime; claim confirmed at shopping-cart-deployment.md:250,:255-256 vs e2e.sh:191-220
**Prior art:** not run (Pass 1 exact slug: no match; Pass 2 `make find-similar-docs` unavailable, embeddings credential not readable from this session)

## What happened

Found 2026-11-30 by Claude while building the shopping-cart + e2e explainer from source (read-only, k3d-manager
`k3d-manager-v1.47.0` at `5ea0265e`; operator: "go ahead to file a P3 regarding to that").

`docs/architecture/shopping-cart-deployment.md` (**Last updated:** 2026-08-14) says the opposite of what the code does:

- `:250` substrate table, `k3s-aws` row: "reverse tunnel; **never** registered to hub permanently".
- `:256`: ACG sandboxes "must **never** register to the hub (would leave orphan Applications)".

Current Tier 2 e2e treats the sandbox as a hub-registered app cluster:

- `scripts/plugins/e2e.sh` `_e2e_sandbox_hub_apps_ready` lists hub Applications whose
  `spec.destination.name == "ubuntu-k3s"` and waits until all are Synced and Healthy; with none it fails with
  "cluster-up registers the sandbox with the hub — rerun make up with the k3s-aws provider".
- `scripts/lib/providers/k3s-aws.sh:304` `_k3s_aws_deregister_cluster` removes the hub objects at teardown, which is how
  orphan Applications are avoided today.

Impact: documentation only. A reader (or agent) following the doc would conclude the sandbox must stay off the hub and
could "fix" the registration, breaking Tier 2 e2e.

## Fix options (for triage)

1. Rewrite §5 and the `k3s-aws` table row: the sandbox registers with the hub as `ubuntu-k3s` during `make up`, Tier 2
   waits on its hub Applications, and `_k3s_aws_deregister_cluster` removes them at teardown. Bump **Last updated**.
2. While there, check the rest of the doc (2026-08) against current code for other drift.
