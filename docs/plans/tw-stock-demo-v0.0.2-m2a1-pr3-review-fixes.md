# tw-stock-demo v0.0.2 M2a.1 — PR #3 review fixes (backfill bounds, probe over TCP, roles.sql volume test, docs)

**Status:** LANDED — tw-stock-demo@ccab875a (auto: land 2026-11-30; verify pending); intents approved 2026-11-30
**Tracked:** tw-stock-demo (OOB repo); enabling work, child of [`tw-stock-demo-v0.0.2-m2a-hub-ready.md`](tw-stock-demo-v0.0.2-m2a-hub-ready.md) (no slot)
**Approval:** operator 2026-11-30 — "so just use Fable alone" (Fable stands in for Argon on PR reviews)
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.2` (head `9fe07ab`, PR #3 open to `main`)
**Risk:** low (no cluster change)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (M2a1-E1, M2a1-E2 as shown)

## Why

Fable's blind review of PR #3 (2026-11-30), each finding checked in the code by Claude:

1. The backfill Job is now an ArgoCD Sync hook that runs on every sync, with no `backoffLimit` (default 6) and no
   time bound (`deploy/jobs.yaml:55-62`). During a TWSE outage, M2b's `retry: {limit: 5}` multiplies that into dozens
   of 6-month backfill attempts.
2. The readiness probe `pg_isready -U stockdemo -d stockdemo` (`deploy/postgres.yaml:42`) uses the unix socket. On
   first boot the image's init runs a temporary server on the socket only, then restarts, so the pod can be Ready
   while TCP 5432 is still closed.
3. `assert "roles.sql" in str(manifest["spec"])` (`tests/test_assets.py:83`) can never fail: the command string
   already contains `roles.sql`. Removing the `{key: roles.sql, path: roles.sql}` volume item (`deploy/jobs.yaml:29`,
   `:77`) passes every test, yet psql then fails with "No such file" on any cluster that has `grafana_password`.
4. `docs/operations.md:38` tells the reader to add the datasource with "database and user `stockdemo`" (the owner).
5. `docs/operations.md:49` says "on the hub, delete it and let ArgoCD re-sync"; a hook Job is not a tracked resource,
   so deleting it causes no drift and nothing re-creates it.
6. Nits: `docs/architecture.md:74` describes Secret `stock-demo-pg` with key `password` only; the `"psql -c"` check in
   `tests/test_assets.py` misses `psql -h … -c`; T5 in `tests/test_sql.py` imports `yaml` before its skip guard, so
   `make test` without PyYAML errors instead of skipping.

## Change

1. `deploy/jobs.yaml`, backfill Job `spec`: `backoffLimit: 1`, `activeDeadlineSeconds: 1800`. The CronJob's job
   template is unchanged.
2. `deploy/postgres.yaml`: probe command `[pg_isready, -h, 127.0.0.1, -U, stockdemo, -d, stockdemo]`.
3. `tests/test_assets.py`:
   - replace the `str(manifest["spec"])` check with an exact check that the `app` volume's `configMap.items` contains
     `{"key": "roles.sql", "path": "roles.sql"}` in both the CronJob and the Job;
   - the backfill Job has `backoffLimit == 1` and `activeDeadlineSeconds == 1800`;
   - the probe assert matches the new command;
   - replace `"psql -c" not in script` with `" -c " not in script` (the `sh -c` is argv, not part of the script).
4. `tests/test_sql.py`: in T5, move `import yaml` below the psql guard (`pytest.importorskip("yaml")` unless
   `REQUIRE_PSQL=1`, where a missing module is a failure).
5. Docs:
   - `docs/operations.md:38`: "database `stockdemo`, user `grafana_ro`, password from Secret key `grafana_password`".
   - `docs/operations.md:49`: "on the hub, trigger an ArgoCD sync (`argocd app sync` or the UI); the hook re-creates
     the Job".
   - `docs/architecture.md:74`: keys `password` and optional `grafana_password`.
   - `CHANGELOG.md` v0.0.2: one line for the backfill bounds and the TCP probe.

## What NOT to Do

- Do not change `sql/roles.sql`, the load command, the hook annotations or the sync waves.
- Do not edit `tests/fixtures/`. No password or Secret in the repo.

## Files

| File | Change |
|---|---|
| `deploy/jobs.yaml` | edit |
| `deploy/postgres.yaml` | edit |
| `tests/test_assets.py` | edit |
| `tests/test_sql.py` | edit |
| `docs/operations.md` | edit |
| `docs/architecture.md` | edit |
| `CHANGELOG.md` | edit |

## Contract readers

Backfill Job and Postgres probe are read only by ArgoCD and the kubelet; M2b pins the resulting commit (Claude bumps
M2b's `targetRevision` SHA after this lands).

## Acceptance

```yaml
must:
  - id: M2a1-M1
    text: the backfill Job is bounded (one retry, 30 minutes) and Postgres reports ready only when it accepts TCP connections
  - id: M2a1-M2
    text: the docs name grafana_ro as the Grafana user and give a hub backfill re-run that works
must_not:
  - id: M2a1-N1
    text: a load container missing the roles.sql volume item while the tests pass
  - id: M2a1-N2
    text: an unbounded backfill hook
evidence:
  - id: M2a1-E1
    proves: [M2a1-M1, M2a1-M2, M2a1-N1, M2a1-N2]
    kind: offline
    command: make test && make lint (worker and Claude), make test-sql (Claude, outside the sandbox)
    intent: >-
      The one-time history load gives up after one retry and 30 minutes instead of retrying for hours, Postgres is
      only marked ready when other pods can really connect, and the docs tell you to connect Grafana with the
      read-only login.
  - id: M2a1-E2
    proves: [M2a1-N1, M2a1-N2]
    kind: offline
    command: Claude mutants (a) remove the roles.sql volume item from the CronJob, (b) the same from the Job, (c) drop backoffLimit, (d) drop activeDeadlineSeconds; each must fail make test
    intent: >-
      I break each rule on purpose and confirm a test catches it.
interface:
  - kubectl kustomize .
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. The worktree `.git` is read-only:
do not commit; list the changed files in your last message.
