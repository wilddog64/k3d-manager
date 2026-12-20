# t-rex waiting page, child A: chat questions on the list, ids that stay the same, one entry per task

**Status:** LIVE-VERIFIED — dd17c4c1, 2026-12-18 (TA-E1, TA-E2 PASS: [`docs/captures/2026-12-18-trex-child-a/`](../captures/2026-12-18-trex-child-a/README.md)); rev 2, 2026-12-18 (Claude); Neon review folded in (`docs/reviews/2026-12-18-trex-page-child-a-neon.md`); intents approved
**Parent:** `docs/plans/t-rex-waiting-page.md` (enabling work for the t-rex project; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (one new local state file; read-only adapter changes)
**Prior art:** exact-slug scan of `docs/bugs` and `docs/issues`: `docs/bugs/2026-12-03-waiting-queue-shows-ok-while-ci-running.md` (P3, related: the text output stays as it is here); similarity search unavailable (Keychain locked in this shell)
**Intent approved:** operator, 2026-12-18
**Intent approval words:** "approved those two" (reply to TA-E1 and TA-E2, 2026-12-18)

## Before You Start

Read `memory-bank/activeContext.md`, then `bin/k3dm-trex-source`, `bin/k3dm-waiting`, `scripts/lib/waiting_queue.py`,
`scripts/lib/webhook/redact.py` (`scrub_credentials`), `scripts/lib/hermes/pr_checks.py` (`RUNNING`),
`scripts/tests/bin/test_trex_source.py`, `scripts/tests/bin/test_waiting_queue.py`.

## Goal

The t-rex page will show, for each project, what waits on the operator. Four things in today's data prevent that:

1. A question Claude asks in chat is recorded nowhere.
2. Waiting rows get the id `waiting/{index}` (`bin/k3dm-trex-source:109`), so an id moves to another item when one clears.
3. Waiting rows have `project: null` (same line), so they cannot be shown under a project.
4. A finished build run appears twice (run `done`, and "land or abandon"), and a running CI is not shown at all.

## The item contract (t-rex/v1, inlined)

Item keys today: `id` (unique in the document, 1-200 characters; **a duplicate id makes t-rex reject the whole document**),
`parent`, `kind` (`run`|`attention`), `state` (`idle`|`working`|`done`|`blocked`|`error`), `blocked_kind`
(`permission`|`question`|`auth`|`review`|`other`|null, non-null only when `blocked`), `title`, `project`, `agent`,
`detail`, `since_ts`, `progress`. Readers ignore unknown item keys, so optional keys may be added.

## Change

### 1. New `scripts/lib/chat_questions.py` (stdlib plus `webhook.redact`)

- Store: `${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager/waiting/questions.json`, content
  `{"v":1,"questions":[{"id","project","title","suggest","why","since_ts"}]}`. An empty `XDG_STATE_HOME` counts as unset
  (`os.environ.get("XDG_STATE_HOME") or ...`). `id` is `secrets.token_hex(6)`, drawn again if an open question has it, so a
  question asked again after closing is a new item. `since_ts` is an int, `suggest` and `why` a string or null.
- `clean(text, cap)`, in this order: `scrub_credentials` on the raw text (some of its patterns need the line starts); drop
  format, surrogate and private-use characters and turn control characters and line separators into spaces; collapse
  whitespace and strip; `scrub_credentials` again (an invisible character may have split a token); cut to `cap`. Caps: title
  200, suggest 300, why 300. `suggest` or `why` that is empty after this becomes null.
- `add(project, title, suggest=None, why=None, now=None)` returns the id. `project` must match
  `^[A-Za-z0-9][A-Za-z0-9._-]{0,59}$`, title must not be empty after cleaning: otherwise `ValueError`. An open question
  with the same project and cleaned title returns its existing id, keeps `since_ts` and updates `suggest` and `why`.
  At most 50 open questions: the 51st raises `ValueError`.
- `close(question_id)` removes it and returns True, or False when there is none. The operator's answer is never stored.
- `load()` returns `[]` when the file does not exist, and raises `ValueError` with a fixed message (no input text, also for a
  JSON error) on anything that is not the schema above: exactly the top-level keys `v` and `questions`, exactly the six
  question keys, `type(x) is int` for `v` and `since_ts` (a bool is not an int here), ids 12 hex and unique. It never creates a file or directory. A damaged file is never overwritten: `add` and `close` then raise too.
- Writes: take an exclusive `fcntl.flock` on `questions.lock` beside the store, for the whole read-change-write; write a
  temporary file in the same directory with mode 0600, `fsync`, `os.replace`; directory mode 0700, lock file opened with mode 0600.
- `close` on a missing store returns False and creates nothing, not even the lock file.

### 2. New `bin/k3dm-question` (Python 3, executable, `sys.dont_write_bytecode = True` like `bin/k3dm-waiting`)

- `add --project NAME --title TEXT [--suggest TEXT] [--why TEXT]`: prints the id.
- `close ID`: exit 0, or exit 1 with `k3dm-question: no open question <ID>` on stderr. Check `ID` against
  `^[0-9a-f]{12}$` first; otherwise exit 2 without repeating the value.
- `list [--json]`: text lines `<id> <project>: <title>`; `--json` prints the array. Exit 0 when empty.
- A `ValueError` prints one line on stderr and exits 2, with no traceback.

### 3. `scripts/lib/waiting_queue.py`

- New `questions()`: one row per open question, oldest first: `{"source":"questions","status":"waiting","id":<id>,
  "project","action":<title>,"suggest","why","since_ts"}`. Import `chat_questions` inside the function.
- `collect()`: add `("questions", questions)` after `prs`. It is local, so `--offline` still reads it. A failure gives the
  existing `unknown` row.
- `render()`: after the three existing groups, print `questions:` and its lines **only when there are rows**, so the text
  output without questions does not change.

### 4. `bin/k3dm-trex-source`

Every item keeps today's eleven keys. Question items also carry `suggest` and `why` (string or null, at most 1000
characters); no other item does.

