# Neon blind review — tw-stock-demo ArgoCD false OutOfSync specs (2026-12-05)

Slug `v149-tsd-argocd-noise-spec-neon` (agy, gemini-4-neon-high), brief `docs/plans/review-v1.49.0-tsd-argocd-noise-specs.md`.
Verdict **NEEDS FIXES**. Hook semantics confirmed (`HookSucceeded,BeforeHookCreation`: succeeded Job deleted, failed
Job kept until the next sync); both OutOfSync sources covered.

| # | Sev | Finding | Taken |
|---|---|---|---|
| 1 | Blocker | `argocd_tw_stock_demo.bats` fails 16/16 on bash 3.2 (`vault.sh:33` `declare -A`), so M2 was unsatisfiable | yes — new manifest-only `argocd_tw_stock_demo_appset.bats`; Claude confirmed 16/16 red on bash 3.2 |
| 2 | High | `RespectIgnoreDifferences=true` under `ServerSideApply=true` would push live defaults (incl. `status`) into the apply | yes — not added; syncOptions asserted unchanged |
| 3 | Medium | missed reader tw-stock-demo `docs/architecture.md:80` | yes |
| 4 | Medium | no `namespace`; `persistentVolumeClaimRetentionPolicy` is mutable and not in the drift | yes — namespace added, path dropped, ServerSideDiff fallback noted |
| 5 | Medium | test must use whole-value equality; mutants for 2nd entry / jsonPointers | yes |
| 6 | Nit | `docs/operations.md:56` logs of a deleted Job; CHANGELOG section ambiguous | yes |
