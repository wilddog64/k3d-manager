# tw-stock-demo: dashboard query tests skip silently when promtool or Postgres tools are missing

**Status:** VERIFIED — tw-stock-demo v0.0.6 (merge 1e06eaa8, landed 760f1813; offline verified by Claude, ladder mark offline_tested; test-only change, no live evidence by design)
**Priority:** P3 (proposed; Argon classifies) — test-only; a green `make test` can mean no dashboard SQL or PromQL ran
**Introduced by:** tw-stock-demo v0.0.4b (`tests/test_promql.py`, `tests/test_sql.py` dashboard test)
**Should have been caught by:** spec (4b asked for a skip without promtool and gave no `REQUIRE_` switch)
**Introducing change reviewed:** yes (Fable)
**Triage:** patch → tw-stock-demo v0.0.6, dispatch B (test gates) — operator, 2026-12-01 ("As proposed")
**Branch:** tw-stock-demo `v0.0.6`
**Prior art:** `docs/bugs/2026-11-09-promtool-tests-need-pinned-install-on-every-host.md` (exact-slug pass; semantic pass not run, keychain locked) — read, different repo (k3d-manager), same family

## What happens

`tests/test_promql.py:11-13` skips when `promtool` is not on PATH and has no `REQUIRE_PROMTOOL` switch;
`tests/test_sql.py` skips the dashboard SQL test without Postgres tools unless `REQUIRE_PSQL=1`. The repo has no CI, so
`make test` on a machine without these tools reports green while executing none of the dashboard's queries. Found by
Fable's whole-PR review of PR #5, 2026-11-30; Claude confirmed both by reading `origin/v0.0.4`.

## Fix direction

Add `REQUIRE_PROMTOOL=1` mirroring `REQUIRE_PSQL`, and a `make test-all` (or a CI job) that sets both and runs
`make test-sql`.
