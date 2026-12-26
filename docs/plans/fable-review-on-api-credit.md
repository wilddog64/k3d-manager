# One command for a Fable review, paid by the monthly API credit

**Status:** DRAFT rev 1, 2026-12-26 (Claude): choices of the operator and proofs P1 to P4 open; not ready for a review or a build
**Release:** proposed as the first plan of v1.52.0 at the groom of 2026-12-27 (operator, 2026-12-26: "yes" to "Shall I rewrite the API reviewer plan as this small version and put it first in tomorrow's grooming for v1.52.0?"). v1.52.0 holds 5 of 5 plans, so one plan that has not started moves; this file gets the version in its name then.
**Replaces:** [`v1.48.0-claude-api-blind-reviewer.md`](v1.48.0-claude-api-blind-reviewer.md) (rev 2: 11 blockers, most of them in the parts that are left out here)
**Asked by:** operator, 2026-12-26: "we can also use $100 api credit to review private repos"
**Risk:** medium: a program holds an API key and sends private code to the Claude API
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

One new program, `bin/k3dm-fable-review`:

`k3dm-fable-review --repo PATH --commit SHA [--base SHA] --brief FILE --out FILE [--leave-out PATH]... [--max-usd N]`

1. **A copy, not the repository.** It exports the files of exactly this commit into a new empty folder under `~/.cache/`, without `.git`, and without each `--leave-out` path. With `--base` it adds the diff as a file, also without these paths. The reviewer starts in this folder. The folder is deleted at the end, also after an error or Ctrl-C.
2. **Read only.** The reviewer can open files of the copy. No shell, no writing, no network tool, no MCP, no subagent, no CLAUDE.md, no memory, no hooks, no stored session. A list of all files is part of the prompt, because searching tools may be missing (P2).
3. **Key.** Read from the Keychain into memory, given only to the environment of the one child. Never in arguments, output, log or file. The output is checked for the key before it is written.
4. **Limit.** `--max-usd`, default 3.00, at most 10.00. The program says at the end what the review cost, by the estimate of Claude Code, and that one turn can pass the limit.
5. **Result.** `--out` is written only for a complete answer whose last line is one of the three verdicts (`VERDICT: READY`, `READY WITH FIXES`, `NOT READY`). Otherwise the text goes to `<out>.incomplete` and the exit code is not 0. An existing `--out` is refused.
6. **Record.** One line in `~/.local/share/k3d-manager/api-reviews.jsonl`, mode 600: time, repository name, commit, model, tokens, estimated cost, seconds, exit code. No text of the brief, code or answer.

Exit codes: 0 complete, 2 wrong call, 3 no key, 4 key refused, 5 credit empty, 6 price limit, 7 other error of the API, 8 incomplete answer.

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

- **P1, half:** `claude -p --bare` with the key works, and it says that it uses `ANTHROPIC_API_KEY`. Whether the credit paid is open: the operator looks at the Console.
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

P1 to P4 needed the key and cost less than $1 together.

## Choices for the operator (asked one at a time)

1. Settled, operator, 2026-12-26: "yes" to "May I run these four tests now with your API key, for at most $1 in total?"
2. Which limit for one review: $3 as proposed?
3. Who starts a review: the operator in Terminal.app, or a small service in the desktop session that takes only review orders? Claude cannot read the key.
4. When the credit is used up: stop and use the subagent again (proposed), or buy more?

## Files

| File | Change |
|---|---|
| `bin/k3dm-fable-review` | new |
| `scripts/tests/bin/test_fable_review.py` | new, with real answers from P1 to P3 |
| `docs/howto/fable-review.md` | new |
| `CHANGELOG.md` | one line |

## Contract readers

- Keychain item `k3dm-anthropic-api-key`: read by `bin/k3dm-dispatch-stall-diagnose`, listed in `scripts/etc/machine/secrets.worker.list`. Both unchanged.
- `api-reviews.jsonl` is new and has no other reader.

## Acceptance

```yaml
must:
  - the reviewer gets the files of exactly the named commit, not of the working tree
  - a complete answer is written with its cost, and one record line is added
must_not:
  - a path given with --leave-out is in the copy, in the list of files or in the diff
  - the key is in the arguments of a process, in the output, in a log or in a file
  - the reviewer can open a file outside the copy, write a file or run a program
  - an answer without a verdict counts as a review
  - the copy stays on the disk after the end, an error or Ctrl-C
evidence:
  - id: FR-E1
    kind: offline
    proves: every line above, with a stand-in for claude built from the real answers, and a positive control for each
    intent: The tests show that the reviewer sees only the commit you name, never the files you leave out, and that your key does not appear anywhere.
  - id: FR-E2
    kind: live
    proves: one real review of a private repository, its cost, and that the credit paid for it
    intent: You get one real review for a change that a Fable subagent also reviews, and you see on the Console page that the credit paid for it.
interface: bin/k3dm-fable-review
```
