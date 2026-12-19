# Open P0 and P1 bugs are not raised when a session starts

**Status:** OPEN — fix spec rev 2, 2026-12-19 (Claude); Neon review folded in (`docs/reviews/2026-12-19-urgent-bugs-session-start-neon.md`); intents approved
**Priority:** P2 (proposed) — two P0 fixes waited 8 and 6 days; workaround: the operator asks, or Sunday's groom
**Introduced by:** pre-existing
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-19
**Branch:** k3d-manager-v1.51.0
**Approval:** operator, 2026-12-19, "yes" (to "Do you want me to write the spec for that session-start check?")
**Prior art:** slug glob in docs/bugs and docs/issues: none; `make find-similar-docs` unavailable (no Keychain access); `bin/k3dm-dispatch-metrics` shows bugs on a dashboard but starts nothing
**Implementer:** Luna; **Verifier:** Claude
**Intent approval words:** "all approved" (operator, 2026-12-19, to "Do you approve UB-E1, UB-E2 and the change to those two protected files?")
**Intent approved:** operator, 2026-12-19

## What happened

- The last part of the P0 `2026-12-10-hostinger-monitoring-and-nodeports-open-on-public-ipv4.md` read `Waiting on: dispatch` from
  2026-12-11 to 2026-12-19. The P0 `2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md` was triaged "fix now" on
  2026-12-13 and was not dispatched until 2026-12-19.
- Both came up only because the operator asked for the state of v1.51.0. The handoff block named t-rex as the next work, and
  Claude followed it.
- Nothing lists open P0 and P1 bugs at session start: `.claude/settings.json` runs `check-context-size.sh` on every start, and
  `handoff-on-clear.sh` only after `/clear`.
- `Waiting on … since` is no age: the Slack doc's date became 2026-12-19 when Claude edited that line. The date in the file
  name is the day the bug was found.

## Measured (m4, 2026-12-19, read-only)

A trial of the rules below over all of `docs/bugs/` took 0.07 s and listed exactly the six open P0/P1 docs, and no open doc without a
valid priority. `bin/k3dm-codex-dispatch open --json` took 0.26 s. It prints no spec path; the file
`<worktree root>/<version>/<slug>.run/spec` holds that path on one line. Slack `/ask` starts Claude with `--setting-sources ""`
(`scripts/lib/webhook/agent.py:1063,1079`), so project hooks do not run there.

Hook behaviour, official docs https://code.claude.com/docs/en/hooks and `/headless`, read 2026-12-19 (m4 runs Claude Code 2.1.353):
a `SessionStart` group without a matcher runs for every source (`startup`, `resume`, `clear`, `compact`, `fork`); all hooks'
`additionalContext` values reach Claude and do not show as a chat message; each is capped at 10,000 characters; hooks also run in
`claude -p`. `check-context-size.sh` already uses this form here.

## Change

1. **New `scripts/lib/urgent_bugs.py`** (standard library only; functions take the root, the dispatch rows, the worktree root and today's date as
   arguments):
   - **Which files:** `docs/bugs/*.md` only, not folders below it (`docs/bugs/archive/` holds 208 old docs without a status).
   - **Open:** reuse `_status_value` and `_CLOSED_RE` from `hermes.prior_art`; do not copy them. A doc is open unless its status
     matches `_CLOSED_RE`; no status counts as open, `DEFERRED` too.
   - **Priority:** `P0`-`P3` directly after `**Priority:**` on that line, in the header (the text before the first `## `); reuse `_PRIORITY_RE`. `TBD` is no priority, whatever
     a later line says. An open doc without one is not
     dropped: it is counted in a last line, `N open bug(s) without a valid priority: <file names>`.
   - **Age:** whole days since the date at the start of the file name; no valid calendar date: `age unknown`, sorted before the dated ones of the same priority. Never the `since` date.
   - **Waiting on:** reuse `doc_waiting_on`; shown only when it is one of the six words in `docs/process/rules.md#waiting-on-line`; otherwise `not stated` (no line) or
     `invalid`. Nothing else from a doc is printed, only file names that match `^[0-9A-Za-z._-]+\.md$`; a bug whose name does not match is listed as `<unsafe file name>`, never dropped.
   - **Fix state:** from open dispatches of any project (specs always live in this repo) whose `role` is empty or `build`; `review`, `verify` and
     any other role do not count. One matches when its spec is the bug doc, or when the spec header names the bug's file name in a `**Bug:**`, `**Bugs:**`,
     `**Fixes:**` or `**Parent:**` field, also in the middle of a line, up to the next `**…:**` label. A name elsewhere, such as in `**Prior art:**`, does not count.
     States, best one wins: `build running (<slug>)`; `build finished, not landed (<slug>)` when `exited` is true and `exit_rc` is 0;
     `build failed (<slug>)` when `exited` is true with any other `exit_rc`. **Only a running build is a fix in progress.**
     The spec path is read as a path under the root; one that leaves the root, or a missing file, counts as no match.
   - `version` and `slug` must match `^[A-Za-z0-9._-]+$` and not be `.` or `..` before they become a path.
