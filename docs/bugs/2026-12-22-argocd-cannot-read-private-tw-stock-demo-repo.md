# Bug: the hub ArgoCD cannot read `tw-stock-demo` since the repo is private

**Status:** OPEN — captured 2026-12-22 (Claude), found after the promote of `4f5f677`; not caused by it
**Priority:** P2 (proposed): the demo keeps its last deployed objects, but ArgoCD cannot update or repair them
**Severity:** Medium
**Introduced by:** the change of `wilddog64/tw-stock-demo` from public to private (date unknown, before 2026-12-21)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-22
**Prior art:** none found by exact slug and text search in `docs/bugs/` and `docs/issues/`; `make find-similar-docs` not available (no embeddings credential in this session)

## Symptom (m5, 2026-12-22 14:26 PST, read-only)

`hub-tw-stock-demo` is `Unknown` / `Healthy`; all 12 objects are `Unknown`; the other 30 Applications are `Synced` / `Healthy`.
`ComparisonError` since 2026-12-21T01:05:25Z: `git fetch origin --tags --force --prune` failed: `could not read Username for 'https://github.com': terminal prompts disabled`.

## Cause

Source 1 of 2 is `https://github.com/wilddog64/tw-stock-demo`. `gh repo view` says PRIVATE. The `cicd` namespace has two `cluster` secrets and no `repository` secret,
so ArgoCD reads GitHub without a login. `docs/howto/tw-stock-demo-hub.md:3` still says "public".

## Effect

- A changed object in `stock-demo` is not repaired, and a new pin is not deployed.
- An `Unknown` app can hide a later, real problem.
- Not checked: if `make hub-deploy` stops on this state when it applies the ApplicationSets again (today it skipped that step).

## Operator's rule

Operator, 2026-12-22: "the tw-stock-demo on hub is non-realtime version and it should not have any key". So the hub copy stays, and it gets no KGI key and no GitHub key.

Checked the same day on the m5 (names only): namespace `stock-demo` has one Secret, `stock-demo-pg` (two local database passwords), and no workload names a KGI or GitHub key.
`stock-demo-daily` completed on its last three runs (newest 2026-12-22 12:30 UTC). The pin is v0.0.20 (`945593d3`).

## Options without a key (operator decides)

1. **Stop the ArgoCD management, keep the copy running** (Claude's advice). Remove the ApplicationSet; its preserve-on-deletion policy keeps the workloads, the database and the secrets
   (`docs/howto/tw-stock-demo-hub.md`, Rollback 1). Cost: no repair and no update by ArgoCD, and a rebuilt hub does not get the copy.
2. Copy the v0.0.20 files into this public repo and let ArgoCD read them here. ArgoCD continues to repair the copy. Cost: code of a private repo becomes public here.

Rejected: a deploy key for ArgoCD (operator's rule).
