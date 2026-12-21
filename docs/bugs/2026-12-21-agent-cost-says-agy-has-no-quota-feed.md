# The Agent Cost page says that agy has no quota feed, but agy can report its quota

**Status:** OPEN — captured 2026-12-21 (operator's screenshot); spec rev 1 written, blind review next
**Priority:** P2 (proposed: Neon reviews can stop without a warning when the quota is empty, as on 2026-12-11)
**Introduced by:** agy release with `agy usage` (1.6.1 has it; first version unknown); the panel text was true when it landed in v1.47.0
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Triage:** v1.52.0 — operator, 2026-12-21: "v1.52.0, as a bug (Recommended)"
**Waiting on:** spec — since 2026-12-21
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

## Facts (Claude, m4, agy 1.6.1, 2026-12-21; `docs/captures/2026-12-21-agy-usage/`)

| Case | Exit | Time | Answer |
|---|---|---|---|
| normal | 0 | 1 s | JSON, `agy-usage.json` |
| `env -i` with only `HOME` and `PATH`, as in a LaunchAgent | 0 | 3 s | the same |
| no network | 1 | 8 s | empty stdout, `Error: retrieving quota summary: ...` on stderr |
| signed out (empty `HOME`) | 1 | 1 s | empty stdout, `Error: Please sign in ...` on stderr |

- `remaining_fraction` is what is LEFT; the page shows what is USED for Claude and Codex.
- `reset_time` is missing while a window has not started.
- `com.k3d-manager.dispatch-metrics` runs the program every 900 s, and each dispatch event runs it too
  (`bin/k3dm-codex-dispatch:252`). `make` runs it at `Makefile:648`. The LaunchAgent's `PATH` contains `/opt/homebrew/bin`.

## Fix

1. `bin/k3dm-dispatch-metrics`: new argument `--agy-usage-cmd CMD`, default empty. Empty means: do not run anything.
   New function `_agy_quota(lines, cmd, now)`, called next to `_claude_quota`; it returns whether a reading was made.
   - Run `[CMD, "usage", "--json"]` as a list, no shell, stdin closed, limit 15 s, in its own process group; on timeout stop the group.
   - Accept the answer only when: exit 0, output at most 256 KiB, JSON object, `command.data.groups` is a list.
   - For each bucket whose `id` is one of `gemini-weekly`, `gemini-5h`, `3p-weekly`, `3p-5h`, and whose `remaining_fraction` is a
     finite number from 0 to 1 and not a boolean, write `k3dm_agy_quota_used_ratio{pool="gemini|claude_gpt",limit="weekly|five_hour",window_minutes="10080|300"}`
     = 1 - `remaining_fraction`. When `reset_time` is a valid ISO time, also `k3dm_agy_quota_resets_at_seconds` with the same labels.
     Skip every other bucket.
   - With at least one good bucket, write `k3dm_agy_quota_sample_timestamp_seconds` = `now`.
   - On any failure write no `k3dm_agy_quota_*` line. Print one fixed line on stderr: `agy quota read failed: <timeout|exit|json|missing>`.
     Never print the program's own output.
2. `_quota_source_metrics`: `k3dm_quota_source_present{agent="agy"}` is 1 when `_agy_quota` made a reading, else 0.
3. `bin/k3dm-codex-dispatch:252` and `Makefile:648` pass `--agy-usage-cmd "${K3DM_AGY_USAGE_CMD-agy}"` (in the Makefile with `$$`).
   An empty variable turns the reading off.
4. Agent Cost dashboard:
   - Panel 136: mapping 0 = `no reading — agy did not answer`, 1 = `fresh`; colour red for 0 and green for 1; description
     `Reads agy usage --json with each metrics run.`
   - New gauges at y 99, each h 8, w 6, copied from "Codex weekly limit" (value, reset time, colours, `noValue`): id 137 "agy Gemini weekly limit",
     138 "agy Gemini 5h limit", 139 "agy Claude/GPT weekly limit", 140 "agy Claude/GPT 5h limit".
5. `docs/guides/grafana-dashboards/k3dm-agent-cost.md`: the new gauges, what a missing value means, and the off switch.

## Files

| File | Change |
|---|---|
| `bin/k3dm-dispatch-metrics` | 1, 2 |
| `bin/k3dm-codex-dispatch` | 3, one line |
| `Makefile` | 3, one line |
| `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-cost.yaml` | 4 |
| `docs/guides/grafana-dashboards/k3dm-agent-cost.md` | 5 |
| `scripts/tests/bin/test_dispatch_metrics.py` | tests 1 to 6 |
| `scripts/tests/plugins/agent_dispatch_dashboard.bats` | tests 7 and 8; the assert on the old text of panel 136 changes |

## Tests

A stub `agy` in a scratch folder prints a copy of `agy-usage.json` (host and date in a comment). No test runs the real agy.

1. Good answer: four used ratios (0.3096822500228882, 0, 0, 0), two reset times, the time stamp, source 1.
2. Table of failures, each gives no `k3dm_agy_quota_*` line, source 0, exit 0 and all other metrics unchanged: exit 1 with text on stderr;
   not JSON; JSON list; no `groups`; output over 256 KiB; program missing.
3. Stub that sleeps and starts a child: with the limit set to 1 s in the test, the run ends, and the child is gone.
4. Bad buckets are skipped, the good one stays: `remaining_fraction` true, "0.5", -0.1, 1.1, NaN, missing; unknown `id`; bad `reset_time`
   keeps the ratio and drops the reset line.
5. Text of the program (a made-up address on stdout and stderr) appears in neither the metrics nor our stderr.
6. Without `--agy-usage-cmd`, a stub `agy` first in `PATH` is not started (it would write a marker file); with it, the marker exists.
7. Dashboard: ids 137 to 140, positions, queries by `pool` and `limit`; ids stay unique over all dashboards.
8. Panel 136: texts and colours for 0 and 1.

## What NOT to do

- Do not estimate, keep or repeat an old reading. Do not read files under `~/.gemini`.
- Do not change the Claude or Codex readers, tiles 134 and 135, or the token charts.
- Do not run the real `agy` in a test. Do not commit or push.

## Contract readers

| Contract | Readers and writers | What changes |
|---|---|---|
| `k3dm_quota_source_present{agent="agy"}` | writer `bin/k3dm-dispatch-metrics:2345`; readers panel 136, `test_dispatch_metrics.py:2636`, `:5421`, `agent_dispatch_dashboard.bats:1538` | can be 1 now; both Python asserts stay true, because the default reads nothing |
| `k3dm_agy_quota_*` | new; readers: panels 137 to 140 | new |

## Acceptance

```yaml
must:
  - id: AQ-1
    text: The Agent Cost page shows how much of each agy pool is used in the week and in 5 hours, and when it resets.
must_not:
  - id: AQ-N1
    text: A failed reading shows as 0 % or 100 % used, or stops the other metrics.   # tests 2, 3, 4
  - id: AQ-N2
    text: Text from agy, for example an account name, gets into metrics or logs.   # test 5
  - id: AQ-N3
    text: A test or a dry run starts the real agy when nobody asked for it.   # test 6
evidence:
  - id: AQ-E1
    proves: [AQ-1, AQ-N1, AQ-N2, AQ-N3]
    kind: offline
    intent: "Claude shows with a stand-in for agy that the page gets the right four numbers, that a failed reading shows no number, and that no text from agy gets into the metrics or the log."
    command: pytest and bats named above, red on the old code, mutants - used and left swapped, failure writes 0, stderr passed on
  - id: AQ-E2
    proves: [AQ-1]
    kind: live
    intent: "After the next hub promote, you open Agent Cost and compare the four agy gauges with the Models and Quota page in agy. The numbers agree to 1 percent."
    command: operator, browser and agy
interface:
  - k3dm_agy_quota_used_ratio, k3dm_agy_quota_resets_at_seconds, k3dm_agy_quota_sample_timestamp_seconds
  - bin/k3dm-dispatch-metrics --agy-usage-cmd
```
