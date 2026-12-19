# t-rex waiting page, child B2b: why a step is red

**Status:** DRAFT rev 1 — 2026-12-19 (Claude); blind review next, then intents
**Parent:** `docs/plans/t-rex-waiting-page.md` ("Error hint on red"; enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head, after child B5 (`t-rex-waiting-page-child-b5-urgent-bugs.md`) has landed: both change `trex_projects.py`
**Worker:** Luna via `bin/k3dm-codex-dispatch`; **Verifier:** Claude
**Risk:** medium (shows parts of logs; one new read-only network call)
**Proof of outside behaviour:** `docs/captures/2026-12-19-ci-failure-logs/README.md` (`gh` 2.107.0, ten real failed jobs)
**Intent approved:** pending

## Goal

Operator, 2026-12-18: "and if I hover the red, it will provide hint for what error (maybe a few line of error trace)". For every red step `bin/k3dm-trex-projects` gives what failed, when, and at most six lines of the log.
The page (child C) draws the box.

## Change

1. **New `scripts/lib/trex_error_lines.py`**, two pure functions:
   - `clean_log(text)`: remove the byte order mark, GitHub's time stamp at the start of a line, escape sequences (CSI and OSC) and carriage returns, **then** `scrub_credentials` and `tildify_home` on the **whole** text. In this
     order, because a colour code inside a token would hide it from the filter. Nothing is cut before the filter has run.
   - `pick(text) -> {"lines": [...], "recognised": bool}` on cleaned text, first rule that finds something:
     a. bats: each `not ok …` with the `# ` lines that follow it, at most two each;
     b. pytest: each `FAILED …`, or, when there are none, the `E   …` lines;
     c. none: the last non-empty lines before the first `##[error]`, or of the text when there is none; `recognised` false.
     At most 6 lines, 160 characters each, every line through `clean`. In a. and b., when there are more failures than fit, the last line is `and N more failures`.
2. **CI.** `_ci` keeps for a failed commit also `failed_jobs`: id, name and `completed_at` of at most two failed check runs, newest first, only those whose `app.slug` is `github-actions` (others have no job log).
   `_read_repo` then fetches each log with the deadline it already has:
   `gh api --allow-escape-sequences repos/<origin>/actions/jobs/<id>/logs`. The id must be a positive integer. Text over 5 MB is not used.
   **Once per job:** `entry["ci_why"][<id>]` in the cache file holds the result of `pick`, never the log, and is used as long as that job is the failed one; a failed fetch is tried again after 10 minutes. `--offline` uses the cache only.
3. **Landing refused.** Reason `tests`: the file in `validation`; reason `fast-gate`: `land-fast-gate.log` in the run folder. The resolved path must lie inside that run's own folder
   (`<worktree root>/<version>/<slug>.run/`), be a regular file and be at most 5 MB, else no lines. Other reasons have no log; they get one fixed sentence: `scope` "It changed files that are not in its plan.", `rebase` "It no longer fits
   on the branch.", `target_diverged`, `target_rewritten`, `target_moved_during_land` "The branch changed meanwhile.", `hidden_text` "It holds hidden characters.", anything else "No details recorded."
4. **Worker stopped with an error:** "The worker stopped with code N." No lines from its log: it quotes whole files.
5. **Output:** a step with `state: failed` gets `why`, all other steps get none:

```json
"why": {"what": "test (3)", "ts": 1797698545, "text": null, "lines": ["not ok 7 rollback names a commit …", "#   `run ! git …' failed"], "recognised": true, "read": "ok"}
```

   `read` is `ok`, `none` (there is nothing to show) or `unknown` (it exists but could not be read). `text` holds the fixed sentence of 3 and 4. For a failed `build` step with two failed jobs, `what` names both and the lines of the newer
   job come first, three each.
6. A `waiting` step is not an error and gets no `why`; the page says so itself.

## Files

| File | Change |
|---|---|
| `scripts/lib/trex_error_lines.py` | new |
| `scripts/lib/trex_projects.py` | `_ci`, `_read_repo`, cache field, passing the result on |
| `scripts/lib/trex_steps.py` | `why` on failed steps |
| `scripts/tests/bin/test_trex_error_lines.py` | new |
| `scripts/tests/bin/test_trex_projects.py` | `FakeRunner` answers the logs call; the list of copied files; nothing else |
| `scripts/tests/bin/test_trex_source.py` | the list of copied files only |
| `docs/howto/operator-waiting-queue.md` | "Facts per repo": the new field |

## New tests (`test_trex_error_lines.py`)

1. `test_real_logs_give_the_failure` — the three files in `docs/captures/2026-12-19-ci-failure-logs/`, with the byte order mark (`\ufeff`, removed from the files) put back in front at run time: bats names test 64 and its failed command; pytest names `test_project_legacy_open_history`; setup gives the `E: Failed to fetch` line with
   `recognised: false`. None gives only "Process completed with exit code".
2. `test_secret_never_leaves_the_log` — fake values of the filter's kinds (GitHub, Vault, Slack, AWS, a private key over several lines, `password=`), plain, split by a colour code, behind a time stamp, and crossing column 160: no part longer than
   6 characters of any value in the result or in the cache file. Control: the same line without a secret is shown.
3. `test_limits` — 30 failures: 6 lines, the last `and N more failures` with the right N; a line of 5,000 characters: 160; control characters and right-to-left marks are gone.
4. `test_failed_ci_log_is_fetched_once` — two runs: one `gh` call for the log; a new failed job: one more; a failed fetch: `read: unknown`, no second call within 10 minutes, one after it; `--offline`: none; the argument list holds `--allow-escape-sequences`.
5. `test_other_apps_and_bad_ids_are_not_fetched` — a failed check of another app, id `0`, id `"1/../../x"`: no call, `read: none`.
6. `test_refused_landing_reads_only_its_own_run_folder` — `validation` inside the folder: lines; outside, through `..`, through a link, a folder, over 5 MB: no lines, `read: unknown`; each fixed sentence; worker exit code 4.
7. `test_only_failed_steps_have_why` — done, running, waiting, pending, unknown: no field; every field that existed before is unchanged.
8. `test_slow_log_does_not_hold_the_others` — a log that takes longer than the deadline: the other repos are complete, this one has `read: unknown`.

Mutants for the verifier: BL-a filter after the cut, red on 2; BL-b filter before the colour codes are removed, red on 2; BL-c no cache, red on 4; BL-d flag left out, red on 4; BL-e path not checked, red on 6; BL-f app not checked, red on 5; BL-g whole log
stored in the cache, red on 2; BL-h `why` on every step, red on 7; BL-i only the `##[error]` line, red on 1.

## Contract readers

- `projects.json` (cache): written and read by `trex_projects.py` only; a cache without `ci_why` is valid.
- Output of `bin/k3dm-trex-projects`: passed on by `bin/k3dm-trex-source:80-90`, `:204`; child C will read it.
- `land_refused` in `ledger.jsonl`: written by `bin/k3dm-codex-dispatch:1584-1713`; read only.
- `scrub_credentials`, `tildify_home` (`scripts/lib/webhook/redact.py`), `clean` (`scripts/lib/chat_questions.py:25`): used, not changed.

## Rules

Standard library only. `make lint-python` clean. All existing tests pass. Test secrets are made at run time from parts, so no file holds something that looks like a real one. LF endings. No change outside `## Files`.

## What NOT to Do

- No model call and no rewritten text. No log text in an error message, the cache, the ledger or Slack. No lines from a worker's own log.
- Do not change `redact.py`. Do not commit with `--no-verify`. Do not change `memory-bank/`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`. No PR.

## Definition of Done

- [ ] Changes 1-6, eight tests green, existing tests green, lint clean; report the files changed and the run time of `bin/k3dm-trex-projects --offline`.

## Acceptance

```yaml
must:
  - id: M1
    text: A red step says what failed, when, and shows up to six lines that name the failure, for CI and for a refused landing.
must_not:
  - id: N1
    text: A password, token or key from a log reaches the output or the cache.
    red_on_prefix: new behaviour; mutants BL-a, BL-b and BL-g red on test 2
  - id: N2
    text: A file outside the run's own folder is read.
    red_on_prefix: new behaviour; mutant BL-e red on test 6
  - id: N3
    text: The same log is fetched at every refresh, or a slow one holds up the other repos.
    red_on_prefix: new behaviour; mutant BL-c red on test 4, test 8
  - id: N4
    text: A reason that could not be read looks like "no error".
    red_on_prefix: new behaviour; tests 4 and 6 ask for unknown
evidence:
  - id: BL-E1
    proves: [M1, N1, N2, N3, N4]
    kind: offline
    how: "the eight tests, the existing tests and mutants BL-a..BL-i, run by Claude; plus the ten real failed logs of 2026-12-19 through clean_log and pick, read by Claude"
    intent: "Claude shows with tests and with real failed builds that a red step tells you in a few lines what went wrong, and that passwords and tokens in a log are removed before anything is shown or stored."
interface:
  - "bin/k3dm-trex-projects [--offline]: field why on failed steps"
```
