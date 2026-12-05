# Blind spec review brief — v1.48.0 plan 3 — coordinator activity analysis

**Status:** review brief, 2026-12-02
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Write spec for 3 am vs 4 am vs have them reviewed by neon and fable"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

The spec below (rev 1, inlined in full, written 2026-12-02). Check every claim about existing code against this worktree.

## Files

| File | Change |
|---|---|
| `docs/reference/coordinator-activity-2026-12.md`, `docs/roadmap.md`, `scripts/lib/coord_activity.py`, `scripts/tests/bin/test_coord_activity.py`, `scripts/tests/fixtures/coord_activity/`, `bin/k3dm-codex-dispatch`, `scripts/lib/spec_intent.py` | read only (new files do not exist yet) |

## Questions

1. Are the claims about existing code, data and contracts accurate (file:line)?
2. Is this the smallest slice that meets the intent lines? What would you cut or add?
3. Acceptance: does each must_not have a test that can go red; does each evidence item prove what it claims and carry
   an operator-facing intent; any contract reader or writer missing?
4. Security and privacy: secrets, private data, least privilege, outward messages.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.

---

## The spec (rev 1, inlined)

## v1.48.0 plan 3 — coordinator activity analysis: where Claude's tokens go, by activity, from data already on disk

**Status:** DRAFT rev 1 — spec for review (Neon + Fable); intents not approved; not dispatched
**Approval:** operator, 2026-10-24 ("plan those two caveats with proper release"); spec requested 2026-12-02 ("Write spec for 3 am vs 4 am vs have them reviewed by neon and fable. Then send me intents")
**Source:** `docs/roadmap.md` v1.48.0 plan 3 ("test the 2026-10-24 impression that a Claude bug sweep uses the weekly quota slowly")
**Branch:** `k3d-manager-v1.48.0`
**Risk:** low-medium — read-only, local; reads private session transcripts, so output is aggregate only
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-02

### Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator, deciding which work to hand Claude and which to hand cheaper workers, and when quota will run
   out.
2. **Must never:** print, store or send any conversation text, command text, file content or secret from the
   transcripts; it reads only token counts, times, model names and which kind of tool a turn used.
3. **Done when:** one command shows, per week, how many of Claude's tokens went to each kind of work (bug capture and
   triage, spec writing, reviews, verifying and landing, dispatch handling, conversation), and a short report answers
   whether a bug sweep is cheap.

### Change from the roadmap

The roadmap made this plan wait for a week of plan 5's activity ledger (`bin/k3dm-coord`, not built; plan 5 is parked
for the 2026-12-06 groom). The data already exists, so this plan no longer depends on plan 5:

- **Claude Code session transcripts**, `~/.claude/projects/<project-dir>/*.jsonl` (31 files for k3d-manager on
  2026-12-02; Claude read their structure, not their text): assistant entries carry `message.usage`
  (`input_tokens`, `output_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens`), `message.model`,
  `timestamp`, `sessionId`, and `message.content[]` items of `type: tool_use` with `name` and `input`.
- **The dispatch ledger**, `$K3DM_DISPATCH_WORKTREE_ROOT/ledger.jsonl`: `primary_coordinator` (551 events),
  `codex_usage` (868), `agent_usage` (186), `start`, `land`, `verify`, `state_mark`.

### Change 1 — `scripts/lib/coord_activity.py` (new) and `bin/k3dm-coord-activity` (new wrapper)

1. **Read** each transcript line; keep only assistant entries with `message.usage`. From each keep: timestamp, session
   id, model, the four token counts, and an **activity label**. Drop everything else as soon as the label is computed;
   never keep `input`, `content` text or tool results.
2. **Label** an assistant entry by the tool uses in its `content` (first rule that matches wins; rules in one table in
   the module, each with a unit test):

   | Activity | Matches |
   |---|---|
   | `bug` | `Skill` with `skill` = `bugfix`; `Write`/`Edit` whose `file_path` is under `docs/bugs/` or `docs/*/bugs/`; `Bash` command containing `find-similar-docs` |
   | `spec` | `Write`/`Edit` under `docs/plans/` not starting `review-`; `Skill` `spec-review` |
   | `review` | `Agent` with `model` set; `Write` of `docs/plans/review-*`; `Bash` `codex-dispatch start` with `--role review` |
   | `verify_land` | `Skill` `verify-dispatch`; `Bash` containing `codex-dispatch land`, `codex-dispatch mark`, `make test`, `bats `, `pytest` |
   | `dispatch` | `Bash` containing `codex-dispatch start` (not review), `codex-dispatch status`, `gate-status` |
   | `release` | `Bash` containing `gh pr `, `gh release`, `hub-deploy`, `hub-promote` |
   | `memory` | `Write`/`Edit` under `memory-bank/` or the Claude memory directory |
   | `other_tool` | any other tool use |
   | `conversation` | no tool use |

   Matching uses only the tool name and a substring or path-prefix test on the input; the input string is never logged,
   printed or returned.
