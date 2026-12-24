# v1.51.1: Claude sessions side by side on the agent cost dashboard

**Status:** LANDED 2026-12-23, `7f7ec0be`; CS-E2 passed live 2026-12-24 (operator, picture of the row on the hub); CS-E1 offline tested: 317 pytest, 61 bats in both shells, 12 of 12 breakages caught. Claude repaired four points before the land (cost today, the table join, a failure in the new part stops only the new part, exact tests). CS-E2 (live) waits for the next hub deploy.
**Intent approved:** operator, 2026-12-23
**Intent approval words:** "yes" (operator, 2026-12-23, to "Do you approve building both now in v1.51.1, with these tests?"; CS-E1, CS-E2)
**Operator, 2026-12-23:** "are we able to have our daskboard to track Opus 4.8 work?", "and tokens consumption", then "I treat this a bit high pri. I'd like it to happen right now as for on going buildup. we can treat this as a high pri enhancement"
**Release:** v1.51.1, an exception to "bug fixes only" that the operator approved with the words above. The file name has no version, because the milestone check accepts only bug-fix plans for a patch release
**Branch:** `k3d-manager-v1.51.1`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch start`; **Verifier:** Claude
**Risk:** low (read-only numbers, two new panels)

## Goal

The Agent Cost dashboard shows each Claude session of the last 7 days: its name, project, model, tokens, cost and last activity.

## Facts

- `_claude_rollup` (`bin/k3dm-dispatch-metrics:177`) reads one folder, `~/.claude/projects/<k3d-manager>`. Each record has `session`, the SHA-256 of the transcript's path, so a subagent has another value than its parent.
- Paths: `<project folder>/<session uuid>.jsonl`, and `<project folder>/<session uuid>/subagents/….jsonl` for subagents.
- `scripts/etc/projects.list` has the project names and paths. A project's transcript folder is its absolute path with each `/` as `-`.
- 41 sessions were active in 14 days (m4, 2026-12-23). The exporter runs each 15 minutes from the operator's checkout.
- `~/.local/share/k3d-manager/claude-session-names.json` maps a session uuid to a short name: `{"<uuid>": "k3dm"}`. The agent board writes it (outside this repo). It can be missing.

## Change

1. **`bin/k3dm-dispatch-metrics`, new function `_render_claude_sessions`:** for each project in `projects.list` whose transcript folder exists. For k3d-manager use the records that are there already; for each other project call `_claude_rollup` with its own cache file `claude-usage/rollup-<project>.json`.
   Map `session` to the uuid by hashing the paths that exist now; a subagent counts for its parent. Records with no path left count as session `gone`.
2. **Series,** for sessions with activity in the last 7 days:
   - `k3dm_claude_session_tokens{session,project,model,window,kind}`, `window` `today` (local day) or `7d`, `kind` as in `k3dm_dispatch_claude_tokens`
   - `k3dm_claude_session_cost_usd{session,project,model,window}`; no series if the model has no price
   - `k3dm_claude_session_last_active_timestamp_seconds{session,project}`
   `session` is the name from the names file if it matches `[a-z0-9-]{1,24}`, else the first 8 characters of the uuid. Two uuids with one name are added together.
   Only the 12 sessions with the latest activity; the others are added together as `other`.
3. **All existing series stay as they are**, byte for byte. Other projects never enter them.
4. **Dashboard `grafana-dashboard-agent-cost.yaml`,** new row "Claude sessions" at the end: a table (session, project, model, tokens today, tokens 7 days, cost 7 days, last active) and a stacked bar chart, tokens today by session. The description says that tokens include cache reads.
5. **`docs/guides/grafana-dashboards.md`** one section; `CHANGELOG.md` one line.

## Tests (each by this name)

`scripts/tests/bin/test_dispatch_metrics.py`:
1. `test_claude_sessions_split_two_sessions`: two sessions with one model: exact tokens, cost and last activity for each.
2. `test_claude_sessions_subagent_counts_for_parent`.
3. `test_claude_sessions_names`: named, not named, bad name, names file missing or broken, two uuids with one name.
4. `test_claude_sessions_today_and_7d`: around local midnight and at 7 days.
5. `test_claude_sessions_cap_and_other`: 15 sessions: 12 and `other`; the total equals the sum.
6. `test_claude_sessions_other_projects_do_not_change_existing_series`: the output without the new series is byte-equal with and without a second project that has records. Positive control: the new series has that project.
7. `test_claude_sessions_unpriced_model_has_tokens_and_no_cost`.
8. `test_claude_sessions_export_no_text`: a transcript with marked text in the prompt, title, path and tool call: no mark in the output.
9. `test_claude_opus_4_8_has_a_price` (the real price file).

`scripts/tests/plugins/agent_dispatch_dashboard.bats`: 10. `agent cost dashboard has the Claude sessions row`: exact expressions; ids and places do not collide; the panels before it are unchanged.

**Red on pre-fix:** 1 to 8 and 10. 9 is green since the price fix (`docs/bugs/2026-12-23-claude-opus-4-8-has-no-price.md`).

## Mutants (Claude)

M1 subagent not joined → 2. M2 no name check → 3. M3 UTC day → 4. M4 no `other` → 5. M5 other projects added to the old records → 6. M6 cost 0 for an unpriced model → 7. M7 title used as name → 8.

## Files

| File | Change |
|---|---|
| `bin/k3dm-dispatch-metrics` | parts 1 to 3 |
| `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-cost.yaml` | part 4 |
| `scripts/tests/bin/test_dispatch_metrics.py`, `scripts/tests/plugins/agent_dispatch_dashboard.bats` | tests |
| `docs/guides/grafana-dashboards.md`, `CHANGELOG.md` | part 5 |

## Contract readers

- `claude-session-names.json`: writer the agent board's `board-wait` (outside the repo); reader this change only.
- `_claude_rollup` cache `claude-usage/rollup.json`: unchanged. New files `rollup-<project>.json`: writer and reader this change.
- New series: reader the two new panels only.

## What NOT to do

- Do not export a prompt, title, path, full uuid or any other text of a transcript.
- Do not change an existing series, panel or cache file. Do not add a dependency.
- Do not edit `memory-bank/`. Do not push metrics from a test: use `--dry-run` or call the functions.

## Acceptance

```yaml
must:
  - id: CS-M1
    text: Tokens, cost and last activity are shown for each Claude session of the last 7 days, with its name and project.
must_not:
  - id: CS-N1
    text: Text of a session (prompt, title, path, tool call) or its full id reaches the metrics.
  - id: CS-N2
    text: An existing Claude total changes because another project is read.
evidence:
  - id: CS-E1
    proves: [CS-M1, CS-N1, CS-N2]
    mode: offline
    intent: The computer runs the tests with made-up sessions. They show that two sessions with the same model stay apart, that helper agents count for their parent, that no text from a session gets out, and that today's totals do not change.
    command: python3 -m pytest scripts/tests/bin/test_dispatch_metrics.py && bats scripts/tests/plugins/agent_dispatch_dashboard.bats
  - id: CS-E2
    proves: [CS-M1]
    mode: live
    intent: After the next hub deploy, you open the Agent Cost dashboard. You see one line for my session and one line for the Opus 4.8 session, with tokens, cost and the time of the last activity.
interface:
  - "Claude Code transcripts under ~/.claude/projects (read only)"
  - "Grafana dashboard k3dm-agent-cost"
```

## Relation to other plans

`v1.53.0-claude-usage-one-place` (quota, credits) stays as it is; it does not cover sessions. `t-rex agent` shows live work, not cost.
