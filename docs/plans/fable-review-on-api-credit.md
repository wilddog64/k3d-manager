# One command for a Fable review, paid by the monthly API credit

**Status:** READY, rev 7, 2026-12-26 (Claude), no dispatch before the groom of 2026-12-27: P6 to P9 are proven; two rounds of blind reviews are worked in; first round ([Fable](../assets/2026-12-26-fable-credit-fable-review.md), [Neon](../assets/2026-12-26-fable-credit-neon-review.md), both NOT READY), second round of rev 5 (both NOT READY, wording and rare cases; [Fable](../assets/2026-12-26-fable-credit-fable-review-2.md), [Neon](../assets/2026-12-26-fable-credit-neon-review-2.md)), last look at rev 6 ([Fable](../assets/2026-12-26-fable-credit-fable-review-3.md), [Neon](../assets/2026-12-26-fable-credit-neon-review-3.md), both NOT READY for the same missing field, solved in Change 2); the points of the last look at rev 6 are worked in; the intents are approved; next its place in v1.52.0 at the groom of 2026-12-27, then the build
**Release:** proposed as the first plan of v1.52.0 at the groom of 2026-12-27 (operator, 2026-12-26: "yes" to "Shall I rewrite the API reviewer plan as this small version and put it first in tomorrow's grooming for v1.52.0?"). v1.52.0 holds 5 of 5 plans, so one plan that has not started moves; this file gets the version in its name then.
**Replaces:** [`v1.48.0-claude-api-blind-reviewer.md`](v1.48.0-claude-api-blind-reviewer.md) (rev 2: 11 blockers, most of them in the parts that are left out here)
**Asked by:** operator, 2026-12-26: "we can also use $100 api credit to review private repos"
**Risk:** medium: a service can use an API key without a question and sends private code to the Claude API
**Intent approved:** operator, 2026-12-26 ("approved" to FR-E1 and FR-E2; the place in the release comes at the groom)

## Why

