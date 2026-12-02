# tw-stock-demo v0.0.10 — CI: lint, tests and Postgres SQL tests on every PR

**Status:** DRAFT — placeholder; spec, intent lines and Acceptance written when v0.0.10 starts
**Approval:** operator, 2026-12-02 — "Can we setup ci in next run?" (first item for v0.0.10)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.10` (not yet cut)
**Filed:** 2026-12-02

## Why

tw-stock-demo has no CI: PRs #9 and #10 had no checks, and Claude's local `make test-all` was the only test run. The
required check `review/argon` is stale (nothing posts it since Argon retired), so both PRs needed admin merges.

## Scope (to be specified)

- A GitHub Actions workflow on PRs and pushes to release branches: `make lint`, `make test`, `make test-sql` with
  Postgres as a pinned service container (`postgres:17-alpine`, as `make test-sql` uses); actions pinned to tags;
  `permissions: contents: read`.
- Branch protection on `main`: replace `review/argon` with the new CI job (operator-run settings change).
