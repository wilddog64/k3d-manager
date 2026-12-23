# The Agent Cost page says that agy has no quota feed, but agy can report its quota

**Status:** LANDED — e1ad97f9 (k3d-manager-v1.52.0), AQ-E1 proven offline 2026-12-21: 299 pytest, 13 of 13 deliberate errors found; AQ-E2 after the next hub promote
**Priority:** P2 (proposed: Neon reviews can stop without a warning when the quota is empty, as on 2026-12-11)
**Introduced by:** agy release with `agy usage` (1.6.1 has it; first version unknown); the panel text was true when it landed in v1.47.0
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Triage:** v1.51.1 — operator, 2026-12-21: "v1.52.0, as a bug (Recommended)" (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Waiting on:** live check — since 2026-12-21
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve both (Recommended)" (question card with AQ-E1 and AQ-E2, 2026-12-21)
**Prior art:** `docs/plans/agy-quota-dashboard.md` (would estimate the quota), `docs/plans/v1.53.0-model-quota-planning-four-pools.md` (agy rows "unknown"), `docs/bugs/2026-11-29-agent-cost-quota-source-tiles-colour-inverted.md` (same tile, its colour) — read; similarity search not run (Keychain locked)

## What happened

Panel 136 "agy quota source" shows "no source — agy has no quota feed". The value 0 is fixed in the code
(`bin/k3dm-dispatch-metrics:2345`). `agy usage --json` now gives the real quota:
`docs/captures/2026-12-21-agy-usage/agy-usage.json`.

| Pool | Window | Left | Resets |
|---|---|---|---|
| Gemini (Neon, Flash family) | week | 69% | 2026-12-26 19:03 PST |
| Gemini | 5 hours | 100% | 2026-12-21 09:48 PST |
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
   `render()` gets `agy_usage_cmd=""`. New function `_agy_quota(lines, cmd, now, timeout=15)`, called next to `_claude_quota`;
   it returns True when it wrote at least one ratio, else False.
   - Run `[CMD, "usage", "--json"]` as a list, no shell, stdin and stderr `DEVNULL`, in its own process group. Read at most
     256 KiB + 1 byte. Over the time or over the size: KILL the group and collect the child.
   - Accept the answer only when: exit 0, JSON object, `command` and `command.data` are objects, `command.data.groups` is a list.
     A group or bucket that is not an object, or a `buckets` that is not a list, is skipped. A known `id` that comes twice makes the
     whole answer bad (two equal series would make Pushgateway refuse ALL metrics).
   - For each bucket whose `id` is one of `gemini-weekly`, `gemini-5h`, `3p-weekly`, `3p-5h`, and whose `remaining_fraction` is a
     finite number from 0 to 1 and not a boolean, write `k3dm_agy_quota_used_ratio{pool="gemini|claude_gpt",limit="weekly|five_hour",window_minutes="10080|300"}`
     = 1 - `remaining_fraction`. When `reset_time` is an ISO time with a time zone (Python 3.9: `Z` replaced by `+00:00`), also `k3dm_agy_quota_resets_at_seconds` with the same labels.
     Skip every other bucket.
   - With at least one good bucket, write `k3dm_agy_quota_sample_timestamp_seconds` = `now`.
   - On any failure write no `k3dm_agy_quota_*` line. Print one fixed line on stderr: `agy quota read failed: <word>`:
     `missing` = program not found or not executable; `timeout`; `exit` = exit code not 0; `size` = too long;
     `json` = not JSON, wrong shape, a known `id` twice; `empty` = no good bucket.
     Never print the program's own output.
2. `_quota_source_metrics`: `k3dm_quota_source_present{agent="agy"}` is 1 when `_agy_quota` returned True, else 0.
   New last parameter with a default: `agy_present=False` (tests call the function with three arguments, `test_dispatch_metrics.py:5466`, `:5519`).
3. `bin/k3dm-codex-dispatch:252` passes `--agy-usage-cmd "${K3DM_AGY_USAGE_CMD-agy}"`; an empty variable turns the reading off.
   `Makefile:648` passes the same (with `$$`), but with `DRY_RUN=1` it passes `"$${K3DM_AGY_USAGE_CMD:-}"`, so a dry run starts agy only when asked.
4. Agent Cost dashboard:
   - Panel 136: the same query as panels 134 and 135, with `agy` and `k3dm_agy_quota_sample_timestamp_seconds` (a stopped exporter
     leaves old numbers in Pushgateway; the tile must say so). Mapping 0 = `no reading — agy did not answer`, 1 = `fresh`,
     2 = `stale (over 2 h)`. Colours: 0 red, 1 green, 2 orange. Description `Reads agy usage --json with each metrics run.`
   - New gauges at y 99, x 0, 6, 12, 18, each h 8, w 6, copied from "Codex weekly limit" (value, reset time, colours), plus
     `"noValue": "no data"`: id 137 "agy Gemini weekly limit",
     138 "agy Gemini 5h limit", 139 "agy Claude/GPT weekly limit", 140 "agy Claude/GPT 5h limit".
5. `docs/guides/grafana-dashboards/k3dm-agent-cost.md`: the new gauges, what a missing value means, and the off switch; "no structured quota feed" goes.

## Files

| File | Change |
|---|---|
| `bin/k3dm-dispatch-metrics` | 1, 2 |
| `bin/k3dm-codex-dispatch` | 3, one line |
| `Makefile` | 3, one line |
| `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-cost.yaml` | 4 |
| `docs/guides/grafana-dashboards/k3dm-agent-cost.md` | 5 |
| `scripts/tests/bin/test_dispatch_metrics.py` | tests 1 to 6 |
| `scripts/tests/bin/codex_dispatch_metrics.bats` | test 9 |
| `scripts/tests/bin/codex_dispatch_project.bats` | `setup` exports `K3DM_AGY_USAGE_CMD=""` (it uses the real metrics program) |
| `scripts/tests/plugins/agent_dispatch_dashboard.bats` | tests 7 and 8; existing asserts below |

Existing asserts in `agent_dispatch_dashboard.bats` that change, and only these: the id lists at `:506` and `:508` and the count at `:513`
(120 to 124); the list of new panels at `:526`; the exempt list at `:1020`; query, text and mapping of panel 136 at `:1525`, `:1535`, `:1538`;
the phrase at `:1576` (now `agy usage --json`).

## Tests

A stub `agy` in a scratch folder prints a copy of `agy-usage.json` (host and date in a comment). No test runs the real agy.

1. Good answer: four used ratios (0.3096822500228882, 0, 0, 0), two reset times, the time stamp, source 1.
2. Table of failures. Each row: no `k3dm_agy_quota_*` line, source 0, exit 0 of a `--dry-run`, all other metrics unchanged, the exact stderr
   line, and a marker file that proves the stub ran (not for `missing`). Rows: exit 1 with text on stderr (`exit`); not JSON, a JSON list,
   `command` a text, no `groups`, a known `id` twice (`json`); over 256 KiB (`size`); no groups inside the list (`empty`); no program (`missing`).
3. Stub that sleeps and starts a child, `timeout=1`: `timeout` line, the run ends, and the child is gone.
4. Bad buckets are skipped, the good one stays: `remaining_fraction` true, false, "0.5", -0.1, 1.1, NaN, missing; unknown `id`; bucket that is
   a text; bad `reset_time` and one without a time zone keep the ratio and drop the reset line.
5. A made-up address in the output is neither in the metrics nor in our stderr, two cases: failure (stdout and stderr, exit 1: line `exit`), and
   a good answer with the address in `response`, `description` and an unknown `id` (the four ratios are there).
6. Without `--agy-usage-cmd`, a stub `agy` first in `PATH` is not started (it would write a marker file); with it, the marker exists.
7. Dashboard: ids 137 to 140, positions, queries by `pool` and `limit`; ids stay unique over all dashboards.
8. Panel 136: query, texts and colours for 0, 1 and 2.
9. `make -s -n dispatch-metrics` with and without `DRY_RUN=1` (this target only prints one line; it is not a lifecycle target), and
   `schedule-metrics` with a stub metrics program: arguments with the variable not set (`agy`) and empty (empty).

## What NOT to do

- Do not estimate, keep or repeat an old reading. Do not read files under `~/.gemini`.
- Do not change the Claude or Codex readers, tiles 134 and 135, or the token charts.
- Do not run the real `agy` in a test. Do not commit or push.

## Contract readers

| Contract | Readers and writers | What changes |
|---|---|---|
| `k3dm_quota_source_present{agent="agy"}` | writer `bin/k3dm-dispatch-metrics:2345`; readers panel 136, `test_dispatch_metrics.py:2636`, `:5421`, `agent_dispatch_dashboard.bats:1538` | can be 1 now; both Python asserts stay true, because the default reads nothing; the BATS asserts change as listed under Files |
| `k3dm_agy_quota_*` | new; ratio and reset time: panels 137 to 140; time stamp: panel 136 | new |

## Acceptance

```yaml
must:
  - id: AQ-1
    text: The Agent Cost page shows how much of each agy pool is used in the week and in 5 hours, and when it resets.
must_not:
  - id: AQ-N1
    text: A failed reading shows as 0 % or 100 % used, or stops the other metrics.   # tests 2, 3, 4, 8
  - id: AQ-N2
    text: Text from agy, for example an account name, gets into metrics or logs.   # test 5
  - id: AQ-N3
    text: A test or a dry run starts the real agy when nobody asked for it.   # tests 6, 9
evidence:
  - id: AQ-E1
    proves: [AQ-1, AQ-N1, AQ-N2, AQ-N3]
    kind: offline
    intent: "Claude uses a stand-in for agy. The page gets the right four numbers. A failed reading shows no number. No text from agy gets into the metrics or the log."
    command: pytest and bats named above, red on the old code, mutants - used and left swapped, failure writes 0, output passed on, double id accepted, dry run starts agy
  - id: AQ-E2
    proves: [AQ-1]
    kind: live
    intent: "After the next hub promote, you open Agent Cost and compare the four agy gauges with the Models and Quota page in agy. The numbers agree to 1 percent."
    command: operator, browser and agy
interface:
  - k3dm_agy_quota_used_ratio, k3dm_agy_quota_resets_at_seconds, k3dm_agy_quota_sample_timestamp_seconds
  - bin/k3dm-dispatch-metrics --agy-usage-cmd
```
