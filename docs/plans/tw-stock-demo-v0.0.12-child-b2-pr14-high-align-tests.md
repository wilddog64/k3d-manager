# tw-stock-demo v0.0.12 — child B2: PR #14 review fix (pin the high label's align at all three positions)

**Status:** LANDED — tw-stock-demo@4ff983d2 (auto: land 2026-12-03; verify pending); child of an approved plan; ready for dispatch
**Parent:** `docs/plans/tw-stock-demo-v0.0.11a-low-label-beside-arrow.md` (release v0.0.12); follows `tsd-v0012-low-label` (landed `9912a56`)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "Approved" (parent E1-E2). This fix makes the landed tests meet the parent's approved Change and M2; no new intent.
**Source:** blind Neon review of PR #14 (`tsd-v0012-pr14-neon-review`), NEEDS FIXES; finding 1 confirmed by Claude (parent spec line 68 requires `"center"`, `"right"` and `"left"`); finding 2 (formatter key already stripped by `JSON.stringify`) not taken — harmless defensive filter
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.12` (head `9912a56`)
**Implementer:** Luna (codex). **Verifier:** Claude.
**Risk:** low (test only)

## Context (inlined)

`dashboards/echarts/kline.js` places the period high/low markers. The high label's `align` is
`chosen > dates.length * 0.85 ? 'right' : chosen < dates.length * 0.15 ? 'left' : 'center'`. `tests/test_echarts_scripts.py`
`test_echarts_kline_markers()` asserts full marker dicts, but its fixtures have at most 4 candles and it recomputes the
expected `align` with the same formula as the code. With `n <= 4` the last candle is never `> 0.85 * n`, so `"right"` is
never asserted, and a recomputed expectation cannot catch a changed threshold.

## Change

In `tests/test_echarts_scripts.py` only:
1. Give every fixture its expected high `align` as a **literal** (no formula in the test).
2. Add 7-candle fixtures with the high at index 0 (`"left"`), index 3 (`"center"`) and index 6 (`"right"`); keep the
   low marker assertions (full dict) for each.

No change to `kline.js`, the dashboards or any other file.

## Files

| File | Change |
|---|---|
| `tests/test_echarts_scripts.py` | literal high-align expectations; 7-candle fixtures |

## What NOT to do

- Do not change production code or dashboards; do not remove or weaken any existing assert.

## Acceptance

```yaml
must:
  - id: M1
    text: The marker test asserts the high label align "left", "center" and "right" from literal expectations, including a 7-candle frame for each, with the existing full-dict low and high asserts kept.
must_not:
  - id: N1
    text: A kline.js whose high align never returns "right" (threshold changed to 0.95) passes the tests.   # red on that mutant with the old test (it recomputes the formula / never reaches right); green-killed with the new test
interface:
  - tests/test_echarts_scripts.py::test_echarts_kline_markers
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    command: Claude runs make test-all (pyflakes venv, REQUIRE_PROMTOOL=1 REQUIRE_NODE=1, Docker test-sql); mutants on kline.js (all four copies) - right threshold 0.85->0.95, left threshold 0.15->0.05, align fixed to center - each caught by the new test; the 0.95 mutant survives the old test
    intent: "Proves before release that the 最高 label's edge alignment is tested at the left edge, the middle and the right edge, so a change to it cannot slip through."
```

## Worker environment

No network, no Docker, no pyflakes in the sandbox: run `REQUIRE_NODE=1 python3 -m pytest -q -rs tests`; Claude runs the
full gate.
