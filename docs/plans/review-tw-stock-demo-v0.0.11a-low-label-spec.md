# Blind spec review brief — tw-stock-demo v0.0.11a low label beside arrow (rev 1)

**Status:** review brief, 2026-12-03
**Parent:** tsd-v011a-low-label
**Spec under review:** `docs/plans/tw-stock-demo-v0.0.11a-low-label-beside-arrow.md` (this repo)
**Repos:** k3d-manager (this worktree, read only); tw-stock-demo `main` `44da033a` at `/Users/cliang/src/gitrepo/personal/tw-stock-demo` (read with `git show origin/main:<path>`)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "Be sure you have fable/argon reviewed and send me intents" (approves running this review; the spec's intent lines still need the operator)
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.11a-low-label-beside-arrow.md` | none (read only) |

## Questions

1. Is the change right for ECharts 5.6.0 markPoint labels: side positions with `distance`, no `align`, split at `dates.length / 2`? Any case where the side label still collides with the date labels, the plot edge, the arrow or the candle (very narrow panels, a low on the first or last candle, ties)?
2. Are N1 and N2 genuinely red on `44da033a` and on the named mutant? Do the Acceptance items prove I1 and I2?
3. Is E2 a sound live check at phone width? Anything the proof table does not actually show?
4. Contract readers and scope: any reader of the K-line `getOption` or the low-marker shape missed (cite file:line)? Is the pin-bump note right?

Answer with a verdict (READY / NEEDS FIXES), then numbered findings ranked by severity, each with file:line, the
problem, and a concrete fix. Say so plainly if a claim in the spec is wrong. Do not edit anything.
