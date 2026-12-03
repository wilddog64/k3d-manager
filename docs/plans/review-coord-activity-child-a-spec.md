# Blind spec review brief — plan 3 child A (match real command forms)

**Status:** review brief, 2026-12-02
**Repo / branch:** k3d-manager `k3d-manager-v1.48.0`. Read only.
**Intent approved:** operator, 2026-12-02 (parent intents inherited)
**Intent approval words:** parent plan intents approved 2026-12-02; this child is enabling work
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| `scripts/lib/coord_activity.py`, `scripts/tests/bin/test_coord_activity.py`, `docs/plans/v1.48.0-coordinator-activity-analysis.md` | read only |

## Questions

1. Do the Change 1 normalisation rules (segment split, wrapper stripping, env, `bash -c`, basename) label every real-shape command in Change 2, and leave every negative unlabelled? Any shape that would still be missed or wrongly matched (heredocs, `$(...)`, quoted operators, `&` background)?
2. Do the thirteen positives really fail on the landed module, and do the four mutants each go red with the listed tests?
3. Could the change break the parent's no-leak rules (N1) or dedupe/priority (N2, N3)?
4. Is the E2 metric honest, given that "real run" uses the same parser? Anything the spec states that is false?

## Output

Verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES), then numbered findings: severity, file:line, problem, fix. No praise.

---

# v1.48.0 plan 3 — child A: match the command forms Claude actually runs

