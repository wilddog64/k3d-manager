# Blind diff review brief — tw-stock-demo PR #1 (v0.0.1 M1)

**Status:** review brief, 2026-11-30
**Repo / branch:** `tw-stock-demo`, `v0.0.1` vs `main`, read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "Don't skip review" (standing for PRs; every OOB PR gets a blind Argon review)
**Reviewer role:** blind, read-only; change no files

## What to review

`git diff main...HEAD` in this worktree. A demo app: stdlib-only Python exporter for Taiwan stock data (TWSE, TPEx,
T86, FinMind) writing CSVs; a live poller of the TWSE MIS quote endpoint serving Prometheus `/metrics`; Postgres schema
and an idempotent `\copy` + upsert load; Kubernetes manifests (root `kustomization.yaml`, `deploy/*.yaml`); a Grafana
dashboard. Tests are offline against captured fixtures in `tests/fixtures/`.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py`, `stockdemo/export.py`, `stockdemo/live.py`, `stockdemo/fetch.py`, `stockdemo/config.py` | read only |
| `sql/schema.sql`, `sql/load.sql`, `kustomization.yaml`, `deploy/jobs.yaml`, `deploy/live.yaml`, `deploy/postgres.yaml` | read only |
| `dashboards/tw-stock-demo.json`, `tests/` | read only |

## Questions

1. Parsing: ROC dates, comma numbers, `--`/`-`/`X` values, Decimal (never float). Can a no-trade day be stored as a
   bar, or `pz` be used when `z` is `-`? Any off-by-one in column indexes against the fixtures?
2. Live poller: is MIS ever called outside Mon–Fri 09:00–13:35 Asia/Taipei or faster than every 5 s? Does backoff
   double to a 120 s cap and reset on success? Is `/metrics` valid Prometheus text (no NaN, escaped labels)?
3. Export: does a failing secondary source degrade to a header-only CSV, and a failing `STOCK_DAY_ALL` exit 2? Does
   backfill sleep at least 3 s between TWSE calls?
4. SQL: is the load idempotent? Can a CSV with an empty numeric field fail the `\copy`? Any injection through
   `$code` in the dashboard SQL (Grafana variable from `SELECT code FROM ticker`)?
5. Manifests: digest-pinned images, non-root with limits, no Secret, no ClusterRole, no token mount; will Postgres
   (uid 70, `fsGroup: 70`) start on a fresh PVC; will `python -m stockdemo.export` find the package from the
   ConfigMap mount with `PYTHONPATH=/app`; will `psql` find `/app/schema.sql`?
6. Tests: which rule above has no test that would fail if it were broken? Can any test reach the network?

## Round 2 (2026-11-30)

Re-review after `0410fa5`, which addresses round-1 findings 1–7 (spec
`docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-pr1-argon-review-fixes.md`). Check each earlier finding is fixed and
look for anything the fixes broke. The Grafana Prometheus queries keep `"$code"` on purpose (codes are now alphanumeric).

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should / nit), file:line,
problem, and a concrete fix. No praise.
