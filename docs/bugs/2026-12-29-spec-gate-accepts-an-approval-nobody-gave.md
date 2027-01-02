# The build gate accepts "Intent approved" without a source, so a wrong summary starts a build

**Status:** LANDED — `k3d-manager-v1.52.1`, 2026-12-30, offline tested (AS-E1, AS-E2); read and approved by the security lead; the source of an operator approval is asked from 2026-12-31 on
**Fix commit:** cd45d709
**Instruction files approved:** operator, 2026-12-30: "yes" to landing with the changes to `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` and `docs/process/rules.md`; these four only
**Priority:** P2 (proposed; the operator can stop a build by hand, nothing lands without tests and review)
**Introduced by:** pre-existing (v1.43.15, the gate itself)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Branch:** `k3d-manager-v1.52.1`
**Approval:** operator, 2026-12-29: "yes" to "Shall I file this as a P2 bug and write the plan now, ahead of the t-rex work?"
**Policy choice:** operator, 2026-12-29: "yes" to "Shall I plan it that way: B, with a short list that you approve first?" (B: documents and test data, and certain harmless program files, each listed by name)
**Intent approved:** operator, 2026-12-29
**Intent approval words:** "approved" to "Do you approve the first list and the checks AS-E1 and AS-E2 for the approval gate?"; the three groups of the list, both intents, and that all four specs of this day would have been a question, were shown right before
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

An answer in a question window is a tool result, and its form alone proves nothing: another tool can return the same form. Its `tool_use_id` names the
call of the assistant. In the newest 12 logs all 28 such answers point to a call with the name `AskUserQuestion`, and `sourceToolAssistantUUID` is the
message that holds that call.

## Change

1. **New `scripts/lib/approval_source.py`** (standard library only).
   - `approval_code(name, items, must, must_not, files) -> str`: `checks-` and the first 10 hex digits of SHA-256 over JSON of the spec's name (repository path or
     `project:path`) and, for each evidence item in order, `id`, `kind`, `intent`; then all lines of `must` and `must_not`, and the paths of the Files table, sorted. White space is folded. So a weaker check or a wider scope after the yes needs a new yes.
   - `find(code, projects_dir) -> Answer | None`: reads the logs of the last 60 days, newest first, only files that hold the code. Accepted:
     - **chat:** the code stands in text of the assistant written since the operator's previous message, it is the only code in that text, and the operator's next message is a plain yes;
     - **window:** the result's `tool_use_id` leads to a call of the assistant in the same log, not in a side chain, with the name `AskUserQuestion`, in the message `sourceToolAssistantUUID`; the code stands in the question as that call asked it, as its only code; and the chosen answer starts with `Approve` or `Yes`. The form `answers`/`questions` alone is never enough.
     - Two different codes in one text or one question: not accepted for any of them.
     - The newest question with the code decides. If its answer is not a yes, an older yes does not count.
   - A plain yes, whole message, case ignored: `yes`, `yes please`, `yes to all`, `approve`, `approved`, `approve all`, `approve both`, `go ahead`,
     `可以`, `同意`; `.` or `!` may follow. "yes, but …" is not a plain yes. `ok`, `okay`, `sure` and `好` can also mean "I have read it", so they do not count: the question is asked once more.
   - Never counted: `isSidechain`, `isMeta`, any `origin.kind` but `human`, any `promptSource` but `typed` and `queued`, an `entrypoint` other than `cli`, text inside tool results except the window's own answer.
   - Command line: `code <spec> [--name N]` prints the code; `find <spec> [--name N]` prints day and time, kind, session id, the last 300 characters before the code's
     end, and the answer. It prints nothing else from a log.
