# t-rex v0.0.5 (stub) — usage source: tokens per project and limits left

**Status:** STUB — not specced; placed in v0.0.5 (with Claude Code hooks and the shared collector) by the operator 2026-12-13 ("sounds good"); the Grafana part comes first
**Repo:** `wilddog64/t-rex`, managed from k3d-manager with `bin/k3dm-codex-dispatch --project t-rex`
**Operator words (2026-12-13):** "can we build grafana dashboard to track these dynamically (when we add a new oob project)"; "can we build this to t-rex"

## Idea

A read-only usage view in t-rex: one row per project with tokens for the current Claude week and the current Codex week,
split by agent, and one line with the limits left (5-hour and weekly) and when they reset.

## Shape

- t-rex does not read Claude or Codex session files. It reads one small local JSON through its versioned source interface, so it
  stays independent of any agent. k3d-manager writes that JSON and is the first client.
- The same collector feeds the Grafana dashboard (ideas row of 2026-12-13), so both show the same numbers. Build that first.
- The file holds project names, counts, percentages and times only: no prompts, paths, session ids or account data.
- A missing or old file shows "no data since <time>", never zero.

## Open questions

- Percent of the weekly limit per project is an estimate (the weights are not published). Show tokens only, or tokens and a marked estimate?
- Which machine's sessions are counted when work runs on more than one Mac?
