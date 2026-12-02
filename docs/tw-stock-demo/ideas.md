# tw-stock-demo ideas

tw-stock-demo is an out-of-band (OOB) project, tracked separately from k3d-manager (operator, 2026-11-30: "I would treat
this as an out of band project. it's a quick demo"): its ideas live here and its bugs in `docs/tw-stock-demo/bugs/`,
never in `docs/ideas.md` or `docs/bugs/`, and its work never enters a k3d-manager release or grooming queue. Repo:
`wilddog64/tw-stock-demo` (private). Runs on the hub in namespace `stock-demo`; dashboard in the hub Grafana.

| Date | Idea | Source | Status |
|---|---|---|---|
| 2026-11-30 | `export daily` fetches the full TPEx payload (~5 MB) once per OTC ticker; fetch once and parse all OTC codes (Argon round-2 nit on PR #1; harmless with one OTC ticker) | Argon review | new |
| 2026-12-02 | **CI for tw-stock-demo (first item for v0.0.10)**: a GitHub Actions workflow on PRs and pushes to release branches running `make lint`, `make test` and `make test-sql` (Postgres as a pinned service container, `postgres:17-alpine` as in `make test-sql`), actions pinned to tags, `permissions: contents: read`. Replace the stale required check `review/argon` (nothing posts it since Argon retired; PRs #9 and #10 needed admin merges) with the new CI job in branch protection, an operator-run settings change. Today the only test run is Claude's local `make test-all`. | operator, 2026-12-02 ("Can we setup ci in next run?") | next: v0.0.10 |
