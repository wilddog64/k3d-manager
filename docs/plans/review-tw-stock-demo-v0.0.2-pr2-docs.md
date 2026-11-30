# Blind diff review brief — tw-stock-demo PR #2 (documentation)

**Status:** review brief, 2026-11-30
**Repo / branch:** `tw-stock-demo`, `v0.0.2` vs `main`, read only
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "Can you add documents before next pr" (and the standing "Don't skip review")
**Reviewer role:** blind, read-only; change no files

## What to review

`git diff main...HEAD`: docs only. Check every factual claim against the code in this worktree.

## Files

| File | Change |
|---|---|
| `README.md`, `CHANGELOG.md`, `docs/architecture.md`, `docs/data-sources.md`, `docs/data-model.md`, `docs/operations.md`, `docs/development.md` | read only |
| `stockdemo/`, `sql/`, `deploy/`, `kustomization.yaml`, `dashboards/`, `tests/` | read only (to check claims) |

## Questions

1. Is any statement wrong against the code: endpoints, schedules, defaults, limits, metric names and types, table
   columns, CSV headers, object names, failure behaviour, test coverage?
2. Do the commands work as written (paths, flags, working directory for `psql`, `kubectl` object names)?
3. Is anything important missing for someone deploying or changing the app?
4. Does any doc contain a secret, a real password, or personal or employer information?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should / nit), file:line,
problem, and a concrete fix. No praise.
