# Paper-cut git pattern is flagged by CodeQL as a slow regular expression

**Status:** LIVE-VERIFIED — 2026-12-14: CodeQL green on PR #173 head `f3472346`, alerts 44/45 fixed (not dismissed)
**Fix commit:** `6493b65d`
**Live evidence:** 2026-12-14 · run codeql-49453316310 · env github-code-scanning-pr173-f3472346 · scenario alerts-44-45-fixed-not-dismissed-0-open · commit 6493b65d02afbf4a1fd6af9be0182f839fdd8352 · proves E2
**Priority:** P2 (security scanner finding, rated high by CodeQL; measured impact is negligible, see Cause)
**Introduced by:** 9be208c4
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Intent approved:** operator, 2026-12-14
**Intent approval words:** "go ahead", to: offline, same classifier results for every tested command and the flagged pattern gone; on GitHub, CodeQL green with alerts 44 and 45 fixed, not dismissed
**Branch:** `k3d-manager-v1.50.0`
**Parent:** `docs/plans/v1.50.0-paper-cut-loop-a-capture-hook.md` (enabling work for the v1.50.0 release PR #173; no new plan slot)
**Triage:** fix now → v1.50.0 — operator, 2026-12-14 ("yes", to writing the fix spec and sending it to Luna)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (one pure function in one library file; same results for every command)
**Prior art:** none above threshold (by grep for `redos` and `_GIT_SUB` in docs/bugs and docs/issues, 2026-12-14)

## Symptom

On release PR #173 the CodeQL check fails with two `py/redos` alerts (code-scanning alerts 44 and 45, severity high)
on `scripts/lib/papercut.py:43`, the pattern `_GIT_SUB`:

```
^(?:\s+-[Cc]\s+\S+)*\s+(commit|push|merge|rebase|pull|am|cherry-pick)(?=\s|$)
```

CodeQL reports possible exponential backtracking on two shapes: alert 44, input starting with `\t-C` followed by
many `\tx22!\t-C`; alert 45, input starting with `\t-C\t` followed by many `!x22-Cx22`.
The failing check blocks the merge gate.

## Cause

The repeated group ends in an unbounded `\S+` and is followed by `\s+`, which a static scanner treats as ambiguous.
Measured on m4 (Python 3.13, 2026-12-14): four crafted shapes, including both CodeQL examples, capped at the
classifier's 4,096-character limit, each took at most 0.1 ms. CPython's matcher does not blow up here because `\S+`
cannot cross whitespace, so the split into tokens is unique. The finding is a scanner match, not a demonstrated hang;
it still has to be cleared for the gate, and the fix is simpler code.

## Change

In `scripts/lib/papercut.py`, replace `_GIT_SUB` with a small word-based helper, used where `classify()` now calls
`_GIT_SUB.match(rest)`:

- split `rest` on whitespace;
- while the next word is exactly `-C` or `-c` and a word follows it, skip both;
- if the next word is in `SUBS["git"]` (the existing tuple; do not copy the list), return it; otherwise return `None`.

`classify()` must return exactly what it returns today for every command (the existing positive and negative tables
in `scripts/tests/bin/test_papercut.py` stay unchanged and green). No other regular expression changes.

## Files

| File | Change |
|---|---|
| `scripts/lib/papercut.py` | remove `_GIT_SUB`; add the helper; `classify()` uses it |
| `scripts/tests/bin/test_papercut.py` | add the tests below; keep `test_classify_command_without_a_shell_parser` unchanged |

## Tests (new, in `scripts/tests/bin/test_papercut.py`)

1. `test_git_options_before_subcommand`: `git -C /p commit` → `("git","commit")`; `git -c a=b push` →
   `("git","push")`; `git -C a -C b rebase -i` → `("git","rebase")`; `git -C /p status` → `None`;
   `git -C` → `None`; `git -Cx commit` → `None` (attached form is not an option pair today); `git -C /p` → `None`;
   `git\t-C\t/p\tcommit` → `("git","commit")`.
2. `test_git_pattern_has_no_nested_repeat`: reads `scripts/lib/papercut.py` and asserts the text
   `(?:\s+-[Cc]\s+\S+)*` does not occur (red on pre-fix; it guards against reintroducing the flagged pattern).
3. `test_classify_crafted_long_input_is_fast`: for the two inputs
   `("git" + "\t-C" + "\tx22!\t-C" * 1000)[:4096]` and `("git" + "\t-C\t" + "!x22-Cx22" * 1000)[:4096]`, `classify()` returns `None` and the loop of 200 calls finishes in under 1 second. This is an
   invariant (green on pre-fix too, by the measurement above); say so in the test's docstring.

## What NOT to do

- Do not change `_WATCH`, `_EXCLUDED`, `_POS`, `SUBS`, `TOOLS` or `decide()`.
- Do not add a dependency or a shell parser (`shlex`): the module is deliberately parser-free.
- Do not dismiss or suppress the CodeQL alert, and do not add a `# lgtm`/`codeql` suppression comment.
- Do not touch the hook template, the howto or `~/.claude/settings.json`.

## Acceptance

```yaml
must:
  - id: PG-1
    text: classify() gives the same tool and subcommand for every command in the existing tables and for git with -C/-c option pairs.
must_not:
  - id: PG-N1
    text: papercut.py keeps the repeated group that CodeQL flags (alerts 44 and 45).
evidence:
  - id: PG-E1
    proves: [PG-1, PG-N1]
    kind: offline
    intent: The paper-cut classifier still names the same tool and step for every command we test, including git with -C before the step, and the flagged pattern is gone from the file.
    command: python3 -m pytest -q scripts/tests/bin/test_papercut.py scripts/tests/bin/test_papercut_hook.py
  - id: PG-E2
    proves: [PG-N1]
    kind: live
    intent: On GitHub, the CodeQL check on the release PR turns green and alerts 44 and 45 show as fixed, not dismissed.
    command: by Claude, gh api repos/wilddog64/k3d-manager/code-scanning/alerts/44 and /45 after the push
interface:
  - papercut.classify
```
