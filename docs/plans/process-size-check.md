# Process-size and PR-efficiency check

**Status:** LANDED — c147fc1f (auto: land 2026-12-21; verify pending); rev 3, 2026-12-20 (Claude): Neon's second review READY WITH FIXES (`docs/reviews/2026-12-20-process-size-check-rev2-neon.md`), all six blocking findings and the smaller ones taken over; intents approved 2026-12-21; with Luna
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve all three (Recommended)" (question card with PS-E1 to PS-E3 in STE wording, read from this spec; an earlier yes the same morning was for a wrong text and does not count)
**Release:** v1.51.1 (was v1.52.0; moved with the branch, operator, 2026-12-23), exception plan outside the 5-plan count (operator, 2026-12-20: "I want to make an exception on this as th will affect how PR or review to be effective. I'd like to see it being implmented rather than wait for next Sunday grooming")
**Source:** `docs/ideas.md` row 2026-12-20 "Monthly process-size check" (operator: "I hope it won't happen in our workflow", then "yes, please")
**Policy answers (operator, 2026-12-20, cards):**
- Placement: "Separate tool now (Recommended)" — a small tool and a make target now; the Engineering Decision Digest plan reads its numbers later and stays as it is.
- Approval source: "Repo docs only (Recommended)" — the tool counts approval lines in `docs/` and **never opens** Claude chat transcripts (`~/.claude/projects/`).
- Run and post: "Make target, monthly Slack (Recommended)" — `make process-size` at any time; on the 1st of each month a LaunchAgent on m4 runs it, saves the report under `docs/process/size/`, and posts a short summary to Slack.
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Child of the exception plan:** A of two. Child B (enforced shared-budget limits: m4 heavy-job lock, GitHub floor for every `gh` caller) added by the operator, 2026-12-20: "can we combine this with the previous request?". Its rider for A (stop when the GitHub budget is low) is Change 2.

## Why

A video on AI agents that grew their own approval bureaucracy (61,435 requests a day) and a chart that put clear rules ahead of no rules, quotas and negotiation. Our own cost is rounds: on 2026-12-20 B1 needed three Neon reviews and four spec pushes, A2a seven Luna corrections, and the operator answered more than a dozen cards. The check makes that visible each month, so the groom can retire rules or move steps into the approval-by-exception trial when process grows faster than output.

## Facts (Claude, m4, 2026-12-20)

- **Ledger:** `${K3DM_WORKTREE_ROOT:-~/.local/share/k3d-manager/worktrees}/ledger.jsonl`, written by `bin/k3dm-codex-dispatch`, read by `bin/k3dm-dispatch-metrics` (`read_ledger`, and `_task_states`, which keys a task by `(version, slug)`). `ts` is epoch seconds. `role` is on `start`, `link` or `close` only, and older reviews have no role, only a slug that starts with `review-`.
- **Approval lines:** the dated header is `**Intent approved:**` (`scripts/lib/spec_intent.py:229`). `**Intent approval words:**` repeats the same approval and is not counted. Review briefs repeat the standing rule and are not counted. Older `**Approval:**` lines have no `operator, YYYY-MM-DD`; they are reported as undated, not guessed.
- **Prototype of the rules below on the real repo and ledger:**

| Month | Rules lines | Approvals | Undated lines (whole history) | Landed | Luna corrections: total, median, mean | Review dispatches |
|---|---|---|---|---|---|---|
| 2026-10 | n/a (file added 2026-11-15) | 79 | 214 | 206 | 71, 0, 0.34 | 0 |
| 2026-11 | 277 | 507 | 338 | 381 | 238, 0, 0.62 | 52 |
| 2026-12 (to the 20th) | 380 | 248 | 442 | 232 | 229, 0, 0.99 | 256 |

  The median is 0 in every month, so the Signal uses the **mean**.
- **GitHub, REST:** for merged PRs 169, 171, 173 and 174 of k3d-manager, `GET repos/R/commits?sha=<head.sha>&since=<created_at>` gave the same commits after opening as the full commit list of the PR (23, 0, 11, 46) and needs fewer pages (PR 173 has 1,209 commits). Reviews of PR 174 include `github-advanced-security[bot]` (a scan) and one `COMMENTED` review for each reply of the PR author; neither is a review round. (gh 2.108.0, m4)
- **Bare dates:** `git rev-list --before=2026-12-10` uses the current time of day; a full time stamp is needed (Neon, proven on this repo).
- **Slack:** `bin/k3dm-slack-notify` reads the message on stdin. Callers replace it in tests through `K3DM_SLACK_NOTIFY_BIN` (`bin/k3dm-power-watch:42`).
- **LaunchAgent:** `launchd` has no `/opt/homebrew/bin` in its `PATH`; `scripts/etc/launchd/com.k3d-manager.test-metrics.plist.tmpl` sets `HOME` and `PATH`.
- **Tests:** `make test-pytest` collects `scripts/tests/bin/test_*.py`, not `scripts/tests/lib/`. Its tripwire fails the run on an unstubbed `gh api`.