2. **Output of the module when run:** one JSON object in the form `check-context-size.sh` prints, text in `additionalContext`.
   No open P0 or P1 and no doc without priority: no output, exit 0. Else, P0 first, then oldest first:

   ```text
   Open P0/P1 bugs (read from docs/bugs at session start):
   - P0, 9 days: 2026-12-10-….md — build running (hostinger-c2-luna)
   - P0, 7 days: 2026-12-12-….md — NO FIX IN PROGRESS, waiting on: dispatch
   - P1, 5 days: 2026-12-14-….md — no fix in progress, waiting on: dispatch
   Rule: if a P0 has no running build, raise it with the operator before any other work, whatever the handoff says.
   ```

   At most 30 bugs are listed, then `and N more`; of the docs without a priority at most 10 are named, then `and N more`. The text stays under 9,000 characters (the cap is 10,000) and the rule line is always kept.
   The rule line appears only when a P0 has no running build.
3. **It never hides a failure.** If the dispatch list cannot be read (missing, exit other than 0 or 1, bad JSON or JSON that is not a list of objects, over 5 s), the list is
   still printed, with `fix state unknown` per bug, and the rule line treats unknown as no fix. If `docs/bugs` cannot be read or the module fails, the
   output is one line: `Urgent-bug check could not run: <error class>. Check docs/bugs for open P0/P1 by hand.` Always exit 0, so a session
   starts anyway.
4. **New `.claude/hooks/urgent-bugs.sh`** (executable): runs the module with `python3` from `$CLAUDE_PROJECT_DIR`; the imports, `hermes.prior_art` included, are inside the error
   handler. If Python itself fails, the script prints the same "could not run" line as a fixed JSON text that needs neither `python3` nor `jq`.
5. **`.claude/settings.json`:** add the hook beside `check-context-size.sh`, in the group without a matcher, with `"timeout": 15`. Change nothing else there.
6. **`docs/process/rules.md`**, section "Waiting on line": three sentences: what the check prints, the P0 rule (operator, 2026-12-19), and that age counts
   from the file name. `CLAUDE.md` is not changed (10,937 of its 11,000 bytes are used; the hook prints the rule).

## Files

`scripts/lib/urgent_bugs.py` (new), `.claude/hooks/urgent-bugs.sh` (new), `.claude/settings.json`, `docs/process/rules.md`,
`scripts/tests/bin/test_urgent_bugs.py` (new).

## New tests (`scripts/tests/bin/test_urgent_bugs.py`, scratch root and scratch worktree root, fixed date; no real bug doc is read)

1. `test_lists_open_p0_and_p1_p0_first_then_oldest` — docs of P0-P3, open and closed; exact text. A `LANDED` P0 and an open P2 are absent.
   Second case: 60 open P0s with long names: 30 listed, `and 30 more`, under 9,000 characters, rule line present.
2. `test_p0_without_a_fix_is_raised` — rule line present and `NO FIX IN PROGRESS`; control: the same P0 with a running build has neither.
3. `test_only_a_running_build_is_a_fix` — role `review` and role `verify`: no fix. Exited with 0: `build finished, not landed` and the rule line; exited with 1: `build failed`
   and the rule line. One exited and one running build for the same bug, in both orders: `build running`, no rule line. A running build of project `tw-stock-demo`: a fix.
4. `test_fix_found_through_bug_or_parent_field_only` — spec is the doc; `**Bug:**` (also mid-line), `**Bugs:**`, `**Fixes:**`, `**Parent:**`; each a fix. Named only in `**Prior art:**` or in the body: not a fix.
5. `test_age_counts_from_the_file_name` — file of 2026-12-12, `since 2026-12-19`, today 2026-12-19: 7 days. `2026-02-30-….md`: `age unknown`, listed first.
6. `test_open_bug_without_priority_is_named` — counted and named, also when there is no P0 or P1. `**Priority:** TBD` followed by `**Parent:** P0 …` is one of them. A doc in `docs/bugs/archive/` is not read.
7. `test_unreadable_dispatch_list_keeps_the_bugs` — missing program, exit 2, bad JSON, `null`, `{}`, timeout: bugs listed, `fix state unknown`, rule line for a P0.
   Control: exit 0 and exit 1 with a valid list are normal.
