# Blind spec review brief — tw-stock-demo ArgoCD false OutOfSync (two specs)

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind; low risk, Neon alone)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0` (specs, ApplicationSet), tw-stock-demo `main` @ `16d20fe1` (code), read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "approved"
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.19-backfill-hook-cleanup.md`; `docs/plans/k3d-manager-tw-stock-demo-appset-ignore-sts-defaults.md`; `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-argocd-outofsync-while-healthy.md`; `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml`, `scripts/etc/argocd/applicationsets/data-git.yaml`, `scripts/tests/plugins/argocd_tw_stock_demo.bats`, `docs/howto/tw-stock-demo-hub.md`; tw-stock-demo `deploy/jobs.yaml`, `deploy/postgres.yaml`, `tests/test_assets.py`, `docs/operations.md`, `docs/architecture.md` at `16d20fe1` (`git -C /Users/cliang/src/gitrepo/personal/tw-stock-demo show 16d20fe1:<path>`) | read only |

## Questions

0. From the bug doc alone: what priority (P0–P3), in one line?
1. Hook spec: does `HookSucceeded,BeforeHookCreation` delete a succeeded Job and keep a failed one until the next sync, as claimed? Any reader of the Job's presence (docs, tests, scripts in either repo) the Contract readers miss?
2. ApplicationSet spec: is the ignore rule scoped tightly enough (kind, name, paths)? Is `RespectIgnoreDifferences=true` right next to `ServerSideApply=true`? Will N1/N2 go red on the pre-fix file as specified?
3. Together, do the two specs remove every OutOfSync source the bug's 2026-12-05 Recurrence lists? Anything else that would keep `hub-tw-stock-demo` OutOfSync?

## Output

Answer 0 first, then a verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT) and numbered findings: severity,
file:line, problem, concrete fix. No praise.