2. **`scripts/lib/spec_intent.py`**: the approver is exactly `operator` or `standing approval`; anything else is a gap. For `operator`, from the day of the
   start `2026-12-31` on, `approval_source.find` must give an answer. The gap says: `no plain yes of the operator found for checks-… ; ask again and show this code`.
   **The refusal says what changed** (idea of a reader of the dev.to article, 2026-12-29: a vague refusal does not show whether the change was caught or the gate was only careful).
   `code` also saves the bound text under its code in `~/.local/share/k3d-manager/approval-text/`. When there is no yes for the present code but one for an older code of the same spec, the gap names the day of
   that yes and each part that differs, for example `must_not 2 changed`, `file added: bin/x`. Without the saved text it says `an older version was approved on <day>; what changed is not known`.
   **The evidence stands behind the summary** (the same reader, 2026-12-29: the summary makes them look, the raw diff is what they trust). Under the
   summary the refusal prints the command that shows the plain diff of the saved text and the text of now, unshortened. Summary and diff come from the
   same two texts by program, never from a model. A summary that names no part (`something changed`) is a fault.
   The saved text serves the message only: it never makes an approval valid.
   `--name` is new. A log line that cannot be read is skipped; no readable log folder is a gap, not a pass. There is no switch or variable that turns it off.
   For `standing approval` (written by Claude itself, so it needs its own bound), all of these, else a gap that says "ask the operator":
   - the line `**Intent approval words:**` is there and names the four points of the rule;
   - the spec repairs a file in `docs/bugs/` or names its approved plan;
   - **every** path of the Files table is allowed by the list `scripts/etc/agents/standing-approval.list`; a path that is not on it is a gap that names the path. So a new file is refused until the operator puts it on the list. A spec without a readable Files table is a gap.
     - An entry is `project:path`. Two kinds of entries take a folder: `docs/` with only `*.md`, and `scripts/tests/fixtures/` with only plain data (`.txt`, `.log`, `.json`, `.md`). All other entries are one exact file.
     - A program, a settings file or a template needs its own entry; so does each test program, beside the file it tests. A test that runs is never a "fixture" (`conftest.py`, bats helpers, stand-ins).
     - Compared is the path from the root of the repository, in its plain form: `..`, a leading `/`, a symbolic link in any part of it, or other upper and lower case is a gap.
     - **Fixed core in the module, stronger than the list:** the list itself, all of `bin/`, all of `scripts/plugins/`, `scripts/lib/spec_intent.py`, `scripts/lib/approval_source.py`, `scripts/lib/secret_argv.py`, `Makefile`, `.githooks/`, `.github/`, `.claude/`, `scripts/check-*`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/`, `docs/security/`, and the whole project security-checks, by the project id of the spec and not by a path. An entry that hits the core makes the list invalid: then no standing approval passes at all.
     - A missing, empty or unreadable list: no standing approval passes.
   - Only the operator adds an entry, after the security lead has read the file: does it load, run or feed anything sensitive?
   - The start prints "standing approval" and the files, so that the operator sees it.
3. **`bin/k3dm-codex-dispatch`**, at `:1219`: passes `--name "$recorded_spec"`, and prints the found answer (day, session, answer) at the start.
4. **`Makefile`**: `make approval-code SPEC=<path>` prints the code for the card.
5. **Rules:** `docs/process/rules.md` (Acceptance block; Standing approval: a fifth point, all files are on the list) and the shared line in `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`: a card shows the code; an approval without it is asked again.

## First list (approved by the operator, 2026-12-29; the tests in the last column only after the security lead has read them)

| Entry | Why it is harmless | Its test |
|---|---|---|
| `docs/` (`*.md`) | text; rules and security documents are in the core | none |
| `CHANGELOG.md` | text | none |
| `scripts/tests/fixtures/` (plain data) | data, never run | none |
| `scripts/etc/argocd/platform-ops/grafana-dashboard-host-disk.yaml` | a picture of numbers, read by the security lead | `scripts/tests/bin/test_cni_ipam_dashboard.py`, `scripts/tests/bin/test_host_disk_rules.py`, `scripts/tests/bin/test_orbstack_metrics.py` |
| `scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml` | a picture of numbers, read by the security lead | `scripts/tests/bin/test_dashboard_queries.py`, `scripts/tests/bin/test_vectordb_bug_metrics.py`, `scripts/tests/plugins/grafana_dashboard_appsets.bats`, `scripts/tests/plugins/grafana_dashboard_bugs.bats` |
| `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-dispatch.yaml` | a picture of numbers, read by the security lead | `scripts/tests/bin/test_dispatch_metrics.py`, `scripts/tests/plugins/agent_dispatch_dashboard.bats` |

Not on it, on purpose: all alert rules (a changed limit can silence an alert; `host-orbstack.yaml` has such a one too), Hermes, all plugins, hooks. A test of a listed file goes on the list only after the security lead has read it as well.
Of the four specs of 2026-12-29 none would pass: with this first list each repair of a program is a question to the operator. The list grows by the operator's word.

## Files

| File | Change |
|---|---|
| `scripts/lib/approval_source.py` | new |
| `scripts/lib/spec_intent.py` | approver, source, `--name`, the list and the core |
| `scripts/etc/agents/standing-approval.list` | new; the entries that the operator approved |
| `bin/k3dm-codex-dispatch` | name in, answer out |
| `Makefile` | `approval-code` |
| `scripts/tests/bin/test_approval_source.py` | new, tests 1 to 9 and 14 to 17 |
| `scripts/tests/bin/test_spec_intent.py` | tests 10 to 12; old fixtures |
| `scripts/tests/bin/codex_dispatch_cross_repo.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_helpers.bash` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_land.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_one_per_file.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_prior_art.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_project_spec.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_project.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_scope.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch_start.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `scripts/tests/bin/codex_dispatch.bats` | fixtures only: approver `operator`, and a session log with the answer in the scratch HOME, made by one helper |
| `docs/process/rules.md` | the rule |
| `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` | the shared line, identical |
| `CHANGELOG.md` | one line |

## Contract readers

- `**Intent approved:**`: also read by `scripts/lib/decision_digest.py`, `scripts/lib/trex_steps.py`, `scripts/check-plan-status.py` and `bin/k3dm-vectordb-metrics`. The line keeps its form; they do not change.
- `spec_intent.check(path)`: callers `bin/k3dm-codex-dispatch:1219` and `make check-spec-intent`. Both get the new rule.
- Session logs: writer is Claude Code; its form can change with an update. Then the gate refuses with a clear line, and the reader is repaired.

## Correction after the first build (Claude, 2026-12-30)

- The fixtures of the dispatch tests cannot use `standing approval`: their files are not on the list, rightly. They get a source instead: a helper writes a log with the code and a plain yes into the scratch HOME.
- The real forms, counted in 25 logs of this day (structure only): a window answer is a row `type:user` **without** `origin` and `promptSource`; `sourceToolAssistantUUID` stands on the row, `tool_use_id` in `message.content[0]`, not in `toolUseResult`. A message sent while Claude worked is a row `type:attachment` **without** `origin`; `origin.kind`, `humanTurn` and `prompt` (a text or a list of blocks) stand inside `attachment`.

- Claude finished the build after the worker had stopped three times with parts open. Stricter than the text above, found on the way:
  - An answer in a window counts only when it is one of the offered answers, not an own text that begins with "Approve".
  - The dispatcher lets the worker change every path in backticks of the Files section. So the code covers the same paths, not only the first column.
  - An Acceptance block that cannot be read completely (a mapping in place of a list, a key twice, a stray line) is refused; before, such lines were left out in silence.
  - A new question with the code without an answer cancels the older yes, also in another session. So the code is not repeated between the yes and the start.
- Checked on 45 real logs (in memory, counts only): 415 of 415 plain answers found, none of 3,488 other answers counted. The false approval of 2026-12-28 is refused.

## Tests

Fixtures are short logs made after the real form, with invented text; the log folder is a parameter of the function, and every test asserts that it is not under the real home.

1. chat: code, then `yes` → found; also with another assistant text after the code, before the answer.
2. chat: a different message of the operator between the question and the `yes` → not found.
3. the answers `no`, `yes, but only the first`, `wait`, a long text that contains `yes` → not found, one case each.
4. window: `Approve …` found; `Deny`, an own text, a second question in the same window without the code → not found.
5. `yes` with origin `peer`, `task-notification`, `sdk`, side chain, meta, none → not found, one case each.
6. sent while Claude worked (both forms) → found.
7. an older yes, then the same code asked again and refused → not found.
8. the code changes when an intent, a kind, an id, the order, the spec's name, a `must`, a `must_not` or a path of the Files table changes; it does not change with white space or text outside these.
9. broken lines, an empty folder, no folder → no exception, not found; the output holds nothing but the fields named above.
10. **the real case:** a log with a yes to the question about the check run, and a spec with the line `operator, 2026-12-28` → refused, and the text names the missing answer as the reason. With the right code in the question the same log is accepted (control).
11. `standing approval` needs no log, but its bound: accepted when all paths are on the list; refused without the words, without a Files table, for a path that is on no list, for one path of each kind of the core, for each file of security-checks also when its path is on the list for k3d-manager, for `docs/x/../../bin/y`, for a symbolic link, for a program in the fixtures folder. A list with an entry of the core, an empty one and a missing one → everything refused. One spec with an allowed and a not allowed path → refused, and the text names the second (control: without it, accepted). `operator (per board)`, `security lead`, `test` → refused.
12. the day of the start decides, not a date in the spec.
13. bats: `start` refuses a spec without a source and creates no worktree; with a source in a scratch HOME it starts and prints the answer.
14. window, forged: a result of the same form from another tool, from a call that is not in the log, from a call in a side chain, and one whose question text differs from the call → not found, one case each; the same with the real call → found (control).
15. two codes in one text, then `yes` → not found for both; two codes in one question → the same; two questions with one code each in one window → each decides for itself.
16. `ok`, `okay`, `sure`, `好` → not found.
17. a yes to an older code: refused, and the text names the day and exactly the changed part (one case each: intent, must, must_not, file added, file removed); without the saved text → refused, "not known"; a changed or forged saved text → still refused. The printed command shows both the old and the new line of each changed part, and no part is in the diff that the summary does not name.

## Acceptance

```yaml
must:
  - a build starts when the operator answered a plain yes to a question that shows the code of the spec's present checks
  - the start prints when and in which session that answer was given
  - when the checks changed after a yes, the refusal names the day of the yes and what changed
