# Blind spec review brief — tw-stock-demo v0.0.15 (explain the MA5 signal)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.48.0` (spec), tw-stock-demo `main` @ `0f22a5e7` (code), read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "1. looks good but need to be Chiese (short but precise) 2. go with A but need to consider mobile device as well 3. yes 4. let's share dashboard for now" (go-ahead for the v0.0.15 spec; its I1/I2 intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.15-signal-explanation.md`; tw-stock-demo `dashboards/tw-stock-taiex.json`, `tests/test_sql.py`, `tests/test_assets.py`, `docs/data-model.md` at `0f22a5e7` (checkout `/Users/cliang/src/gitrepo/personal/tw-stock-demo`; use `git show 0f22a5e7:<path>`) | read only |

## Questions

1. Are the definitions complete and unambiguous enough that two people would write the same five lines for any day?
   Check the case table, the rounding-pair rule, `out_close`/`out_date`, n < 6, and zero rows.
2. Is the identity `ma5 − ma5_prev = (close − out_close) / 5` right for the window used, and does the 均線 line's
   direction word always agree with it (exact `numeric`, not rounded)?
3. Will each must_not mutant (N1–N6) go red on the tests specified? Name any rule that no test can catch.
4. Panel 3 changes from stat to table: are the Grafana 12.4.15 options named (`showHeader`, `custom.wrapText`,
   `custom.width`, `color-background` with a transparent threshold) right, and is h 11 at full width enough for five
   wrapped lines at 402 px? Is anything else needed for mobile?
5. Are Files, Contract readers (every test that reads panels 3–5) and What NOT to do complete?
6. Is any wording a forecast or advice, or longer than it needs to be?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
