# tw-stock-demo PR #7 (v0.0.6) — Fable blind review

**Date:** 2026-12-01 · **Reviewer:** Fable (blind, read-only) · **Head reviewed:** `760f1813` · **Verdict:** APPROVE WITH NITS

Diff `origin/main...v0.0.6` (`bc2ba71` spec A, `760f181` spec B). Fable ran: `make test` 31 passed / 3 skipped (SQL
only; promtool on PATH); `make lint` and `make test-all` stop at the missing-pyflakes hint (no network to install it);
`make test-sql` 3 passed; 15 SQL mutants, 14 killed; Grafana `valueFormats.ts` at v12.4.15 read via `gh api`.
Checked correct: Valuation `DISTINCT ON` / alias / LEFT JOIN (ticker.code is the PK, no fan-out), `currency:financial:NT$`
parse, CronJob field placement, MA column indexes, date generator, tolerance, Makefile exit path and stage order.

## Findings and dispositions

1. **should-fix** — `docs/architecture.md:52`, `docs/operations.md:64` say the next run "catches up" after a failed daily
   Job, but `daily()` (`stockdemo/export.py:33-40`) fetches only `STOCK_DAY_ALL`, the newest trading day. Spec A defect
   (the architecture text was spec-mandated; the operations wording predates v0.0.6). Claude confirmed in the code.
   **Fixed** `cfd9a83`: the missed day stays empty unless the Job is re-run the same day or the backfill runs again.
2. **nit** — `docs/development.md:7` lists the test-all stages out of order (spec B text). **Fixed** `cfd9a83`.
3. **nit** — `t.name IS NOT NULL AND` in the Valuation CASE is redundant (`NULL <> v.code` already falls to `ELSE`); the
   surviving mutant is equivalent. Spec-exact; **no action**, not counted as a tested property.
4. **nit** — removing `os` from `stockdemo/export.py` changes the `stock-demo-app` ConfigMap hash. Claude confirmed with
   `kubectl kustomize`: `stock-demo-app-d262m5tfcc` (de51e5c, bc2ba712) → `stock-demo-app-88f6dg8f2t` (head), so the live
   poller rolls on promote. Harmless; **noted** in the PR's live-check section.
5. **nit** — in `make test-all` the host pytest stage lists 3 psql skips before the docker stage runs them. **No action**
   this release (the docker stage is the SQL gate; documented in the PR); candidate for a later ideas row.
6. **nit** — a missing `python3` also reports "pyflakes is not installed". **No action** (demo).
