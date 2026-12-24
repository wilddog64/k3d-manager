# tw-stock-demo backfill: a failure anywhere in the Job re-fetches the whole history from TWSE/FinMind, multiplied by the Job and ArgoCD retry layers

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.5 (`de51e5c`) on the hub via deploy/hub `52e7254a` (hub-promote/20261201T231530Z): live Job stock-demo-backfill has backoffLimit 0 and completed on its single attempt (Claude, read-only, 2026-12-01; evidence ~/.local/share/k3d-manager/evidence/v0.0.5/tsd-v005-live.txt); was: LANDED — tw-stock-demo `585ca91` on `v0.0.5` (2026-12-01, via tsd-v005c); in-Job retry removed; ArgoCD sync retry kept (operator decision); live check after hub-deploy
**Priority:** P3 (proposed; no harm observed — a politeness and IP-block risk against public exchange APIs, only when the backfill fails)
**Classified:** P3 by Fable (blind, doc only), 2026-12-01 — no incident or harm observed: a latent retry-amplification (politeness/IP-block) risk against public APIs in a demo, reached only when the backfill Job fails
**Introduced by:** tw-stock-demo `1ab8f65` (M1: Sync-hook backfill Job with `backoffLimit: 1`, re-fetch in an initContainer) together with k3d-manager's tw-stock-demo ApplicationSet `retry: {limit: 5}`; widened by v0.0.5b (6 → 11 months, 30 → 55 requests per run)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** carry → tw-stock-demo v0.0.5 — operator 2026-12-01 ("agree": follow-up after `tsd-v005b-deeper-backfill` lands, same file `deploy/jobs.yaml`)
**Branch:** tw-stock-demo `v0.0.5`
**Fix spec:** `docs/plans/tw-stock-demo-v0.0.5c-backfill-single-attempt.md` (tw-stock-demo repository, `docs/plans/tw-stock-demo-v0.0.5c-backfill-single-attempt.md`) (rev 2, intents pending)
**Prior art:** exact list of `docs/tw-stock-demo/bugs/` — none on retries or backfill; `make find-similar-docs` not run (vector store unavailable from this session)
**Found by:** Claude, 2026-12-01, while comparing the stack with Uber's "How Uber Protects Against Retry Storms" (2026-09-17) at the operator's request

## What happened

No incident. Reading the three retry layers at tw-stock-demo `9c3d5255` and k3d-manager `82ae256b` (m4-air, 2026-12-01):

| Layer | Where | Behaviour |
|---|---|---|
| Loader | `stockdemo/fetch.py:7-18` | `get_json(..., retries=1)`: 2 attempts per URL, 1 s apart, 20 s timeout each |
| Loader fallback | `stockdemo/export.py:66-80` | a failed TWSE month falls back to FinMind (2 more attempts); a failure is printed and skipped; `backfill()` exits 2 only when **no** rows at all were fetched (`:81`) |
| Job | `deploy/jobs.yaml:58-62` | Sync hook, `BeforeHookCreation`, `backoffLimit: 1`, `activeDeadlineSeconds: 1800`, `restartPolicy: Never`; the fetch runs in the `export` initContainer (`:84` at `5103ff4`) and the Postgres load in the `load` container (`:92`, `ON_ERROR_STOP=1`) |
| ArgoCD | k3d-manager `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:36-39` | `automated: {prune: true, selfHeal: true}`, `retry: {limit: 5, backoff: 30s ×2, max 5m}` |

**The realistic trigger is downstream, not upstream.** The fetch layer already absorbs a single upstream's failure (TWSE down → FinMind). But if the **load** step fails — a Postgres restart mid-load, a schema or role error, a wrong password ("not ready yet" is largely ruled out: Postgres is sync wave 0 with a `pg_isready` probe, `deploy/postgres.yaml:41-43`) — the pod fails after a *successful* fetch. The Job's `backoffLimit: 1` then starts a new pod, whose initContainer re-fetches the whole history; and if the Job fails, the Sync hook fails the sync, and (pending proof, below) ArgoCD's retry re-runs the hook up to 5 more times. Worst case **2 pods × 6 syncs = 12 full backfills ≈ 660 requests** (12 × 55 with v0.0.5b) to TWSE and FinMind for an error neither caused. That is Uber's retry-storm pattern: retries at every layer, triggered by an error the retried dependency does not own.

The upstream-outage case is smaller but also amplified: with both TWSE and FinMind failing, each month costs 4 attempts and the run exits 2, so the same Job × ArgoCD multiplication applies (bounded per run by the 1800 s deadline when requests time out rather than fail fast).

FinMind's unauthenticated limit is 300 requests/hour (cited in the v0.0.5b spec, `finmind.github.io/quickstart/`, fetched 2026-12-01): 12 backfills inside an hour would pass it, and TWSE publishes no limit but is known to throttle and block abusive IPs.

## External behaviour (proven from source, 2026-12-01)

Hub Argo CD: Helm chart `argo-cd` 10.10.5 (`scripts/etc/argocd/vars.sh:9`, used at `scripts/plugins/argocd.sh:465-466,525-526`) = app **v3.5.5** (argo-helm `charts/argo-cd/Chart.yaml` at tag `argo-cd-10.10.5`). Read-only source citation via `gh api` at tag `v3.5.5`, m4-air:
- **Retry re-runs the whole sync, hooks included:** `controller/appcontroller.go:1703-1715` (on `OperationFailed`/`OperationError` with `RetryCount < Retry.Limit`, phase back to Running, `RetryCount++`) and `:1633-1663` ("Get rid of sync results … This will start the retry attempt": `SyncResult = nil`) — a fresh run, not a resume. With `limit: 5`: 1 + 5 = 6 runs, backoff 30 s, 60 s, 120 s, 240 s, 300 s (cap). `retry.refresh` is unset, so retries stay on the same revision.
- **Bounded per revision:** after the retries are exhausted, automated sync skips the same revision (`appcontroller.go:2487-2491`, "Skipping auto-sync: failed previous sync attempt … will not retry"; `docs/user-guide/auto_sync.md:138-144`), and `selfHeal` applies only after a successful sync (`:2509-2511`). So the storm is at most **6 Job runs × 2 pods = 12 full backfills per revision**, over about 13 minutes of backoff plus run time; a new pin bump or a manual sync starts another.
- Not proven from source: the gitops-engine code that marks the sync Failed when a Sync-hook Job fails (documented behaviour), the `BeforeHookCreation` ordering, and the `NextRetryAt` arithmetic. No live run.

## Fix options (for triage)

Give upstream errors a single owner, the loader (Uber's "error ownership"):
- Split fetch from load so a load failure never re-fetches: e.g. `backoffLimit: 0` on the backfill hook Job, and let the daily CronJob (or the next sync) fill any gap.
- Optionally make an upstream-unavailable backfill exit 0 with a warning (the daily job reloads), so upstream outages never reach the Job and ArgoCD layers.
- Keep ArgoCD's app-level `retry` for manifests; it should not multiply a Job that talks to third-party APIs.

`deploy/jobs.yaml` belongs to the open dispatch `tsd-v005b-deeper-backfill`, so a fix is a follow-up after it lands (one dispatch per file).
