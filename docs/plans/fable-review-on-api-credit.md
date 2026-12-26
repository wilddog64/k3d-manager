# One command for a Fable review, paid by the monthly API credit

**Status:** DRAFT rev 3, 2026-12-26 (Claude): the ten points of the security lead are worked in (table below); next a blind review by Neon, then the intents
**Release:** proposed as the first plan of v1.52.0 at the groom of 2026-12-27 (operator, 2026-12-26: "yes" to "Shall I rewrite the API reviewer plan as this small version and put it first in tomorrow's grooming for v1.52.0?"). v1.52.0 holds 5 of 5 plans, so one plan that has not started moves; this file gets the version in its name then.
**Replaces:** [`v1.48.0-claude-api-blind-reviewer.md`](v1.48.0-claude-api-blind-reviewer.md) (rev 2: 11 blockers, most of them in the parts that are left out here)
**Asked by:** operator, 2026-12-26: "we can also use $100 api credit to review private repos"
**Risk:** medium: a service can use an API key without a question and sends private code to the Claude API
**Intent approved:** pending

## Why

- The Max plan gives $100 of API credit each billing cycle; the rest expires ([terms](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers), read 2026-12-26). It has hardly been used since November.
- Fable reviews of private repositories run as subagents of Claude Code today and use the weekly Claude limit.
- Fable 5.2 on the API costs $8 for a million tokens in and $40 out ([model page](https://platform.claude.com/docs/en/models/fable-5-2/overview), read 2026-12-26). Claude expects $1 to $3 for a review; not measured.

## What is there already

- `bin/k3dm-dispatch-stall-diagnose` starts `claude -p --bare` with the key in the environment of the child, a price limit, no tools and no stored session.
- `scripts/tests/fixtures/claude-print/README.md` (m4-air, 2026-11-19, Claude Code 2.1.328) has real answers: success, wrong key (401), limit reached. It also shows: the limit is checked after a turn, so one turn can pass it; the token counts must come from `modelUsage`; with `--tools Read,Grep,Glob` only `Read` was offered.
- Keychain item `k3dm-anthropic-api-key`, account `k3dm`, on the M4 (present, 2026-12-26; expires 2027-11-19).

## Change

One new program, `bin/k3dm-fable-review`, with three uses: `order` (Claude or the operator places an order), `serve` (the service works on the orders), `status`.

`k3dm-fable-review order --repo NAME --commit SHA [--base SHA] --brief FILE --out FILE [--leave-out PATH]... [--max-usd N]`

1. **A copy, not the repository.** It exports the files of exactly this commit into a new empty folder under `~/.cache/`, without `.git`, and without each `--leave-out` path. With `--base` it adds the diff as a file; git leaves these paths out while it makes the diff (`git diff BASE COMMIT -- . ':(exclude,top,literal)PATH'`, without rename detection), and no finished diff is ever filtered. The reviewer starts in this folder. The folder is deleted at the end, also after an error, Ctrl-C or TERM. After a hard kill, the next start of `serve` deletes what is left, and only folders that the service made in its own place.
2. **Read only.** The reviewer can open files of the copy. No shell, no writing, no network tool, no MCP, no subagent, no CLAUDE.md, no memory, no hooks, no stored session. The set of flags is fixed in one place: `--bare --tools Read --permission-mode dontAsk --permission-prompts none --strict-mcp-config --no-session-persistence`, and **no** `--allowedTools` in any form. A test compares the whole set. Only `Read` is offered, although P3 ran with `Read,Grep,Glob`: if a later version brings the searching tools back, nobody has proven where they may search. The check of Change 10 proves the set as it stands here. A list of all files is part of the prompt, because searching tools may be missing (P2).
3. **Key.** Read from the Keychain into memory, given only to the environment of the one child. Never in arguments, output, log or file. It is never in the prompt or in a file of the copy, so the model does not see it. The answer, the text for `<out>.incomplete`, the reasons of `status` and the record line are all checked for the key before they are written; a hit writes nothing but the reason "key found".
4. **Limit.** $3 for one review, $10 for one day (local time); `--max-usd` can only make the first one smaller. Before a start the service counts what the reviews of the day cost, and gives the new one at most the rest. A review that was cut off counts with its full limit. The cost is the estimate of Claude Code, and one turn can pass the limit.
5. **Result.** `--out` is written only for a complete answer whose last line is one of the three verdicts (`VERDICT: READY`, `READY WITH FIXES`, `NOT READY`). Otherwise the text goes to `<out>.incomplete` and the exit code is not 0. An existing `--out` or `<out>.incomplete` is refused.
6. **Record.** One line in `~/.local/share/k3d-manager/api-reviews.jsonl`, mode 600: time, who placed the order (as the caller says it), repository name, commit, model, tokens, estimated cost, seconds, exit code. No text of the brief, code or answer.

7. **The service.** A LaunchAgent in the desktop session of the M4, `com.k3d-manager.fable-review`, started by a new file in the order folder `~/.local/share/k3d-manager/fable-review/orders/` (mode 700). One review at a time. `make fable-review-install` and `make fable-review-uninstall`; only the operator runs them.
8. **An order is data.** A JSON file with exactly the fields of the command. The service checks all of it again: the repository is a name from `scripts/etc/agent/fable-review-repos.list` (name and path), the commit is 40 hex digits and exists there, `--out` lies in the results folder of the service after all links and `..` are resolved, also in the parent folders; the order itself is a plain file and no link; no unknown field. A wrong order is refused with its reason, never run. No text of an order becomes part of a command line, except the checked limit.
9. **No silent failure.** `status` shows for each order: waits, runs, complete, refused or failed with the reason, and what is left of the day. A locked Keychain is a reason of its own. When the credit is used up (exit 5), the other orders are refused with this reason until the next day; the service does not try again in a loop.
10. **The wall is proven for each version of Claude Code.** Claude Code updates itself and keeps only its last few versions, so a fixed version would be gone after some days. The service therefore resolves the program once for each review to its full versioned path and uses exactly this one. For a version that has no proof yet, it first repeats the four reads of P3 with the same flags: the file inside must be read, the three ways outside must be refused. Only then is the version noted as proven. If one outside read works, or the inside one fails, no review runs and `status` says why. The check costs about 5 cents and counts for the day.

**Controls of the security lead (Opus 4.8, 2026-12-26), all in the first version:** orders only from this Mac, never over the network; the list of repositories is the service's own; the service makes the copy itself; each order is in the record, and the answer goes only to the results folder. The same copy (one commit, without named files, without history) shall serve other workers too: `k3dm-fable-review copy` makes only the copy.

**What the limits are for:** mistakes and loops, not an attacker. A program under the operator's account can place orders and could change these files. The hard limit is the credit itself: without bought credit and without auto-reload, requests stop when it is used up ([terms](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers), "When credits run out").

**Precondition, checked by the operator on the billing page before the install: auto-reload is off and there is no bought credit.** The service cannot see either. If credit is ever bought, the service first gets a workspace of its own with a monthly spend limit, which Anthropic enforces.

**The answer is data.** A repository under review can hold text that steers the reviewer to a good verdict. The reviewer can only write text, but whoever reads it follows no instruction in it, and a READY alone releases nothing: tests and the operator's Promote stay.

Exit codes: 0 complete, 2 wrong call, 3 no key, 4 key refused, 5 credit empty, 6 price limit, 7 other error of the API, 8 incomplete answer.

### The ten points of the security lead (2026-12-26: "sound, two must-fix points before build")

| Point | Where |
|---|---|
| H1 the wall can change with a version | Change 10, `must_not`, FR-E1, FR-E2. A proof for each version in place of a fixed one, because old versions are deleted |
| H2 auto-reload off | precondition above; choice 5 |
| M1 the key scan covers everything that is written | Change 3 |
| M2 the exact flags | Change 2: `dontAsk` without `--allowedTools` |
| M3 the diff leaves paths out at the source | Change 1; also without rename detection, which could name a left-out file |
| M4 resolve paths fully | Change 8 |
| M5 a copy after a hard stop | Change 1 |
| N1 terms for private code | below |
| N2 the answer is data | above |
| N3 an existing `.incomplete` | Change 5: refused |

**Terms for private code (N1), read 2026-12-26:** the [Commercial Terms](https://www.anthropic.com/legal/commercial-terms) (effective June 17, 2025) say: "Anthropic may not train models on Customer Content from Services." The [Privacy Center](https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training) names feedback as an exception: a conversation that is reported with it can be used for training. The service sends no feedback. Fable 5.2 keeps inputs and outputs for 30 days (its model page). The operator chose this way for private code on 2026-12-26 ("we can also use $100 api credit to review private repos").

## Not here

- Dashboard, batch mode at half price, starting through codex-dispatch, use by other programs: later, when the first month shows that it is worth it.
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

- **P5, answered by the security lead (2026-12-26):** the tool `security` cannot give the key to one program only: the trust is on the tool, not on its caller. The first condition is dropped.

**The limit of the first version, plainly:** code that runs under the operator's account can get the key. The border is the account, not the service. What stays proven: the key in no file, no argument and no log, and other users cannot read it.
**Later, in this order:** (1) an own signed program that reads the key through the Keychain interface, with only this program on the list of the item; it stops the simple ways, not a debugger. (2) A service user of its own with its own Keychain: the hard border.

P1 to P4 needed the key and cost less than $1 together.

## Choices for the operator (asked one at a time)

1. Settled, operator, 2026-12-26: "yes" to "May I run these four tests now with your API key, for at most $1 in total?"
2. Settled, operator, 2026-12-26: "yes" to "Shall the reviews be started by a small service in your desktop session on the M4, with a limit of $3 for one review and $10 for one day?"
3. Settled, operator, 2026-12-26: "yes, and you can tell 4.8 that suggestion approved" to "Do you accept for the first version that programs under your own account could get the API key?"
4. When the credit is used up: stop and use the subagent again (proposed), or buy more?
5. Open: is auto-reload off, and is there no bought credit? The operator looks at the billing page.

## Files

| File | Change |
|---|---|
| `bin/k3dm-fable-review` | new |
| `scripts/etc/agent/fable-review-repos.list` | new |
| `scripts/etc/launchd/com.k3d-manager.fable-review.plist.tmpl` | new |
| `scripts/etc/machine/not-installed.list`, `bin/k3dm-hub-deploy`, `scripts/tests/bin/hub_deploy.bats` | the hub deploy never installs this job (see part B of the recovery drill) |
| `Makefile`, `docs/howto/makefile.md` | two commands |
| `scripts/tests/bin/test_fable_review.py` | new, with real answers from P1 to P3 |
| `docs/howto/fable-review.md` | new |
| `CHANGELOG.md` | one line |

## Contract readers

- Keychain item `k3dm-anthropic-api-key`: read by `bin/k3dm-dispatch-stall-diagnose`, listed in `scripts/etc/machine/secrets.worker.list`. Both unchanged.
- `api-reviews.jsonl` and the order folder are new and have no other reader or writer.
- The table of launchd jobs: `bin/k3dm-hub-deploy` (the case with `power-watch`), `scripts/etc/machine/not-installed.list`, `scripts/tests/bin/hub_deploy.bats` ("P1 launchd table").

## Acceptance

```yaml
must:
  - the reviewer gets the files of exactly the named commit, not of the working tree
  - a complete answer is written with its cost, and one record line is added
must_not:
  - a path given with --leave-out is in the copy, in the list of files or in the diff
  - the key is in the arguments of a process, in the prompt, in the answer, in the incomplete answer, in the record, in a log or in any other file
  - the reviewer can open a file outside the copy, write a file or run a program
  - an answer without a verdict counts as a review
  - the copy stays on the disk after the end, an error, Ctrl-C or TERM, or after the next start that follows a hard kill
  - the call of claude has any other flags than the fixed set, or --allowedTools in any form
  - a review runs with a version of claude for which the four reads were not proven, or after one outside read worked
  - an order or an output path that is a link, or has a link in a parent folder, leads out of its folder
  - an order for a repository that is not on the list, with an unknown field or with an own path is run
  - a review starts when the day has reached $10, or two reviews run at the same time
  - the service tries again by itself on the same day after the credit is used up
evidence:
  - id: FR-E1
    kind: offline
    proves: every line above, with a stand-in for claude built from the real answers, and a positive control for each
    intent: The tests show that the reviewer sees only the commit you name, never the files you leave out, and that your key does not appear anywhere.
  - id: FR-E2
    kind: live
    proves: the four reads with the installed version, then one real review of a private repository, its cost, and that the credit paid for it; auto-reload is off
    intent: You get one real review for a change that a Fable subagent also reviews, and you see on the Console page that the credit paid for it.
interface: bin/k3dm-fable-review
```
