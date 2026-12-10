# tw-stock-demo v0.0.19 — delete the backfill hook Job once it succeeds (stop the hub's false OutOfSync)

**Status:** DEPLOYED — pin 31fa1f78 on deploy/hub 5a461afe; E2 open: no sync has run the hook since (v0.0.19 changes only a hook, so ArgoCD saw no diff and ran no sync); the 00:02Z v0.0.18 Job still carries BeforeHookCreation; was LANDED — PR #21 merged `31fa1f78` (2026-12-05 12:02Z), pin bumped on k3d-manager-v1.49.0; awaiting hub-deploy + E2; was — tw-stock-demo@f1d6be0d (auto: land 2026-12-04; verify pending); dispatch after k3d-manager PR #169 merges; intents approved (operator "approved", 2026-12-05); rev 2 (Neon NEEDS FIXES: the two doc findings taken here)
**Source:** `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-argocd-outofsync-while-healthy.md` (Recurrence 2026-12-05)
**Operator decision (2026-12-05):** "go with your recommendation for both" — Job cleanup in tw-stock-demo v0.0.19 for a
Luna dispatch after #169; the StatefulSet half is `docs/plans/k3d-manager-tw-stock-demo-appset-ignore-sts-defaults.md`
**Intent approved:** operator, 2026-12-05
**Repo / branch:** `wilddog64/tw-stock-demo`, new branch `v0.0.19` from `main` @ `16d20fe1`. (The parked trailing-zero
plan named v0.0.19 is closed won't-fix; if reopened it takes the next free version.)
**Review:** Neon (blind, `v149-tsd-argocd-noise-spec-neon`, 2026-12-05): NEEDS FIXES; for this spec, missed readers `docs/architecture.md:80` and `docs/operations.md:56` — taken
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (one annotation, its test, two doc lines)

## Context (inlined)

`deploy/jobs.yaml:55-60`: Job `stock-demo-backfill` is an ArgoCD Sync hook, wave 1, with
`argocd.argoproj.io/hook-delete-policy: BeforeHookCreation`. A succeeded Job therefore stays in the cluster until the
next sync. On the hub (ArgoCD v3.5.5, read-only capture m5 2026-12-05T02:0xZ) the app lists it as
`Job stock-demo-backfill hook=True requiresPruning=True`, status OutOfSync, which keeps `hub-tw-stock-demo`
OutOfSync and fires a Hermes incident (`scripts/lib/hermes/sensors.py:458`, any `OutOfSync`), although
`argocd app diff --core` shows no field difference.

ArgoCD v3.5.5 reads the delete policy as a comma-separated list
(`gitops-engine/pkg/sync/hook/delete_policy.go`, `resourceutil.GetAnnotationCSVs`, read 2026-12-05 with `gh api` at tag
`v3.5.5`). `HookSucceeded` deletes the Job after it succeeds; keeping `BeforeHookCreation` too means a **failed** Job
stays for debugging and is replaced by the next sync, as today.

## Change

1. `deploy/jobs.yaml:60`: `argocd.argoproj.io/hook-delete-policy: HookSucceeded,BeforeHookCreation`. Nothing else in the
   file changes.
2. `tests/test_assets.py:154`: assert the new value exactly (`== "HookSucceeded,BeforeHookCreation"`).
3. `docs/operations.md:55` ("Re-run the backfill"): the Job is gone after a successful run, so the command becomes
   `kubectl -n stock-demo delete job stock-demo-backfill --ignore-not-found && kubectl apply -k .`; keep the hub note.
4. `docs/architecture.md`: append to the backfill item (`:42-44`): "ArgoCD deletes the Job once it succeeds; a failed Job
   stays until the next sync." In `## ArgoCD ordering` (`:80`), the sentence "The backfill hook is deleted before
   recreation on each sync …" becomes "The backfill hook is deleted once it succeeds, and a failed one is deleted before
   recreation on the next sync, so immutable pod templates follow app ConfigMap changes."
4a. `docs/operations.md:56` ("Check a load"): add "(on the hub the backfill Job exists only while it runs or after it
   failed; a succeeded run's logs go with it)".
5. `CHANGELOG.md`: new `## v0.0.19 (unreleased)` at the top: "The backfill Job is deleted once it succeeds, so the hub
   app no longer shows OutOfSync after every sync."

## Files

| File | Change |
|---|---|
| `deploy/jobs.yaml` | 1 |
| `tests/test_assets.py` | 2 |
| `docs/architecture.md` | 4 |
| `docs/operations.md` | 3, 4a |
| `CHANGELOG.md` | 5 |

## What NOT to do

- Do not change the hook type, wave, command, `--months 11`, backoffLimit, deadline, the CronJob or any other resource.
- Do not weaken or delete any other assertion. Do not edit the frozen run spec. Do not commit.

## Contract readers

The annotation is read by ArgoCD (hub app `hub-tw-stock-demo`), `tests/test_assets.py:154` (exact value, changes) and
`:157` (sync waves, unaffected); `tests/test_export.py:53` reads the Job's command only (unaffected). Docs that
describe the Job's lifetime: `docs/operations.md:55,56` and `docs/architecture.md:42-44,80` (change 3, 4, 4a); k3d-manager
`docs/howto/tw-stock-demo-hub.md:15,17` say the hook runs on each sync and a failed hook is recreated, both still true.
The hub reads the repo through the ArgoCD pin (k3d-manager `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30`,
bumped after merge). Writers: none besides this file.

## Acceptance

```yaml
must:
  - id: M1
    text: deploy/jobs.yaml gives stock-demo-backfill hook-delete-policy "HookSucceeded,BeforeHookCreation"; every other field of every resource is unchanged from 16d20fe1.
  - id: M2
    text: make test-all (pyflakes 3.2.0, Docker test-sql) is green.
must_not:
  - id: N1
    text: A succeeded backfill Job stays in the cluster after its sync (delete policy without HookSucceeded).   # red on 16d20fe1 under the new test
interface:
  - deploy/jobs.yaml Job stock-demo-backfill metadata.annotations
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1]
    command: make test-all by Claude on the task branch; 16d20fe1's jobs.yaml under the new test (red); a yaml diff against 16d20fe1 shows only the annotation; mutant - policy back to BeforeHookCreation alone (red)
    intent: "Proves before release that only the backfill Job's cleanup rule changes, so nothing else about the demo's deploy is touched."
  - id: E2
    kind: live
    proves: [M1, N1]
    command: after merge, pin bump and hub-deploy, Claude reads (read-only) that the sync's backfill Job succeeded and is then absent from stock-demo, and that hub-tw-stock-demo no longer lists the Job as OutOfSync; the StatefulSet half is checked by its own plan
    intent: "Shows on the hub that after a deploy the backfill finishes, its Job is cleaned up, and the app's OutOfSync from that Job — and its Hermes alert — is gone."
```

## Worker environment

No network and no Docker. Worker gate: `make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`
(pyflakes may be missing; then run the pytest part and say so). `make test-all` needs Docker: report it as not run;
Claude runs it for M2.
