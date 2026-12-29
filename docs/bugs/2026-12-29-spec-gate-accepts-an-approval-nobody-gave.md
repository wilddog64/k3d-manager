# The build gate accepts "Intent approved" without a source, so a wrong summary starts a build

**Status:** OPEN — spec rev 1 (Claude), 2026-12-29
**Priority:** P2 (proposed; the operator can stop a build by hand, nothing lands without tests and review)
**Introduced by:** pre-existing (v1.43.15, the gate itself)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** review — since 2026-12-29
**Branch:** `k3d-manager-v1.52.0`
**Approval:** operator, 2026-12-29: "yes" to "Shall I file this as a P2 bug and write the plan now, ahead of the t-rex work?"
**Intent approved:** pending
**Prior art:** `docs/bugs/2026-12-05-spec-intent-gate-skipped-for-old-filed-date.md` — read, same gate, other hole (the date of the spec could switch it off; so this rule takes the day of the start). `docs/bugs/2026-11-10-hermes-approval-not-bound-to-evaluated-state.md` — read, same idea for Slack approvals. Similarity search not run
**Idea from:** a reader of the dev.to article on the security lead (`docs/ideas.md`, 2026-12-29)

## What happened

On 2026-12-28 the operator approved a read-only check run in security-checks. A summary turned that into an approval of a repair. The spec
said `**Intent approved:** operator, 2026-12-28`, and on 2026-12-29 a build was started on it. It was noticed and stopped by hand.

`scripts/lib/spec_intent.py:230-242` tests that the line has a name and a date. On the spec with the false line (security-checks `dee8170`)
it answers `spec-intent: OK` (run by Claude, 2026-12-29). A name and a date are a claim, not a source.

## The rule

An approval by the operator counts for a build only when the gate itself finds **a question that shows a code of exactly these checks, and
right after it an answer of the operator that is a plain yes.** Else: stop and ask again.

## Proof of the outside behaviour (Claude Code 2.1.358, m4, 2026-12-29, read-only)

Session logs: `~/.claude/projects/<folder>/<session>.jsonl`, kept 365 days (`cleanupPeriodDays`). Counted in the newest 80 logs:

| What | How it stands in the log | Count |
|---|---|---|
| typed by the operator | `type:user`, `origin.kind:human`, `promptSource:typed`, `entrypoint:cli` | 3,180 |
| sent while Claude worked | the same with `promptSource:queued`, or `attachment.type:queued_command` with `origin.kind:human`, `humanTurn:true` | 214 and 510 |
| background task, other session | `origin.kind:task-notification` or `peer` | never counts |
| answer in a question window | `toolUseResult.answers` (object, key = text of the question) beside `toolUseResult.questions` | 159 |
| `claude -p`, desktop | `promptSource:sdk` | never counts |

A prototype (kept outside the repository, `keep/2026-12-29/approval-source-prototype.py`) read one log in 0.3 s: two real questions with "yes"
were found, a real question that got another answer was not accepted, a text that nobody wrote was not found.

## Change

1. **New `scripts/lib/approval_source.py`** (standard library only).
   - `approval_code(name, items) -> str`: `checks-` and the first 10 hex digits of SHA-256 over JSON of the spec's name (repository path or
     `project:path`) and, for each evidence item in order, `id`, `kind`, `intent` with white space folded. Nothing else enters: what the operator reads is what is bound.
   - `find(code, projects_dir) -> Answer | None`: reads the logs of the last 60 days, newest first, only files that hold the code. Accepted:
     - **chat:** the code stands in text of the assistant written since the operator's previous message, and the operator's next message is a plain yes;
     - **window:** the code stands in the question or one of its options, and the chosen answer starts with `Approve` or `Yes`.
     - The newest question with the code decides. If its answer is not a yes, an older yes does not count.
   - A plain yes, whole message, case ignored: `yes`, `yes please`, `yes to all`, `approve`, `approved`, `approve all`, `approve both`, `ok`, `okay`, `sure`, `go ahead`,
     `好`, `可以`, `同意`; `.` or `!` may follow. "yes, but …" is not a plain yes.
   - Never counted: `isSidechain`, `isMeta`, any `origin.kind` but `human`, any `promptSource` but `typed` and `queued`, an `entrypoint` other than `cli`, text inside tool results except the window's own answer.
   - Command line: `code <spec> [--name N]` prints the code; `find <spec> [--name N]` prints day and time, kind, session id, the last 300 characters before the code's
     end, and the answer. It prints nothing else from a log.
2. **`scripts/lib/spec_intent.py`**: the approver is exactly `operator` or `standing approval`; anything else is a gap. For `operator`, from the day of the
   start `2026-12-31` on, `approval_source.find` must give an answer. The gap says: `no plain yes of the operator found for checks-… ; ask again and show this code`.
   `--name` is new. A log line that cannot be read is skipped; no readable log folder is a gap, not a pass. There is no switch or variable that turns it off.
