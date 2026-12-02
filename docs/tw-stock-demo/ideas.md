# tw-stock-demo ideas

tw-stock-demo is an out-of-band (OOB) project, tracked separately from k3d-manager (operator, 2026-11-30: "I would treat
this as an out of band project. it's a quick demo"): its ideas live here and its bugs in `docs/tw-stock-demo/bugs/`,
never in `docs/ideas.md` or `docs/bugs/`, and its work never enters a k3d-manager release or grooming queue. Repo:
`wilddog64/tw-stock-demo` (private). Runs on the hub in namespace `stock-demo`; dashboard in the hub Grafana.

| Date | Idea | Source | Status |
|---|---|---|---|
| 2026-11-30 | `export daily` fetches the full TPEx payload (~5 MB) once per OTC ticker; fetch once and parse all OTC codes (Argon round-2 nit on PR #1; harmless with one OTC ticker) | Argon review | new |