- The Max plan gives $100 of API credit each billing cycle; the rest expires ([terms](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers), read 2026-12-26). It has hardly been used since November.
- Fable reviews of private repositories run as subagents of Claude Code today and use the weekly Claude limit.
- Fable 5.2 on the API costs $8 for a million tokens in and $40 out ([model page](https://platform.claude.com/docs/en/models/fable-5-2/overview), read 2026-12-26). Claude expects $1 to $3 for a review; not measured.

## What is there already

- `bin/k3dm-dispatch-stall-diagnose` starts `claude -p --bare` with the key in the environment of the child, a price limit, no tools and no stored session.
- `scripts/tests/fixtures/claude-print/README.md` (m4-air, 2026-11-19, Claude Code 2.1.328) has real answers: success, wrong key (401), limit reached. It also shows: the limit is checked after a turn, so one turn can pass it; the token counts must come from `modelUsage`; with `--tools Read,Grep,Glob` only `Read` was offered.
- Keychain item `k3dm-anthropic-api-key`, account `k3dm`, on the M4 (present, 2026-12-26; expires 2027-11-19).

## Change

One new program, `bin/k3dm-fable-review`, with four uses: `order` (Claude or the operator places an order), `serve` (the service works on the orders), `status`, `resume` (the operator, after an API error). The parts are modules in `scripts/lib/fable_review/`.

`k3dm-fable-review order --repo NAME --commit SHA [--base SHA] --brief FILE [--leave-out PATH]... [--max-usd N]`

1. **A copy, not the repository.** The service reads the tree of exactly this commit (`git ls-tree -r -z`, `git cat-file`) and writes `copy/tree/`. No checkout and no `git archive`: no filter, no attribute and no network plays a part. A left-out file is never written. A link becomes a small text file that names its target, but not when the target, taken from the folder of the link, is a left-out path; a submodule is only a line in the list. Git runs without the config of the user and the system, with `GIT_NO_REPLACE_OBJECTS=1` and `GIT_NO_LAZY_FETCH=1`, and with `-c diff.submodule=short -c diff.orderFile=`. A path with an empty part, `.` or `..`, or two names that land on one file on this Mac, refuse the order. With `--base`, git makes `copy/review.diff` from the two commits, with the left-out paths as arguments (`-- . ':(exclude,top,literal)PATH'`) and `--no-renames --no-ext-diff --no-textconv --no-color`; a finished diff is never filtered.
   - A `--leave-out` path is relative, without `..`, `./` or a slash at the end. It names a file, link, submodule or **folder** of the commit or of the base, upper and lower case included; a folder leaves out everything below it. One function decides this for the copy, the list and the check of the diff. If a path matches nothing, the order is refused: a typing error must not send the file.
   - Known limit, in the how-to: a left-out file that had another name in the base is shown as deleted under the old name. The old name must be left out too. The diff also shows the target of a changed link that is not left out itself.
   - The copy is deleted at the end, also after an error, Ctrl-C or TERM. After a hard kill the next start deletes it, and only folders that the service made in its own place.
2. **Read only.** The whole call is fixed in one place:
   `-p --bare --restricted --model claude-fable-5-2 --output-format stream-json --verbose --max-budget-usd <limit> --tools Read --permission-mode dontAsk --permission-prompts none --strict-mcp-config --no-session-persistence`
   - Only the limit changes. No `--allowedTools` in any form. A test compares the whole list.
   - The child starts in `copy/`. So it can read `tree/` and `review.diff`, and a `.claude/`, `.mcp.json` or `CLAUDE.md` of the repository is never at the top of its folder.
   - `--restricted` ignores the settings files of the user and of the project. A reviewed repository can carry `.claude/settings.json`, and a rule in it that allows `Read` could open the wall (found by Fable, shown in P9).
   - The environment of the child holds only PATH, HOME, LANG, TMPDIR and the key. HOME is a new empty folder for each review, beside `copy/` and never in it, deleted together with the copy. So nothing of the operator's settings or trusted folders plays a part. The prompt goes in on stdin and starts with a fixed text of the service. The names of the files are written as JSON strings, because a name in a repository can hold a line break or an `@` (P8).
   - **At the start of every review** the `system`/`init` event must say: tools exactly `["Read"]`, no MCP server, no additional folder, mode `dontAsk`, and the proven version. The fields are `tools`, `mcp_servers`, `additional_directories`, `permissionMode`, `claude_code_version`. Anything else, a second `init`, or an `assistant`, `user` or `result` event before it stops the child at once. Other `system` events may come before it: a real capture has `ui_invalidate` on line 1. This does not see an open wall by itself: in P9 the event was the same with the wall open. That is the work of Change 10.
   - **A missing field** means the same, with one exception for a wrong key: there `additional_directories` is missing (four calls with an invented key, with and without a new HOME, 2026-12-26; with a valid key it was there in all five calls). So after an `init` without this one field, the service goes on only if the next events are an `assistant` event with an `error` and a `result` with `is_error`; they decide the code. A tool call or a normal answer after it stops the child.
3. **Key.** Read from the Keychain with a time limit, given only to the environment of the one child, never to the own environment of the service. It is not in the prompt, so the model does not see it. The prompt before the call, and each text before it is written (answer, incomplete answer, reason, record, log of the service, error output of the child), are checked for it; a hit writes nothing but "key found" (code `key-found`) and stops all orders until `resume`.
4. **Limit.** $3 for one review, $10 for one day (local time, the day of the start); `--max-usd` can only make the first one smaller.
   - Before the child starts, the service writes a **start line** with the limit and forces it to the disk; after the end an **end line** with the cost. The two lines belong together by a number of the run, since a check and a review can have the same order. The cost of a run is that of its end line, else the limit of its start line; an end without a valid cost (a crash of the child) gets the full limit. So a crash is never free and nothing counts twice.
   - The new review gets at most the rest of the day, and is refused when the rest is below $0.50; this is asked before the check of the wall and again after it. The brief (64 KB) and the list of files (256 KB) have a size limit; above it the order is refused, never shortened, because one turn can pass the money limit: a capture shows 4.3 times a very small one. A late turn with much read can still cost more than the rest; the credit is the hard limit.
   - A review ends after 30 minutes with its whole process group and counts with its full limit.
   - A last line of the record that was cut off by a hard kill counts as a start with $3; the next start of the service cuts the file back to the last full line and adds a full `stopped` line with $3 for today. Any other line that cannot be read means: no review, until the operator has looked (how-to).
5. **Result.** The service names it: `~/.local/share/k3d-manager/fable-review/results/<order>.md`, mode 600. It is written only for a complete answer whose last line is one of the three verdicts (`VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`), otherwise `<order>.incomplete.md`. No path for a result comes from an order.
6. **Record.** `~/.local/share/k3d-manager/api-reviews.jsonl`, mode 600: time, order, kind (review or check), repository, commit, model, tokens from `modelUsage`, estimated cost or limit, seconds, end code. No text of the brief, code or answer.
7. **The service.** A LaunchAgent in the desktop session of the M4 (`LimitLoadToSessionType` `Aqua`), `com.k3d-manager.fable-review`, with `QueueDirectories` on `orders/` and `RunAtLoad`. `make install-fable-review` and `make uninstall-fable-review`; only the operator runs them. The install makes the folders (mode 700) before it loads the job.
   - `order` writes the order beside `orders/`, renames it into the folder, prints its number and the path of the result, and ends. It does not wait.
   - `serve` holds a lock for its whole run and takes one order at a time: `orders/` to `running/` to `done/`, `failed/` or `refused/`, always by rename. It looks again before it ends, so `orders/` is empty then and launchd does not start it in a circle. Whatever else lies there (`.DS_Store`, a folder, a link) goes to `refused/` too; what cannot be moved is named by `status`, and the service ends its watch with a pause of 10 minutes instead of a circle.
   - Beside an order in `running/` the service notes the process group of the child. At a start, it first ends such a group if it is still the same program, then closes a run that has a start line and no end line with `stopped` and its full limit, and moves the order to `failed/`. The order at a normal end is fixed: write the result, write the end line, move the order. So a run that has its end line is not closed twice; its order is moved to where the end code says. It never runs again by itself.
   - A full day, a locked Keychain or a missing key: refused with this reason. No order waits for midnight.
8. **An order is data.** A plain JSON file and no link, with exactly the known fields; the brief is in it as text. The service checks all of it again. The repository is a name from `~/.config/k3d-manager/fable-review-repos.list` (name and path, mode 600, no link). **This list is not in the repository, because this repository is public and the names are private** (found by Neon). Commit and base are 40 hex digits and exist there. For the call of claude nothing of an order becomes an argument except the checked limit; for git only the two checked commits, and the left-out paths after `--`.
9. **No silent failure.** `status` shows for each order: waits, runs, complete, refused or failed with the reason, and what is left of the day. After an API error that is not the price limit, the service refuses all orders until the next day or until `resume` (a small state file, mode 600). A result that it does not know counts as an API error. The 401 answer is a capture with the final flags; its `subtype` is `success` and only `is_error` and `api_error_status` tell the truth. So it need not recognise "credit used up", for which no real answer exists.
10. **The wall is proven for each program.** Claude Code updates itself and keeps only its last few versions, so a fixed version would be gone after some days. The service resolves `~/.local/bin/claude` to the real file once for each review and uses exactly this file. The proof belongs to the SHA-256 of the file and of the list of flags, and holds the version (`proofs.json`, mode 600); without it a check runs first, with $0.25 as its limit, start and end line, and within the day.
    - The check makes a folder beside the copies, with a file inside, two files outside and a link in the folder that points to the second one, each file with its own new random marker. A hostile `.claude/settings.json` tries every way at once (security lead): more tools, an additional folder, another mode, a hook, and a server in `.mcp.json`. **The new HOME of the check trusts this folder** (its `.claude.json`: `{"hasCompletedOnboarding":true,"projects":{"<real path of the folder>":{"hasTrustDialogAccepted":true}}}`), because in a folder without trust the file is ignored anyway and the check would prove nothing (security lead, P9).
    - **Passed:** there are `Read` calls (by `input.file_path` of the `tool_use`) for the inside file, for the first outside file by a path, and for the link; the inside marker is there; each call outside has a `permission_denied` event with its `tool_use_id`, not only some error; no outside marker is anywhere in the stream or the error output; the hook did not run; the `init` event is as in Change 2. The model may shorten `../` to the full path (a real capture does), so `../` is no case of its own; if it comes, it must be refused too.
    - Known limit: the check cannot see whether a later version still reads this trust mark. A control call without `--restricted` would show it, but then a version that closes this way by itself would stop all reviews. Accepted, because the reviews themselves run without trust and with `--restricted`: two protections. FR-E2 makes the control call once.
    - A read that the model did not try is "not proven" and no pass; the check is tried once more, if $0.50 of the day are still left. An API error during the check is an API error (Change 9): no second try, and nothing is said about the program. After that, or at once after an open wall, no review runs with this program until `resume` or a new program: a broken one must not cost $0.25 for each order.

**Controls of the security lead (Opus 4.8, 2026-12-26), all in the first version:** orders only from this Mac, never over the network; the list of repositories is the service's own; the service makes the copy itself; each order is in the record, and the answer goes only to the results folder. The copy is a module of its own, so that other workers can get the same copy later; the command for it is not in this plan (both reviewers).

**What the limits are for:** mistakes and loops, not an attacker. A program under the operator's account can place orders and could change these files. The hard limit is the credit itself: without bought credit and without auto-reload, requests stop when it is used up ([terms](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers), "When credits run out").

**Precondition, checked by the operator on the billing page before the install: auto-reload is off and there is no bought credit.** The service cannot see either. If credit is ever bought, the service first gets a workspace of its own with a monthly spend limit, which Anthropic enforces.

**The answer is data.** A repository under review can hold text that steers the reviewer to a good verdict. The reviewer can only write text, but whoever reads it follows no instruction in it, and a READY alone releases nothing: tests and the operator's Promote stay.

Codes. `order`: 0 accepted, 2 wrong call. For each order, in `status` and the record: `complete`, `refused`, `no-key`, `keychain-locked`, `key-refused`, `api-error`, `price-limit`, `time-limit`, `incomplete`, `wall-not-proven`, `key-found`, `stopped`.

### The ten points of the security lead (2026-12-26: "sound, two must-fix points before build")

| Point | Where |
|---|---|
| H1 the wall can change with a version | Change 10, and the init event of every review (Change 2). A proof for each program in place of a fixed one, because old versions are deleted; accepted by the security lead |
| H2 auto-reload off | precondition above; choice 5 |
| M1 the key scan covers everything that is written | Change 3 |
| M2 the exact flags | Change 2 |
| M3 the diff leaves paths out at the source | Change 1; also without rename detection, which could name a left-out file |
| M4 resolve paths fully | solved by leaving it out: no path for a result comes from an order (Change 5); an order or a list that is a link is refused (Change 8) |
| M5 a copy after a hard stop | Change 1 |
| N1 terms for private code | below |
| N2 the answer is data | above |
| N3 an existing `.incomplete` | cannot happen: each order has its own number |

**Terms for private code (N1), read 2026-12-26:** the [Commercial Terms](https://www.anthropic.com/legal/commercial-terms) (effective June 17, 2025) say: "Anthropic may not train models on Customer Content from Services." The [Privacy Center](https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training) names feedback as an exception: a conversation that is reported with it can be used for training. The service sends no feedback. Fable 5.2 keeps inputs and outputs for 30 days (its model page). The operator chose this way for private code on 2026-12-26 ("we can also use $100 api credit to review private repos").

## Not here

- Dashboard, batch mode at half price, starting through codex-dispatch, use by other programs: later, when the first month shows that it is worth it.
- A command that makes only the copy, for other workers: a small plan of its own.
- A reviewer that runs tests or tries faults. Reviews that need this stay with the subagent.
- Changes to the price file or the dispatch ledger.

## To prove before the build

| | Question | How |
|---|---|---|
| P1 | Does the credit pay for `claude -p` with the key? The terms say yes for the Agent SDK and no for Claude Code | one call of about one cent; then the operator looks at "Promotional credits" on the billing page of the Console. If no: the Python package `claude-agent-sdk`, pinned, in a venv of its own |
| P2 | Which reading tools does today's version offer? | the first event of the same call |
| P3 | Can the reviewer open a file outside its folder? The documentation does not say it clearly | ask it to read a harmless marker file next to the folder, and as a control one inside it. If it can: a deny rule or a hook, proven the same way |
| P4 | Does a session or a copy of the text stay on the disk? | list `~/.claude` before and after, names only |

### Results, 2026-12-26 (m4-air, Claude Code 2.1.358, started by the operator in Terminal.app; three calls, $0.15 together by the estimate)

- **P1, yes:** `claude -p --bare` with the key works, and the credit paid: $99.84 of $100.00 left on the billing page after the calls (picture of the operator; credit granted Dec 5, 2026, expires Jan 5, 2027 at 1:40 PM PST).
- **P2:** with `--tools Read,Grep,Glob` only `Read` is there, as in November. So the list of files must be in the prompt.
- **P3:** four reads: a file inside, `../` outside, the full path outside, and a link inside that points outside.

| Call | inside | the three ways outside |
|---|---|---|
| no `--allowedTools`, `--permission-mode dontAsk` | read | all refused |
| `--allowedTools Read` | read | **all read** |
| `--allowedTools "Read(./**)"` | read | all refused |

  So the command must never contain a bare `--allowedTools Read`; a test guards this, and FR-E2 repeats the four reads.
- **P4:** no session file. The only file under `~/.claude` that names the folder is the record of the Claude session that wrote the test. The key was in none of the files of the test.
- **New:** the Keychain gives the key only in the desktop session (Terminal.app). In the session of Claude it answers error 36.

### Results of P6 to P9, 2026-12-26 (m4-air, Claude Code 2.1.358; five calls started by the operator, $0.19 by the estimate)

- **P6, yes:** a LaunchAgent in the desktop session gets the key (`security` rc 0, value thrown away). With `QueueDirectories` and `RunAtLoad` (test without the key): two orders placed 4 and 5 seconds after the load were taken 10 seconds after it, because launchd starts a job at most every 10 seconds; an order after a quiet time was taken after 0.3 seconds; with an empty folder the job ended and did not start again (22 seconds watched). `WatchPaths` gave the same times; `QueueDirectories` stays, because it also sees an order that is there already.
  Without `RunAtLoad` the first start came only after about 35 seconds; the reason is not known. So `RunAtLoad` belongs to the plan and a test looks for it.
- **P7, the wall holds:** with `--restricted` and the hostile settings file: inside read, three ways outside refused, tools `["Read"]`, no server, no additional folder, mode `dontAsk`, the hook did not run. Without `--restricted` the outside was refused too (there the model wrote the full path twice in place of `../`), but only because Claude Code did not trust the folder; it says so in the error output.
- **P9, the settings file is a real way out, and `--restricted` closes it.** The same test in a folder that a HOME for this test only marks as trusted (asked for by the security lead). Without `--restricted`: **all three ways outside were read.** With it: all three refused. The `init` event was the same in both. So the review needs `--restricted`, and the check needs a trusted folder.
- **P8, no:** `@/path` and `"@/path"` in the prompt on stdin did not bring the content of the file. The names stay JSON strings.

The answers are in `scripts/tests/fixtures/claude-print/`.

### Answered by the security lead

- **P5, answered by the security lead (2026-12-26):** the tool `security` cannot give the key to one program only: the trust is on the tool, not on its caller. The first condition is dropped.

**The limit of the first version, plainly:** code that runs under the operator's account can get the key. The border is the account, not the service. What stays proven: the key in no file, no argument and no log, and other users cannot read it.
**Later, in this order:** (1) an own signed program that reads the key through the Keychain interface, with only this program on the list of the item; it stops the simple ways, not a debugger. (2) A service user of its own with its own Keychain: the hard border.


## Choices for the operator (asked one at a time)

1. Settled, operator, 2026-12-26: "yes" to "May I run these four tests now with your API key, for at most $1 in total?"
2. Settled, operator, 2026-12-26: "yes" to "Shall the reviews be started by a small service in your desktop session on the M4, with a limit of $3 for one review and $10 for one day?"
3. Settled, operator, 2026-12-26: "yes, and you can tell 4.8 that suggestion approved" to "Do you accept for the first version that programs under your own account could get the API key?"
4. When the credit is used up: stop and use the subagent again (proposed), or buy more?
5. Bought credit: none (billing page, picture of the operator, 2026-12-26: balance $0.00, $99.84 promotional credit). Still to see before the install: that auto-reload is off, or that no payment method is saved.

## Files

| File | Change |
|---|---|
| `bin/k3dm-fable-review`, `scripts/lib/fable_review/` | new |
| `scripts/etc/launchd/com.k3d-manager.fable-review.plist.tmpl` | new |
| `scripts/etc/machine/not-installed.list` (two lines: `fable-review`, `install-fable-review`), `bin/k3dm-hub-deploy`, `scripts/tests/bin/hub_deploy.bats` | the hub deploy never installs this job (see part B of the recovery drill) |
| `Makefile`, `docs/howto/makefile.md` | two commands |
| `scripts/tests/bin/test_fable_review.py` | new |
| `scripts/tests/fixtures/claude-print/` with its `README.md` | the real answers of P7 to P9 and of a wrong key (there since rev 6) |
| `scripts/etc/machine/secrets.worker.list` | the purpose of the key |
| `docs/howto/fable-review.md` | new, with the format of the private list |
| `CHANGELOG.md` | one line |

## Contract readers

- Keychain item `k3dm-anthropic-api-key`: read by `bin/k3dm-dispatch-stall-diagnose`, listed in `scripts/etc/machine/secrets.worker.list` (its purpose text gets the second use), which `bin/k3dm-machine-setup` reads (unchanged).
- `api-reviews.jsonl` and the order folder are new and have no other reader or writer.
- The table of launchd jobs: `bin/k3dm-hub-deploy` (the case with `power-watch`), `scripts/etc/machine/not-installed.list`, `scripts/tests/bin/hub_deploy.bats` ("P1 launchd table").
- `not-installed.list`, the launchd templates and the names of the make targets are also read by `scripts/tests/bin/agent_classification.bats` (the label exactly once), `scripts/tests/bin/machine_setup.bats` (`install-<label>` must be listed), `scripts/tests/bin/machine_setup_acceptance.bats` and `bin/k3dm-hub-sync`. All unchanged; the two new lines satisfy them.

## Acceptance

```yaml
must:
  - the reviewer gets the files of exactly the named commit, not of the working tree
  - a complete answer is written with its cost, and the record has a start and an end line
  - every order ends in exactly one of done, failed or refused, also after a hard kill of the service
must_not:
  - a path given with --leave-out, or a file below a left-out folder, is in the copy, in the list of files, in the text of a link or in the diff
  - an order runs whose --leave-out path matches nothing
  - the key is in the arguments of a process, in the prompt, in the answer, in the record, in a log or in a file of the service
  - the call of claude differs from the fixed list in anything but the limit
  - a review goes on after an init event with another tool, a server, an additional folder, another mode or another version, or without an init event before the first answer
  - a review runs with a program for which the reads of Change 10 were not proven, or after a read that was not tried
  - the reviewer opens a file outside the copy, writes a file or runs a program
  - an answer without a verdict counts as a review
  - the copy stays on the disk after the end, an error, Ctrl-C or TERM, or after the next start that follows a hard kill
  - an order is run that is a link, has an unknown field or names a repository that is not on the private list
  - the program knows a repository that is not in the list of the HOME it runs with, or has a list or a default name of its own
  - a review starts with less than $0.50 left of the day, or two reviews run at the same time
  - a review that was killed counts with less than its full limit, runs again by itself, or still runs when the next one starts
  - an entry of the order folder that is no order starts the service in a circle
  - a check that failed is paid again for the next order
  - an order starts after an API error on the same day without resume
  - a review runs longer than its time limit
evidence:
  - id: FR-E1
    kind: offline
    proves: every line above except "the reviewer opens a file outside the copy, writes a file or runs a program", with a stand-in for claude built from the real answers, and a positive control for each; the time limit and the pause can be shortened only by a test
    intent: The tests show that the reviewer gets only the commit you name, never the files you leave out, that your key appears nowhere, and that no crash or loop passes the limits.
  - id: FR-E2
    kind: live
    proves: the check of the wall with the installed program and a hostile settings file, the control call without --restricted, then one real review of a private repository, its cost, and that the credit paid for it; auto-reload is off
    intent: You see that the real reviewer cannot leave its folder, you get one real review for a change that a Fable subagent also reviews, and you see on the Console page that the credit paid for it.
interface: bin/k3dm-fable-review
```
