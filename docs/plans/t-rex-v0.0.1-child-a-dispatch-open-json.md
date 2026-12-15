# t-rex v0.0.1 child A — k3d-manager as t-rex's first source: `open --json`, `bin/k3dm-trex-source`, registry row

**Status:** LANDED — 1eaee649 (auto: land 2026-12-10; verify pending); rev 3, 2026-12-10 (Claude); Neon r1 and r2 folded in; redesigned to the t-rex source protocol; intents approved
**Parent:** `docs/plans/t-rex-v0.0.1-live-agent-view.md` (enabling work for the t-rex project; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`; base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (new read-only output mode, a read-only adapter script, one data row, one per-repo error guard)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "Approved" (reply to the A, B and C intents sent 2026-12-10)

## Before You Start

Read `memory-bank/activeContext.md`, then: `bin/k3dm-codex-dispatch` `_dispatch_open` (about 1835-1880) and its usage
line (about 493); `scripts/tests/bin/codex_dispatch_project.bats` (setup at :12 and test `project P7` at :136);
`scripts/lib/waiting_queue.py` `dispatches()` (:132-151), `prs()` (:154-179) and `collect()` (:240-250); `bin/k3dm-waiting`;
`scripts/etc/projects.list`; `scripts/tests/bin/test_waiting_queue.py`.

## Goal

t-rex (a separate, agent-agnostic terminal view) reads **sources**: local programs that print one JSON document in the
t-rex protocol `t-rex/v1` (inlined below). k3d-manager is its first source. This child adds the data k3d-manager needs to
expose (`open --json`), the adapter that maps k3d-manager's dispatches and waiting queue onto `t-rex/v1`
(`bin/k3dm-trex-source`), and the `t-rex` project row so later t-rex work can be dispatched. All k3d-manager knowledge
stays in k3d-manager; t-rex never names it.

## The t-rex/v1 document (contract, owned by t-rex; inlined)

One JSON object on stdout, nothing else:
```
{"schema":"t-rex/v1","generated_ts":<int unix seconds>,"items":[<item>, ...]}
```
Item keys: `id` (string, required, non-empty, unique in the document, at most 200 chars), `parent` (string or null), `kind`
(`"run"` or `"attention"`), `state` (`"idle"`, `"working"`, `"done"`, `"blocked"` or `"error"`), `blocked_kind`
(`"permission"`, `"question"`, `"auth"`, `"review"`, `"other"` or null; non-null only when state is `blocked`),
`title` (string, required), `project` (string or null), `agent` (string or null), `detail` (string or null),
`since_ts` (int or null), `progress` (int 0-100 or null). At most 500 items. Every key is present on every item (null
where not applicable).

## Change

### 1. `bin/k3dm-codex-dispatch` `_dispatch_open` — `--json`

- New flag `--json`. Refuse `--json` with `--count` (`_dispatch_error "--json and --count cannot be combined"`)
  **before** the missing-ledger early return, in either order of the flags.
- Pass `json` (`1`/`0`) to the Python block as a sixth argument. With `--json` and no ledger file, print `[]`, exit 0.
- For each row text mode prints (same filters: version, project, not `land`, `abandon` or `close`), build an object
  with exactly these ten keys, each coerced so `null` or a float in the ledger never leaks:
  `version` = `str(...)`, `slug` = `str(...)`, `project` = `str(first project or "k3d-manager")`,
  `role` = `str(role of the latest start or link event that has one, else "")` (json mode only; text and `--count`
  unchanged), `agent` = `str(starts[0].get("agent") or "codex")`, `age_days` = the text-mode formula computed from the
  coerced `started_ts` (so a `null` or float `ts` cannot raise; text mode itself is left as is),
  `last_event` = `str(events[-1].get("event") or "unknown")`, `started_ts` = `int(starts[0].get("ts") or 0)`,
  `exited` = `true` when a `codex_exit` or `agent_exit` event comes after the latest `start` or `resume`, else `false`
  (the same rule as `waiting_queue.py:143-146` and `bin/k3dm-codex-dispatch:2049-2053`), `exit_rc` = `int` of that
  exit event's `exit` when `exited` and it is an int, else `null` (ten keys in all).
- Print `json.dumps(rows, separators=(",", ":"))` and a newline, nothing else on stdout; exit 0 (also when empty).
- Text mode and `--count`: output and exit codes unchanged byte for byte (text mode still exits 1 when rows print).
- Usage line: `bin/k3dm-codex-dispatch open [--version vX.Y.Z] [--project NAME] [--count | --json]`.

### 2. New `bin/k3dm-trex-source` (Python 3, executable, `#!/usr/bin/env python3`, stdlib only)

Prints one `t-rex/v1` document. No arguments except optional `--offline` (passed to `k3dm-waiting`). Steps:
- Run, **concurrently** (two threads), `[<repo>/bin/k3dm-codex-dispatch, open, --json]` (timeout 10 s) and
  `[<repo>/bin/k3dm-waiting, --json]` (+ `--offline` when given; timeout from `K3DM_TREX_WAITING_TIMEOUT`, an integer
  1-60, default 25 when unset or invalid), where `<repo>` is the parent of the script's own directory. No shell. The
  whole adapter thus finishes within about 26 s, inside t-rex's default 30 s source timeout.
- Map each open row to an item: `id` = `"dispatch/<version>/<slug>"`, `parent` null, `kind` `"run"`, `project` =
  row project, `agent` = row agent, `title` = `"<slug> (<version>)"`, `since_ts` = `started_ts` or null when 0,
  `progress` null, `blocked_kind` null; `state` and `detail`:
  - `last_event` `land_refused` → `"error"`, detail `"land refused"`;
  - not exited → `"working"`, detail `"last <last_event>"`;
  - exited → `"done"`, detail `"exited rc <exit_rc>, awaiting land"` (`rc ?` when null) for a build run, or
    `"exited rc <exit_rc>"` for role `review`/`verify`.
  Role, when not empty, is appended to detail as `", role <role>"`. Run items are never `blocked`: the operator's
  action for an exited build run comes from the waiting queue's single `dispatches` row, so it shows once.
- Map each waiting row whose `status` is not `ok` or `skipped` to an item: `id` = `"waiting/<n>"` (n = index),
  `parent` null, `kind` `"attention"`, `project` null, `agent` null, `title` = row `action` (or `"<source>: <status>"`
  when absent), `detail` = row `source`, `since_ts` null, `progress` null; `state` `"error"` with `blocked_kind` null
  when status is `unknown`, else `"blocked"` with `blocked_kind` `"review"`.
- A sub-command that fails to start (`OSError`), times out, exits non-zero, prints invalid JSON, prints JSON that is not
  a list, or has a non-object element adds one item `id` `"source-error/dispatch"` or `"source-error/waiting"`, `kind`
  `"attention"`, `state` `"error"`, `title` `"k3d-manager <dispatch|waiting> unavailable: <spawn failed|timeout|exit
  N|invalid json>"`, other optional keys null; the other half is still emitted. Exit 0 whenever a document is printed.
- Strings copied from the sub-commands pass through unchanged (t-rex sanitizes on display). Caps: `id` at most 200 chars
  (when longer: first 183 chars + `"#"` + first 16 hex of the SHA-256 of the full id, so ids stay unique); every other
  string at most 1000 chars; at most 500 items.

### 3. `scripts/lib/waiting_queue.py` `prs()` — one failing repo does not hide the others

Wrap the per-repo `gh pr list` call and its parsing in `try/except (subprocess.SubprocessError, OSError, ValueError,
TypeError, KeyError, AttributeError)`; on failure append one row `{"source": "prs", "status": "unknown", "repo": <repo>, "error":
<exception type name>, "action": f"unknown prs for {repo}: {type name}"}` and continue with the next repo. Rows for
healthy repos are unchanged.

### 4. `scripts/etc/projects.list`

Append exactly: `t-rex|~/src/gitrepo/personal/t-rex|wilddog64/t-rex|tag|main`

### 5. Tests (names exact)

`scripts/tests/bin/codex_dispatch_project.bats` (scratch `K3DM_WORKTREE_ROOT/ledger.jsonl`, P7 style; JSON parsed
with `python3 -c 'import json,sys; d=json.loads(sys.stdin.read())'` as one document):
1. `project P7j: open --json rows, keys, types, defaults and order` — ledger: k3d-manager start without `agent`,
   `role` or `ts`; dirused start `agent:codex`, `ts` 1700000000.5 (float), then `codex_usage`; dirused start
   `role:review`, `agent:agy` then `agent_exit` with `exit: 0`; a start with `"ts": null` and `"role": null`; a start
   (no role) then `link` with `role: review`; a start, `codex_exit` `exit: 1`, then `resume`; dirused task with `land`;
   dirused review task with `close`. Assert: exactly the open rows, sorted by (version, slug); each has exactly the ten
   keys; `type(...) is int` for `age_days` and `started_ts` (float becomes 1700000000, null becomes 0), `exited` is
   bool, `exit_rc` int or None, others str; defaults (`agent` `codex`, `role` `""`, `project` `k3d-manager`); role
   `review` on the linked task; `exited` false on the resumed task and true with `exit_rc` 0 on the `agent_exit` task;
   `last_event` `codex_usage` on the float-ts row; landed and closed tasks absent; status 0.
2. `project P7j: open --json filters by --project and --version like text`.
3. `project P7j: open --json prints [] with nothing open or no ledger` — exact output `[]`, status 0, both cases.
4. `project P7j: open --json refuses --count in either order, even with no ledger` — `--json --count` and
   `--count --json`, ledger present and absent: non-zero, message contains `cannot be combined`.
5. `project P7j: text open output is unchanged` — P7 fixture: exactly the expected number of lines, every line matches
   `^v[0-9.]+ [A-Za-z0-9._-]+ [0-9]+d [a-z_]+( \[[a-z0-9-]+\])?$`, no line starts with `[` or `{`; status as today.
6. `registry R1: t-rex row is well formed and resolvable` — reads `"$BATS_TEST_DIRNAME/../../../scripts/etc/projects.list"`
   (not `$K3DM_PROJECTS_LIST`): exactly one line equal to the row in Change 4, no trailing space. Then, with
   `K3DM_PROJECTS_LIST` pointed at that real file and a scratch `K3DM_WORKTREE_ROOT`, `start --project t-rex --branch
   v0.0.1 --spec <scratch>/missing.md` fails without the text `unknown or invalid project` (project lookup at
   `bin/k3dm-codex-dispatch:1081-1083` runs before anything else touches the spec), and the negative control
   `--project nope` fails with that text. The scratch worktree root holds no new directory afterwards.

New `scripts/tests/bin/test_trex_source.py` (pytest; stub `bin/k3dm-codex-dispatch` and `bin/k3dm-waiting` in a
scratch repo copy holding the real `bin/k3dm-trex-source`; assert the scratch layout first):
7. `test_document_shape` — stubs print one open row (exited false) and the real 2026-12-10 waiting capture (below):
   output parses as one object, `schema` `t-rex/v1`, `generated_ts` int, every item has all eleven keys with the
   stated types, ids unique and 1-200 chars, `blocked_kind` null on every non-blocked item.
8. `test_state_mapping` — open rows: not exited; exited build (`exit_rc` 1); exited review; `land_refused`. Waiting
   rows: `dispatches` `waiting`, `unknown`, `ok`, `skipped`. States in order: `working`; `done` with detail containing
   `rc 1, awaiting land`; `done` with no `awaiting land`; `error`; `blocked`/`review`; `error`; `ok` and `skipped`
   absent. No item of kind `run` has state `blocked` (each exited build run appears once in "needs you", via the
   waiting row).
9. `test_one_failed_half_still_emits` — dispatch stub exits 1: document has the waiting items plus
   `source-error/dispatch` with title containing `exit 1`; waiting stub sleeps 5 s with `K3DM_TREX_WAITING_TIMEOUT=2`:
   `source-error/waiting` with `timeout`, and the whole run takes under 4 s (the halves run concurrently); stub prints
   `{}`, `[1]` or invalid text: `invalid json`; stub path not executable: `spawn failed`. Exit 0 in all.
10. `test_offline_flag_passed` — the waiting stub records its argv: `--json --offline` with `--offline`, `--json` without.
11. `test_no_shell_and_caps` — the script never uses `shell=True` or `os.system` (static check of the file, with a
    positive control that the check finds a planted `shell=True` in a scratch copy); two 1500-char slugs sharing their
    first 1400 chars give two ids of at most 200 chars that differ, and titles of exactly 1000 chars; 600 open rows
    yield 500 items.

`scripts/tests/bin/test_waiting_queue.py` (new test):
12. `test_prs_one_failing_repo_keeps_others` — three-row projects list; gh stub fails for the first repo, returns
    `[1]` (non-object element) for the second and one release PR for the third: `unknown` rows naming the first two
    repos and the third repo's PR row; no exception.

Real waiting capture for tests 7-8 (m4, 2026-12-10T15:52Z):
`[{"source":"ci","status":"waiting","branch":"k3d-manager-v1.50.0","sha":"230af94328ec6d4d4540fe1cf8b4792cf059627b","checks":["test (4)","test-python"],"url":"https://github.com/wilddog64/k3d-manager/actions/runs/48584818647/job/149288223107","action":"fix red CI on k3d-manager-v1.50.0 @230af943: test (4), test-python"}]`

## Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | `--json` in `_dispatch_open`, usage line |
| `bin/k3dm-trex-source` | new adapter |
| `scripts/lib/waiting_queue.py` | per-repo guard in `prs()` |
| `scripts/etc/projects.list` | one row |
| `scripts/tests/bin/codex_dispatch_project.bats` | tests 1-6 |
| `scripts/tests/bin/test_trex_source.py` | tests 7-11 |
| `scripts/tests/bin/test_waiting_queue.py` | test 12 |

## Regression tests (must stay green unchanged except as listed above)

`codex_dispatch.bats`, `codex_dispatch_abandon.bats`, `codex_dispatch_close.bats`, `codex_dispatch_one_per_file.bats`,
the existing tests in `codex_dispatch_project.bats` and `test_waiting_queue.py`. Under `/bin/bash` 3.2,
`codex_dispatch_project.bats` tests `project P2` and `project P4` already fail on the base
(`docs/bugs/2026-12-07-codex-dispatch-project-p2-p4-fail-under-bash32.md`): run that file under 3.2 with
`bats --filter 'project P1|project P3|project P5|project P6|project P7|registry R1'` and in full under bash 5.

## Contract readers

- `open` text and `--count`: unchanged. New reader of `open --json`: `bin/k3dm-trex-source` only.
- `role` in `--json` reads the latest start/link role (same as `waiting_queue.py:145` and `dispatch_overlap.py:83`);
  text and `--count` keep their current reading (open P2 `docs/bugs/2026-11-17-open-count-ignores-linked-review-role.md`).
- `scripts/etc/projects.list` (new row): `bin/k3dm-codex-dispatch:15,39` (t-rex becomes a valid `--project`);
  `scripts/lib/waiting_queue.py:154-179` (`gh pr list -R wilddog64/t-rex --state open --json
  number,title,url,isDraft,headRefName`; with Change 3 a failure there is one `unknown` row, not a lost `prs` source);
  `bin/k3dm-vectordb-metrics:1176-1245` (missing clone skipped at :1184, missing `docs/bugs` skipped, per-project try at
  :1241-1244: expected zero rows for t-rex).
- t-rex/v1 is owned by t-rex (child B writes its `docs/source-protocol.md`); this adapter is its first producer.

## Proof owed before dispatch

- Hub (m5) `gh pr list -R wilddog64/t-rex --state open --json number,title,url,isDraft,headRefName` with the hub's gh
  token: result recorded (host, date). Change 3 makes a failure harmless; the proof says whether the hub shows t-rex PRs.
- m4 proof (2026-12-10, gh as the operator): the `--json number` form returned `[]`, rc 0.

## Rules

- Bash 3.2 compatible; bats under bash 5 and `/bin/bash` 3.2 (filter above); non-final `[[ ]]` end with `|| false`.
- `shellcheck -S warning bin/k3dm-codex-dispatch`; `make lint-python`; `_agent_audit` as AGENTS.md requires. LF endings.

## What NOT to Do

- Do NOT update `memory-bank/`; do NOT run git add, commit or push; do NOT create a PR; do NOT skip hooks.
- Do NOT change text-mode or `--count` output or exit codes; do NOT add keys beyond the ten (open) and eleven (items).
- Do NOT add third-party Python packages; do NOT use a shell in the adapter.
- Do NOT modify files outside the Files table.

## Definition of Done

- [ ] Changes 1-5; bats per Regression tests; pytest on `test_trex_source.py` and `test_waiting_queue.py`;
      shellcheck; `make lint-python`; `_agent_audit`.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `feat(t-rex): k3d-manager source adapter, open --json, per-repo PR guard; register t-rex`.)

