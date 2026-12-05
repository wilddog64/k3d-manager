# Blind spec review brief — tw-stock-demo v0.0.17 (tables that work on a phone)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewers: Neon and Fable, each blind to the other
**Repo / branch:** k3d-manager `k3d-manager-v1.48.0` (spec), tw-stock-demo `main` @ `dc2bbfc` (code), read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Yes, and have fable/neon reviewed then send me intents" (go-ahead for the review; the spec's E1/E2 intents go to the operator after it)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.17-phone-width-tables.md`; `docs/tw-stock-demo/bugs/2026-12-04-tw-stock-demo-tables-cut-off-at-phone-width.md`; tw-stock-demo `dashboards/tw-stock-demo.json`, `dashboards/tw-stock-taiex.json`, `tests/test_assets.py`, `tests/test_sql.py`, `docs/data-model.md` at `dc2bbfc` (checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo`; use `git show dc2bbfc:<path>`) | read only |

## Questions

0. From the bug doc alone, before reading the spec: what priority (P0–P3) would you give it, and why, in one line?
1. Is every number in the width and height budgets consistent with the measured text widths and Grafana constants in
   the spec's Context? Name any column that would still clip, any table that would still scroll vertically on a
   phone, and any desktop overlap (check both dashboards' gridPos stay disjoint).
2. `computeColWidths` gives auto columns `max(minWidth, share)` without subtracting other columns' excess. Does the
   spec's arithmetic for Valuation (fixed `code` width 108, others share) and the two frozen tables respect that?
3. The ORDER BY trap: are all date ORDER BYs in the three queries covered? Do the new year-crossing tests actually go
   red on the named mutants (check the stored rows the tests rely on really exist in `tests/test_sql.py`)?
4. Will each must_not (N1–N4) go red on `dc2bbfc` or its named mutant? Can `test_tables_fit_phone_or_freeze_first_column`
   as described be implemented unambiguously (column order, columns without overrides, TAIEX panels 3 and 5)?
5. Are Files, Contract readers, What NOT to do and the Accepted trade-offs complete? Any other reader of the changed
   date text, `Dividend yield` header, or gridPos?
6. Is `options: {"showHeader": true, "frozenColumns": {"left": 1}}` enough for Grafana 12.4.15 to render the table
   (or does a partial `options` object lose other defaults)?

## Output

Answer 0 first. Then a verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity,
file:line, the problem and a concrete fix. No praise.