| Waiting row | Item |
|---|---|
| `dispatches`, `waiting`, with non-empty `version` and `slug` equal to an open dispatch row | no item of its own. The run item becomes `state: "blocked"`, `blocked_kind: "review"`, with its `detail` unchanged (including `land refused`) |
| `dispatches`, `waiting`, no such open row | id `waiting/dispatch/<version>/<slug>`, or `waiting/dispatch/<12 hex of SHA-256 of action>` when either is missing or empty; project null |
| `ci`, `waiting` | id `waiting/ci/<branch>` (or `waiting/ci`), project `k3d-manager` |
| `ci`, `ok`, with a non-empty `checks` list | id `ci/<branch>` (or `ci`), kind `run`, project `k3d-manager`, title `CI on <branch>` (or `CI`). Any check state in `pr_checks.RUNNING`: state `working`, detail `<n> of <m> checks still running`. Every state `success`, `skipped` or `neutral`: state `done`, detail `<m> checks passed`. Otherwise state `idle`, detail `no clear result` |
| `ci`, `ok`, without `checks` | no item, as today |
| `prs`, `waiting` | id `waiting/pr/<repo>/<number>`, project = last part of `<repo>` |
| `prs`, `unknown`, with `repo` | id `waiting/prs-unknown/<repo>`, project = last part of `<repo>` |
| `questions`, `waiting` | id `waiting/question/<id>`, kind `attention`, state `blocked`, blocked_kind `question`, project, title = `action`, detail `"Question from Claude"`, `since_ts`, `suggest`, `why` |
| any other `unknown` | id `waiting/unknown/<source>`, project null |

- The queue cleans `version` and `slug` (`waiting_queue.clean`: escapes `&<>`, cuts at 100 characters); `open --json` does
  not. A slug changed by that does not join and takes the second line of the table: it shows twice, but is never lost.
- An empty project becomes null. `suggest` or `why` that is not a string becomes null.
- `skipped` gives no item, as today. All other fields of these items stay as they are now (`error` for `unknown`,
  `blocked`/`review` for the others).
- The dispatch half must be read before waiting rows are mapped. When the dispatch half failed, every dispatches row takes
  the second line of the table, so nothing waiting is lost.
- After building all rows and before the 500 cut, drop any later item whose `id` was already used. In the 500 cut,
  `attention` items and `blocked` or `error` runs are kept first; the order among the kept rows does not change.
- `pr_checks` is imported inside `main`, after adding `<repo>/scripts/lib` to `sys.path`. If the import fails, use the
  same five names as a local fallback tuple, so the adapter still prints a document.

### 5. Documentation

`docs/howto/operator-waiting-queue.md`: a section "Questions asked in chat" with the three commands, where the file is,
that answers are never stored, and that secrets must not be put in a question although they are filtered.

### 6. Tests (names exact)

Every test sets `HOME` and `XDG_STATE_HOME` to scratch directories and asserts that the store path is inside them first.

New `scripts/tests/bin/test_chat_questions.py`:

1. `test_add_list_close_round_trip` — through `bin/k3dm-question`: add prints 12 hex; `list --json` shows exactly the six
   keys; close exits 0 and the list is empty; a second close exits 1; `close 'x;y'` exits 2 and does not echo `x;y`.
