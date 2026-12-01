# tw-stock-demo v0.0.5c — backfill Job makes one attempt: a failure no longer re-fetches the whole history inside the Job

**Status:** SPEC WRITTEN — rev 1 (Claude, 2026-12-01); Fable blind review pending; intents pending
**Fixes:** P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-backfill-retries-amplify-upstream-requests.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-backfill-retries-amplify-upstream-requests.md)
(triage: carry → tw-stock-demo v0.0.5, operator 2026-12-01 "agree"; after 0.0.5b lands, same file).
Everything the worker needs is in this file.
**Approval:** operator 2026-12-01 — "Can you write Rey-storm spec and have fable review it then send me intents"
**Project / version:** OOB `tw-stock-demo`, `v0.0.5`
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.5` at `5103ff4` (0.0.5b `1b0082b` and the
dashboard polish are already on it), landed onto `v0.0.5`. PR #6 (`v0.0.5` → `main`) is held for this change.
**Risk:** low. One manifest field, one existing test assertion, docs. It halves the worst case; it does not remove the
ArgoCD retry layer (see Residual risk).

## Why

The backfill Job (`deploy/jobs.yaml:52-100` at `5103ff4`) is an ArgoCD **Sync hook** (`:58`). Its `export` initContainer
fetches 11 months from TWSE and FinMind (`:84`, 44 + 11 requests per run since 0.0.5b) and its `load` container writes
Postgres (`:92`). `backoffLimit: 1` (`:61`) lets a failed pod be retried once, and the new pod re-runs the initContainer,
so **any** failure — including a Postgres-side one after a successful fetch — repeats the whole fetch. On top of that the
k3d-manager ApplicationSet retries a failed sync up to 5 times (`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:36-39`),
and each retry re-runs the hook.

Worst case today, per revision: 6 sync runs × 2 pods = **12 full backfills ≈ 660 requests**. FinMind's unauthenticated limit
is 300 requests/hour, and when TWSE is down every month falls back to FinMind (`stockdemo/export.py:66-80`).

### Proofs (external behaviour)

1. **Kubernetes Job backoff, at the hub's version.** Hub server `v1.32.0+k3s1` (read-only `kubectl version` in the
   operator's hub pane, m4 → m5, 2026-12-01). Kubernetes source at tag `v1.32.0` (`gh api`, 2026-12-01):
   - `pkg/controller/job/job_controller.go:912`: `exceedsBackoffLimit := jobCtx.failed > *job.Spec.BackoffLimit`, and
     `:931-934` then marks the Job failed (`BackoffLimitExceeded`) instead of creating a pod. With `backoffLimit: 0`, the
     first failed pod fails the Job; with `1`, a second pod runs.
   - `pkg/apis/batch/v1/defaults.go:44-48`: an **absent** `backoffLimit` defaults to **6** (or MaxInt32 with
     `backoffLimitPerIndex`). So removing the field would make things worse; the test must require the key and the value 0.
2. **ArgoCD retry re-runs hooks, bounded per revision** (Argo CD v3.5.5, source at the tag, in the bug doc's "External
   behaviour" section): a retry is a fresh sync run including hooks (`controller/appcontroller.go:1633-1663,1703-1715`);
   after the retries are exhausted, auto-sync skips the same revision (`:2487-2491`).
3. **Postgres readiness is already gated:** Postgres is sync wave 0 (`deploy/postgres.yaml:6,16`) and the hook is wave 1
   (`deploy/jobs.yaml:57`); `docs/architecture.md:79` records that `pg_isready` must pass before wave 0 is healthy. So the
   load step rarely meets an unready Postgres; a wait loop in the load container would add little and is not in scope.

### After this change

Per revision: 6 sync runs × 1 pod = at most **6 full backfills ≈ 330 requests**, and only when the failure persists through
every retry. A one-off failure costs one backfill, then ArgoCD's next attempt.

### Residual risk (accepted unless the operator chooses otherwise; open questions)

- ArgoCD's sync retry still re-runs the hook up to 5 times per revision. With TWSE fully down, 6 runs × 55 FinMind
  fallbacks could pass FinMind's 300/hour. Closing that needs either a per-app retry change in k3d-manager or making an
  all-upstreams-down backfill exit 0 (open questions 1-2). Neither is in this spec.
- The daily CronJob (`deploy/jobs.yaml:1-50`) keeps its own Job defaults; it fetches one day (a handful of requests) and
  is not a hook, so ArgoCD does not retry it. Out of scope.

## Change 1 — the backfill Job never retries a pod (`deploy/jobs.yaml:61`)

`backoffLimit: 1` → `backoffLimit: 0`. Nothing else in the file changes: `activeDeadlineSeconds: 1800`, the hook and
delete-policy annotations, the sync wave, both containers, the CronJob.

## Change 2 — tests (`tests/test_assets.py`)

- The **existing** assertion `assert job["spec"]["backoffLimit"] == 1` (`tests/test_assets.py:129`) becomes
  `assert "backoffLimit" in job["spec"] and job["spec"]["backoffLimit"] == 0`. The key check is required: an absent field
  defaults to 6 (Proof 1). Keep every other assertion in that test unchanged.
- No new test file. No network.

## Change 3 — docs

- **`docs/architecture.md:42`:** after "an ArgoCD Sync hook that runs on every sync" add "; a failed run is not retried by
  the Job (`backoffLimit: 0`), and ArgoCD retries a failed sync at most 5 times per revision".
- **`docs/data-sources.md:37`:** append " A failed backfill is not retried inside the Job; at most 6 runs per revision
  (one per ArgoCD sync attempt)."
- **`docs/operations.md`** troubleshooting table (`:66` area): add a row — "Backfill Job failed (sync failed) | The Job
  makes one attempt (`backoffLimit: 0`). Check the `export` and `load` container logs; ArgoCD retries the sync up to 5
  times, then stops for that revision. Fix the cause, then sync again (or wait for the next daily run to fill the newest
  day)."
- **`CHANGELOG.md`** v0.0.5 line: append "; the backfill Job no longer retries a failed pod, so a failure does not
  re-fetch the whole history inside the Job (0.0.5c)".

## What NOT to Do

- Touch only the files in `## Files`.
- Do not change `stockdemo/` (exit codes, retries in `fetch.py`, fallback), `sql/`, `dashboards/`, the CronJob, the hook
  annotations, the sync wave or `activeDeadlineSeconds`.