8. `test_failure_is_said_out_loud` — no `docs/bugs`; and through the hook with a `python3` stub that fails: "could not run", valid JSON, exit 0.
9. `test_no_text_from_a_doc_is_printed` — title, status and waiting line hold `CANARY` text and an instruction; a spec path `../../outside.md` and a slug `..`:
   no `CANARY`, nothing outside the root is read. A P0 whose file name has a space is listed as `<unsafe file name>`.
10. `test_silent_when_nothing_is_open` — empty output, exit 0.
11. `test_hook_is_wired_for_every_start` — `.claude/settings.json` has the hook once, in a `SessionStart` group without a matcher; the file is executable; the old
    hooks are still there.

Mutants for the verifier: U-a (age from `since`) red on 5; U-b (reviews count) red on 3; U-c (whole spec searched) red on 4; U-d (dispatch failure returns
nothing) red on 7; U-e (missing priority skipped) red on 6; U-f (rule line only when the fix state is known) red on 7; U-g (waiting text printed as is) red on 9; U-h (an exited build counts as a fix) red on 3.

## Contract readers

- `docs/bugs` header lines `Status`, `Priority`, `Waiting on`: other readers `scripts/lib/hermes/prior_art.py`, `scripts/check-bug-status.py`,
  `bin/k3dm-vectordb-metrics`; unchanged, this only adds a reader.
- `bin/k3dm-codex-dispatch open --json` (`:1869-1940`) and `<slug>.run/spec` (writer: `start`): unchanged; new reader. Root from `K3DM_WORKTREE_ROOT`, default as in `:11`.
- `.claude/settings.json` `SessionStart`: reader Claude Code; one entry added.

## Rules

Standard library only, and valid under Python 3.9 (`/usr/bin/python3` on a Mac): run the new tests' hook case with it when present. `make lint-python`,
`shellcheck .claude/hooks/urgent-bugs.sh` and the new tests pass. LF endings. No change outside `## Files`.

## Landing

`land` refuses `.claude/*` files without `--allow-instruction-files`, on purpose: they steer Claude. The operator's approval for exactly
`.claude/hooks/urgent-bugs.sh` and `.claude/settings.json` was asked together with the intents. **Instruction files approved:** operator, 2026-12-19, "all approved"; these two files only

## What NOT to Do

- Do not block a session from starting, call the network, write any file, or change `bin/k3dm-codex-dispatch`.
- Do not change `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` or `memory-bank/`. Do not commit with `--no-verify`. No PR.

## Definition of Done

- [ ] Changes 1-6, 11 new tests green, `make lint-python` and `make test-pytest` green; report the files changed.

## Acceptance

```yaml
must:
  - id: M1
    text: Every session start lists each open P0 and P1 with its age since it was found, what it waits for and whether a build is running.
  - id: M2
    text: An open P0 without a running build tells Claude to raise it with the operator before any other work.
must_not:
  - id: N1
    text: A failure of the check looks like "no urgent bugs".
    red_on_prefix: new behaviour; mutants U-d and U-f red on test 7
  - id: N2
    text: A review, a crashed or finished build, or a plan that only mentions a bug counts as a fix in progress.
    red_on_prefix: new behaviour; mutants U-b, U-h and U-c red on tests 3 and 4
  - id: N3
    text: Editing a bug doc makes the bug look younger.
    red_on_prefix: new behaviour; mutant U-a red on test 5
  - id: N4
    text: Free text from a bug doc reaches the session through this check.
    red_on_prefix: new behaviour; mutant U-g red on test 9
evidence:
  - id: UB-E1
    proves: [M1, M2, N1, N2, N3, N4]
    kind: offline
    how: "tests 1-11 and mutants U-a..U-h, run by Claude"
    intent: "Claude shows with tests that open P0 and P1 bugs are listed with their real age, that a P0 nobody is fixing must be raised first, that reviews and crashed builds don't count as fixes, and that a broken check says so instead of staying silent."
  - id: UB-E2
    proves: [M1, M2]
    kind: live
    how: "Claude compares the hook's output with an independent count of docs/bugs; then the operator starts one new session"
    intent: "After the fix lands, you open one new session in this repo, and Claude's first reply there names the open P0 and P1 bugs without being asked."
interface:
  - "additionalContext text of SessionStart; scripts/lib/urgent_bugs.py"
```
