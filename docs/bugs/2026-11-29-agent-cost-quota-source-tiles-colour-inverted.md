# Agent Cost quota-source tiles show "fresh" in red and "no source" in green

**Status:** OPEN — captured, not triaged
**Priority:** P3 (Neon 2026-12-05; was: P3 (proposed; Argon classifies) — the text is right; only the colour is inverted, which reads as an alarm on a healthy s)
**Triage:** carry → v1.52.0 — operator, 2026-12-27 ("yes" to "put the 10 into v1.52.0") (was: patch → v1.50.2)
**Branch:** `k3d-manager-v1.52.0`
**Classified:** P3 by Fable (blind, doc only), 2026-11-29 — correct text and values, only the stat colour is inverted; cosmetic.
**Introduced by:** `dc1b9172` (v1.47.0 plan 3, `docs/plans/v1.47.0-dispatch-agent-five-hour-window-usage.md`)
**Should have been caught by:** spec
**Introducing change reviewed:** no
**Waiting on:** spec — since 2026-12-27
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

## Related observation (2026-11-30, Claude, read-only)

Operator saw **Codex quota source = stale (over 2 h)** in red at ~09:05 PST. Not a fault: the exporter was healthy
(`push_time_seconds{job="k3dm-dispatch"}` 09:06) and the stored `k3dm_codex_quota_sample_timestamp_seconds` was 06:38,
the last `rate_limits` line in m4's rollouts (`~/.codex/sessions/2026/11/30/rollout-2026-11-30T06-33-06-…`, Luna ACG
review-fixes run); no Codex session ran between 06:38 and 09:09. Codex writes a rate-limit sample only while a session
runs, so "stale" here means "Codex idle for 2 h", and red reads as an alarm. When this bug is triaged, consider wording
such as `idle (no Codex run in 2 h)` in a neutral colour, keeping red only for "no source".

## Recurrence

2026-12-02 ~12:10 UTC, operator screenshot of k3dm Agent Cost on the hub (asked "why codex quota is stale and agy quota
has no source"): Claude **fresh** in red, Codex **stale (over 2 h)** in red, agy **no source** in green. Still the
shared green-base / red-from-1 thresholds with `colorMode: value`. The texts were right: no Codex run had written a
rollout for about 8 h (newest `~/.codex/sessions` rollout 2026-12-01 20:27 PST), and agy has no quota feed by design.
Ships in v1.47.0 unless fixed before the merge.

2026-12-17 14:49 PST, operator phone screenshot ("Staled"): Claude **fresh** in red, Codex **stale (over 2 h)** in red
(reading age 4.31 h; the last Codex run, fix A, ended 10:31 PST, so stale is the true state while Codex is idle). Same
thresholds (`grafana-dashboard-agent-cost.yaml`, green base, red from 1). Still unfixed: the v1.50.2 patch it was
triaged to has no branch or tag (only `v1.50.0` exists) and 42 bugs carry `Triage: patch → v1.50.2`.
