# t-rex v0.0.1 child A — `codex-dispatch open --json` and the t-rex registry row

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); not reviewed; no intents
**Parent:** `docs/plans/t-rex-v0.0.1-live-agent-view.md` (enabling work for the t-rex project; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`; base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (new output mode of a read-only subcommand; one data row)

## Before You Start

Read `memory-bank/activeContext.md`, then `bin/k3dm-codex-dispatch` `_dispatch_open` (about lines 1835-1880) and the
usage text (about line 493), `scripts/tests/bin/codex_dispatch_project.bats` test `project P7` (about line 136), and
`scripts/etc/projects.list`.

## Goal

t-rex needs the open dispatch list as data. `open` prints text only (`v0.0.20 tsd-v0020-pr22-review 1d agent_usage
[tw-stock-demo]`). Add `--json`, which prints the same rows as one JSON array, and register the t-rex project so later
dispatches can use `--project t-rex`.

## Change

### 1. `bin/k3dm-codex-dispatch` `_dispatch_open`

- New flag `--json` in the option loop. `--json` with `--count` is an error: `_dispatch_error "--json and --count cannot be combined"`.
- Pass it to the Python block as a sixth argument (`"$json"`, `1` or `0`).
- In the Python block, for each row that the text mode prints today (same filters: version, project, not landed,
  abandoned or closed), build one object with exactly these keys:
  `version` (string), `slug` (string), `project` (string; `k3d-manager` when the ledger has none),
  `role` (string; `""` when none), `agent` (string; the start event's `agent`, `"codex"` when absent),
  `age_days` (integer; same calculation as today), `last_event` (string; same as today's fourth field),
  `started_ts` (integer; the start event's `ts`, `0` when absent).
  Rows keep today's order (sorted by version, then slug).
- With `--json`: print `json.dumps(rows, separators=(",", ":"))` followed by a newline, nothing else on stdout, and exit 0
  (also when the array is empty). The ledger-missing early return prints `[]` and exits 0 when `--json` is set.
- Without `--json`, output and exit codes are unchanged byte for byte (including today's exit 1 when rows are printed).
- Usage line: `bin/k3dm-codex-dispatch open [--version vX.Y.Z] [--project NAME] [--count | --json]`.

### 2. `scripts/etc/projects.list`

Append one row: `t-rex|~/src/gitrepo/personal/t-rex|wilddog64/t-rex|tag|main`

### 3. Tests — `scripts/tests/bin/codex_dispatch_project.bats` (new tests, names exact)

Use the P7 ledger fixture style (a scratch `K3DM_WORKTREE_ROOT/ledger.jsonl`). Parse JSON with `python3 -c` or `jq`.
1. `project P7j: open --json lists the same rows as text, as an array with the fixed keys` — four starts (one
   k3d-manager, two dirused, one dirused `role:review` with `agent:agy`) plus one dirused task that has a `land`
   event: the array has exactly the four open rows, each object has exactly the eight keys, `project` is `k3d-manager`
   for the row without one, the review row has `role` `review` and `agent` `agy`, the landed task is absent; status 0.
2. `project P7j: open --json filters by --project and --version like text` — `--project dirused` returns only dirused
   rows; `--version v1.44.2` returns only that row.
3. `project P7j: open --json prints [] and exits 0 when nothing is open` — one start plus its `abandon`; output is
   exactly `[]`; status 0. And with no ledger file at all: output `[]`, status 0.
4. `project P7j: open --json refuses --count` — non-zero status, message contains `cannot be combined`.
5. `project P7j: text open output is unchanged` — the P7 fixture: text output and status equal the values the existing
   P7 test asserts (positive control that `--json` did not change the default).
6. `registry R1: t-rex row is well formed` — `scripts/etc/projects.list` has exactly one line starting `t-rex|`, with
   five `|`-separated fields, scheme `tag`, repo `wilddog64/t-rex`.

## Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | `--json` in `_dispatch_open`, usage line |
| `scripts/etc/projects.list` | one row |
| `scripts/tests/bin/codex_dispatch_project.bats` | tests 1-6 |

Existing tests that read `open` or the registry and must stay green unchanged: `codex_dispatch_project.bats` (all),
`codex_dispatch.bats`, `codex_dispatch_abandon.bats`, `codex_dispatch_close.bats`, `codex_dispatch_one_per_file.bats`,
`scripts/tests/bin/test_waiting_queue.py` (it copies the real `projects.list` at `:275`, then writes its own list).

## Contract readers

`open` text output: `scripts/lib/waiting_queue.py` reads the ledger directly, not `open` (unchanged); the
`k3dm-waiting` dispatch source is unaffected. New reader of `open --json`: t-rex child B.

`scripts/etc/projects.list` (adding a row):
- `bin/k3dm-codex-dispatch:15,39` — field lookup and name list; a new row adds `t-rex` as a valid `--project`.
- `scripts/lib/waiting_queue.py:154-195` `prs()` — runs `gh pr list -R wilddog64/t-rex`. Proof (m4, 2026-12-10, gh as
  the operator): `gh pr list -R wilddog64/t-rex --state open --json number` returns `[]`, rc 0. **Owed before dispatch:**
  the same command on the hub (m5) with the hub's gh token; if it fails, the whole `prs` source shows `unknown` there
  (`waiting_queue.py:247`), which would hide other projects' PRs on the hub. If the hub lacks access, this spec adds a
  per-repo `try` in `prs()` instead of the row reaching the hub unguarded.
- `bin/k3dm-vectordb-metrics:1176-1185,1233-1245` — publishes per-project bug metrics; a missing clone is skipped with a
  message, any other error is caught per project. t-rex has no `docs/bugs/` yet; expected result is zero rows.

## Rules

- Bash 3.2 compatible; tests pass under bash 5 and `/bin/bash` 3.2; non-final `[[ ]]` in bats end with `|| false`.
- `shellcheck -S warning bin/k3dm-codex-dispatch` clean. LF endings. No other edits.

## What NOT to Do

- Do NOT update `memory-bank/`; do NOT run git add, commit or push; do NOT create a PR; do NOT skip hooks.
- Do NOT change text-mode output, `--count` output or any exit code of the existing modes.
- Do NOT add fields beyond the eight keys, or print anything but the JSON line on stdout in `--json` mode.
- Do NOT modify files outside the Files table.

## Definition of Done

- [ ] Changes 1-3; `env -i` bats on the files listed above under bash 5 and `/bin/bash` 3.2; shellcheck clean.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `feat(codex-dispatch): open --json for t-rex; register the t-rex project`.)

## Acceptance

```yaml
must:
  - id: M1
    text: open --json prints one JSON array of the open rows with exactly the eight keys, same filters and order as text mode, exit 0 even when empty or with no ledger
  - id: M2
    text: t-rex is a registered project (one well-formed row)
must_not:
  - id: N1
    text: text-mode or --count output or exit codes change
    red_on_prefix: invariant guarded by test 5 and the existing P7 test; mutant M-a (print the JSON in text mode too) red on test 5
  - id: N2
    text: --json leaks a landed/abandoned task, drops the review row, or mixes other text into stdout
    red_on_prefix: tests 1-3 red on pre-fix (no --json); mutants M-b (skip the land/abandon filter in json mode) red on 1/3, M-c (print a header line before the array) red on 1, M-d (exit 1 when rows exist, as text does) red on 1
  - id: N3
    text: --json combined with --count silently picks one
    red_on_prefix: test 4 red on pre-fix (unknown option message differs); mutant M-e (drop the combination check) red on 4
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude - env -i bats on the listed files under bash 5 and /bin/bash 3.2, shellcheck; pre-fix red; mutants M-a..M-e applied (count==1) and each red; registry row grep
    intent: "A laptop test shows the dispatch tool can now list its open agent runs as data for t-rex, with the same rows as before and nothing finished mixed in, that the old text listing is unchanged, and that t-rex is a project the dispatch tool knows."
interface:
  - bin/k3dm-codex-dispatch open --json
  - scripts/etc/projects.list row "t-rex"
```

No live evidence: a local read-only output mode; t-rex child B is its first consumer and is verified there.

## Review history

- rev 1 (Claude, 2026-12-10).
