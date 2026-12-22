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

## Options (operator decides)

1. A read-only deploy key for this one repo, from Vault through ESO into a `repository` secret in `cicd`. The hub copy works again.
2. Remove the hub copy of the demo, if the copy on the KGI VM is the only one in use.