2. `test_same_question_keeps_id_and_since` — same title with other spacing and a new suggestion, later `now`: same id, same
   `since_ts`, new suggestion, one entry. Control: the same title in another project makes a second entry.
3. `test_text_is_cleaned_and_scrubbed` — title with ESC, a newline, U+202E and `token=canary123`; a `why` in
   which a Vault-style token (`s.` and 30 letters, after a space) starts 10 characters before the cap; a three-line text with
   `client-key-data: canary456` on line 2; a `ghp_` token split by U+200B: none of the canaries, not even the part before the
   cut, is in the file or in either list output. Control: ordinary words from each text are present, and
   `scrub_credentials` alone leaves the first 10 characters of the Vault-style token unchanged.
4. `test_rejects_bad_input` — projects `""`, `../x`, `a b`, 61 characters; titles empty and only control characters; the
   51st open question: exit 2 each, no traceback, file bytes unchanged.
5. `test_damaged_store_is_never_overwritten` — invalid JSON; wrong `v`; a question with a missing key; a question with an
   extra key; an extra top-level key; `since_ts: true`; two equal ids: `load`, `add` and `close` raise `ValueError`, bytes unchanged. Control: the same calls work on a valid file.
6. `test_modes_and_lock` — the test holds `flock` on `questions.lock` while a child process runs `add`: the child has not
   finished after 1 s and the store is unchanged; after release it finishes and the entry is there. Then eight processes
   start together at a `multiprocessing.Barrier`, five adds each: 40 entries. File and lock mode 0600, directory 0700, no
   temporary file left. `list` and `close` on a missing store create nothing. `XDG_STATE_HOME=""` uses `$HOME/.local/state`.

`scripts/tests/bin/test_waiting_queue.py`:

7. new `test_questions_rows_and_offline` — two stored questions: `collect(offline=True)` has two rows with the stated keys,
   oldest first; `render` ends with `questions:` and two lines; with a damaged store, one `unknown` row for `questions` and
   the other sources still present.
8. new `autouse` fixture `_scratch_state` — for every test in the file, `HOME` and `XDG_STATE_HOME` point into `tmp_path`, and
   it asserts that the store path is inside. Without it `test_sources_report_unknown_error_class_only`,
   `test_pr_source_filters_drafts_and_non_release_heads_and_fails_closed`, `test_collect_render_has_three_exact_next_steps`
   and `test_branch_validation_and_offline_dispatch` would read the operator's real questions. Their assertions stay the same.
9. changed `_make_cli_sandbox` — also copy `scripts/lib/chat_questions.py`, `scripts/lib/webhook/__init__.py` and
   `scripts/lib/webhook/redact.py`; its scratch `XDG_STATE_HOME` stays as it is.

`scripts/tests/bin/test_trex_source.py` (`harness` may take a flag to copy `pr_checks.py`):

10. new `test_waiting_ids_do_not_move` — rows: red CI, one PR, one question; run again without the CI row: the ids of the
    other two are unchanged, and no id matches `^waiting/[0-9]+$`.
11. new `test_projects_filled` — CI, PR, unknown-PR and question rows carry the stated project.
12. new `test_finished_build_shows_once` — open row exited, plus its dispatches row: exactly one item mentions the slug,
    `blocked`/`review`, detail contains `awaiting land`; the same with `land_refused`, whose detail stays
    `land refused`; a dispatches row without an open row
    gives one `waiting/dispatch/...` item; with the dispatch half failing, the waiting item is still there.
13. new `test_ci_run_states` — checks with one `in_progress`; all `success`; one `cancelled`; no `checks`: `working`, `done`,
    `idle`, no item. Repeat the first case without `pr_checks.py` in the scratch repo: still `working`.
14. new `test_question_item_shape` — question items have thirteen keys (the eleven, `suggest`, `why`), every other
    item exactly the eleven.
15. new `test_duplicate_ids_and_cap` — two equal CI rows: one item; 600 working runs plus one question: 500 items, unique
    ids, the question is among them.
16. changed `test_one_failed_half_still_emits`, `test_trex_source_validates_and_isolates` — the id `waiting/0` becomes
    `waiting/ci`. No other assertion changes.

## Files

| File | Change |
|---|---|
| `scripts/lib/chat_questions.py` | new store |
| `bin/k3dm-question` | new command |
| `scripts/lib/waiting_queue.py` | `questions()`, `collect()`, `render()` |
| `bin/k3dm-trex-source` | item mapping |
| `docs/howto/operator-waiting-queue.md` | new section |
| `scripts/tests/bin/test_chat_questions.py` | tests 1-6 |
| `scripts/tests/bin/test_waiting_queue.py` | tests 7-9 |
| `scripts/tests/bin/test_trex_source.py` | tests 10-16 |