3. **Aggregate** by ISO week (local time) × activity: entries, input, output, cache-creation and cache-read tokens, and
   a weighted total (`input + output + cache_creation`, cache reads listed separately). Add per week, from the ledger,
   the count of bugs captured (`docs/bugs` writes), dispatches started and lands, so a "tokens per bug" and "tokens per
   land" ratio can be shown.
4. **Output:** a text table, `--json`, `--since YYYY-MM-DD`, `--project-dir PATH` (default: the k3d-manager project
   transcripts). Exit 0; a transcript line that does not parse is counted (`skipped_lines`), never fatal.

### Change 2 — the answer, `docs/reference/coordinator-activity-2026-12.md` (new)

Claude (not the worker) runs the tool after landing over all transcripts on disk, and writes a one-page report: tokens
by activity per week, tokens per bug captured vs per land and per spec, and a plain answer to "does a bug sweep use the
weekly quota slowly?", with what the data cannot show (below).

### Limits stated in the report

- Tokens, not quota percent: the weekly quota meter is not recorded locally.
- One project's transcripts; other projects' sessions (tw-stock-demo work done from k3d-manager is included, other
  repos' sessions are not unless `--project-dir` is given).
- A turn using two kinds of tool gets the first rule's label.

### What NOT to do

- Never print, log, cache or commit transcript text, tool inputs, tool results or file paths outside the label rules.
- No network; no Anthropic API; read-only on transcripts and ledger.
- No change to `bin/k3dm-codex-dispatch` or the ledger format; no LaunchAgent; no Grafana panel in this slice.
- Tests use synthetic transcript lines built from the field names above (a comment cites the 2026-12-02 structure
  read), never copies of real transcripts.

### Files

| File | Change |
|---|---|
| `scripts/lib/coord_activity.py` | new |
| `bin/k3dm-coord-activity` | new |
| `scripts/tests/bin/test_coord_activity.py` | new |
| `scripts/tests/fixtures/coord_activity/` | new — synthetic transcript and ledger lines |
| `Makefile` | `coord-activity` target |
| `docs/reference/coordinator-activity-2026-12.md` | new — written by Claude after landing (Change 2) |
| `docs/roadmap.md` | plan 3 paragraph: no longer depends on plan 5 |

### Contract readers

Reads Claude Code's transcript format (writer: Claude Code; not ours, may change: unknown fields ignored, missing usage
skipped and counted) and the dispatch ledger (writer: `bin/k3dm-codex-dispatch`). Changes neither.

### My fill-ins (operator: keep or cut)

1. **Weighted total excludes cache reads**, which are listed separately: they are cheap per token but large in volume.
2. **Activity rules as above;** the report states that the labels are heuristic.
3. **The report is written once (December 2026),** not on a schedule.

### Acceptance

```yaml
must:
  - id: M1
    text: "for synthetic transcripts covering every activity rule, the tool attributes each entry's tokens to the right activity and ISO week, with cache reads separate"
  - id: M2
    text: "per-week counts of bugs captured, dispatches started and lands come from the ledger, with tokens-per-bug and tokens-per-land ratios"
  - id: M3
    text: "unparseable lines and entries without usage are counted, not fatal"
must_not:
  - id: N1
    text: "any transcript text, tool input, tool result or secret appears in the output, json or any file the tool writes"
    red_on_prefix: "invariant (new tool); pinned by a fixture whose tool inputs and text contain a unique canary string and a fake token: neither appears in text or json output, and the tool writes no file"
  - id: N2
    text: "a turn's tokens are counted twice or dropped"
    red_on_prefix: "invariant (new); pinned by a fixture whose per-activity sums must equal the fixture's total; mutant double-counting multi-tool turns fails"
  - id: N3
    text: "a bugfix turn is labelled as something else"
    red_on_prefix: "invariant (new); mutant reordering the rule table so `other_tool` precedes `bug` fails the label test"
evidence:
  - id: E1
    proves: [M1, M2, M3, N1, N2, N3]
    kind: offline
    command: "Claude on m4: pytest scripts/tests/bin/test_coord_activity.py; mutants for N2, N3 and one that prints the matched command; make lint-python"
    intent: "The tests fail if the tool puts tokens under the wrong kind of work, counts a turn twice, or lets any conversation or command text slip into what it prints."
  - id: E2
    proves: [M1, M2]
    kind: live
    command: "Claude on m4 after landing: bin/k3dm-coord-activity over all k3d-manager transcripts; per-week totals checked against a direct sum of usage fields; report written"
    intent: "Run over your real sessions, the numbers add up, and a one-page report tells you whether bug sweeps are cheap compared with specs, reviews and landing."
interface:
  - "bin/k3dm-coord-activity [--json] [--since DATE] [--project-dir PATH]; make coord-activity"
```

### Worker environment

k3d-manager, branch from `k3d-manager-v1.48.0`. No network. Do not read `~/.claude/projects/`; use only synthetic
fixtures.

### Worker definition of done

Change 1 and the roadmap line only (Change 2 is Claude's); the new pytest green; `make lint-python` green. Last message:
the diff summary, exact commands and counts, anything you could not run.
