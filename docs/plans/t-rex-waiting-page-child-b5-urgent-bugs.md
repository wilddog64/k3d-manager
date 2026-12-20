# t-rex waiting page, child B5: open P0 and P1 bugs per repo

**Status:** LANDED — a731ac80 (auto: land 2026-12-19; verified offline by Claude, 18 of 18 breaks red); 2026-12-19 (Claude); Neon's review folded in (`docs/reviews/2026-12-19-trex-page-child-b5-neon.md`); intent approved 2026-12-19, dispatched
**Parent:** `docs/plans/t-rex-waiting-page.md` ("Open P0 and P1 bugs on the page"; enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head
**Worker:** Luna via `bin/k3dm-codex-dispatch`; **Verifier:** Claude
**Risk:** low (read-only, local files only, no network call, no new process, no file written)
**Prior art:** children B1 and B2 (same module and tests); `scripts/lib/urgent_bugs.py` (session start), `scripts/lib/hermes/urgent_bug_reminder.py` (Slack)
**Intent approval words:** "approved" (operator, 2026-12-19, to "Do you approve this check for the urgent bugs on the t-rex page, so Luna can start building it?"; B5-E1)
**Intent approved:** operator, 2026-12-19

## Goal

Operator, 2026-12-19: "yes, also t-rex might need these too.." and "if P0, P1 or any critial events happen they should be red and blinking"; "once event resolved then it should stop, and become green (resolved)".
Today `bin/k3dm-trex-projects` says per repo only that a P0 or P1 bug is open (`scripts/lib/trex_projects.py:370-375`). It must say which ones, how old they are, what they wait for, whether a fix is running, and which
were closed in the last day. The page (child C) draws it; this child only delivers the data.

## Change

1. **New `scripts/lib/trex_bugs.py`**, `collect(root, names, events, worktree_root, now) -> (by_repo, ok)`. `events=None` means that the ledger could not be read (`trex_projects.collect` passes it when `ledger_read_ok` is false);
   an empty list is a ledger without events. It uses `urgent_bugs.parse_bug` (change 3) for every file in `docs/bugs/`, `trex_projects._bug_owners` for
   the repo (a bug can belong to two) and `urgent_bugs.fix_states` (change 3) for the fix. It does not parse a status, priority or waiting word itself, so the page, the session start and Slack cannot disagree.
   "Today" is the local date of `now`.
2. **Open builds come from the ledger events that `trex_projects.collect` has already read**, not from a new `k3dm-codex-dispatch open` process (`--offline` must start none). Rules exactly as in `_read_ledger`
   (`:257-291`): started, no `land`, `abandon` **or `close`** event for that version and slug; last role not `review` or `verify`. Each row has `version`, `slug`, `role`, `exited`, `exit_rc` (the event's field is called `exit`), as
   `fix_states` expects. `resume` after an exit means running again. Do not use `dispatch_overlap.open_build_tasks`: it does not know `close`.
3. **`_fix_states` gets a structured twin.** Move its body to `fix_states(root, rows, worktree_root, docs)`, which returns `{"state": "none|running|finished|failed|unknown", "slug": str|None}` per path; the
   text function formats that result. The session-start text stays byte for byte the same.
   Also `parse_bug(name, text, today)`, which returns the same fields plus `closed: bool`; `parse_urgent_bug` calls it and still returns `None` for a closed bug. The hook may run on the system's Python 3.9: no newer syntax.
4. **New fields per repo** in the output of `bin/k3dm-trex-projects` (nothing else changes; readers ignore unknown fields):

```json
"bugs": {"read": "ok",
  "open": [{"file": "2026-12-10-x.md", "priority": "P0", "age_days": 9, "waiting_on": "scheduled run", "fix": {"state": "none", "slug": null}}],
  "more": 0, "no_priority": 0,
  "resolved_read": "ok",
  "resolved": [{"file": "2026-12-19-y.md", "priority": "P0", "resolved_ts": 1797697000}]}
```

   - `open`: only P0 and P1; P0 first, then oldest first, unknown age first within its priority; at most 30, the rest counted in `more`.
   - `waiting_on`: the fixed words, or `not stated`, or `invalid`, as `parse_urgent_bug` returns them. `age_days`: a number or null.
   - `no_priority`: open bug files of this repo without a valid priority, counted only.
   - `resolved`: P0 and P1 files that are closed now and whose build landed in the last 24 hours: a `land` event with its `ts`, the bug file found as `_fix_states` finds it (the run's `spec` file, or a
     bug named in that spec's header). Newest first, at most 10. A bug that is open again is only in `open`. A bug closed by hand, without a build, is not listed: there is no time to show.
     One row per bug, with its newest landing. `ts` must be a number with `0 <= now - ts <= 86400`; older landings are dropped before any file of theirs is opened. Landings of `review` or `verify` runs do not count.
   - If any bug file cannot be read, or the folder is missing or empty: `read` **and** `resolved_read` are `"unknown"` and all lists are empty, never a partial list.
   - If only the ledger cannot be read: `read` stays `"ok"` and `open` is complete, every fix is `unknown`, `resolved` is empty and `resolved_read` is `"unknown"`.
   - Every text passes `clean`; a file name that is not plain letters, digits, `.`, `_`, `-` is shown as `<unsafe file name>`.
5. The check `bugs` in `promote.checks` keeps its rules and its text.

## Files

| File | Change |
|---|---|
| `scripts/lib/trex_bugs.py` | new |
| `scripts/lib/trex_projects.py` | call it, add the field |
| `scripts/lib/urgent_bugs.py` | `fix_states`, `parse_bug` (change 3) |
| `scripts/tests/bin/test_trex_bugs.py` | new |
| `scripts/tests/bin/test_trex_projects.py` | only the list of files copied into the scratch folder (`:706-711`) |
| `scripts/tests/bin/test_trex_source.py` | only the list of files copied into the scratch folder (`:355-360`) |
| `docs/howto/operator-waiting-queue.md` | "Facts per repo" (`:20-27`): the new fields |

## New tests (`test_trex_bugs.py`; scratch root, fake ledger events, no network)

1. `test_open_urgent_bugs_are_listed_per_repo` — P0, P1, P2, a closed P0, a bug of two repos: content and order as in change 4; the P2 and the closed one are absent; another repo gets an empty list with `read: ok`.
2. `test_list_agrees_with_session_start` — the same folder of 12 varied files given to `render_urgent_bugs` and to `collect`: same names, priorities, ages, waiting words and fix states.
3. `test_fix_state_from_ledger_events` — running, exited 0, exited 1, resumed after an exit, landed, closed, a review run, two builds of which one runs: `running`, `finished`, `failed`, `running`, `none`, `none`, `none`, `running`.
4. `test_resolved_needs_a_landing_in_the_last_day_and_a_closed_status` — 23 h 59 min: listed; 24 h 1 min: not; landed but still open: only in `open`; reopened: only in `open`; a P2: not; two landings of one bug: one row with the newer time; a landing without a number as `ts`: not.
5. `test_unreadable_input_is_unknown_not_empty` — bad bytes in one file; missing folder; empty folder; `events=None`: as in change 4; `events=[]`: fixes `none` and `resolved_read: ok`. Control: the same input repaired gives `ok` and the list.
6. `test_long_lists_are_cut_and_counted` — 33 open: 30 and `more: 3`, all P0 kept; 12 resolved: 10.
7. `test_unsafe_text_does_not_reach_the_output` — a file name with a control character and one with `<b>`.
8. `test_offline_still_starts_no_process_and_old_fields_are_unchanged` — `collect(offline=True)` of `trex_projects` with a runner that fails on any call, and with `subprocess.run` and `subprocess.Popen` replaced by functions that fail; every field that existed before equals the result before the change (a stored sample).
9. `test_session_start_text_is_unchanged` — the text of `render_urgent_bugs` for the folder of test 2 equals a stored sample made with the code before the change.

Mutants for the verifier: B5-a closed bugs listed, red on 1; B5-b owner ignored, red on 1; B5-c review runs count as a fix, red on 3; B5-d resume ignored, red on 3; B5-e no 24 h limit, red on 4; B5-f landed but open shown as resolved, red on 4;
B5-g read error gives an empty list with `ok`, red on 5; B5-h `more` always 0, red on 6; B5-i own process for the open builds, red on 8; B5-j a closed run counts as a fix, red on 3; B5-k `resolved_read` stays `ok` for an unreadable ledger, red on 5.

## Contract readers

- Output of `bin/k3dm-trex-projects`: `bin/k3dm-trex-source:80-90`, `:204` passes the rows on unchanged (`test_trex_source.py`); child C will read them; fields are only added.
- `urgent_bugs._fix_states`, `parse_urgent_bug` (both stay): readers `scripts/lib/urgent_bugs.py` (session-start hook `.claude/hooks/urgent-bugs.sh`) and `scripts/lib/hermes/urgent_bug_reminder.py`; text unchanged (test 9).
- `ledger.jsonl`: written by `bin/k3dm-codex-dispatch`; read only.

## Rules

Standard library only. `make lint-python` clean. The existing tests pass; in `test_trex_projects.py` and `test_trex_source.py` only the copied-file lists grow. Reading all bug files (about 1,500) adds about 0.1 s; report it if it is more than 0.5 s. LF endings. No change outside `## Files`.

## What NOT to Do

- No network call, no new process, no cache change, no write. No page code, no alert, no colour or blinking here. Do not copy parsing rules into the new file.
- Do not change `memory-bank/`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`. Do not commit with `--no-verify`. No PR.

## Definition of Done

- [ ] Changes 1-5, nine tests green, existing tests green, lint clean; report the files changed and the run time of `bin/k3dm-trex-projects --offline` before and after.

## Acceptance

```yaml
must:
  - id: M1
    text: Each repo's open P0 and P1 bugs are listed with age, waiting word and fix state, the same as at session start.
  - id: M2
    text: A P0 or P1 bug whose fix landed in the last day, and that is closed, is listed as resolved.
must_not:
  - id: N1
    text: Bugs that could not be read look like "no bugs".
    red_on_prefix: new behaviour; mutants B5-g and B5-k red on test 5
  - id: N2
    text: The page and the session start disagree about which bugs are open or being fixed.
    red_on_prefix: new behaviour; mutants B5-a, B5-c, B5-d and B5-j red on tests 1 and 3
  - id: N3
    text: A bug is called resolved while it is still open.
    red_on_prefix: new behaviour; mutant B5-f red on test 4
evidence:
  - id: B5-E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    how: "the nine tests, the existing tests and mutants B5-a..B5-k, run by Claude; plus one run on the real bug list compared by hand with the session-start text"
    intent: "Claude shows with tests and with today's real bug list that t-rex gets the same urgent bugs as your session start and Slack, each with its age and whether a fix is running, and that a bug turns 'resolved' only after its fix has landed and the bug is closed."
interface:
  - "bin/k3dm-trex-projects [--offline]: field bugs per repo"
```
