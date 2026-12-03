# waiting-queue fixtures

Captured read-only by Claude on m4, 2026-12-03 (gh 2.106.0), trimmed to the fields the tool reads.

- `check-runs-real-cancelled-882f516b.json` — real check-runs of k3d-manager `882f516b` (seven superseded runs cancelled by CI `cancel-in-progress`, plus the passing runs).
- `check-runs-real-410160bd.json` — real check-runs of `410160bd` (19 runs, all green; two `test-python` runs from a rerun).
- `check-runs-derived-failed-then-passed.json` — derived from the 410160bd capture: the older `test-python` run's conclusion set to `failure` (GitHub kept no real failed attempt on that head).
- `check-runs-derived-red-lint.json` — derived from the 410160bd capture: the newest `lint` run set to `failure` (a red head).
- `check-runs-real-410160bd-paginated.txt` — the 410160bd capture split into two concatenated JSON pages, which is what `gh api --paginate` prints for a multi-page response (verified live: 4 pages at per_page=2, `json.loads` fails on it).
- `ledger-real.jsonl` — real dispatch ledger lines (fields event, version, slug, role, parent, ts only) for a landed, an abandoned, a review-role exited and an exited task; the four `hub-dr-drill-prefix-*` tasks are real-history prefixes of the landed `hub-dr-drill` task under renamed slugs (running, exited before resume, resumed and running, resumed then exited). `bin/k3dm-codex-dispatch open` on this ledger lists 6 tasks; the waiting set is 3: `review-tsd-pr12`, `hub-dr-drill-prefix-exited-before-resume`, `hub-dr-drill-prefix-resumed-then-exited`.