## Change

### 1. `scripts/lib/process_size.py` and `bin/k3dm-process-size`

Python 3, standard library only. One function for each source in the library; the CLI only reads arguments and prints.

| Option | Meaning |
|---|---|
| `--month YYYY-MM` | default: the month before today. Not a real month: exit 2. All options are checked before any `git`, `gh` or file access |
| `--repo DIR` | default: the repository that holds the script |
| `--ledger FILE` | default: `ledger.jsonl` under `K3DM_WORKTREE_ROOT` (see Facts) |
| `--out DIR` | default `<repo>/docs/process/size`; created if missing |
| `--dry-run` | print the report, write nothing. With `--post`: exit 2 |
| `--no-github` | no `gh` call at all; PR rows say `not read` |
| `--post` | see Change 3 |

**Month limits:** local time of the machine, from `YYYY-MM-01T00:00:00` (included) to the same of the next month (excluded), with the UTC offset, for all sources. January follows December of the year before.

For the month and the month before:

- **Month commit:** `git rev-list -1 --before=<last second of the month, full time stamp with offset> HEAD` (`--before` includes the given second, so use the end of the month minus 1 second). No commit: rules and approvals are `n/a`.
- **Rules:** from `git show <month commit>:docs/process/rules.md`: number of lines, and headings `^#{2,3} ` outside fenced code blocks. File not there: `n/a`.
- **Approvals:** from `git grep -n -E '^\*\*(Intent approved|Scope addition|Approval):\*\*' <month commit> -- docs/plans docs/bugs` (exit 1 = no match = 0; any other failure = `not read`). Left out: files in `docs/plans/` whose name matches `^review-|-review(-[a-z])?\.md$`, because review briefs repeat the standing approval. Other names with `review` in them (`...-preview-only.md`, `...-review-fixes.md`) are build specs and count. A line counts once for each different month in its `operator, YYYY-MM-DD` texts (any case of `operator`). Lines without such a text are not counted; the report names their number at the month commit of the month.
- **Dispatch:** a task is `(version, slug)`. It is a review when one of its events has role `review` or `verify`, or the slug starts with `review-`. *Landed*: tasks that are not reviews and have a `land` event in the month (several lands in one month count once). *Corrections*: `resume` events of those tasks with `ts` after their last `land` before the month, if there is one, and up to their last `land` in the month: total, median and mean. *Review dispatches*: review tasks with a `start` in the month. No landed task: median and mean are `n/a`. Ledger file missing or not readable: all rows `not read`. Lines that are not JSON objects with a finite number in `ts` (`true` is not a number) are skipped, and the report names their number. Events without a text in `slug` belong to no task.
- **PRs:** repos in a fixed list: `k3d-manager`, `lib-foundation`, `t-rex`, `adversary-checks`, `ai-communication`, `tw-stock-demo` (owner `wilddog64`). Only `gh api` GET:
  1. `repos/R/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=N`, until a page has fewer than 100 items or its last `updated_at` is before the month before. Keep PRs with `merged_at` in one of the two months.
  2. *Hours to merge*: `merged_at` minus `created_at`.
  3. *Commits after opening*: number of items of `repos/R/commits?sha=<head.sha>&since=<created_at>&per_page=100&page=N`.
  4. *Reviews*: items of `repos/R/pulls/<n>/reviews?per_page=100&page=N`, without state `PENDING`, without the PR's author, and without `github-advanced-security[bot]`.

  Every paged call stops at the first page with fewer than 100 items. A page that is not a JSON list is a failure. `user` can be null: such a review counts.

  The report shows, for all readable repos together, the number of merged PRs and the median of 2, 3 and 4 (`n/a` with no PR). If any call for a repo fails or gives no valid JSON, the whole repo is left out of both months and the report names it: `not read: <names>`. If no repo could be read, all PR rows say `not read`, never 0. No retry.