## Acceptance

```yaml
must:
  - id: M1
    text: open --json prints one array of open rows with exactly ten typed keys, same filters and order as text, exit 0 even when empty or with no ledger
  - id: M2
    text: bin/k3dm-trex-source prints one valid t-rex/v1 document mapping dispatches and waiting rows to items with the stated states, and still emits the healthy half when one sub-command fails
  - id: M3
    text: t-rex is a registered project, and one repo's PR listing failure no longer hides other repos' PRs
must_not:
  - id: N1
    text: text-mode or --count output or exit codes change
    red_on_prefix: invariant guarded by test 5 and the existing P7 test; mutant M-a (also print the JSON array in text mode) red on test 5
  - id: N2
    text: open --json leaks a landed or closed task, emits null or float values, or mixes other text into stdout
    red_on_prefix: tests 1-3 red on pre-fix; mutants M-b (skip the land/abandon/close filter in json mode) red on 1, M-c (drop the int() coercion of ts) red on 1 (float ts row), M-d (print a header line first) red on 1, M-e (exit 1 when rows exist) red on 1, M-j (role from starts[0] only) red on 1 (linked row), M-k (exited = any exit event) red on 1 (resumed row)
  - id: N3
    text: --json with --count is accepted, or the adapter drops a healthy half, maps states wrongly, shows one exited run twice, breaks the id limit, or uses a shell
    red_on_prefix: test 4 red on pre-fix; adapter tests 7-11 red on pre-fix (no script); mutants M-f (drop the combination check) red on 4, M-g (exited ignored, always working) red on 8, M-h (raise on a failed sub-command) red on 9, M-i (subprocess with shell=True) red on 11, M-l (exited build run mapped to blocked) red on 8, M-m (run the halves one after the other) red on 9, M-n (cap ids at 1000 like other strings) red on 11
  - id: N4
    text: one failing repo hides other repos' PRs
    red_on_prefix: test 12 red on pre-fix (whole prs source becomes unknown)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4]
    command: by Claude - env -i bats (bash 5 full; /bin/bash 3.2 with the filter), pytest on the two Python test files, shellcheck, make lint-python; pre-fix red; mutants M-a..M-i applied (count==1) and each red on its named test
    intent: "A laptop test shows k3d-manager can now describe its running agents and its waiting-on-you list in t-rex's own format, keeps reporting one half when the other is broken, leaves its existing listings unchanged, and no longer loses every project's pull requests when one repository cannot be read."
interface:
  - bin/k3dm-codex-dispatch open --json
  - bin/k3dm-trex-source [--offline]
  - scripts/etc/projects.list row "t-rex"
```