## Contract readers

By `grep -rln "waiting_queue\|k3dm-waiting\|k3dm-trex-source" bin scripts Makefile .github`, 2026-12-18:

- `waiting_queue` is imported by `bin/k3dm-waiting:13` and `scripts/tests/bin/test_waiting_queue.py`. `notify` reads only
  `ci()`, so Slack messages do not change.
- `bin/k3dm-waiting --json`: read by `bin/k3dm-trex-source` only. New source name `questions`.
- `bin/k3dm-trex-source`: read by t-rex through `~/.config/t-rex/sources.json`. t-rex v0.0.1 ignores unknown item keys
  (its `docs/source-protocol.md`, "Forward compatible") and shows a `blocked` run under both "Agents" and "Needs you"
  (`src/ui.rs`), so a finished build still appears under "Needs you" after its own waiting row is gone.
- `questions.json`: written by `bin/k3dm-question` only. It sits beside `ci-red.json`, which does not change.

## Rules

- `make lint-python`; pytest on the three test files; `_agent_audit` as AGENTS.md requires. LF endings. No shell in
  subprocess calls.
- Never print a rejected value or an exception message that contains input text.

## What NOT to Do

- Do NOT update `memory-bank/`; do NOT run git add, commit or push; do NOT create a PR; do NOT skip hooks.
- Do NOT change the text output of `bin/k3dm-waiting` when there are no questions.
- Do NOT store the operator's answers. Do NOT add a network listener, a notification or a schedule.
- Do NOT modify files outside the Files table.

## Definition of Done

- [ ] Changes 1-6; the three pytest files green; `make lint-python`; `_agent_audit`.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `feat(waiting): chat questions, stable ids and one entry per task for the t-rex page`.)

After landing, Claude records each question it asks with `bin/k3dm-question add` and closes it when the operator answers;
that rule goes into Claude's own instructions, not into this change.

## Acceptance

```yaml
must:
  - id: M1
    text: a question can be recorded, listed and closed on m4, and appears in the waiting queue and the t-rex document with its project, suggestion, reason and age
  - id: M2
    text: every waiting item has an id that does not depend on the other items, and a project whenever the row names a repository
  - id: M3
    text: a finished build appears once, as needing the operator, and a CI run in progress appears as working
must_not:
  - id: N1
    text: a question loses its text filter, or a damaged store is overwritten
    red_on_prefix: tests 3 and 5 red on pre-fix (no module); mutants M-a (cut before scrub) red on 3, M-b (treat a damaged file as empty) red on 5, M-c (no lock) red on 6 (the held lock)
  - id: N2
    text: ids move, repeat, or lose an item that waits on the operator
    red_on_prefix: tests 10 and 12 red on pre-fix; mutants M-d (id from the index) red on 10, M-e (no duplicate check) red on 15, M-f (plain cut at 500) red on 15, M-g (drop every dispatches row) red on 12
  - id: N3
    text: CI without a clear result is shown as passed
    red_on_prefix: test 13 red on pre-fix; mutant M-h (anything not running is done) red on 13
  - id: N4
    text: the waiting queue's text output changes when there are no questions, or a test reads the operator's real questions
    red_on_prefix: invariant guarded by test_collect_render_has_three_exact_next_steps and the fixture in 8; mutant M-i (always print the questions group) red on that test
evidence:
  - id: TA-E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4]
    command: by Claude - pytest on the three test files with a scratch HOME, make lint-python; pre-fix red; mutants M-a..M-i applied (count==1) and each red on its named test
    intent: "A laptop test shows that a question Claude asks you is kept on the waiting list until it is closed, with secrets filtered out, that each item keeps its own identity when others clear, and that finished work shows once."
  - id: TA-E2
    kind: live
    proves: [M1, M2, M3]
    command: by Claude on m4 - record one real open question, run bin/k3dm-trex-source, close another item, run it again, close the question; compare ids and projects
    intent: "On the real Mac, one of Claude's actual open questions shows up in the list under the right project, keeps its identity while other items change, and disappears once it is closed."
interface:
  - bin/k3dm-question add|close|list
  - bin/k3dm-waiting --json rows with source "questions"
  - bin/k3dm-trex-source item ids and the optional keys suggest and why
```

## Review history

- rev 1 (Claude, 2026-12-18).
- rev 2 (Claude, 2026-12-18): Neon (READY WITH FIXES, 3 blocking) folded in: a token that the cut really breaks in test 3;
  scratch state for every queue test; the sandbox keeps its own state path; `waiting` stated for dispatches rows; a held-lock
  test; slug join fallback stated; store schema, lock mode and random ids; text filter before and after whitespace.
