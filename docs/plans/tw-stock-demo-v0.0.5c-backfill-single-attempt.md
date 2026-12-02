# tw-stock-demo v0.0.5c — backfill Job makes one attempt: a failure no longer re-fetches the whole history inside the Job

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.5 (`de51e5c`) on the hub via deploy/hub `52e7254a` (hub-promote/20261201T231530Z): live Job stock-demo-backfill has backoffLimit 0 and completed on its single attempt (Claude, read-only, 2026-12-01; evidence ~/.local/share/k3d-manager/evidence/v0.0.5/tsd-v005-live.txt); was: LANDED — tw-stock-demo `585ca91` on `v0.0.5` (2026-12-01, dispatch `tsd-v005c-backfill-single-attempt`, Luna); offline-verified by Claude (clean-env make test 30 passed/4 skipped (promtool, psql), test_hub_ready_assets ran, lint ok, red on 5103ff4, 5/5 mutants killed, jobs.yaml one-line diff); live V5C-E3 after the v0.0.5 PR merge and hub-deploy
**Fixes:** P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-backfill-retries-amplify-upstream-requests.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-backfill-retries-amplify-upstream-requests.md)
(triage: carry → tw-stock-demo v0.0.5, operator 2026-12-01 "agree"; after 0.0.5b lands, same file).
Everything the worker needs is in this file.
**Intent approved:** operator, 2026-12-01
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

Per automated sync of a revision: 6 sync runs × 1 pod = at most **6 full backfills ≈ 330 requests** (counting runs whose
fetch succeeded; under upstream failure each URL costs 2 attempts, `stockdemo/fetch.py:7-17`), and only when the failure
persists through every retry. A one-off failure costs one backfill, then ArgoCD's next attempt. A manual sync starts a
new budget.

### Residual risk (accepted unless the operator chooses otherwise; open questions)

ArgoCD's sync retry still re-runs the hook up to 5 times per automated sync of a revision. TWSE down alone does **not**
trigger it: FinMind supplies the rows, `backfill()` returns 0 (`stockdemo/export.py:81`) and the Job succeeds after one run
of 55 FinMind requests. Six runs need the Job to fail:

- **(a) Load-side failure** (Postgres restart mid-load, schema or role error, wrong password): 6 × 55 = 330 requests, of
  which 66 go to FinMind (330 if TWSE is also down).
- **(b) Both upstreams failing:** 2 attempts per URL, so up to 88 TWSE + 110 FinMind attempts per run and about 660 FinMind
  attempts per revision against a service that is already failing; each run is bounded by the 1800 s deadline when requests
  time out. Open question 2 addresses (b) only.

Closing (a) without touching k3d-manager needs a preflight (see Considered alternatives); closing both needs a per-app
retry change in k3d-manager (open question 1).

**Daily CronJob** (`deploy/jobs.yaml:1-50`): its `jobTemplate` has no `backoffLimit` (`:11-12`), so by Proof 1 it allows 6
retries — up to 7 pods per scheduled run, each re-running `export daily`, which exits 2 whenever `STOCK_DAY_ALL` is
unreachable or empty (`stockdemo/export.py:57`; holidays and TWSE maintenance, `docs/operations.md:66`). About 7 × 4 URLs ×
2 attempts = 56 requests per failing day; not ArgoCD-multiplied. Out of scope for this spec; open question 3.

### Considered alternatives (not in scope)

- **Preflight initContainer** before `export` (same pinned postgres image, `pg_isready -h stock-demo-pg` plus
  `psql -c 'select 1'`): a Postgres-unreachable or bad-credential failure would then cost zero upstream requests on all 6
  ArgoCD runs. Small benefit given Proof 3 (Postgres readiness is gated), needs the securityContext and limits that
  `tests/test_assets.py:79-82` enforce, and is a second container. Declined unless the operator wants it.
- **Wait loop in the load container:** little benefit for the same reason. Declined.

## Change 1 — the backfill Job never retries a pod (`deploy/jobs.yaml:61`)

`backoffLimit: 1` → `backoffLimit: 0`. Nothing else in the file changes: `activeDeadlineSeconds: 1800`, the hook and
delete-policy annotations, the sync wave, both containers, the CronJob.

## Change 2 — tests (`tests/test_assets.py`)

- The **existing** assertion `assert job["spec"]["backoffLimit"] == 1` (`tests/test_assets.py:129`) becomes
  `assert type(job["spec"].get("backoffLimit")) is int and job["spec"]["backoffLimit"] == 0`. The type check matters:
  YAML `false` and `0.0` both compare `== 0` in Python, and an absent key (default 6, Proof 1) gives `None`. Keep every
  other assertion in that test unchanged.
