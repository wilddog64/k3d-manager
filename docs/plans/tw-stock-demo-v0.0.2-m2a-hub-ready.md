# tw-stock-demo v0.0.2 M2a — make the app hub-ready (read-only Grafana role, dashboard ConfigMap, sync order)

**Status:** READY — intents approved 2026-11-30; Argon/Neon spec review findings to apply before dispatch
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
SELECT format('CREATE ROLE grafana_ro LOGIN PASSWORD %L', :'ro_password')
  WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'grafana_ro') \gexec
ALTER ROLE grafana_ro PASSWORD :'ro_password';
GRANT CONNECT ON DATABASE stockdemo TO grafana_ro;
GRANT USAGE ON SCHEMA public TO grafana_ro;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO grafana_ro;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO grafana_ro;
```

`\getenv` (psql 15+; the pinned image is psql 17) reads the password from the environment, so it never appears in a
command line. In both load containers (`deploy/jobs.yaml`, CronJob and backfill Job) the command becomes:

```sh
cd /work && psql -h stock-demo-pg -U stockdemo -d stockdemo -v ON_ERROR_STOP=1 -f /app/schema.sql -f /app/load.sql \
  && if [ -n "$GRAFANA_RO_PASSWORD" ]; then psql -h stock-demo-pg -U stockdemo -d stockdemo -v ON_ERROR_STOP=1 -f /app/roles.sql; fi
```

with env `GRAFANA_RO_PASSWORD` from Secret `stock-demo-pg` key `grafana_password`, `optional: true` (a cluster without
the key still loads data; Grafana then has no reader). Add `roles.sql` to the root `configMapGenerator` and to the
CronJob and Job volume `items` (`path: roles.sql`).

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

### 3. Sync order

Annotation `argocd.argoproj.io/sync-wave` on: StatefulSet and Service `stock-demo-pg` → `"0"`; CronJob, Job, Deployment,
Service and ServiceMonitor `stock-demo-live` → `"1"`. M2b's ExternalSecret for the password uses `"-1"`; it reaches the
same ArgoCD Application as a second source, so the waves order across both (waves only order within one Application).
The annotations are inert outside ArgoCD.

### 4. Docs

`docs/operations.md` "Deploy on a cluster": the Secret has keys `password` and optional `grafana_password`; the
dashboard ConfigMap is created by `kubectl apply -k .` (no manual import when the cluster's Grafana sidecar watches all
namespaces). `docs/architecture.md`: add `roles.sql`, the dashboard ConfigMap and the sync waves. `docs/data-model.md`:
role `grafana_ro` (SELECT only). `CHANGELOG.md` v0.0.2 entry.

## Tests

| ID | Test |
|---|---|
| M2a-T1 | `test_assets`: rendered ConfigMap `tw-stock-demo-dashboard` exists in `stock-demo`, label `grafana_dashboard: "1"`, no name hash, its `tw-stock-demo.json` equals the bytes of `dashboards/tw-stock-demo.json` |
| M2a-T2 | `test_assets`: both load containers have env `GRAFANA_RO_PASSWORD` from `stock-demo-pg`/`grafana_password` with `optional: true`; no container command contains the substring `PASSWORD=` or `-v ro_password` (password never in argv) |
| M2a-T3 | `test_assets`: sync waves as listed; the app ConfigMap now includes `roles.sql` equal to `sql/roles.sql` |
| M2a-T4 | `test_sql.py` (when psql exists): after schema + load + roles with `GRAFANA_RO_PASSWORD` set, `grafana_ro` can `SELECT` from all four tables and **cannot** `INSERT` into `daily_bar` (permission denied); running roles twice succeeds; positive control: the owner can insert |
| M2a-T5 | existing T1–T15 and F1–F6 still pass |

## What NOT to Do

- No password, token or Secret object in the repo; never put the password on a command line.
- Do not change table, metric or CSV names, or the Secret name `stock-demo-pg` / key `password`.
- No ClusterRole; do not touch the parsers, exporter or poller logic.
- Do not edit `tests/fixtures/`.

## Files

| File | Change |
|---|---|
| `sql/roles.sql` | new |
| `kustomization.yaml` | edit |
| `deploy/jobs.yaml` | edit |
| `deploy/postgres.yaml` | edit |
| `deploy/live.yaml` | edit |
| `tests/test_assets.py` | edit |
| `tests/test_sql.py` | edit |
| `docs/operations.md` | edit |
| `docs/architecture.md` | edit |
| `docs/data-model.md` | edit |
| `CHANGELOG.md` | edit |

## Contract readers

Creates, read by M2b: Secret `stock-demo-pg` key `grafana_password` (optional); role `grafana_ro` (the Grafana
datasource user); ConfigMap `tw-stock-demo-dashboard` (read by the hub Grafana dashboard sidecar, `NAMESPACE=ALL`).
Unchanged: Service `stock-demo-pg:5432`, database `stockdemo`, metric names, ServiceMonitor label.

## Acceptance

```yaml
must:
  - id: M2a-M1
    text: a read-only role grafana_ro is created idempotently from a password read from the environment, never from argv
  - id: M2a-M2
    text: the dashboard renders as ConfigMap tw-stock-demo-dashboard with label grafana_dashboard "1" and the dashboard JSON byte for byte
  - id: M2a-M3
    text: sync waves order Postgres before Jobs and the poller
must_not:
  - id: M2a-N1
    text: grafana_ro able to write
  - id: M2a-N2
    text: the Grafana password on a container command line
  - id: M2a-N3
    text: the data load failing on a cluster whose Secret has no grafana_password
evidence:
  - id: M2a-E1
    proves: [M2a-M1, M2a-M2, M2a-M3, M2a-N1, M2a-N2, M2a-N3]
    kind: offline
    command: make test && make lint, plus tests/test_sql.py run in the pinned postgres:17-alpine image
    intent: >-
      Grafana gets its own read-only database login that cannot change any data, the dashboard is packaged so the hub's
      Grafana picks it up by itself, and the data load still works where no Grafana password is set.
  - id: M2a-E2
    proves: [M2a-N1, M2a-N2, M2a-N3]
    kind: offline
    command: Claude mutants (a) GRANT INSERT to grafana_ro, (b) pass the password with -v on the command line, (c) drop optional true
    intent: >-
      I break each rule on purpose and confirm a test catches it.
interface:
  - kubectl kustomize .
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. The worktree `.git` is read-only:
do not commit; list the changed files in your last message.
