# Open P0 and P1 bugs are not raised when a session starts

**Status:** OPEN — fix spec rev 1, 2026-12-19 (Claude); Neon review and intents pending
**Priority:** P2 (proposed) — two P0 fixes waited 8 and 6 days; workaround: the operator asks, or Sunday's groom
**Introduced by:** pre-existing
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-19
**Branch:** k3d-manager-v1.51.0
**Approval:** operator, 2026-12-19, "yes" (to "Do you want me to write the spec for that session-start check?")
**Prior art:** slug glob in docs/bugs and docs/issues: none; `make find-similar-docs` unavailable (no Keychain access); `bin/k3dm-dispatch-metrics` shows bugs on a dashboard but starts nothing
**Implementer:** Luna; **Verifier:** Claude
**Intent approved:** pending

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
   - **Open:** reuse `_status_value` and `_CLOSED_RE` from `hermes.prior_art`; do not copy them. A doc is open unless its status
     matches `_CLOSED_RE`; no status counts as open, `DEFERRED` too.
   - **Priority:** first `P0`-`P3` after `**Priority:**` in the header (the text before the first `## `). An open doc without one is not
     dropped: it is counted in a last line, `N open bug(s) without a valid priority: <file names>`.
   - **Age:** whole days since the date at the start of the file name; no valid date: `age unknown`. Never the `since` date.
   - **Waiting on:** shown only when it is one of the six words in `docs/process/rules.md#waiting-on-line`; otherwise `not stated` (no line) or
     `invalid`. Nothing else from a doc is printed, only file names that match `^[0-9A-Za-z._-]+\.md$`.
   - **Fix in progress:** an open dispatch with `role` other than `review` and `project` `k3d-manager` whose spec is the bug doc, or whose spec
     header names the bug's file name in a `**Bug:**` or `**Parent:**` field (from that label to the next `**…:**` label). Show the
     slug, and `build running` or, when `exited` is true, `build finished, not landed`. A name elsewhere, such as in
     `**Prior art:**`, does not count. The spec path is read as a path under the root; one that leaves the root, or a missing file, counts as no match.
   - `version` and `slug` must match `^[A-Za-z0-9._-]+$` and not be `.` or `..` before they become a path.
2. **Output of the module when run:** one JSON object in the form `check-context-size.sh` prints, text in `additionalContext`.
   No open P0 or P1 and no doc without priority: no output, exit 0. Else, P0 first, then oldest first:

   ```text
   Open P0/P1 bugs (read from docs/bugs at session start):
   - P0, 9 days: 2026-12-10-….md — build running (hostinger-c2-luna)
   - P0, 7 days: 2026-12-12-….md — NO FIX IN PROGRESS, waiting on: dispatch
   - P1, 5 days: 2026-12-14-….md — no fix in progress, waiting on: dispatch
   Rule: if a P0 has no fix in progress, raise it with the operator before any other work, whatever the handoff says.
   ```

   At most 30 bugs are listed, then `and N more`; the text stays under 9,000 characters (the cap is 10,000) and the rule line is always kept.
   The rule line appears only when a P0 has no fix in progress.
3. **It never hides a failure.** If the dispatch list cannot be read (missing, non-zero exit other than its normal 1, bad JSON, over 5 s), the list is
   still printed, with `fix state unknown` per bug, and the rule line treats unknown as no fix. If `docs/bugs` cannot be read or the module fails, the
   output is one line: `Urgent-bug check could not run: <error class>. Check docs/bugs for open P0/P1 by hand.` Always exit 0, so a session
   starts anyway.
4. **New `.claude/hooks/urgent-bugs.sh`** (executable): runs the module with `python3` from `$CLAUDE_PROJECT_DIR`; if Python itself fails, it
   prints the same "could not run" line as JSON.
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
3. `test_a_review_or_other_project_is_not_a_fix` — open dispatch with role `review`, and one of another project, both naming the bug: no fix in progress.
4. `test_fix_found_through_bug_or_parent_field_only` — spec is the doc; `**Bug:**`; `**Parent:**`; each a fix. Named only in `**Prior art:**` or in the body: not a fix.
5. `test_age_counts_from_the_file_name` — file of 2026-12-12, `since 2026-12-19`, today 2026-12-19: 7 days.
6. `test_open_bug_without_priority_is_named` — counted and named, also when there is no P0 or P1.
7. `test_unreadable_dispatch_list_keeps_the_bugs` — missing program, exit 2, bad JSON, timeout: bugs listed, `fix state unknown`, rule line for a P0.
   Control: exit 1 with valid JSON is normal.
8. `test_failure_is_said_out_loud` — no `docs/bugs`; and through the hook with a `python3` stub that fails: "could not run", valid JSON, exit 0.
9. `test_no_text_from_a_doc_is_printed` — title, status and waiting line hold `CANARY` text and an instruction; a spec path `../../outside.md` and a slug `..`:
   no `CANARY`, nothing outside the root is read.
10. `test_silent_when_nothing_is_open` — empty output, exit 0.
11. `test_hook_is_wired_for_every_start` — `.claude/settings.json` has the hook once, in a `SessionStart` group without a matcher; the file is executable; the old
    hooks are still there.

Mutants for the verifier: U-a (age from `since`) red on 5; U-b (reviews count) red on 3; U-c (whole spec searched) red on 4; U-d (dispatch failure returns
nothing) red on 7; U-e (missing priority skipped) red on 6; U-f (rule line only when the fix state is known) red on 7; U-g (waiting text printed as is) red on 9.

## Contract readers

- `docs/bugs` header lines `Status`, `Priority`, `Waiting on`: other readers `scripts/lib/hermes/prior_art.py`, `scripts/check-bug-status.py`,
  `bin/k3dm-vectordb-metrics`; unchanged, this only adds a reader.
- `bin/k3dm-codex-dispatch open --json` (`:1869-1940`) and `<slug>.run/spec` (writer: `start`): unchanged; new reader. Root from `K3DM_WORKTREE_ROOT`, default as in `:11`.
- `.claude/settings.json` `SessionStart`: reader Claude Code; one entry added.

## Rules

Standard library only. `make lint-python` and the new tests pass. LF endings. No change outside `## Files`.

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
    text: An open P0 without a fix in progress tells Claude to raise it with the operator before any other work.
must_not:
  - id: N1
    text: A failure of the check looks like "no urgent bugs".
    red_on_prefix: new behaviour; mutants U-d and U-f red on test 7
  - id: N2
    text: A review, or a plan that only mentions a bug, counts as a fix in progress.
    red_on_prefix: new behaviour; mutants U-b and U-c red on tests 3 and 4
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
    how: "tests 1-11 and mutants U-a..U-g, run by Claude"
    intent: "Claude shows with tests that open P0 and P1 bugs are listed with their real age, that a P0 nobody is fixing must be raised first, that reviews don't count as fixes, and that a broken check says so instead of staying silent."
  - id: UB-E2
    proves: [M1, M2]
    kind: live
    how: "Claude compares the hook's output with an independent count of docs/bugs; then the operator starts one new session"
    intent: "After the fix lands, you open one new session in this repo, and Claude's first reply there names the open P0 and P1 bugs without being asked."
interface:
  - "additionalContext text of SessionStart; scripts/lib/urgent_bugs.py"
```
