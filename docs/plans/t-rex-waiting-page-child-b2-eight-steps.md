# t-rex waiting page, child B2: the eight steps per repo

**Status:** SPEC rev 1 — 2026-12-19 (Claude); Neon review and intents pending
**Parent:** `docs/plans/t-rex-waiting-page.md` ("Status bar per repo"; enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head
**Worker:** Luna via `bin/k3dm-codex-dispatch`
**Risk:** low (read-only, local data only, no new network call, no new file written)
**Proof of outside behaviour:** `docs/captures/2026-12-18-trex-child-b-sources/README.md`, sections "Sources for the eight steps (B2)" and "Rules checked on the real ledger"
**Prior art:** child B1 (`docs/plans/t-rex-waiting-page-child-b1-repo-facts.md`), same module and tests
**Intent approved:** pending

The error lines for a red step are child B2b, not this one: they need network calls and a secret filter.

## Before You Start

Read `memory-bank/activeContext.md`, then `scripts/lib/trex_projects.py` (all), `bin/k3dm-trex-projects`,
`scripts/lib/spec_intent.py:225-245`, `scripts/tests/bin/test_trex_projects.py` (`FakeRunner`, `world_factory`).

## Goal

Each entry of `projects` gets two more keys, `task` and `task_read`. All other keys keep their values.

```json
"task_read":"ok",
"task":{"slug":"trex-waiting-page-b1-luna","title":"t-rex waiting page, child B1: facts per repo",
 "needs_operator":false,"moved_ts":1797655325,"current":"promote",
 "steps":[{"step":"plan","state":"done","detail":"spec found","since_ts":null}, "... eight in all"]}
```

- `steps`: always eight, in the order `plan, review, approve, code, build, promote, deploy, live`.
- `state`: `done`, `running`, `waiting` (on the operator), `failed`, `pending` (still to come), `unknown`, `not_used`.
- `current`: the first step that is `running`, `waiting`, `failed` or `pending`; else null.
- `needs_operator`: true when a step is `waiting`.
- `task_read`: `unknown` when the ledger is missing, unreadable or has a line that is not a JSON object; then `task` is null.
  With `ok`, a null `task` means the repo has no task.

## Which task is shown

Group the ledger by (version, slug), as `_read_ledger` does. Project, role and the life events are defined as there.
The ledger is read once per run and both users get the same events. Groups without a `start` or without a slug are ignored.

- **Build:** role is not `review` or `verify`. A group with `abandon`, or with `close` and no `land`, is dropped.
- **Plan of a build:** `spec` of its last `start`. It must match `^docs/(plans|bugs)/[A-Za-z0-9._-]+\.md$` and is read from the k3d-manager
  root, for every project (measured: all 422 builds of 30 days keep it there).
- **Plan of a review** (role `review`, not abandoned, started in the last 30 days): `spec` of a review is its **brief**, not
  the plan. Take the first match of `docs/(?:plans|bugs)/[A-Za-z0-9._-]+\.md` in the brief's text whose file name does not
  start with `review-` and that exists. The brief's path must match the same pattern or `^docs/reviews/[A-Za-z0-9._-]+\.md$`. The recorded
  `parent` is used only when the brief gives no plan: then the plan of the newest build with slug equal to `parent`.
- A review belongs to a build when project and plan are equal.
- **Task:** every build, and every plan that has a review but no build of any kind, also no dropped one. An abandoned plan
  is therefore not shown again because of its old review. A plan that has neither is not a task (operator answer below).
- `moved_ts`: the newest `ts` of the group's `start`, `resume`, `codex_exit`, `agent_exit`, `land_refused`, `land`,
  `state_mark`; for a build also of its reviews. A `ts` that is not an int, or in the future, is ignored.
- **Choice per repo**, first that exists: (1) the newest task with Approve `waiting`; (2) when `promote.state` is `ready`, the
  newest landed task, if its Promote step comes out `waiting`; (3) the task with the newest `moved_ts`; ties: larger slug.
- `slug`: the build's, else the newest review's. `title`: the plan's first line that starts with `# `, without the `# `, cleaned, at most
  160 characters; without one, the slug.

## The eight rules

"Started" means the task has a build. "Contains(X, C)": C equals X, or `git rev-list --count X..C` in the local clone
gives exactly 0; a positive number is "no"; a missing commit, a failed call or another output is "unknown". No fetch.

| Step | Rule, first match wins |
|---|---|
| plan | plan file read, with a line starting `**Status:**`: `done`; else `unknown` |
| review | no review: `unknown` "no record" when started, else `pending`. Started: one finished with exit 0: `done`, else `unknown`. Not started, by the newest review: still running: `running`; exit not 0: `failed` "review stopped, code N"; else `done` "N reviews finished" |
| approve | plan not readable: `unknown`; approved: `done`; started: `unknown` "no record"; line `**Waiting on:** operator decision`: `waiting`; else `pending` |
| code | not started: `pending`; landed: `done` "landed <8 hex>"; by the last of `start`, `resume`, `codex_exit`, `agent_exit`, `land_refused`: refused: `failed` "landing refused"; exit not 0: `failed` "worker stopped, code N"; exit 0: `running` "finished, being checked"; else `running` "worker running" |
| build | not landed: `pending`; no landed commit or no `head`: `unknown`; contains(head, landed) is no or unknown: `unknown`; `ci.state` `passed`: `done`, `running`: `running`, `failed`: `failed`, `none`: `not_used` "no CI", else `unknown` |
| promote | places list invalid: `unknown`; no place: `not_used`; not landed: `pending`; no place commit: `unknown`; contains(place, landed) yes: `done`; unknown: `unknown`; contains(head, landed) not yes: `unknown`; `promote.state` `ready`: `waiting`; `not_ready`: `pending`, detail of the first failed check; else `unknown` |
| deploy | no place: `not_used`; places list invalid: `unknown`; mark `deployed`: `done`; promote `done`: kind `demo-host`: `done` (the install writes that record), kind `hub-ref`: `unknown` "ArgoCD cannot be read from here"; promote `unknown`: `unknown`; else `pending` |
| live | mark `live_verified`: `done`; not landed: `pending`; deploy `pending`: `pending`; else `unknown` "not recorded" |

- Approved: only a line `^\*\*Intent approved:\*\*\s*[^,\n]+,\s*\d{4}-\d{2}-\d{2}\s*$`, the form `spec_intent.py:239` demands before a
  dispatch. `**Approval:**` does not count: many of those lines only approve writing or filing the plan.
- A mark is a `state_mark` event of the same version and slug. It counts only for a landed task.
- "Landed" is a `land` event with no `start` or `resume` after it; the landed commit is that event's `commit`, 40 hex.
- An exit that is missing or not an int is "code ?", and `failed`.
- `since_ts`: review: its last event used; approve: null; code: its last event used; deploy and live with a mark: the mark;
  promote `waiting`: the land; everything else null.
- Never use `next_action` or `independently_verified` of `gate-status`: they said "verify" for a task that was already live.

## Change

1. New `scripts/lib/trex_steps.py` (stdlib plus `chat_questions.clean`): pure rules. `collect` passes in the events, the k3d-manager
   root, the repo's `head`, `ci`, place (kind, commit), places_ok, `promote`, the contains function and the time.
2. `scripts/lib/trex_projects.py`: read the ledger once, give the events to `_read_ledger` and to the new module, add the
   contains function (same runner, `_env`, deadline and limits as `_ahead`) and the two keys. `ahead`, checks and promote
   state do not change.
3. A fault in one repo's steps gives that repo `task: null`, `task_read: "unknown"`; its other keys and the other repos stay.
4. Briefs and plans are read once per run. A file over 1 MiB, a link that leads out of the k3d-manager root, or text that is not UTF-8 counts as
   not readable. Every string goes through `clean`, `detail` at most 120 characters.
5. `docs/howto/operator-waiting-queue.md`, "Facts per repo": one paragraph on the steps and what `unknown` means.

## Acceptance

```yaml
must:
  - id: B2-M1
    text: each repo's newest task has the eight steps, in order, with the states of the rules above
  - id: B2-M2
    text: a task appears when its first review or build starts, not before
must_not:
  - id: B2-N1
    text: a step without a record, or with unreadable data, is shown as done
    red_on_prefix: tests 1 and 4 red on pre-fix (no module); mutant M-a (missing mark counts as done) red on 6; M-b (contains unknown counts as yes) red on 5; M-c (an `**Approval:**` line counts) red on 3
  - id: B2-N2
    text: build or promote is done for a landed commit that the checked or promoted commit does not contain
    red_on_prefix: mutant M-d (skip the contains check) red on 5
  - id: B2-N3
    text: the review brief is taken for the plan, or a review is joined to another plan's build
    red_on_prefix: mutant M-e (plan = spec of the review) red on 2; M-f (parent wins over the brief) red on 2
  - id: B2-N4
    text: a task is shown as waiting for the operator when it is not
    red_on_prefix: mutant M-g (a finished review makes Approve waiting) red on 3; M-h (not_ready makes Promote waiting) red on 5
  - id: B2-N5
    text: the keys of B1 change, a network process is added, or one bad repo hides the others
    red_on_prefix: invariant guarded by tests 8 and 9; mutant M-i (fetch in contains) red on 8; M-j (no fault barrier) red on 9
evidence:
  - id: B2-E1
    kind: offline
    command: by Claude - pytest on test_trex_steps.py, test_trex_projects.py, test_trex_source.py; make lint-python; pre-fix red; mutants M-a..M-j applied (count==1), each red on its named test
    proves: [B2-M1, B2-M2, B2-N1, B2-N2, B2-N3, B2-N4, B2-N5]
    intent: With made-up tasks in every stage, each step shows "done" only when there is a record of it, and only a real question for you shows as waiting for you.
  - id: B2-E2
    kind: live
    command: by Claude on m4 - run bin/k3dm-trex-projects and compare each repo's task and steps with the ledger, the plan file, gh and git
    proves: [B2-M1, B2-M2]
    intent: On m4 all six repos show their latest task, and every step matches what the plan, GitHub and our dispatch log say.
```

## Tests (new `scripts/tests/bin/test_trex_steps.py`; same scratch `HOME`, state and worktree roots, asserted first)

1. `test_full_path_of_one_task` — events added one by one: review started, finished, plan approved, build started, exited 0, landed, CI
   green, promoted (`demo-host`), live mark; after each the eight states and `current` are compared as a whole list.
2. `test_review_finds_its_plan` — the brief names the plan first and others later; a `review-` file name first; a path that does
   not exist first; `parent` names another build than the brief (brief wins); brief missing, `parent` used; review older than 30 days.
3. `test_approve_states` — the approved form; `pending`, `no`, approved without a date; only an `**Approval:** operator, <date>` line (not approved); started without a line
   (`unknown`); finished review (`pending`); `**Waiting on:** operator decision` (`waiting`); `**Waiting on:** dispatch` (`pending`).
4. `test_unreadable_is_unknown` — plan missing, without Status, over 1 MiB, not UTF-8, a link out of the root, `spec` with `..` or absolute; ledger
   missing, damaged line, the line `null`: never `done`, no traceback.
5. `test_build_and_promote_need_the_commit` — contains yes (control), no, failed call, bad output, commit missing; each
   `ci.state`; each `promote.state`; landed commit null; no head; places list invalid.
6. `test_deploy_and_live_need_a_record` — hub place promoted without a mark (`unknown`), with a mark, demo-host promoted, no place,
   mark of another slug, of another version, mark without land.
7. `test_which_task_is_shown` — newest wins; waiting approve beats newer; `ready` picks the landed one over a newer running one;
   landed one already at the place falls back to newest; abandoned build with its old review: none; plan file alone: none; other project's
   task stays there; future `ts` ignored; rework after a land is `running`.
8. `test_other_facts_unchanged_and_no_network` — the B1 keys equal those computed with an empty ledger apart from the `dispatches` check; recorded commands
   hold no new `ssh`, `gh`, `fetch` or `ls-remote`; `--offline` gives steps too.
9. `test_one_bad_repo_is_isolated` — the steps function raises for one repo: that one is `unknown`, the others complete, exit 0.
10. `test_text_is_cleaned` — a token-shaped string and control characters in a title and slug do not reach the output; lengths.

## Files

`scripts/lib/trex_steps.py`, `scripts/lib/trex_projects.py`, `docs/howto/operator-waiting-queue.md`,
`scripts/tests/bin/test_trex_steps.py`, `scripts/tests/bin/test_trex_projects.py` (only shared helpers; no assertion changes).

## Contract readers

- `projects[]` in the `t-rex/v1` document: written by `bin/k3dm-trex-projects`, passed on unchanged by `bin/k3dm-trex-source:86,204`. No reader
  of `projects` yet (t-rex v0.0.1 ignores it; child C will read it).
- `ledger.jsonl`: read only; written by `bin/k3dm-codex-dispatch`, unchanged.
- Plan header lines `**Status:**`, `**Intent approved:**`, `**Approval:**`, `**Waiting on:**`: read only; format unchanged.

## Policy answer (operator, 2026-12-19)

Asked: when should a task first appear on the page: when its first review or build starts (A), or as soon as a plan file exists
(B)? Answer: "YES" to A.

## Rules

- `make lint-python`; pytest on the three test files; `_agent_audit` as AGENTS.md requires. LF endings.
- Write all 10 tests, with these names and every case listed.

## Definition of Done

- [ ] Changes 1-5, 10 tests, three files green, lint and audit clean; changes left in the working tree; every changed file
      listed. (Coordinator's commit message: `feat(trex): eight steps per repo`.)

## What NOT to Do

- Do NOT update `memory-bank/`, commit, push or create a PR; do NOT skip hooks.
- Do NOT add a network call, a cache key or a fetch; do NOT call `gate-status`.
- Do NOT modify files outside the Files list.

## Review history

- rev 1 (Claude, 2026-12-19): rules checked on the real ledger first; error lines moved to child B2b.