- No new test file. No network.

## Change 3 — docs

- **`docs/architecture.md`** "Failure behaviour" table (`:50-56`): add a row "The backfill Job fails (load error, or no
  rows fetched) | the Job makes one attempt (`backoffLimit: 0`), so the fetch is not repeated inside the Job; the Sync hook
  fails the sync. On the hub, ArgoCD's automated sync retries up to 5 times per revision (k3d-manager ApplicationSet);
  with `kubectl apply -k` there is no retry". Leave `:42` as is.
- **`docs/data-sources.md:37`:** append " A failed backfill is not retried inside the Job; on the hub, at most 6 runs per
  automated sync of a revision (ArgoCD's retry; a manual sync starts another)."
- **`docs/operations.md`** troubleshooting table (`:66` area): add a row — "Backfill Job failed (sync failed) | The Job
  makes one attempt (`backoffLimit: 0`). Check the `export` and `load` container logs. On the hub, ArgoCD retries the
  sync up to 5 times, then stops for that revision. Fix the cause, then sync again; the daily run fills only the newest
  day, so history still needs a successful backfill."
- **`CHANGELOG.md`** v0.0.5 line: append "; the backfill Job no longer retries a failed pod, so a failure does not
  re-fetch the whole history inside the Job (0.0.5c)". Leave the older "one retry" entry (history).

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
| `docs/architecture.md` | Failure behaviour table row (Change 3) |
| `docs/data-sources.md` | `:37` (Change 3) |
| `docs/operations.md` | troubleshooting row (Change 3) |
| `CHANGELOG.md` | v0.0.5 line (Change 3) |

## Contract readers

The backfill Job's retry behaviour (`spec.backoffLimit`). Grep of tw-stock-demo at `5103ff4` for `backoffLimit`,
`stock-demo-backfill`, and k3d-manager `scripts/`, `bin/` for `stock-demo-backfill`, 2026-12-01:

- **writer:** `deploy/jobs.yaml:61` — edited.
- **reader:** Kubernetes Job controller (Proof 1).
- **tests:** `tests/test_assets.py:129` — edited; `tests/test_export.py:54` reads the backfill Job's export command (the
  11-month argument), unchanged; `tests/test_sql.py:96-97` reads the CronJob document, not the backfill Job, unchanged.
- **docs:** `docs/architecture.md` (Failure behaviour table), `docs/data-sources.md:37`, `docs/operations.md` — updated;
  `docs/architecture.md:42` and `docs/operations.md:57` (re-running the Job by hand) still true.
- **k3d-manager:** the ApplicationSet syncs the manifest; no reader of `backoffLimit` or `stock-demo-backfill` in
  `scripts/`, `bin/` or the `Makefile` (grep: none; confirmed by the Fable review). Pin bump after merge
  is Claude's, as for the rest of v0.0.5.

## Acceptance

```yaml
must:
  - id: V5C-M1
    text: the stock-demo-backfill Job declares backoffLimit 0 (key present); activeDeadlineSeconds 1800, the Sync hook and BeforeHookCreation annotations, the sync wave and both containers are unchanged; the daily CronJob is unchanged
  - id: V5C-M2
    text: docs/architecture.md, docs/data-sources.md, docs/operations.md and CHANGELOG.md say the backfill makes one attempt per sync and, on the hub, ArgoCD's automated sync retries at most 5 times per revision
must_not:
  - id: V5C-N1
    text: a backfill Job with backoffLimit 1 (the 5103ff4 manifest) passes the tests (red on 5103ff4)
  - id: V5C-N2
    text: a backfill Job with no backoffLimit key (Kubernetes default 6), or a non-int 0 (false, 0.0, "0"), passes the tests (mutant guard; the key is present on pre-fix code)
evidence:
  - id: V5C-E1
    proves: [V5C-M1, V5C-N1, V5C-N2]
    kind: offline
    command: >-
      make test and make lint (Claude on m4, PYTHONDONTWRITEBYTECODE=1), with test_hub_ready_assets shown as run, not
      skipped (it skips without kustomize/kubectl or PyYAML, tests/test_assets.py:101-105). The changed assertion is
      run against the 5103ff4 manifest and its failure pasted (red on pre-fix). Mutants, each making it fail:
      backoffLimit 0 → 1; backoffLimit removed; 0 → "0"; 0 → false; 0 → 0.0. git diff 5103ff4 -- deploy/jobs.yaml
      shows exactly one changed line (:61), so the containers, annotations and CronJob are unchanged
    intent: >-
      The tests now fail if the backfill job is allowed to retry itself, including by
      leaving the setting out (Kubernetes would then retry up to 6 times), and the change touches nothing else in
      the job.
  - id: V5C-E2
    proves: [V5C-M2]
    kind: offline
    command: Claude reads the docs and CHANGELOG diff against Change 3
    intent: >-
      The docs tell an operator that a failed backfill is not retried inside the Job and
      what to do when it fails.
  - id: V5C-E3
    proves: [V5C-M1]
    kind: live
    command: >-
      With the rest of v0.0.5 after the PR merge, pin bump and operator make hub-deploy: Claude, read-only through the
      operator's hub pane, kubectl -n stock-demo get job stock-demo-backfill -o jsonpath='{.spec.backoffLimit}' prints 0
    intent: >-
      On the hub, the backfill job that ArgoCD runs has retries turned off.
interface:
  - deploy/jobs.yaml Job stock-demo-backfill spec.backoffLimit 0 (int)
```