3. **`bin/k3dm-codex-dispatch`**, at `:1219`: passes `--name "$recorded_spec"`, and prints the found answer (day, session, answer) at the start.
4. **`Makefile`**: `make approval-code SPEC=<path>` prints the code for the card.
5. **Rules:** `docs/process/rules.md` (Acceptance block) and the shared line in `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`: a card shows the code; an approval without it is asked again.

## Files

| File | Change |
|---|---|
| `scripts/lib/approval_source.py` | new |
| `scripts/lib/spec_intent.py` | approver, source, `--name` |
| `bin/k3dm-codex-dispatch` | name in, answer out |
| `Makefile` | `approval-code` |
| `scripts/tests/bin/test_approval_source.py` | new, tests 1 to 9 |
| `scripts/tests/bin/test_spec_intent.py` | tests 10 to 12; old fixtures |
| `scripts/tests/bin/codex_dispatch_cross_repo.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_helpers.bash` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_land.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_one_per_file.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_prior_art.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_project_spec.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_project.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_scope.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch_start.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `scripts/tests/bin/codex_dispatch.bats` | fixture specs only: `standing approval` in place of `operator`/`test`, where `start` reads them |
| `docs/process/rules.md` | the rule |
| `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` | the shared line, identical |
| `CHANGELOG.md` | one line |

## Contract readers

- `**Intent approved:**`: also read by `scripts/lib/decision_digest.py`, `scripts/lib/trex_steps.py`, `scripts/check-plan-status.py` and `bin/k3dm-vectordb-metrics`. The line keeps its form; they do not change.
- `spec_intent.check(path)`: callers `bin/k3dm-codex-dispatch:1219` and `make check-spec-intent`. Both get the new rule.
- Session logs: writer is Claude Code; its form can change with an update. Then the gate refuses with a clear line, and the reader is repaired.

## Tests

Fixtures are short logs made after the real form, with invented text; the log folder is a parameter of the function, and every test asserts that it is not under the real home.

1. chat: code, then `yes` → found; also with another assistant text after the code, before the answer.
2. chat: a different message of the operator between the question and the `yes` → not found.
3. the answers `no`, `yes, but only the first`, `wait`, a long text that contains `yes` → not found, one case each.
4. window: `Approve …` found; `Deny`, an own text, a second question in the same window without the code → not found.
5. `yes` with origin `peer`, `task-notification`, `sdk`, side chain, meta, none → not found, one case each.
6. sent while Claude worked (both forms) → found.
7. an older yes, then the same code asked again and refused → not found.
8. the code changes when an intent, a kind, an id, the order or the spec's name changes; it does not change with white space or a `must` line.
9. broken lines, an empty folder, no folder → no exception, not found; the output holds nothing but the fields named above.
10. **the real case:** a log with a yes to the question about the check run, and a spec with the line `operator, 2026-12-28` → refused, and the text names the missing answer as the reason. With the right code in the question the same log is accepted (control).
11. `standing approval` needs no log; `operator (per board)`, `security lead`, `test` → refused.
12. the day of the start decides, not a date in the spec.
13. bats: `start` refuses a spec without a source and creates no worktree; with a source in a scratch HOME it starts and prints the answer.

## Acceptance

```yaml
must:
  - a build starts when the operator answered a plain yes to a question that shows the code of the spec's present checks
  - the start prints when and in which session that answer was given
must_not:
  - a build starts on an approval line for which no such answer is found
  - a yes to another question, or a yes before the checks were changed, starts a build
  - a message of another agent, a background task or a script counts as the operator's answer
evidence:
  - id: AS-E1
    kind: offline
    proves: all must and must_not, by tests 1 to 13; each must_not is red on the code before
    intent: A build starts only if you yourself said yes to exactly these checks. If I ask about one thing and you say yes, that yes cannot be used for another thing.
  - id: AS-E2
    kind: offline
    proves: the first must_not on this morning's real false approval, and the first must on a real answer in the logs of the M4 (read-only)
    intent: This morning's false approval is refused by the new check, and a real yes of yours is found.
interface:
  - approval_source.approval_code(name, items) -> str
  - approval_source.find(code, projects_dir) -> Answer | None
  - spec_intent.check(path, *, name=None, start_date=None, projects_dir=None) -> list[str]
```

## What this does not do

- It guards against mistakes, not against a program that writes into the logs or types into the terminal under the operator's account.
- It does not judge whether the question was good. The start prints question and answer side by side, so that a mix-up is seen.
- It does not cover merges, promotes and live changes; those stay with the operator's own hand.
- An approval given on another computer or in a cloud session is not in these logs: the question is asked once more on the M4.

## What NOT to do

- No text of a real log in a test, a fixture, a message or the repository.
- No environment variable or flag that skips the check; no fallback to the old rule when nothing is found.
- No change to `resume`, `land` or `mark`.
