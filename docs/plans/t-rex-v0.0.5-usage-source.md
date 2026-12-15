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

## Added 2026-12-13 (operator: "we should have this for t-rex", Infinitary picture "how much quota is left per subscription")

- One row per subscription, not one shared chart: Claude and Codex reset at different times.
- A small trend line since the last reset, and a forecast in words: "x% left at reset" or "runs out Wednesday evening".
- Yellow at 70% used, red at 80% (the limits we already work by).

**Second panel, machines** (operator: "we should be able to make this configurable if there are multiple nodes that agent need to access"): CPU and memory per machine, same pattern, after the
limits view. Machines are listed in the settings (`[[nodes]]`: name, source `local` or `file`, path, warning levels). t-rex measures only its own machine and reads a small file for each other one; a
separate collector writes those files, so t-rex needs no SSH key and no cluster access. Old data says so. Agents may read the same numbers later, suggestions only. The tw-stock VM is on the
friend's hardware: CPU and memory only, and tell the friend first.

## Open questions

- Percent of the weekly limit per project is an estimate (the weights are not published). Show tokens only, or tokens and a marked estimate?
- Which machine's sessions are counted when work runs on more than one Mac?
