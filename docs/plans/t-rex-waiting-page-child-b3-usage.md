# t-rex waiting page, child B3: tokens and limits

**Status:** LANDED — 6ec5e81e (auto: land 2026-12-19; verify pending); 2026-12-19 (Claude); Neon's review folded in, all 8 findings (`docs/reviews/2026-12-19-trex-page-child-b3-neon.md`); intent approved 2026-12-19
**Parent:** `docs/plans/t-rex-waiting-page.md` ("Tokens per model", "Date, time and limit resets in the banner"; enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head (child B2b landed, `9aee2491`)
**Worker:** Luna via `bin/k3dm-codex-dispatch`; **Verifier:** Claude
**Risk:** low to medium (reads Claude's own session files, which hold whole conversations; only numbers and a model name may leave them)
**Proof of outside behaviour:** section "Measured"
**Intent approval words:** "Approved" (operator, 2026-12-19, to "Do you approve this check for tokens and limits on the t-rex page, so Luna can build it when a slot is free?"; B3-E1)
**Intent approved:** operator, 2026-12-19

## Goal

Operator, 2026-12-18: "if we can provide token consumption for each model on the top banner"; "top for coordnator like you. other can be on show on the agent status"; "might add a datetime stamp and 5-hour/weekly tokens reset".
This child gives the numbers; the page (child C) draws them. B3 is split: the short exchange per agent is child B3b, the events for the bar are child B3c. Neither is part of this one.

## Measured (m4, 2026-12-19 about 15:50 PST, Claude Code, read only)

| Fact | Consequence |
|---|---|
| One answer of Claude stands on several lines of its session file, each with the same `usage`: 1,964 lines, 785 answers in one file. Added up: 12.6 million tokens today; counted once per `message.id`: 4.1 million. No id had two different values, none stood in two files | Count each `message.id` once |
| Reading every main session file touched today (115 MB in 24 hours) took 0.08 to 0.14 s | No stored running count is needed; this replaces that line of the parent plan |
| Limits file `/tmp/claude/statusline-usage-cache.json`: owner is the operator, mode 0644, 31 s old; `five_hour` and `seven_day` hold `utilization` (number) and `resets_at` (ISO time with offset); more than 30 other keys, among them account and spending data | Take these four values and nothing else |
| `codex_usage` in the ledger is cumulative per `session` (`input` includes `cached_input`); `agent_usage.usage.input_tokens` is without `cache_read_tokens`, per round, and has no model | Two different rules, below |

## Change

1. **New `scripts/lib/trex_usage.py`** with pure functions and one `collect(now, ...)`, and **new `bin/k3dm-trex-usage`**, which prints one JSON list of objects and exits 0. Paths come from parameters with these defaults: ledger as in `trex_projects.py` (`K3DM_WORKTREE_ROOT`), sessions `~/.claude/projects`, limits `${STATUSLINE_CACHE_DIR:-/tmp/claude}/statusline-usage-cache.json`.
2. **Limits** (one object):

```json
{"kind": "limits", "read_ts": 1797724000, "five_hour": {"state": "ok", "used": 5, "resets_ts": 1797735600}, "seven_day": {"state": "ok", "used": 16, "resets_ts": 1798149600}}
```

   - Open with `O_NOFOLLOW` and `O_NONBLOCK`; it must be a regular file, owned by this user, at most 256 KB. `read_ts` is the file's modification time.
   - `state`, first that fits: `no_data` (file or value missing, damaged, not a finite number from 0 to 1000, no time with an offset; `true` is not a number; a modification time more than 60 s in the future), `reset` (`resets_ts` is not after `now`), `old` (file older than 600 s), `ok`.
   - `used` is the value rounded to a whole number. With `no_data` and `reset`, `used` is null: an old percentage is never given for a new period. With `no_data`, `resets_ts` is null too. `read_ts` is null when the file is missing or refused. Each of the two limits has its own state.
3. **Coordinator** (one object per model, most tokens first, at most five; or one with `state: "no_data"` and null values when the folder cannot be read):

```json
{"kind": "coordinator", "state": "ok", "model": "claude-opus-5-5", "new_input": 3407567, "output": 687614, "since_ts": 1797667200}
```

   - Files `<sessions>/<project>/<session>.jsonl` only (not `subagents/`), regular files, no links, changed since midnight in m4's local time. The project folder is checked without following links; a file is opened with `O_NOFOLLOW` and `O_NONBLOCK` and must be a regular file. A folder or a file of today that cannot be read gives `no_data` for the coordinator, never a smaller number. Only lines of `type` `assistant` with a time since midnight count.
   - Each `message.id` counts once over all files; if its values differ, the highest of each of the three fields; the model is that of the first line. `input_tokens` and `output_tokens` must be there, a missing `cache_creation_input_tokens` is 0. A line without an id, with a damaged time, or with a number that is not an integer of at least 0 (`true` is not one) is left out.
   - `new_input` = `input_tokens` + `cache_creation_input_tokens`; text read again from the cache is not counted.
   - A last line that is still being written is skipped without an error. Read line by line; a line over 20 MB is skipped. When the files of today are together over 1 GB, or reading takes longer than 4 s: `state: "no_data"`, never a partial number.
   - No answer today: `state: "ok"`, `model` null, both numbers 0. `since_ts` is today's local midnight, also with `no_data`. Order: `new_input` + `output`, highest first, then the model name.
   - The model name is checked **raw**, before any cleaning or cutting: a string of 1 to 60 characters that as a whole matches `[A-Za-z0-9._\[\]-]+`; anything else is `other`. (Cleaning first would make a short, valid-looking name out of a long text.)
4. **Workers** (one object per dispatch started or resumed in the last 14 days):

```json
{"kind": "worker", "version": "v1.51.0", "slug": "trex-waiting-page-b2b-luna", "state": "ok", "model": "gpt-6-luna", "new_input": 302093, "output": 93218}
```

   - Codex: per `session` the highest `input` − `cached_input`, and the highest `output`; sessions of one dispatch are added up. agy: the rounds (`run`) are added up, the last event per `run` counts; `thinking_tokens` is already part of `output_tokens`: never add it. `model` is that of the newest `start` or `resume` that names one, in `model` or else `worker_identity.model` (a `resume` has only the second); null, empty and `unknown` name none; then that of the newest `codex_usage`, else null; checked as in 3.
   - Numbers are integers of at least 0 (`true` is not one), `cached_input` at most `input`, `session` a non-empty text, `run` at least 1. A usage event that breaks this counts as missing.
   - A dispatch is `version` + `slug`. A new `start` for the same pair begins at zero. The 14 days are counted from the newest `start` or `resume` of the dispatch; its earlier rounds then count in full.
   - `state` comes from the newest of `start`, `resume`, `codex_exit`, `agent_exit` (as `bin/k3dm-codex-dispatch:1900` does), not from the place of the usage event: the exit is written before the usage, and `usage-backfill` can add a usage line at any later time.
     `start` or `resume`: `running`, with the numbers of the rounds before, both null when there are none. An exit: `ok` when that round has its usage (Codex: a `codex_usage` after the newest `start` or `resume`; agy: an `agent_usage` with the same `run`), else `no_data` with null values,
     also when earlier rounds have numbers, because their sum would be too small and look complete.
   - Damaged ledger lines are skipped; a ledger that cannot be read gives one object `{"kind": "worker", "version": null, "slug": null, "state": "no_data", "model": null, "new_input": null, "output": null}`.
5. **Errors.** The command catches every error; it never prints a path, file content or a traceback, also not to stderr.
6. **`bin/k3dm-trex-source`** runs the new command beside the others (limit 8 s; one more worker in the pool; `--offline` is not passed on). A worker's numbers go on its own item `dispatch/<version>/<slug>` as `tokens: {"state", "model", "new_input", "output"}`; a dispatch item without a match gets `tokens: null`; no other item gets the field, `waiting/dispatch/…` neither. The match is on the raw `version` and `slug`, before `cap_id`.
   Limits and coordinator go into a new top-level field `usage: {"limits": {…}|null, "coordinator": […]}` without `kind`. When the command fails, `usage` is `{"limits": null, "coordinator": []}` and one item `source-error/usage` in the style of the others appears. When the file `bin/k3dm-trex-usage` does not exist: the same empty `usage`, `tokens: null`, and no error item, as for papercut.
   All items and fields that exist today stay as they are.

## Files

| File | Change |
|---|---|
| `scripts/lib/trex_usage.py` | new |
| `bin/k3dm-trex-usage` | new, executable |
| `bin/k3dm-trex-source` | change 6 |
| `scripts/tests/bin/test_trex_usage.py` | new |
| `scripts/tests/bin/test_trex_source.py` | only what change 6 needs: the new field in the two exact key comparisons (`:52`, `:305`) |
| `docs/howto/operator-waiting-queue.md` | the new command and fields |

## New tests (`test_trex_usage.py`; every path under `tmp_path`, checked first; the clock is a parameter)

1. `test_an_answer_counts_once` — an answer on three lines, one id in two files, two models, differing values for one id; control: two ids with equal numbers count twice. Every answer has `cache_creation_input_tokens` (counted) and `cache_read_input_tokens` (not counted), both different from 0. Seven models: five objects in the right order, a tie included. `since_ts` is local midnight.
2. `test_only_today_and_only_main_sessions` — lines of 23:59:59 yesterday and 00:00:00 today in local time (zone set in the test, also on the two days of the year when the clock changes); a file under `subagents/`; a linked file; a user line with a `usage` field: only today's main answers count.
3. `test_damaged_session_lines` — half a last line, no JSON, no id, a bad time, `true`, a negative number, a text number: left out, the good line still counts; a sessions folder, a project folder or one file of today that cannot be read: `no_data`; a linked project folder is not followed; a named pipe `x.jsonl` does not hang; no answer today: zeros with `ok`; over the size limit (limit given as a parameter) and over the time limit: `no_data`, not a partial number.
4. `test_nothing_but_numbers_leaves_a_session` — session lines whose text, project folder, session id, `cwd` and branch hold canary words, and three model names: a canary with a right-to-left mark (made with `chr()`, so the file holds no hidden character), a canary of 5,000 plain letters, a canary with a space: no canary in the output of the command or in its error output; the model is `other`.
5. `test_limits_states` — one case per state and per border (age 600 and 601 s; `resets_ts` equal to `now`), the two limits in different states; an old file **and** a reset time in the past: `reset`; a file of another owner (the owner check gets the user id as a parameter); a modification time 61 s in the future; a value `true`, `NaN`, −1, "5"; a link, a named pipe (must not hang), a folder, a file over 256 KB; canaries in the other keys never appear.
6. `test_codex_rounds_are_differences_not_sums` — three rounds of one session (cumulative), then a new session, then a new `start` for the same slug; a `resume` that names another model only in `worker_identity`, and one with `unknown`.
7. `test_agy_rounds_are_added` — two rounds, one of them written twice; thinking not added; model from `start`.
8. `test_running_and_missing_usage` — first round running: null; second round running: the first round's numbers and `running`; ended without usage: `no_data`, also in round 2 when round 1 has numbers; a backfilled usage line after a `resume`: still `running`; a dispatch started 15 days ago and resumed today: all rounds count; an older dispatch than 14 days: absent; damaged ledger lines; no ledger.
9. `test_source_puts_tokens_on_the_right_item` — the real `k3dm-trex-source` with stub commands: tokens on the matching dispatch only, also when two versions have the same slug; `usage` filled; command fails: the error item, `usage` empty and all other items unchanged; command missing: no error item, `tokens: null` on dispatch items only.

Mutants for the verifier: B3-a every line counted, red on 1; B3-b UTC day, red on 2; B3-c `subagents/` read, red on 2; B3-d partial number at the limit, red on 3; B3-e model name not checked, red on 4; B3-f `old` before `reset`, red on 5; B3-g old percentage kept after the reset, red on 5; B3-h Codex rounds added up, red on 6; B3-i cached input counted, red on 1 and 6; B3-j missing usage gives 0, red on 8; B3-k match by slug only, red on 9; B3-l whole limits file passed on, red on 5; B3-m unreadable file skipped, red on 3; B3-n state from the place of the usage line, red on 8; B3-o `unknown` taken as a model, red on 6; B3-p no limit of five models, red on 1; B3-q owner not checked, red on 5.

## Contract readers

- Ledger events `start`, `resume`, `codex_exit`, `agent_exit`, `codex_usage`, `agent_usage`: written by `bin/k3dm-codex-dispatch`; read only.
- `/tmp/claude/statusline-usage-cache.json`: written by `~/.claude/statusline.sh:259`; read only.
- Output of `bin/k3dm-trex-source`: t-rex v0.0.1 ignores unknown fields (t-rex `docs/source-protocol.md`, "Forward compatible"); child C will read the new ones.
- `clean` (`scripts/lib/chat_questions.py:25`): used, not changed.

## Rules

Standard library only. `make lint-python` clean. All existing tests pass. LF endings. No change outside `## Files`. Tests never read the real `~/.claude`, `/tmp/claude` or ledger.

## What NOT to Do

- No text, path, project name, session id or account value from a session file or the limits file in the output, in an error message, in a log or in a test.
- No network call, no login file, no Keychain, no model call. Nothing is written anywhere.
- No prices and no share of the limit per project: the weights are not published.
- Do not commit with `--no-verify`. Do not change `memory-bank/`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`. No PR.

## Definition of Done

- [ ] Changes 1-6, nine tests green, existing tests green, lint clean; report the files changed and the run time of `bin/k3dm-trex-usage` (numbers only).

## Acceptance

```yaml
must:
  - id: M1
    text: The page's data says how many tokens Claude used today per model, how much of the 5-hour and weekly limits is used and when they reset, and what each agent used for its task.
must_not:
  - id: N1
    text: Anything but numbers, times, states and a model name leaves a session file or the limits file.
    red_on_prefix: new behaviour; mutants B3-e and B3-l red on tests 4 and 5
  - id: N2
    text: A missing, old or partial source looks like a small number or zero.
    red_on_prefix: new behaviour; mutants B3-d, B3-g and B3-j red on tests 3, 5 and 8
  - id: N3
    text: The same tokens are counted more than once.
    red_on_prefix: new behaviour; mutants B3-a, B3-h and B3-i red on tests 1 and 6
evidence:
  - id: B3-E1
    proves: [M1, N1, N2, N3]
    kind: offline
    how: "the nine tests, the existing tests and mutants B3-a..B3-q, run by Claude; plus one run on m4's real files, compared with an independent count written by Claude"
    intent: "Claude shows with tests and with today's real numbers that the token counts and limits are right, that missing data says 'no data' instead of zero, and that nothing from your conversations gets into the page's data except numbers and model names."
interface:
  - "bin/k3dm-trex-usage"
  - "bin/k3dm-trex-source: field usage; field tokens on dispatch items"
```
