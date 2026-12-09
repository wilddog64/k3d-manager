# Blind diff review brief — tw-stock-demo v0.0.20 PR #22

**Status:** review brief, 2026-12-08
**Repo / branch:** `tw-stock-demo`, `v0.0.20` (`a66c13b`) vs `main` (`31fa1f7`), read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "Approved" (v0.0.20 intents; release PRs outside Copilot's repos get a blind Neon review per CLAUDE.md PR merge gate)
**Reviewer role:** blind, read-only; change no files, make no network request; your last message is the review.

## What to review

`git diff main...HEAD` in this worktree (two commits). Context: a Grafana dashboard of Taiwan stocks, fed by a daily
exporter (Python, stdlib only) that writes CSVs loaded into Postgres. This release adds TPEx (上櫃, OTC) sources:

1. `stockdemo/parse.py`: parsers for the TPEx P/E-ratio analysis and the TPEx three-institution daily trading
   responses (fixtures under `tests/fixtures/tpex_*`, captured 2026-12-04/07).
2. `stockdemo/export.py`: OTC codes take valuation and institutional flows from TPEx; each source fails independently
   (a TPEx failure must not drop the TWSE rows, and the reverse), and a source that returns an earlier trading day is
   reported as stale, not written as today's data.
3. `deploy/jobs.yaml`: the daily CronJob moves to 12:30 UTC (20:30 Taipei).
4. Tests (`tests/test_parse.py`, `tests/test_export.py`), docs (`docs/architecture.md`, `docs/data-sources.md`,
   `docs/operations.md`, `tests/fixtures/README.md`), `CHANGELOG.md`.

## Files

| File | Change |
|---|---|
| everything in the diff | read only |
| `sql/schema.sql`, `sql/load.sql`, `dashboards/tw-stock-demo.json`, `Makefile` | read only (schema, loader, panels, gate) |
| k3d-manager `docs/plans/tw-stock-demo-v0.0.20-tpex-otc-coverage.md` (the spec; read it only after forming your own view of the diff) | read only |

## Questions

1. Parsers: number formats (thousands separators, `--`, blanks, negative flows), ROC dates, a code present on both
   TWSE and TPEx, empty or `null` payloads, unexpected field order; anything silently dropped or wrongly typed.
2. Export: is source failure really independent; can a stale TPEx day overwrite or mask a current row; are units the
   same as the TWSE rows the dashboard already shows (shares vs lots, NT$ vs thousands)?
3. Schedule: is 12:30 UTC after both TWSE and TPEx publish on a normal weekday; any timezone or `timeZone:` mistake in
   the CronJob?
4. Tests: do they pin behaviour (would a broken parser or a merged failure path go red), or only shape?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