No live evidence here: t-rex child B's live check (E2) runs this adapter against the real ledger and queue.

## Review history

- rev 1 (Claude, 2026-12-10): `open --json` and registry row.
- rev 2 (Claude, 2026-12-10): operator principle "t-rex should provide an interface ... Treat k3d-manager as its first
  contract client" -> adapter `bin/k3dm-trex-source` emitting t-rex/v1. Neon r1 (READY WITH FIXES, 4 blocking) folded
  in: bash 3.2 P2/P4 filter; regression list moved out of Files; tests 1 and 5 strengthened (types, defaults,
  last_event, close exclusion, exact text lines); coercion of null/float; hub gh proof listed and made harmless by a
  per-repo guard (Change 3); R1 reads the real registry; latest start/link role in json mode; `--json --count` checked
  before the missing-ledger return in either order; lint-python and `_agent_audit` in DoD.
- rev 3 (Claude, 2026-12-10): Neon r2 (READY WITH FIXES, 4 blocking) folded in: id cap 200 with hash suffix; float and
  null `ts` rows and exact int types; R1 resolves the project through `start`'s registry lookup with a negative
  control; exited runs map to `done` so each needs-you entry appears once and review runs never do; link and resume
  cases in test 1; halves run concurrently within 26 s; non-list JSON and spawn errors; `exit_rc` key; AttributeError
  in the per-repo guard; line ranges; `_agent_audit` in DoD.
