# tw-stock-demo daily CronJob uses the Kubernetes default of 6 retries, so a failing day re-runs the fetch up to 7 times

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.6 (merge 1e06eaa8, landed bc2ba712), hub promote hub-promote/20261202T005013Z: CronJob backoffLimit 0 on the hub (Claude, read-only, 2026-12-01)
**Priority:** P3 (proposed; Argon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** patch → tw-stock-demo v0.0.6, dispatch A (deploy/jobs.yaml) — operator, 2026-12-01 ("As proposed")
**Branch:** tw-stock-demo `v0.0.6`
**Prior art:** docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-backfill-retries-amplify-upstream-requests.md (exact-dir scan; find-similar-docs returned nothing) — read, same mechanism on a different Job; captured separately per operator decision (0.0.5c open question 3, 2026-12-01 "Go with your recommendations")

## What happened

Found by the Fable review of the 0.0.5c spec (`docs/plans/tw-stock-demo-v0.0.5c-backfill-single-attempt.md`, finding 4),
tw-stock-demo `5103ff4`, 2026-12-01:

- The daily CronJob's `jobTemplate` (`deploy/jobs.yaml:11-12`) has no `backoffLimit`. Kubernetes v1.32.0 (the hub's
  version) defaults it to 6 (`pkg/apis/batch/v1/defaults.go:44-48`), so a failing run can start up to 7 pods.
- Each pod re-runs the `export daily` initContainer, which exits 2 whenever `STOCK_DAY_ALL` is unreachable or empty
  (`stockdemo/export.py:57`; holidays and TWSE maintenance, `docs/operations.md:66`).
- About 7 × 4 URLs × 2 attempts = 56 upstream requests on a failing day. Not ArgoCD-multiplied (not a hook).

## Fix options (for triage)

- Set `backoffLimit: 0` (or 1) on the CronJob `jobTemplate`, with a `test_assets.py` assertion checking the int type, as
  0.0.5c does for the backfill Job.
