# Process-size and PR-efficiency check

**Status:** PLANNED — 2026-12-20 (Claude); next: Neon blind review, then intents
**Release:** v1.52.0, exception plan outside the 5-plan count (operator, 2026-12-20: "I want to make an exception on this as th will affect how PR or review to be effective. I'd like to see it being implmented rather than wait for next Sunday grooming")
**Source:** `docs/ideas.md` row 2026-12-20 "Monthly process-size check" (operator: "I hope it won't happen in our workflow", then "yes, please")
**Policy answers (operator, 2026-12-20, cards):**
- Placement: "Separate tool now (Recommended)" — a small tool and a make target now; the Engineering Decision Digest plan reads its numbers later and stays as it is.
- Approval source: "Repo docs only (Recommended)" — the tool counts approval lines in `docs/` and **never opens** Claude chat transcripts (`~/.claude/projects/`).
- Run and post: "Make target, monthly Slack (Recommended)" — `make process-size` at any time; on the 1st of each month a LaunchAgent on m4 runs it, saves the report under `docs/process/size/`, and posts a short summary to Slack.
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Child of the exception plan:** A of two. Child B (enforced shared-budget limits: m4 heavy-job lock, GitHub floor for every `gh` caller) added by the operator, 2026-12-20: "can we combine this with the previous request?". Rider for A, folded in with Neon's findings: the tool reads `gh api rate_limit` first and stops with "GitHub budget low" (exit 3, no report) when core remaining is below 1000.

## Why

A video on AI agents that grew their own approval bureaucracy (61,435 requests a day) and a chart that put clear rules ahead of no rules, quotas and negotiation. Our own cost is rounds: on 2026-12-20 B1 needed three Neon reviews and four spec pushes, A2a seven Luna corrections, and the operator answered more than a dozen cards. The check makes that visible each month, so the groom can retire rules or move steps into the approval-by-exception trial when process grows faster than output.

## Facts (Claude, m4, 2026-12-20)

- Dispatch ledger: `~/.local/share/k3d-manager/worktrees/ledger.jsonl` (written by `bin/k3dm-codex-dispatch:86`, read by `bin/k3dm-dispatch-metrics:929` `read_ledger`). 10,830 lines. Events used here: `start` (`slug`, `ts`, `version`), `resume` (`slug`, `n`, `ts`, `version`), `land` (`slug`, `ts`, `version`, `wait_seconds`). Review dispatches have slugs that start with `review-`.
- Approval lines in docs: `**Intent approval words:**` (528 lines, 208 files dated 2026-12), `**Scope addition:**`, `**Approval:**`, and roadmap `(operator, YYYY-MM-DD` quotes. Each carries `operator, YYYY-MM-DD`.
- `docs/process/rules.md`: 374 lines, 26 `##`/`###` headings.
- Slack: `bin/k3dm-slack-notify` reads the message on stdin and posts through `hermes.slack.post_summary` with Keychain item `k3dm-slack-webhook`.
- LaunchAgent pattern: `scripts/etc/launchd/com.k3d-manager.test-metrics.plist.tmpl` with `StartCalendarInterval`, installed by `make install-test-metrics` (`Makefile:189`), which honours `K3DM_AGENT_LOAD=0`.

## Change

