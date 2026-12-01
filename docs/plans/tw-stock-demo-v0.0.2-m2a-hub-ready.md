# tw-stock-demo v0.0.2 M2a — make the app hub-ready (read-only Grafana role, dashboard ConfigMap, sync order)

**Status:** LANDED — tw-stock-demo@9fe07abe (auto: land 2026-11-30; verify pending); rev 3 (Fable review and re-review findings applied 2026-11-30); intents approved 2026-11-30
**Tracked:** tw-stock-demo (OOB repo), not a k3d-manager release.
**Parent:** M2 (hub deploy); sibling [`tw-stock-demo-v0.0.2-m2b-hub-wiring.md`](tw-stock-demo-v0.0.2-m2b-hub-wiring.md) (k3d-manager side)
**Approval:** operator 2026-11-30 — "let's first focus on stock demo"; repo made public for ArgoCD ("Make it public (Recommended)")
**Repo / branch:** `wilddog64/tw-stock-demo` (public), task branch from `v0.0.2` (head `7ce22a6`, equal to `main` content)
**Risk:** low (no cluster change; M2b and the operator's promote apply it)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (M2a E1–E2, M2b E1–E3 as shown; re-ask if a review changes the wording)

## Goal

Three changes so the hub can run the app as an ArgoCD application without manual steps:

1. **Grafana reads with a read-only database role**, not the owner account (least privilege).
2. **The dashboard ships as a ConfigMap** the hub Grafana sidecar loads (label `grafana_dashboard: "1"`; the sidecar
   watches all namespaces, verified live on the hub 2026-11-30: `NAMESPACE=ALL`, `LABEL=grafana_dashboard`, `LABEL_VALUE=1`).
3. **ArgoCD creates things in order:** the password Secret first, then Postgres, then the Jobs and the poller.

## Change

### 1. `sql/roles.sql` (new) and the loader

```sql
\getenv ro_password GRAFANA_RO_PASSWORD
BEGIN;
SET LOCAL log_min_error_statement = 'panic';
SELECT format('CREATE ROLE grafana_ro LOGIN PASSWORD %L', :'ro_password')
  WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'grafana_ro') \gexec
ALTER ROLE grafana_ro PASSWORD :'ro_password';
COMMIT;
ALTER ROLE grafana_ro CONNECTION LIMIT 5;
ALTER ROLE grafana_ro SET statement_timeout = '30s';
ALTER ROLE grafana_ro SET default_transaction_read_only = on;
SELECT format('REVOKE TEMPORARY ON DATABASE %I FROM PUBLIC', current_database()) \gexec
SELECT format('GRANT CONNECT ON DATABASE %I TO grafana_ro', current_database()) \gexec
GRANT USAGE ON SCHEMA public TO grafana_ro;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO grafana_ro;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO grafana_ro;
```

- `\getenv` (psql 15+; the pinned image is psql 17) reads the password from the environment, so it never appears in a
  command line. `\gexec` on zero rows runs nothing (idempotent create).
- `SET LOCAL log_min_error_statement = 'panic'` keeps a failing password statement's text out of the Postgres log
  (the loader `stockdemo` is the image's `POSTGRES_USER`, a superuser, so it may set it).
- The database name comes from `current_database()`, so the same file works in the test database and in `stockdemo`.
- The `ALTER DEFAULT PRIVILEGES` grant covers tables created later by `stockdemo`, the role that runs `schema.sql`.
- `default_transaction_read_only` is defence in depth only (`grafana_ro` may `SET` it off); the privilege grants are
  the boundary, and the tests check the grants with the default switched off.

In both load containers (`deploy/jobs.yaml`, CronJob and backfill Job) the command becomes, in this order
(**schema → roles → load**, so a failed TWSE load still leaves Grafana a login):

```sh
cd /work && psql -h stock-demo-pg -U stockdemo -d stockdemo -v ON_ERROR_STOP=1 -f /app/schema.sql \
  && if [ -n "$GRAFANA_RO_PASSWORD" ]; then psql -h stock-demo-pg -U stockdemo -d stockdemo -v ON_ERROR_STOP=1 -f /app/roles.sql; fi \
  && psql -h stock-demo-pg -U stockdemo -d stockdemo -v ON_ERROR_STOP=1 -f /app/load.sql
```

with env `GRAFANA_RO_PASSWORD` from Secret `stock-demo-pg` key `grafana_password`, `optional: true` (a cluster without
the key still loads data; Grafana then has no reader). `GRAFANA_RO_PASSWORD` appears in each command exactly once, inside
the `[ -n "$GRAFANA_RO_PASSWORD" ]` test; never pass it with `-v`, `-c` or `PASSWORD=`. Add `roles.sql` to the root
`configMapGenerator` and to the CronJob and Job volume `items` (`path: roles.sql`).

### 2. Dashboard ConfigMap

In the root `kustomization.yaml`, a second `configMapGenerator` entry:

```yaml
  - name: tw-stock-demo-dashboard
    files:
      - tw-stock-demo.json=dashboards/tw-stock-demo.json
    options:
      disableNameSuffixHash: true
      labels:
        grafana_dashboard: "1"
```

(Rendered and checked with kustomize v5.8.1 on a scratch copy at `7ce22a6`, 2026-11-30: label present, no hash,
namespace `stock-demo`.)

### 3. Sync order and the backfill Job

- Annotation `argocd.argoproj.io/sync-wave` on: StatefulSet and Service `stock-demo-pg` → `"0"`; CronJob, Job,
  Deployment, Service and ServiceMonitor `stock-demo-live` → `"1"`. M2b's ExternalSecret for the password uses `"-1"`;
  it reaches the same ArgoCD Application as a second source, so the waves order across both (waves only order within
  one Application). The annotations are inert outside ArgoCD.
- The backfill **Job** also gets `argocd.argoproj.io/hook: Sync` and `argocd.argoproj.io/hook-delete-policy:
  BeforeHookCreation`. Reason: its volume names the hash-suffixed app ConfigMap, a Job's `spec.template` is immutable,
  so without the hook the first version bump that changes Python or SQL fails to sync. As a hook it is re-created on
  each sync (the load is an idempotent upsert), and a failed run is cleared by the next sync instead of leaving a
  Degraded Job behind. `kubectl apply -k .` outside ArgoCD ignores these annotations.

- `deploy/postgres.yaml`: add a readinessProbe on the Postgres container,
  `exec: {command: [pg_isready, -U, stockdemo, -d, stockdemo]}`, `periodSeconds: 5`, so wave 0 is healthy only once
  Postgres accepts connections (otherwise the first hook pod can race initdb).

### 4. `Makefile` target `test-sql`

```make
test-sql:
	docker run --rm -v "$(CURDIR)":/src:ro postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73 \
	  sh -c 'apk add --no-cache python3 py3-pytest py3-yaml >/dev/null && cp -r /src /work && chown -R postgres /work && cd /work && su postgres -c "REQUIRE_PSQL=1 python3 -m pytest -q -rs tests/test_sql.py"'
```

Same pinned digest as `deploy/`. `initdb` refuses to run as root, hence `su postgres`; the tree is copied so the
container never writes to the checkout. `REQUIRE_PSQL=1` makes the SQL tests **fail** instead of skip when psql,
initdb or PyYAML is missing, so "must pass, not skip" is enforced. Add `test-sql` to `.PHONY`. The worker sandbox has no container runtime:
the worker adds the target, **Claude runs it** outside the sandbox.

### 5. Docs

`docs/operations.md` "Deploy on a cluster": the Secret has keys `password` and optional `grafana_password`; the
dashboard ConfigMap is created by `kubectl apply -k .` (no manual import when the cluster's Grafana sidecar watches all
namespaces); `make test-sql`. `docs/architecture.md`: add `roles.sql`, the dashboard ConfigMap, the sync waves and the
backfill Sync hook. `docs/data-model.md`: role `grafana_ro` (SELECT only, read-only default, 30 s statement timeout,
5 connections). `CHANGELOG.md` v0.0.2 entry.

## Tests

| ID | Test |
|---|---|
| M2a-T1 | `test_assets`: rendered ConfigMap `tw-stock-demo-dashboard` exists in `stock-demo`, label `grafana_dashboard: "1"`, no name hash, its `tw-stock-demo.json` equals the bytes of `dashboards/tw-stock-demo.json` |
| M2a-T2 | `test_assets`: both load containers have env `GRAFANA_RO_PASSWORD` from `stock-demo-pg`/`grafana_password` with `optional: true`; in each command the string `GRAFANA_RO_PASSWORD` occurs **exactly once**, inside `[ -n "$GRAFANA_RO_PASSWORD" ]`; the script string (the argument after `sh -c`) contains no `PASSWORD=`, no `-v ro_password` and no psql `-c`; the three `-f` files appear in the order `schema.sql`, `roles.sql`, `load.sql` |
| M2a-T3 | `test_assets`: sync waves as listed; the backfill Job carries `hook: Sync` and `hook-delete-policy: BeforeHookCreation`, the CronJob carries neither; the Postgres container has a `pg_isready` readinessProbe; the app ConfigMap includes `roles.sql` equal to `sql/roles.sql` |
| M2a-T4 | `test_sql.py` (when psql exists; `make test-sql` provides it): after schema + roles + load with `GRAFANA_RO_PASSWORD` set, and connecting **as `-U grafana_ro`**: SELECT from all four tables succeeds; with `PGOPTIONS='-c default_transaction_read_only=off'` (so the read-only default cannot mask a grant), INSERT into `daily_bar`, `CREATE TABLE` in `public` and `CREATE TEMP TABLE` each fail with an error containing `permission denied`; separately, a default `grafana_ro` session reports `SHOW transaction_read_only` = `on`; a table the owner creates **after** `roles.sql` is SELECT-able but not INSERT-able; `pg_authid.rolpassword` for `grafana_ro` starts with `SCRAM-SHA-256$`; `rolconnlimit` = 5 and `rolconfig` holds `statement_timeout=30s` and `default_transaction_read_only=on`; running roles twice succeeds. Positive control: the owner can INSERT |
| M2a-T5 | `test_sql.py`, on its **own** `initdb` cluster (roles are cluster-wide): the fixture creates superuser `stockdemo` and database `stockdemo`; the CronJob's load-container command is read from `deploy/jobs.yaml` with PyYAML (no kustomize in the container), with only `-h stock-demo-pg` → the test socket plus `-p <port>`, `/app/` → the repo `sql/` directory and `/work` → the CSV temp dir rewritten. With `GRAFANA_RO_PASSWORD` **unset** it exits 0, loads the rows, and no role `grafana_ro` exists. Positive control: the same command with the variable set creates the role |
| M2a-T6 | existing T1–T15 and F1–F6 still pass |

## What NOT to Do

- No password, token or Secret object in the repo; never put the password on a command line.
- Do not change table, metric or CSV names, or the Secret name `stock-demo-pg` / key `password`.
- No ClusterRole; do not touch the parsers, exporter or poller logic.
- Do not edit `tests/fixtures/`.
- Do not weaken T4/T5 to skip under `make test-sql`: with `REQUIRE_PSQL=1` a missing tool is a failure.

## Files

| File | Change |
|---|---|
| `sql/roles.sql` | new |
| `kustomization.yaml` | edit |
| `deploy/jobs.yaml` | edit |
| `deploy/postgres.yaml` | edit |
| `deploy/live.yaml` | edit |
| `Makefile` | edit |
| `tests/test_assets.py` | edit |
| `tests/test_sql.py` | edit |
| `docs/operations.md` | edit |
| `docs/architecture.md` | edit |
| `docs/data-model.md` | edit |
| `CHANGELOG.md` | edit |

## Contract readers

Creates, read by M2b: Secret `stock-demo-pg` key `grafana_password` (optional); role `grafana_ro` (the Grafana
datasource user); ConfigMap `tw-stock-demo-dashboard` (read by the hub Grafana dashboard sidecar, `NAMESPACE=ALL`).
Backfill Job becomes an ArgoCD Sync hook (read by M2b's "how to bump the tag" doc).
Unchanged: Service `stock-demo-pg:5432`, database `stockdemo`, metric names, ServiceMonitor label.

## Acceptance

`must_not` items are red on pre-fix code only because the files do not exist yet; the E2 mutants carry the proof.

```yaml
must:
  - id: M2a-M1
    text: a read-only role grafana_ro is created idempotently from a password read from the environment, never from argv
  - id: M2a-M2
    text: the dashboard renders as ConfigMap tw-stock-demo-dashboard with label grafana_dashboard "1" and the dashboard JSON byte for byte
  - id: M2a-M3
    text: sync waves order Postgres before Jobs and the poller, and the backfill Job is a Sync hook re-created on each sync
must_not:
  - id: M2a-N1
    text: grafana_ro able to write (insert, create a table, create a temp table)
  - id: M2a-N2
    text: the Grafana password on a container command line
  - id: M2a-N3
    text: the data load failing on a cluster whose Secret has no grafana_password
evidence:
  - id: M2a-E1
    proves: [M2a-M1, M2a-M2, M2a-M3, M2a-N1, M2a-N2, M2a-N3]
    kind: offline
    command: make test && make lint (worker and Claude), then make test-sql (Claude, outside the sandbox; T4 and T5 must pass, not skip)
    intent: >-
      Grafana gets its own read-only database login that cannot change any data, the dashboard is packaged so the hub's
      Grafana picks it up by itself, and the data load still works where no Grafana password is set.
  - id: M2a-E2
    proves: [M2a-N1, M2a-N2, M2a-N3]
    kind: offline
    command: Claude mutants (a) GRANT INSERT to grafana_ro, (b) pass the password with -v on the command line, (c) drop optional true, (d) remove the [ -n "$GRAFANA_RO_PASSWORD" ] guard, (e) drop the REVOKE TEMPORARY line, (f) put load.sql before roles.sql
    intent: >-
      I break each rule on purpose and confirm a test catches it.
interface:
  - kubectl kustomize .
  - make test-sql
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason; T4/T5 may skip in the sandbox only for "psql not
installed"), `make lint` clean. The worktree `.git` is read-only: do not commit; list the changed files in your last
message.