**Status:** READY — child of an in-flight plan; intents inherited
**Parent:** `docs/plans/v1.48.0-coordinator-activity-analysis.md` (Changes 1 and 3 LANDED `b6483020`; Change 2, the report, blocked on this)
**Intent approved:** operator, 2026-12-02 (parent intents; E1 intent unchanged: "The tests fail if the tool counts a turn twice, puts a bug sweep's tokens under the wrong kind of work, or lets any conversation text, command, file path or session id slip into what it prints.")
**Approval:** enabling work for the parent (CLAUDE.md "Enabling work rides with its parent"): no WIP slot, no cap count.
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`
**Risk:** low — a read-only local analysis tool; no live system
**Implementer:** Luna (codex). **Verifier:** Claude.

## Why

Claude's E2 run on m4, 2026-12-02, over all k3d-manager transcripts (counts only, no command text read out): the
landed rules leave unlabelled 810 of 812 `codex-dispatch start` commands, 686 of 693 `status`, 734 of 745 `land`/`mark`,
1,598 of 1,632 `bats`/`pytest` and 413 of 538 `gh pr`. The parent spec (Claude's defect) wrote its rule examples by hand
as bare `codex-dispatch land`; real commands have:

- a path prefix and the `k3dm-` name: `bin/k3dm-codex-dispatch land …`, `/abs/path/bin/k3dm-codex-dispatch start …`;
- a compound line: `cd /repo; bin/k3dm-codex-dispatch land …`, `git push … && bin/k3dm-codex-dispatch start …`,
  `W=/x; cd $W; env -i HOME=… PATH=… python3 -m pytest …`, several lines separated by newlines;
- leading assignments and `env`: `TZ=UTC bats x`, `env -i HOME=a PATH=b bash --norc -c 'bats x'`,
  `env PYTHONDONTWRITEBYTECODE=1 python3 -m pytest`.

## Change 1 — `scripts/lib/coord_activity.py`

1. Split a `Bash` command into **segments** on newlines and the shell operators `;`, `&&`, `||`, `|` (outside quotes;
   use `shlex.shlex(command, posix=True, punctuation_chars=True)` and break on the operator tokens). A command matches a
   rule if **any segment** matches. On a `shlex` error fall back to no match (as today).
2. In each segment repeatedly drop, until none applies: leading `(`/`{` tokens; the words `!`, `do`, `then`, `else`,
   `if`, `while`, `until`, `time`, `builtin`, `command`; `timeout`, its options and its duration; `NAME=value` words;
   and `env` with its options (words starting `-`) and its `NAME=value` words. (Real shapes: `( cd /x; bats t )`,
   `{ bin/k3dm-codex-dispatch status s; }`, `for s in a b; do bin/k3dm-codex-dispatch mark …; done`,
   `timeout 600 bin/k3dm-codex-dispatch land …`.)
3. If the first word is then `bash`/`sh`/`zsh` with `-c`, apply 1–2 to the `-c` string (one level only).
4. Compare the **basename** of the segment's first word: `k3dm-codex-dispatch` or `codex-dispatch` both mean the
   dispatcher (so `bin/k3dm-codex-dispatch land` and `/abs/bin/k3dm-codex-dispatch land` match as `codex-dispatch land`).
   `bats`, `pytest`, `gh`, `make`, `python3` are compared by basename too (`/opt/homebrew/bin/bats` is `bats`).
5. The rule table, priorities and path rules are unchanged. `hub-deploy` / `hub-promote` / `find-similar-docs` stay
   "token anywhere in a segment".
6. Near-misses that must still **not** match: `echo bin/k3dm-codex-dispatch land`, `grep pytest x`,
   `cat bin/k3dm-codex-dispatch`, `echo make test-only`, `git log -- docs/bugs` (a Bash path, not a Write/Edit).

## Change 2 — `scripts/tests/bin/test_coord_activity.py`

Add parametrized positive cases, each in the real shapes above (written as literals in the test, from Claude's
capture of the forms, m4 2026-12-02; no real paths beyond `/repo`, `/x`):

- `cd /repo; bin/k3dm-codex-dispatch land --slug s --test "make test"` → `verify_land`
- `git push -q origin b && bin/k3dm-codex-dispatch start --spec docs/plans/p.md --slug s` → `dispatch`
- `/repo/bin/k3dm-codex-dispatch start --spec p --role review --parent s` → `review`
- `bin/k3dm-codex-dispatch status s 2>&1 | tail -3` → `dispatch`
- `cd /x\nbin/k3dm-codex-dispatch mark --slug s --state offline_tested` (two lines) → `verify_land`
- `W=/x; cd $W; env -i HOME=/h PATH=/p TZ=UTC python3 -m pytest -q t.py` → `verify_land`
- `env -i HOME=/h PATH=/p bash --norc --noprofile -c 'bats a.bats'` → `verify_land`
- `TZ=UTC /opt/homebrew/bin/bats a.bats` → `verify_land`
- `cd /repo; gh pr view 5 --json state` → `release`
- `( cd /x; TZ=UTC bats a.bats )` → `verify_land`
- `{ bin/k3dm-codex-dispatch status s; }` → `dispatch`
- `for s in a b; do bin/k3dm-codex-dispatch mark --slug $s --state offline_tested; done` → `verify_land`
- `timeout 600 bin/k3dm-codex-dispatch land --slug s --no-test` → `verify_land`

and the near-misses in Change 1 item 6, plus `for f in a; do echo bats; done`, as negatives. Existing tests stay green unchanged.

## Proof before dispatch

Claude prototyped Change 1 in a scratch script against the landed `_matches` (m4, 2026-12-02, all k3d-manager
transcripts, counts only): real runs unlabelled 0 of 656 land/mark, 0 of 633 start, 0 of 624 status, 0 of 676
bats/pytest, 0 of 528 gh pr; all negatives unmatched. Without item 2's wrapper stripping, 14-49% stayed unlabelled.
The "real run" count uses the same parser, so it shows the rules cover what the parser finds; the residual it cannot
see (about 60 unparseable heredocs) is reported, not hidden.

## Files

| File | Change |
|---|---|
| `scripts/lib/coord_activity.py` | Change 1 |
| `scripts/tests/bin/test_coord_activity.py` | Change 2 |

## What NOT to do

- Do not change priorities, the path rules, dedupe, spans, output or the no-leak rules.
- Do not read `~/.claude/projects/`; literals only. Do not add a dependency.

## Acceptance

```yaml
must:
  - id: M1
    text: "each real-shape command in Change 2 gets its activity; any segment of a compound command can match; dispatcher matched by basename k3dm-codex-dispatch or codex-dispatch"
must_not:
  - id: N1
    text: "a real dispatch, land, mark, test or gh pr command in a compound or path-prefixed form is left unlabelled"
    red_on_prefix: "the thirteen Change 2 positives fail on b6483020's module (it compares words[:2] of the whole line)"
  - id: N2
    text: "an echo/grep/cat mentioning a rule word is labelled"
    red_on_prefix: "invariant; pinned by the six negatives and a mutant matching rule words anywhere in a segment"
evidence:
  - id: E1
    proves: [M1, N1, N2]
    kind: offline
    command: "Claude: pytest scripts/tests/bin/test_coord_activity.py (TZ=UTC, scratch HOME); the thirteen positives red on b6483020's module; mutants: drop segment split; drop basename; drop wrapper stripping; match anywhere; ruff on both files; make lint-python"
    intent: "The tests fail if the tool counts a turn twice, puts a bug sweep's tokens under the wrong kind of work, or lets any conversation text, command, file path or session id slip into what it prints."
  - id: E2
    proves: [M1]
    kind: live
    command: "Claude on m4, counts only: per kind (dispatch start/status, land/mark, bats/pytest, gh pr), real runs (a segment headed by the command after Change 1 normalisation) under 5% unlabelled, with mentions-only and unparseable commands counted and shown separately; then the parent's E2 report. Prototype on m4 2026-12-02: 0 of 3,117 real runs unlabelled, about 60 unparseable heredoc commands"
    intent: "Run over your real sessions, the totals match the existing usage dashboard's numbers, and a one-page report tells you whether bug sweeps are cheap compared with specs, reviews and landing, and how much of the time could not be labelled."
interface:
  - "unchanged: bin/k3dm-coord-activity [--json] [--since DATE] [--tz TZ] [--project-dir PATH]"
```

## Worker definition of done

Changes 1–2; `TZ=UTC python3 -m pytest -q scripts/tests/bin/test_coord_activity.py`, `ruff check` on both files and
`make lint-python` green. No network. Last message: diff, exact commands and counts.