1. **`bin/k3dm-process-size`** (Python 3, standard library only, modular: the reading of each source in its own function in `scripts/lib/process_size.py`, the CLI in `bin/`). `--month YYYY-MM` (default: the month before today, local time); `--out DIR` (default `docs/process/size`); `--dry-run` (print, write nothing); `--no-github` (skip PR numbers, mark them "not read").
   For the month and the month before, it counts:
   - **Approvals:** lines in `docs/**/*.md` that match `**Intent approval words:**`, `**Scope addition:**` or `**Approval:**` and contain `operator, YYYY-MM-DD` with the date in that month. Only files under the repo's `docs/`; never `~/.claude`.
   - **Rules:** the lines and the `##`/`###` headings of `docs/process/rules.md` at the last commit of that month (`git show <sha>:docs/process/rules.md`; the sha from `git rev-list -1 --before=<first day of next month> HEAD`).
   - **Dispatch:** from the ledger, the landed slugs whose `land` is in the month (slugs starting with `review-` excluded), and for them the `resume` events (any month); the median and the total resumes per landed slug; the count of review dispatches (`start` of `review-*` in the month).
   - **PRs:** for the repos in a fixed list in the code (`wilddog64/k3d-manager`, `wilddog64/lib-foundation`, `wilddog64/t-rex`, `wilddog64/adversary-checks`, `wilddog64/ai-communication`, `wilddog64/tw-stock-demo`), the PRs merged in the month, through `gh api` (read-only GET; `gh` from `PATH`): hours from created to merged (median), commits pushed after the PR was created (from the PR's commits, `committedDate` after `createdAt`; median), and reviews submitted (median). A repo that `gh` cannot read is listed as "not read", never guessed.
   It writes `docs/process/size/YYYY-MM.md`: one table with the numbers for the month and the month before, a change column, and one line "Signal:" that says **"process grows faster than output"** when approvals or rules lines or resumes-per-landed rose by more than 20% while landed slugs did not rise, else "no signal". It prints the same table.
2. **`--post`**: after writing, sends a summary of at most 8 lines (the table's key rows and the Signal line, plus the report path) on stdin to `bin/k3dm-slack-notify`. Without `--post`, nothing is sent.
3. **`make process-size`** (`MONTH=YYYY-MM` optional) runs the tool without `--post`; **`make process-size-post`** runs it with `--post` (used by the LaunchAgent).
4. **LaunchAgent** `scripts/etc/launchd/com.k3d-manager.process-size.plist.tmpl`: `StartCalendarInterval` Day 1, Hour 9, Minute 0; runs `make process-size-post` in `{{K3DM_REPO_ROOT}}`; log `{{HOME}}/Library/Logs/k3dm-process-size.log`; `RunAtLoad` false. **`make install-process-size`** and **`make uninstall-process-size`** copy the pattern of `install-test-metrics` (including `K3DM_AGENT_LOAD=0`).
5. The report file is written but **not committed** by the tool; Claude commits it with the next docs batch.

## New tests (`scripts/tests/lib/test_process_size.py`, pytest)

Every test uses a scratch repo (`tmp_path`, `git init`, made-up docs and rules) and a made-up ledger file; assert the fixture paths first.

- T1 approvals: three lines in the month, one in the month before, one in another month, one `**Intent approval words:**` line with no date, one approval-like line outside `docs/` → counts 3 and 1.
- T2 rules at month end: two commits of `rules.md` (10 lines in the month, 14 after it) → 10 lines for the month.
- T3 dispatch: ledger with two landed slugs in the month (0 and 4 resumes), one landed the month before, one `review-x` start and land, one bad JSON line → landed 2, resumes total 4, median 2, review dispatches 1, bad lines reported.
- T4 PRs with a stub `gh` on `PATH` (a script that prints a fixed JSON from a capture in the test, with host and date in a comment): median hours, pushes after open, reviews; one repo where the stub exits 1 → "not read".
- T5 Signal: approvals +30% with landed flat → "process grows faster than output"; approvals +30% with landed +30% → "no signal" (positive control).
- T6 `--post` sends to a stub `k3dm-slack-notify` (records stdin to a file under `tmp_path`); without `--post` the stub's file does not exist; the message has at most 8 lines.
- T7 transcripts never opened: run with `HOME` set to `tmp_path/home` that holds `.claude/projects/x.jsonl`, with the file **and** the folders `.claude` and `.claude/projects` at mode 000 → the run succeeds (a list or a read would fail), and `--dry-run` writes no file under `--out`. Restore the modes in a `finally` so `tmp_path` can be removed.
- T8 `make -n process-size` and `make -n process-size-post` show the expected command line (`--post` only in the second). **Never** run `make -n install-process-size` in a test.

## Files

| File | Change |
|---|---|
| `bin/k3dm-process-size` | new |
| `scripts/lib/process_size.py` | new |
| `scripts/tests/lib/test_process_size.py` | new |
| `scripts/etc/launchd/com.k3d-manager.process-size.plist.tmpl` | new |
| `Makefile` | `process-size`, `process-size-post`, `install-process-size`, `uninstall-process-size` |
| `docs/process/size/README.md` | new: what the numbers mean, how to read the Signal line |

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| `~/.local/share/k3d-manager/worktrees/ledger.jsonl` | writer `bin/k3dm-codex-dispatch:86`; readers `bin/k3dm-dispatch-metrics:929`, new `scripts/lib/process_size.py` | read-only new reader; format unchanged |
| `bin/k3dm-slack-notify` (stdin message) | existing callers unchanged; new caller `bin/k3dm-process-size --post` | unchanged |
| Keychain `k3dm-slack-webhook` | read by `bin/k3dm-slack-notify` only | unchanged; the new tool never reads it |
| LaunchAgent label `com.k3d-manager.process-size` | new | new |

## Rules

- `python3 -m pytest scripts/tests/lib/test_process_size.py` green; `ruff check` on the new Python files; `make test-pytest` green.
- Python standard library only; no network except `gh api` GET calls; `gh` errors are reported, not retried in a loop.
- LF line endings; no secrets in code, tests or report.

## What NOT to do

- Do not open, list or read anything under `~/.claude` (operator policy, 2026-12-20).
- Do not post to Slack without `--post`; do not read the Slack webhook yourself.
- Do not run `make install-process-size`, `launchctl` or `make -n` on install or lifecycle targets.
- Do not change `bin/k3dm-dispatch-metrics`, `bin/k3dm-codex-dispatch`, `bin/k3dm-slack-notify` or the ledger.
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
    text: The tool opens Claude chat transcripts. (T7 with mode 000 on the folders and the file; mutant "list ~/.claude/projects".)
  - id: PS-N2
    text: A summary is posted without --post. (T6 negative case; mutant "post always".)
  - id: PS-N3
    text: A repo or ledger line that cannot be read is guessed instead of reported. (T3 bad line, T4 "not read"; mutant "skip silently".)
evidence:
  - id: PS-E1
    proves: [PS-M1, PS-N1, PS-N2, PS-N3]
    mode: offline
    intent: On a made-up repo and ledger, the report counts the right approvals, rule lines, Luna corrections and PR rounds, says "process grows faster than output" only when it should, never opens the chat transcripts, and posts nothing unless asked.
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
