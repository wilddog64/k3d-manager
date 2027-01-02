# tw-stock-demo: one malformed TWSE row (or `data: null`) drops a whole month of TAIEX bars

**Status:** LANDED — tw-stock-demo v0.0.9 `6195957`. Closed 2026-12-30: a row that cannot be read is skipped, the month stays
**Priority:** P3 (proposed; never seen from TWSE, fails safe)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-01 — higher than proposed; P2 stands until the operator decides ("drops an entire month … but self-heals on the next daily refetch")
**Introduced by:** tw-stock-demo v0.0.8 (`17e9243`, `parse_taiex_hist` / `parse_fmtqik`)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Fable reviewed the spec; Neon found this in the PR #9 review)
**Prior art:** none above threshold (Pass 1 exact slug: no match; Pass 2 `make find-similar-docs` unavailable: vector store context `k3d-k3d-cluster` missing on m4)
**Triage:** fix in tw-stock-demo v0.0.9 (operator, 2026-12-01: "so we do (b) and fix P3 at v0.0.9?")
**Branch:** tw-stock-demo `v0.0.9` (cut from the v0.0.8 merge)
**Source:** `docs/issues/2026-12-01-tw-stock-demo-pr9-neon-review.md` (tw-stock-demo repository, `docs/issues/2026-12-01-tw-stock-demo-pr9-neon-review.md`) finding 4

## What happened

Neon, blind review of PR #9, 2026-12-01; checked by Claude against `stockdemo/parse.py` at `17e9243`:

- `parse_taiex_hist` and `parse_fmtqik` loop `for r in data.get("data", [])`. An answer `{"stat": "OK", "data": null}`
  makes that `None` and raises `TypeError`.
- Each row's date goes through `roc_date(r[0])` unguarded. A row whose first cell is not a ROC date (a summary or `--`
  row) raises `ValueError`.
- `_index_month` (`stockdemo/export.py`) catches either error, logs `TAIEX <yyyy-mm>: …` or `FMTQIK <yyyy-mm>: …`, and
  uses `[]` / `{}` for that month. So one bad row loses every good row of the month; the exit code is unchanged.

Neither shape has been seen from TWSE (live probes for the v0.0.8 spec, 2026-12-01). The daily run refetches the month
each day, so a one-day glitch heals on the next run.

## Fix options (for the v0.0.9 spec)

1. `for r in data.get("data") or []:`, skip a row that is not a list/tuple, and skip a row whose `roc_date` raises, in
   both parsers; add those cases to `test_taiex_hist_and_fmtqik`.
