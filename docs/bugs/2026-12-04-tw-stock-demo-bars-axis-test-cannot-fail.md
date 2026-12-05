# tw-stock-demo bars.js axis test passes when dataMax reads only the first row and column

**Status:** OPEN — captured, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P3 (proposed; Neon classifies))
**Triage:** deferred to the P3 backlog, batched by file at a later groom — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** unplaced (P3 backlog)
**Introduced by:** tw-stock-demo v0.0.13 (`9eaa6226`, merged as `62cbd112`, PR #15)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon) — the blind review ran after merge; its finding 1 is this bug
**Waiting on:** operator decision — since 2026-12-05
**Prior art:** not run — `make find-similar-docs` had no embeddings credential (keychain locked); exact-slug glob and `git grep -i "bars.js|dataMax" docs/bugs docs/issues` found nothing
**Classified:** P3 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — live code correct; test-coverage gap plus doc and extreme-value nits unobservable at real volumes

## What happened

Blind Neon review `tsd-pr15-neon-review` (gemini-4-neon-high, 2026-12-04, verdict NEEDS FIXES) reported that
`tests/test_echarts_scripts.py::test_bars_axis_steps_and_unchanged_output` only feeds single-row frames with
`down_volume=[None]`. The fixture `tests/fixtures/bars_prechange.json` has `interval`/`max` popped before comparing. As a
result, nothing checks the per-row sum across up and down volume, or the max over rows after the first.

Reproduced by Claude on m4, 2026-12-04, in a scratch worktree at `62cbd112`. The mutant
`const dataMax = Number(col(names[0])[0]);` was applied to `dashboards/echarts/bars.js` and to the three dashboard
`getOption` copies (`tw-stock-demo.json` ×2, `tw-stock-taiex.json` ×1).
`python3 -m pytest -q tests/` → `50 passed, 3 skipped` (the skipped ones are the Docker SQL tests). With the mutant in
`bars.js` only, `test_assets.py::test_echarts_panel_contracts` fails, but only because the copies no longer match.

The live code is correct: Neon re-ran the merged script and every output matched. Only regression protection is missing.
Claude's pre-land verification ran mutants N2/N3/N5 but none on the `dataMax` row sum.

Nits from the same review, carried here (all low, none observable at real volumes in 張):

2. `bars.js:10-12,26`: for `dataMax >= 2.5e22`, float rounding can leave `max` below `dataMax` or off the
   `interval` grid. Above `1.5e308`, `max` overflows to `Infinity` (JSON `null`).
3. `bars.js:11`: the inner reduce starts at 0 and coerces null and `""` to 0, so an all-null frame gives
   `dataMax = 0` rather than `-Infinity`. Output is identical, because `axisStep` returns null for both.
4. `test_echarts_scripts.py:62-64`: `.get("yAxis", {})` lets a no-axis frame pass even if `yAxis.splitNumber: 4` disappears.
5. tw-stock-demo `docs/future-broker-integration.md:49` cites the unreleased v0.0.14 scorecard in present tense.

## Fix options (for triage)

- Add multi-row and up+down cases with explicit `interval`/`max` asserts. Neon suggests
  `[1000, None]`/`[None, 93456]` → `interval == 20000, max == 100000`, and `[60000]`/`[50715]` →
  `interval == 30000, max == 120000`; verify these by hand first. Add a `splitNumber` assert for nit 4.
- Optionally guard `Number.isFinite(axisMax)` (nit 2) and reword the broker doc line (nit 5).
- Small enough to ride with tw-stock-demo v0.0.14 as a child, or a v0.0.13.1 patch.
