# Agent Cost quota-source tiles show "fresh" in red and "no source" in green

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Argon classifies) — the text is right; only the colour is inverted, which reads as an alarm on a healthy source
**Classified:** P3 by Fable (blind, doc only), 2026-11-29 — correct text and values, only the stat colour is inverted; cosmetic.
**Introduced by:** `dc1b9172` (v1.47.0 plan 3, `docs/plans/v1.47.0-dispatch-agent-five-hour-window-usage.md`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-11-29
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run (embeddings credential unavailable this session)
**Component:** `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-cost.yaml` panels 134 (Claude quota source), 135 (Codex), 136 (agy)
**Filed:** 2026-11-29, Claude, during P3-E3 live check

## What happened

Hub Grafana, k3dm Agent Cost, Plan quotas row, 2026-11-29 ~19:30 PST (operator screenshot): "Claude quota source" and
"Codex quota source" show **fresh** in red; "agy quota source" shows **no source — agy has no quota feed** in green.
The values are correct (P3-E3 text check passed; reading ages 11.1 and 30.4 min).

Cause (read at `k3d-manager-v1.47.0`): each panel has `colorMode: value`, `color.mode: thresholds` and the Grafana default
steps `[{green, null}, {red, 1}]`, with value mappings 0 = "no source", 1 = "fresh", 2 = "stale (over 2 h)". So 0 is
green and 1 and 2 are red. The spec (`:78`) required only that each stat has thresholds or a fixed colour, not which.

## Fix options (for triage)

1. Per-value colours in the mappings (0 grey/text, 1 green, 2 orange) and a bats assert that value 1 maps to green and 0
   is not green/red, in the existing dashboard test that checks thresholds (`:346-366`).