**Report** `<out>/YYYY-MM.md`, also printed: a table with the columns Measure, month before, month, change (`+N%`, `-N%` or `0%`, rounded, or `n/a` when a side is not a number or the month before is 0); the line `Signal: ...`; then notes: undated approval lines, bad ledger lines, repos not read.

**Signal**, first case that applies:
The names are always `approvals`, `rules lines` and `mean corrections`.

1. Landed of either month is not a number: `Signal: not computed (ledger not read)`, with nothing after it.
2. Landed did not rise (`now <= before`) and at least one of approvals, rules lines or mean corrections rose by more than 20%: `Signal: process grows faster than output (<names>)`. "More than 20%" is `now * 5 > before * 6` with `before > 0`, in whole numbers; for the mean, compare `total_now * landed_before * 5 > total_before * landed_now * 6`. A side that is `n/a`, `not read` or 0 before never fires.
3. Else `Signal: no signal`.

In cases 2 and 3, if one of the three could not be compared, the line ends with ` — not compared: <names>`.

### 2. GitHub budget

Without `--no-github`, the first `gh` call is `gh api rate_limit`. If `resources.core.remaining` is below 1000: `GitHub budget low: <n> left, resets <local time>` (`resets unknown` if `reset` is not a number). If the call fails or has no number in `remaining`: `GitHub budget unknown`. Both go to stderr with exit 3; no other `gh` call, no report, no post. This is its own function, so that child B can move it to `scripts/lib/github_floor.py`.

### 3. `--post`

After the report is written, send at most 8 lines on stdin to `${K3DM_SLACK_NOTIFY_BIN:-<repo>/bin/k3dm-slack-notify}`: title with the month; approvals; rules lines; landed tasks; mean corrections; median reviews per PR; the Signal line; the report path, relative to the repo if it is inside it, else the full path. Each number line shows the month before and the month. If the notifier fails: error on stderr, exit 4, the report stays. Without `--post` the notifier is never started.

### 4. Makefile

`process-size` (no `--post`), `process-size-post` (`--post`), `install-process-size`, `uninstall-process-size`, all in `.PHONY`. `MONTH` is optional and reaches the shell only as an exported environment variable in double quotes (`"$$MONTH"`), never as `$(MONTH)` in the recipe text. Use the pattern of `Makefile:72-74` (`ifneq ($(filter ...,$(MAKECMDGOALS)),)`, `export MONTH`, `endif`): `target: export MONTH` does not work in the GNU Make 3.81 of macOS.

`install-process-size` copies `install-test-metrics` (its `sed` fills `{{K3DM_REPO_ROOT}}` and `{{HOME}}`; with `mkdir -p` of `~/Library/LaunchAgents` and `~/Library/Logs`, and `K3DM_AGENT_LOAD=0`). `uninstall-process-size` copies `uninstall-power-watch`, which also honours `K3DM_AGENT_LOAD=0`.

### 5. LaunchAgent `scripts/etc/launchd/com.k3d-manager.process-size.plist.tmpl`

As the test-metrics template, with the same `HOME` and `PATH` and without `K3DM_PUSHGATEWAY_URL`: `/usr/bin/make`, `-C`, `{{K3DM_REPO_ROOT}}`, `process-size-post`; `StartCalendarInterval` Day 1, Hour 9, Minute 0; `RunAtLoad` false; both logs `{{HOME}}/Library/Logs/k3dm-process-size.log`.

It is not a hub agent and not part of machine setup: add `install-process-size|...` and `process-size|...` to `scripts/etc/machine/not-installed.list`, and `process-size` to the list of excluded names in `bin/k3dm-hub-deploy` (the `case` with `webhook-token-rotate|dispatch-stall-watch|dispatch-metrics|power-watch`).

### 6. `docs/process/size/README.md`

What each number means, how to read the Signal line, and the limits: a rebase gives old commits a new date; a force-push hides dropped commits; a reopened PR counts its closed time; an approval dated on the last day of a month but committed after it is in no month; a merge of `main` into a PR branch counts the commits of `main` since the PR was opened; each reply of another reviewer counts as a review; approvals of documents that were moved to a private repository before the month end are missing (tw-stock-demo, 2026-12-20); undated older approvals are not counted.

The tool does not commit the report. Claude commits it with the next docs batch.

## New tests (`scripts/tests/bin/test_process_size.py`)

Every test uses a scratch repo under `tmp_path` (`git init`, made-up documents, `GIT_COMMITTER_DATE` and `GIT_AUTHOR_DATE` set), a made-up ledger, `HOME` under `tmp_path` and `TZ=America/Los_Angeles`, and first asserts that these paths are under `tmp_path`. All tests except T4 and T9 pass `--no-github`. The stub `gh` is a script on `PATH` that logs its arguments and answers from fixed JSON (cut from real answers, host and date in a comment).