- Do not remove `backoffLimit` (it would default to 6).
- Do not add a wait loop, a second container or a PVC.
- k3d-manager files are out of scope (the ApplicationSet retry stays).
- No network in tests. Do not commit; Claude commits and lands.

## Files

| File | Change |
|---|---|
| `deploy/jobs.yaml` | `:61` `backoffLimit: 0` (Change 1) |
| `tests/test_assets.py` | `:129` existing assertion → key present and 0 (Change 2) |
| `docs/architecture.md` | `:42` (Change 3) |
| `docs/data-sources.md` | `:37` (Change 3) |
| `docs/operations.md` | troubleshooting row (Change 3) |
| `CHANGELOG.md` | v0.0.5 line (Change 3) |

## Contract readers

The backfill Job's retry behaviour (`spec.backoffLimit`). Grep of tw-stock-demo at `5103ff4` for `backoffLimit`,
`stock-demo-backfill`, and k3d-manager `scripts/`, `bin/` for `stock-demo-backfill`, 2026-12-01:

- **writer:** `deploy/jobs.yaml:61` — edited.
- **reader:** Kubernetes Job controller (Proof 1).
- **tests:** `tests/test_assets.py:129` — edited; `tests/test_sql.py` rewrites the load command only, unchanged.
- **docs:** `docs/architecture.md:42`, `docs/data-sources.md:37`, `docs/operations.md` — updated; `docs/operations.md:57`
  (re-running the Job by hand) still true.
- **k3d-manager:** the ApplicationSet syncs the manifest; no reader of `backoffLimit` (grep: none). Pin bump after merge
  is Claude's, as for the rest of v0.0.5.

