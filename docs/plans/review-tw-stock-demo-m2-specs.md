# Blind spec review brief — tw-stock-demo M2a and M2b (hub deploy)

**Status:** review brief, 2026-11-30
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.47.0`, read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "let's first focus on stock demo" (and the standing "Don't skip review")
**Reviewer role:** blind, read-only; change no files

## What to review

Two task specs, before dispatch:

- `docs/plans/tw-stock-demo-v0.0.2-m2a-hub-ready.md` (changes the tw-stock-demo repo; its current code is public at
  https://github.com/wilddog64/tw-stock-demo, tag-free `v0.0.2` branch)
- `docs/plans/tw-stock-demo-v0.0.2-m2b-hub-wiring.md` (changes this repo)

Read the code each spec names in this repo (`scripts/plugins/argocd.sh`, `scripts/etc/argocd/`, `bin/k3dm-hub-deploy`,
`Makefile`, `scripts/tests/plugins/argocd_vectordb.bats`).

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.2-m2a-hub-ready.md`, `docs/plans/tw-stock-demo-v0.0.2-m2b-hub-wiring.md` | read only |
| `scripts/plugins/argocd.sh`, `scripts/etc/argocd/applicationsets/vectordb.yaml`, `scripts/etc/argocd/projects/platform.yaml.tmpl`, `bin/k3dm-hub-deploy` | read only |

## Questions

1. Will the rollout work as written: multi-source Application with sync waves across sources, ESO template labels on
   the datasource Secret, the Grafana datasource sidecar picking up a Secret in `monitoring`, `\getenv` in psql 17,
   `optional: true` env, ArgoCD retry after the AppProject is updated? Anything that needs a manual step not listed?
2. Security: can the owner password reach Grafana, a log, argv or git? Is `grafana_ro` really read-only (default
   privileges, future tables)? Is the seed safe to re-run? Is pinning to a tag enough?
3. Contract readers: is any reader or writer missing (other ApplicationSet consumers, tests that enumerate
   applicationsets or AppProject destinations, docs)?
4. Acceptance: is each `must_not` red on today's code, does each test catch what it claims, and are the mutants right?
5. Scope: anything in either spec that should not be there, or missing that the hub needs?

## Output

A verdict per spec (APPROVE / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should / nit),
spec section or file:line, problem, and a concrete fix. No praise.