must_not:
  - a build starts on an approval line for which no such answer is found
  - a yes to another question, or a yes before the checks were changed, starts a build
  - a message of another agent, a background task, a script or the result of any tool but the question window counts as the operator's answer
  - one yes counts for two sets of checks
  - a standing approval starts a build that touches a gate, a rule, a login, a secret, access rights or any file of security-checks
  - a standing approval starts a build that touches a file which the operator has not put on the list
evidence:
  - id: AS-E1
    kind: offline
    proves: all must and must_not, by tests 1 to 17; each must_not is red on the code before
    intent: A build starts only if you yourself said yes to exactly these checks. If I ask about one thing and you say yes, that yes cannot be used for another thing.
  - id: AS-E2
    kind: offline
    proves: the first must_not on this morning's real false approval, and the first must on a real answer in the logs of the M4 (read-only)
    intent: This morning's false approval is refused by the new check, and a real yes of yours is found.
interface:
  - approval_source.approval_code(name, items, must, must_not, files) -> str
  - approval_source.find(code, projects_dir) -> Answer | None
  - spec_intent.check(path, *, name=None, start_date=None, projects_dir=None) -> list[str]
```

## What this does not do

- It guards against mistakes, not against a program that writes into the logs or types into the terminal under the operator's account.
- A build that was started before 2026-12-31 is not checked again.
- A file on the list can later get sensitive content, or load other code. The gate does not see that: the start prints the files, and the security lead reads a new or changed `source`, `import`, `exec`, outside address or data link in the review.
- `standing approval` stays a statement of Claude. The bound above limits what it can start; it does not prove that the four points hold.
- It does not judge whether the question was good. The start prints question and answer side by side, so that a mix-up is seen.
- It does not cover merges, promotes and live changes; those stay with the operator's own hand.
- An approval given on another computer or in a cloud session is not in these logs: the question is asked once more on the M4.

## What NOT to do

- No text of a real log in a test, a fixture, a message or the repository.
- No environment variable or flag that skips the check; no fallback to the old rule when nothing is found.
- No change to `resume`, `land` or `mark`.
