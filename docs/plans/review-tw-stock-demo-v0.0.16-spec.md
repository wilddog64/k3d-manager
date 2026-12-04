# Blind spec review brief — tw-stock-demo v0.0.16 (PR #17 review follow-ups, panel 5 phone layout)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.48.0` (spec), tw-stock-demo `main` @ `1016f1e` (code), read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "Go ahead to start v0.0.16 spec writing" and panel 5 layout "Shorter text + wrap (Recommended)" (go-ahead for the v0.0.16 spec; its I1/I2 intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.16-pr17-review-followups.md`; `docs/issues/2026-12-04-tw-stock-demo-pr17-neon-review.md`; tw-stock-demo `dashboards/tw-stock-taiex.json`, `tests/test_sql.py`, `tests/test_assets.py`, `docs/data-model.md` at `1016f1e` (checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo`; use `git show 1016f1e:<path>`) | read only |

## Questions

1. Does the spec close each PR #17 finding (1–4 and nits 5a–5e) completely? Name any part of a finding it drops.
2. Panel 3's `fmt` CTE: is the description precise enough that the new SQL gives byte-identical output to the current
   query for every input (rounding tiers, the 2-tier (close, out_close) pair, `=` branches, n < 6, zero rows)? Does
   anything in the CTE risk breaking `constrained_ma5`'s `count(source) == 1` assert?
3. Are the three new hand cases' literals right (recompute them exactly from the definitions), and does each isolate
   the pair it claims to?
4. Panel 5: is the claim about Grafana 12.4.15 (`computeColWidths`, `COLUMN.DEFAULT_WIDTH 150`, wrapText measurer for
   `auto` and `color-background`) consistent with the cited source, and will `minWidth 50` + `wrapText` + h 16 fit 9
   rows × 4 columns at 402 px without sideways or inner scroll? Is the new description accurate for every row type
   (signal rows count 偏多/偏空 days; 合計 all days; 整理 rows that case's days)?
5. Will each must_not mutant (N1–N7) go red on the tests specified, and do N1, N2 and N5's mutants really pass
   v0.0.15's tests? Name any rule no test can catch.
6. Are Files, Contract readers (every test that reads panels 3 and 5 or the rate text) and What NOT to do complete?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