## Acceptance

```yaml
must:
  - id: V5C-M1
    text: the stock-demo-backfill Job declares backoffLimit 0 (key present); activeDeadlineSeconds 1800, the Sync hook and BeforeHookCreation annotations, the sync wave and both containers are unchanged; the daily CronJob is unchanged
  - id: V5C-M2
    text: docs/architecture.md, docs/data-sources.md, docs/operations.md and CHANGELOG.md say the backfill makes one attempt per sync and ArgoCD retries at most 5 times per revision
must_not:
  - id: V5C-N1
    text: a backfill Job with backoffLimit 1 (the 5103ff4 manifest) passes the tests (red on 5103ff4)
  - id: V5C-N2
    text: a backfill Job with no backoffLimit key (Kubernetes default 6) passes the tests
evidence:
  - id: V5C-E1
    proves: [V5C-M1, V5C-N1, V5C-N2]
    kind: offline
    command: >-
      make test and make lint (Claude on m4, PYTHONDONTWRITEBYTECODE=1). The changed test is red on the 5103ff4
      manifest. Mutants, each making it fail: backoffLimit 0 → 1; backoffLimit removed; backoffLimit 0 → "0" (string);
      activeDeadlineSeconds 1800 → 900 (existing assertion, positive control)
    intent: >-
      Pending operator approval. The tests now fail if the backfill job is allowed to retry itself, including by
      leaving the setting out (Kubernetes would then retry up to 6 times).
  - id: V5C-E2
    proves: [V5C-M1]
    kind: offline
    command: >-
      Claude, before land, on m4 with OrbStack Kubernetes in a throwaway namespace: apply a copy of the backfill Job
      whose export initContainer is replaced by `sh -c 'echo fetched; exit 0'` and whose load container is replaced by
      `sh -c 'exit 1'`, same backoffLimit and restartPolicy; wait for the Job to finish; kubectl get pods shows exactly
      1 pod and the Job condition Failed/BackoffLimitExceeded. Same with backoffLimit 1 shows 2 pods (positive control).
      Delete the namespace
    intent: >-
      Pending operator approval. On a real Kubernetes, a backfill that fails at the database step runs the download
      once, not twice.
  - id: V5C-E3
    proves: [V5C-M2]
    kind: offline
    command: Claude reads the docs and CHANGELOG diff against Change 3
    intent: >-
      Pending operator approval. The docs tell an operator that a failed backfill is not retried inside the Job and
      what to do when it fails.
  - id: V5C-E4
    proves: [V5C-M1]
    kind: live
    command: >-
      With the rest of v0.0.5 after the PR merge, pin bump and operator make hub-deploy: Claude, read-only through the
      operator's hub pane, kubectl -n stock-demo get job stock-demo-backfill -o jsonpath='{.spec.backoffLimit}' prints 0
    intent: >-
      Pending operator approval. On the hub, the backfill job that ArgoCD runs has retries turned off.
interface:
  - deploy/jobs.yaml Job stock-demo-backfill spec.backoffLimit 0 (int)
```

## Pre-fix red record (Claude, m4-air, 2026-12-01)

At `5103ff4`, `deploy/jobs.yaml:61` is `backoffLimit: 1` and `tests/test_assets.py:129` asserts `== 1`, so the changed
assertion (`== 0`, key present) is red on the current manifest by construction.

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. No network. Do not commit; list the
changed files in your last message.

## Open questions for the operator

1. **ArgoCD retry for this app.** Keep `retry: {limit: 5}` on the tw-stock-demo ApplicationSet (recommended: it also
   covers manifest-apply hiccups, and the storm is bounded per revision), or lower it in a separate k3d-manager change?
2. **Total upstream outage.** Keep `backfill` exiting 2 when no rows were fetched (recommended: the failure stays visible
   and ArgoCD stops after 6 runs), or exit 0 with a warning so an outage never fails the sync (hides the failure; the
   daily job would refill)?