No cluster test of the Job behaviour: m4 has no local Kubernetes context (only `ubuntu-hostinger` and `ubuntu-k3s`,
2026-12-01), and creating test Jobs on either would change an outward-facing cluster. Proof 1 (controller source at the
hub's version) covers the behaviour.

## Pre-fix red record (Claude, m4-air, 2026-12-01)

At `5103ff4`, `deploy/jobs.yaml:61` is `backoffLimit: 1`, so the changed assertion fails on it. Claude runs it against
that manifest at verify time and pastes the failure into the evidence file (V5C-E1).

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason; say whether `test_hub_ready_assets` ran), `make lint`
clean. No network. Do not commit; list the changed files in your last message.

## Operator decisions (2026-12-01, "Go with your recommendations")

1. Keep the ApplicationSet `retry: {limit: 5}`.
2. Keep `backfill` exiting 2 when no rows were fetched.
3. CronJob retries captured as P3 [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-daily-cronjob-default-retries.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-daily-cronjob-default-retries.md); not in this spec.

## Open questions for the operator (answered above)

1. **ArgoCD retry for this app.** Keep `retry: {limit: 5}` on the tw-stock-demo ApplicationSet (recommended: it also
   covers manifest-apply hiccups, and the storm is bounded per revision), or lower it in a separate k3d-manager change?
   Removing `retry` does not disable it: automated sync defaults to limit 5 (Argo CD v3.5.5
   `controller/appcontroller.go:2475-2479`), so lowering needs an explicit `limit`. The app is multi-source, so a
   hub-promote of `deploy/hub` while it is failing grants a fresh 6-run budget (not verified whether the app stays
   OutOfSync after a hook failure).
2. **Total upstream outage (case b).** Keep `backfill` exiting 2 when no rows were fetched (recommended: the failure stays
   visible and ArgoCD stops after 6 runs), or exit 0 with a warning so an outage never fails the sync (hides the failure;
   the daily job would refill only the newest day)?
3. **Daily CronJob retries.** Its Job allows 6 retries by default (up to 7 pods, about 56 requests on a failing day).
   Recommended: capture it as its own P3 bug for a later patch (keep this spec one line). Alternative: add
   `backoffLimit: 0` to the CronJob `jobTemplate` in this same change (same file, one more line and test).

## Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

1. Blocker, E2 would hit Hostinger (no local context): **dropped the cluster check**; Proof 1 covers the behaviour.
2. E2 stub Job could not fail as expected: moot (E2 dropped).
3. Residual risk misdescribed: **rewritten** as cases (a) and (b); open question 2 limited to (b).
4. CronJob understated: **stated the numbers**, added open question 3.
5. Bug doc's leading trigger contradicted by Proof 3: **fixed in the bug doc**, plus its line cites.
6. Contract readers: **added** `tests/test_export.py:54`, corrected `tests/test_sql.py:96-97`.
7. M1 unchanged clauses unproven, possible skip: **E1 now requires** the one-line `git diff` and that
   `test_hub_ready_assets` ran.
8. Assertion type hole and wording: **`type(...) is int`**, `false`/`0.0` mutants added, N2 labelled a mutant guard,
   red-on-pre-fix to be pasted at verify time.
9. Docs wording: **attributed** the 5 retries to the hub's ApplicationSet; "per automated sync"; history still needs a
   backfill; row moved to the architecture Failure behaviour table.
10. Open question 1: **added** the default-limit and multi-source facts.
11. Preflight initContainer: **listed** under Considered alternatives, declined.
