# Blind spec review brief — tw-stock-demo v0.0.13 (volume axis) and v0.0.14 (signal scorecard), rev 1

**Status:** review brief, 2026-12-04
**Parent:** tsd-v013-v014-specs
**Specs under review (this repo):**
- `docs/plans/tw-stock-demo-v0.0.13-volume-axis-readability.md`
- `docs/plans/tw-stock-demo-v0.0.14-signal-scorecard.md`

**Repos:**
- k3d-manager: this worktree, read only.
- tw-stock-demo `main` `0d19a7c` at `/Users/cliang/src/gitrepo/personal/tw-stock-demo`. Read it with
  `git show origin/main:<path>`.

**Evidence:** `docs/tw-stock-demo/evidence/2026-12-04-v0.0.13-proof-echarts-axis-max.txt` (this repo).
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "let's start with default", answering Claude's offer to write both specs with its defaults
and run Neon and Fable blind reviews. This approves running the reviews; the specs' intent lines still need the
operator.
**Reviewer role:** blind, read-only. Do not read other reviewers' output or `docs/reviews/`. Change no files.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.13-volume-axis-readability.md` | none (read only) |
| `docs/plans/tw-stock-demo-v0.0.14-signal-scorecard.md` | none (read only) |

## Questions

**v0.0.13**
1. Check every claim about existing code against `0d19a7c`: `bars.js` lines, panel ids and `gridPos`, the SQL, that
   `daily_bar.volume` is shares from every source (`stockdemo/parse.py`, FinMind), and the test line references. Is the
   new `gridPos` table overlap-free, and does it keep panel 2 level with the K-line and Volume column?
2. Is `niceCeil` right for every row of its table (floating point included, e.g. 5,432.1)? Is the `null` fallback
   right for ECharts 5.6.0 per the evidence file?
3. Are N1, N2 and N4 genuinely red on `0d19a7c`, and is the N3 mutant meaningful? Does E1's harness diff actually
   prove "nothing else changed"?

**v0.0.14**
4. Are the signal definitions, KD (9,3,3, seeded at 50) and Wilder RSI (14) stated precisely enough that two people
   would write code giving identical output? Name any ambiguity: ties, warm-up rows, rounding, the null-turnover rule,
   the summary-row count.
5. Is the hit-rate definition sound: the next-row pairing, the newest row excluded, unchanged closes as misses, the 60
   threshold? Could any choice make a signal look better than it is?
6. Can this run as one Postgres query (`WITH RECURSIVE`) as the Grafana read-only role in a public dashboard? Any
   Grafana public-dashboard limit on table panels, value mappings or query shape?
7. Is the Deviation (SQL instead of the collector) correct about the collector being stateless (`stockdemo/export.py`
   `daily()`)?
8. Acceptance: is each must_not red on pre-fix code or on its named mutant? Does each evidence item carry an
   operator-facing intent? Is the wording safe for a non-technical reader, with nothing that reads as a forecast?

**Both**
9. Contract readers and scope: any reader missed (cite file:line)? Is the hub pin-bump note right?

Answer with a verdict per spec (READY / NEEDS FIXES), then numbered findings ranked by severity (blocker / should /
nit), each with file:line, the problem, and a concrete fix. Say so plainly if a claim in a spec is wrong. Do not edit
anything.