- **T1 `test_approvals`:** month: one `Intent approved`, one `Scope addition`, one `Approval`; one line with dates in both months (1 for each); one line with two dates in the month (1). Not counted: `Intent approval words` with a date, a `docs/plans/review-x.md` and a `docs/plans/release-x-review.md` file (a `docs/plans/x-review-fixes.md` file does count), a header in the middle of a line, a file in `docs/reviews/`. One undated `Approval` line is in the notes. Exact counts for both months.
- **T2 `test_rules_at_month_end`:** commits at 23:59:59 on the last day (10 lines) and at 00:00:00 on the 1st (14 lines): the month has 10. Headings: `##` and `###` count; `####` and a `##` inside a code fence do not. A month before without the file: `n/a`, exit 0. Month 2027-01 compares with 2026-12.
- **T3 `test_dispatch`:** landed tasks with 0, 1 and 5 corrections (total 6, median 1, mean 2.0); the same slug in another version with 3 corrections and no land; a correction after the last land; two lands of one task; a task that landed in the month before with 2 corrections and again in the month with 1 (the month counts 1); a review by slug, a review by role only; one bad JSON line, named in the notes. Separate cases: ledger missing gives `not read`; no landed task gives `n/a`.
- **T4 `test_pull_requests`:** exact medians; a PR merged at 2026-12-01T07:59:59Z belongs to November and one at 08:00:00Z to December; two list pages, where the second is needed; the author's reviews, `PENDING` and `github-advanced-security[bot]` do not count, a Copilot review does; one repo where the stub exits 1 is named as `not read` and its PRs are in no number; when all six fail, every PR row says `not read` and no row says 0; a review with `user` null. The stub answers `rate_limit` with 4000. Every logged call is `api` with a path and without `-X`, `--method`, `-f`, `-F` or `graphql`.
- **T5 `test_signal`:** table: approvals +30%, landed equal: fires and names approvals; the same with landed +30%: no signal; exactly +20%: no signal; mean corrections up with an equal median: fires; a value of 0 or `n/a` before: does not fire and is named as not compared; landed not read: not computed.
- **T6 `test_post`:** with `--post` the stub notifier (by `K3DM_SLACK_NOTIFY_BIN`) gets at most 8 lines with the Signal and the path; without it, the stub is not started but the report exists; `--dry-run --post` gives exit 2, no report and no post; a failing notifier gives exit 4 and the report stays.
- **T7 `test_transcripts_never_opened`:** a Python audit hook (`sys.addaudithook`, loaded into the tool's process by a `sitecustomize.py` on `PYTHONPATH`) logs every `open`, `os.listdir`, `os.scandir` and `subprocess.Popen` event with its arguments. `HOME` holds a readable `.claude/projects/x.jsonl` with a dated approval line. The log of the tool's own run must not be empty and must hold the start of `git` and the `open` of the ledger; otherwise the hook was not loaded and the test fails. No logged event names a path under `.claude`, and the counts do not change. The hook opens its log before `sys.addaudithook` and guards against its own events. Positive control: a two-line script under the same hook that lists `.claude/projects` is logged.
- **T8 `test_make_and_dry_run`:** `make -n process-size` and `make -n process-size-post` show the command, `--post` only in the second; `MONTH` = `2026-11; touch <tmp_path>/x` ends with exit 2 before any `gh` call and makes no file `x`. `--dry-run` writes nothing; the same call without it writes the report. `--month 2026-13` gives exit 2. **Never** run `make -n` on an install target.
- **T9 `test_github_budget`:** remaining 999: exit 3, text with 999, one logged call, no report, no post (with `--post`); stub failure on `rate_limit`: exit 3, `GitHub budget unknown`; remaining 1000 (the stub answers `[]` for the lists): report written; `--no-github`: no logged call.
- **T10 `test_install_plist`:** `make install-process-size` with `K3DM_AGENT_LOAD=0` and the scratch `HOME`, with a stub `launchctl` that logs: the plist passes `plistlib`, has Day 1, Hour 9, Minute 0, `RunAtLoad` false, `PATH` with `/opt/homebrew/bin`, no `{{`; `launchctl` was not called. Then `make uninstall-process-size` the same way removes it.

## Files

| File | Change |
|---|---|
| `bin/k3dm-process-size` | new |
| `scripts/lib/process_size.py` | new |
| `scripts/tests/bin/test_process_size.py` | new |
| `scripts/etc/launchd/com.k3d-manager.process-size.plist.tmpl` | new |
| `scripts/etc/machine/not-installed.list` | two entries |
| `bin/k3dm-hub-deploy` | `process-size` in the excluded names |
| `scripts/tests/bin/hub_deploy.bats` | test "P1 launchd table": `process-size` in `expected` and in the list of excluded names |
| `Makefile` | four targets |
| `docs/process/size/README.md` | new |

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| `ledger.jsonl` | writer `bin/k3dm-codex-dispatch`; readers `bin/k3dm-dispatch-metrics`, new `scripts/lib/process_size.py` | new read-only reader; format unchanged |
| `K3DM_WORKTREE_ROOT` | `bin/k3dm-codex-dispatch:11`, `bin/k3dm-dispatch-metrics`, new tool | same meaning |
| `bin/k3dm-slack-notify` (stdin), `K3DM_SLACK_NOTIFY_BIN` | existing callers unchanged; new caller with `--post` | unchanged |
| Keychain `k3dm-slack-webhook` | `bin/k3dm-slack-notify` only | the new tool never reads it |
| `gh api rate_limit` and three REST paths | new reader | GET only |
| LaunchAgent templates | `bin/k3dm-hub-deploy`, `scripts/etc/machine/not-installed.list`, `hub_deploy.bats`, `machine_setup.bats` | one new template, excluded from hub and setup |

## Rules

- `python3 -m pytest scripts/tests/bin/test_process_size.py` green; `ruff check` on the new Python files; `make test-pytest` green; `bats scripts/tests/bin/hub_deploy.bats scripts/tests/bin/machine_setup.bats` green; `shellcheck bin/k3dm-hub-deploy` with no new finding.
- Python standard library only; no network except `gh api` GET calls; `gh` errors are reported, not retried in a loop.
- LF line endings; no secrets in code, tests or report.

## What NOT to do

- Do not open, list or read anything under `~/.claude` (operator policy, 2026-12-20).
- Do not post to Slack without `--post`; do not read the Slack webhook yourself.
- Do not run `make install-process-size` or `make uninstall-process-size` outside T10 (scratch `HOME`, `K3DM_AGENT_LOAD=0`, stub `launchctl`), no real `launchctl`, no `make -n` on install or lifecycle targets.
- Do not change `bin/k3dm-dispatch-metrics`, `bin/k3dm-codex-dispatch`, `bin/k3dm-slack-notify`, the tripwire or the ledger.
- Do not touch `memory-bank/`, do not open a pull request, do not skip hooks.
- If a step cannot be done as written, stop and report which step and why.

## Acceptance

```yaml
must:
  - id: PS-M1
    text: One command gives the month's process numbers next to the month before, with a plain signal line.
  - id: PS-M2
    text: On the 1st of each month the report is saved and a short summary reaches Slack.
must_not:
  - id: PS-N1
    text: The tool opens Claude chat transcripts. (T7; mutants "Path.glob on ~/.claude/projects" and "open inside try/except OSError".)
  - id: PS-N2
    text: A summary is posted without --post. (T6 negative case; mutant "post always".)
  - id: PS-N3
    text: A repo or ledger line that cannot be read is guessed instead of reported. (T3 bad line, T4 "not read"; mutant "skip silently".)
  - id: PS-N4
    text: The tool uses up a low GitHub budget. (T9; mutants "no floor" and "failed rate_limit counts as enough".)
evidence:
  - id: PS-E1
    proves: [PS-M1, PS-N1, PS-N2, PS-N3, PS-N4]
    mode: offline
    intent: On a made-up repo and ledger, the report counts the right approvals, rule lines, Luna corrections and PR rounds, says "process grows faster than output" only when it should, never opens the chat transcripts, stops when the GitHub budget is low, and posts nothing unless asked.
    command: python3 -m pytest -q scripts/tests/bin/test_process_size.py
  - id: PS-E2
    proves: [PS-M1]
    mode: live
    intent: Claude runs "make process-size MONTH=2026-11" on m4 and you read the real November report. The numbers match what you remember of the month.
  - id: PS-E3
    proves: [PS-M2]
    mode: live
    intent: You install the monthly job on m4, and run "make process-size-post" once by hand. A short summary appears in Slack. The job's next run is January 1 at 09:00.
interface:
  - "make process-size [MONTH=YYYY-MM]"
  - "make process-size-post"
  - "make install-process-size / make uninstall-process-size"
```
