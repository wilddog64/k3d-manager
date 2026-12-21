# The Agent Cost page says that agy has no quota feed, but agy can report its quota

**Status:** OPEN — captured 2026-12-21 (operator's screenshot); source proven, fix not specced
**Priority:** P2 (proposed: Neon reviews can stop without a warning when the quota is empty, as on 2026-12-11)
**Introduced by:** agy release with `agy usage` (1.6.1 has it; first version unknown); the panel text was true when it landed in v1.47.0
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-21
**Prior art:** `docs/plans/agy-quota-dashboard.md` (would estimate the quota), `docs/plans/v1.53.0-model-quota-planning-four-pools.md` (agy rows "unknown"), `docs/bugs/2026-11-29-agent-cost-quota-source-tiles-colour-inverted.md` (same tile, its colour) — read; similarity search not run (Keychain locked)

## What happened

Panel 136 "agy quota source" shows "no source — agy has no quota feed". The value 0 is fixed in the code
(`bin/k3dm-dispatch-metrics:2345`). `agy usage --json` now gives the real quota:
`docs/captures/2026-12-21-agy-usage/agy-usage.json`.

| Pool | Window | Left | Resets |
|---|---|---|---|
| Gemini (Neon, Flash family) | week | 69% | 2026-12-26 19:03 PST |
| Gemini | 5 hours | 100% | — |
| Claude and GPT models | week | 100% | not started |
| Claude and GPT models | 5 hours | 100% | not started |

## Fix idea

The metrics program reads `agy usage --json` with a time limit, and publishes used share and reset time for each pool and
window. A failed read shows "no data", never 0 or 100%. The page gets the same gauges as Claude and Codex. No estimate is needed, so the
estimate part of `agy-quota-dashboard.md` falls away; its token charts stay useful.
Open for the spec: does the read work from the LaunchAgent (Keychain sign-in), and what do signed-out and offline answers look like?
