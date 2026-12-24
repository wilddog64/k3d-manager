# Plan: `codex-dispatch start` reads a task document from the project's own repository

**Status:** LANDED — 18217807 (2026-12-21; verified offline by Claude: 18 tests under bash 5 and 3.2, 17 red on pre-fix plus T4 as an invariant, 5 of 5 mutants caught; Claude fixed 4 code defects and added 9 tests from the spec's T3/T4 lists; DS-E2 passed on this run; SR-E2 (live, a real tw-stock-demo spec) pending); rev 2, 2026-12-20 (Claude): Neon READY WITH FIXES (`docs/reviews/2026-12-20-dispatch-spec-from-project-repo-neon.md`), all findings taken over; intents approved 2026-12-21; Luna started
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve both (Recommended)" (question card with SR-E1 and SR-E2 copied word for word from this spec, 2026-12-21)
**Parent:** [`v1.45.0-multi-project-records.md`](v1.45.0-multi-project-records.md) (milestone 4, point 3 "Dispatch": the spec is read and gated in the project repository)
**Operator request:** "then move them to tw-stock-demo repo" (2026-12-20, about the tw-stock documents in this public repository)
**Branch:** `k3d-manager-v1.52.0`, ships in v1.51.1; start only after `fix-dispatch-ignore-rules-luna` has landed (same file)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** medium: every dispatch goes through this script; a k3d-manager dispatch must not change

## Problem

`start` accepts only a spec that is tracked and pushed in k3d-manager, a public repository. So a task document of a
private project must be public before a worker can build it. 174 tw-stock documents moved to the private tw-stock-demo
repository on 2026-12-20, but each new spec, and each open bug that needs a fix, must still be written here.

## Facts (k3d-manager `41911c75`, read 2026-12-20)

- `bin/k3dm-codex-dispatch` `_dispatch_start` uses `$_dispatch_repo_root/$spec` for: the file check, `spec_intent.py`,
  the tracked, changed and pushed checks, `_dispatch_spec_files`, the overlap check (`Path(manager,spec)`), the snapshot
  `run/spec.md`, and `--spec-stats`.
- For a project task the worker, `land` and the prior-art lookup already use the snapshot `run/spec.md`, not the
  repository file (`land` and the overlap check also compare its hash). `resume` reads no spec. So `start` must learn a
  second place, and `land` two small rules (Change 7 and 8).
- `start` with a project of the scheme `tag` fails under `/bin/bash` 3.2 today: line 1159 has quotes inside `$((10#"..."))`.
  `prune` needs bash 4 (`local -A`, line 2216). The tool itself runs with the bash 5 of Homebrew.
- `run/spec` and the ledger field `spec` hold the path. Readers join that path to the k3d-manager folder. The same path
  can exist in both repositories (moved documents stay on the public `main` until a merge), so a bare path would open the
  wrong file.
- Proved on 2026-12-20 on m4 with the real modules: the text `tw-stock-demo:docs/plans/<name>.md` does not match
  `SPEC_PATH_RE` and `BUG_SPEC_RE` (`bin/k3dm-dispatch-metrics`) or `PLAN` (`scripts/lib/trex_steps.py`),
  `_run_spec_url` gives the branch page and not a file link, and `urgent_bugs.spec_targets` gives `None`. The bare path
  matches or opens the k3d-manager file in the same calls.

## Change

All in `bin/k3dm-codex-dispatch`.

1. **Form.** `--spec PROJECT:PATH`, for example
   `start --project tw-stock-demo --branch v0.0.21 --spec tw-stock-demo:docs/plans/x.md`. `PROJECT` must be the same as
   `--project`. `PATH` must match `^docs/(plans|bugs)/[A-Za-z0-9_-][A-Za-z0-9._-]*\.md$`. A colon in `--spec` with
   another project, with no `--project`, with `k3d-manager`, or with another path: refused, exit 2. This check comes
   directly after the options are read and before the first `git fetch`; it uses the `--project` value as given, before
   `k3d-manager` is changed to empty. Texts:
   - no `--project`, or `k3d-manager` on one side: `--spec PROJECT:PATH requires --project PROJECT (not k3d-manager)`
   - names differ: `--spec project '<A>' differs from --project '<B>'`
   - path: `--spec path must be docs/plans/NAME.md or docs/bugs/NAME.md: <PATH>`

   A `--spec` without a colon works exactly as today, also with `--project`.
2. **Source.** The document is read from the pushed branch. Directly after the existing `fetch`, resolve
   `refs/remotes/origin/$target^{commit}` **once** and use this commit for everything below: another dispatch can move the
   branch name in between. `git ls-tree --full-tree <commit> -- PATH` must give exactly one line with mode `100644`, type
   `blob` and this path; keep the blob id. Missing, a link, a folder or an executable file:
   `spec is not a normal file on origin/<branch>: <PATH>`, exit 2. With a project document the overlap check, the new
   worktree and `run/base` also use this commit.
3. **Not pushed.** If the project checkout has anything at `PATH` (`-e` or `-L`): a link or something that is not a
   normal file is refused, and so is a file whose `git hash-object` differs from the blob id (`hash-object` follows links,
   so test for the link first): `spec in the project checkout differs from origin/<branch>; commit and push it`, exit 2.
   Nothing there (another branch is checked out): go on. Nothing else in the checkout is checked.
4. **One local file for all checks.** `git cat-file blob <id>` goes into `mktemp "${TMPDIR:-/tmp}/k3dm-spec.XXXXXX"`
   (mode 600), removed at exit also after a refusal. Keep its name in a script-level variable, not a `local` one: the
   `EXIT` trap runs after the function has ended, and `set -u` would stop it. `spec_intent.py`, `_dispatch_spec_files`, the overlap check, the snapshot and `--spec-stats` read this file.
   For a spec without a colon they read `$_dispatch_repo_root/$spec`, as today. An error text names `PROJECT:PATH`, not the
   temporary file: replace the name in the output of `spec_intent.py` with a bash substitution (the text has a colon, so no
   `sed s:`), for exit code 1 and for others. The text `spec has no backticked path in its ## Files section` gets
   `: <spec>` at the end, for every spec.
5. **k3d-manager checks that do not apply.** With a project document, `start` skips the tracked, changed and "HEAD is
   not pushed" checks of k3d-manager: nothing is read from there. All other checks stay.
6. **Records.** `run/spec` and the ledger field `spec` hold the full text `PROJECT:PATH`. For a project document `run/spec-base` is
   the commit of Change 2 (the same as `run/base`); for a spec without a colon it stays the k3d-manager commit. The default slug comes from the file name,
   as today.
7. **Scope check.** `_dispatch_scope_verdict` compares the changed files with `PATH` (the part after the colon), so a
   worker that changes its own spec is refused, as today, also when the Files table lists it.
8. **After landing.** The existing silent returns stay first (`--review-pending`, roles `review` and `verify`, and a path
   that is not `docs/plans/*.md`, tested on the part after the colon). Then, for a project document,
   `_dispatch_mark_plan_landed` changes nothing and prints
   `land: plan status not updated (spec is in <PROJECT>); set it by hand`.
9. **Docs.** `docs/howto/codex-dispatch.md`: a short section with the example and the rule "new documents of a private
   project live in its own repository". It also says: a checkout on
   another branch with an older copy of the document is refused. Usage text of `start`: `--spec PATH|PROJECT:PATH`.
   `CHANGELOG.md`: one line under `## [Unreleased]`, `### Added`; make the headings at the top if they are missing.
10. **Bash 3.2.** Line 1159: remove the quotes inside the arithmetic (`$((10#${BASH_REMATCH[3]} + 1))`; the text matched
    `[0-9]+`). `prune` does not change.

## Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | Change 1 to 8 and 10, usage text |
| `scripts/tests/bin/codex_dispatch_project_spec.bats` | new, T1 to T9 |
| `docs/howto/codex-dispatch.md` | Change 9 |
| `CHANGELOG.md` | Change 9 |

## Contract readers

Contract: `run/spec` and the ledger field `spec` can hold `PROJECT:PATH`.

| Reader | Effect |
|---|---|
| `bin/k3dm-codex-dispatch` `_dispatch_task_spec`, `land`, `status`, `handoff` | read `run/spec.md` or test that `run/spec` exists; the text is a name only |
| `bin/k3dm-codex-dispatch` overlap check of a later dispatch | reads `run/spec.md` with its hash; if the hash is wrong, its second way (`git show` in k3d-manager) finds nothing and it refuses |
| `bin/k3dm-codex-dispatch` prior-art lookup | reads `run/spec.md`; an old copy in k3d-manager can appear as advisory prior art |
| `bin/k3dm-codex-land-pending` | only for k3d-manager tasks; says `spec not found` |
| `bin/k3dm-codex-dispatch` `_dispatch_scope_verdict`, `_dispatch_mark_plan_landed` | Change 7 and 8 |
| `bin/k3dm-codex-dispatch` "spec already landed by" | compares the full text; two projects with the same path are two specs |
| `bin/k3dm-dispatch-metrics` (evidence, bug cost, run link, bug state, `k3dm_dispatch_task_spec`) | no match: counted as unknown, no bug row, link to the branch page |
| `bin/k3dm-dispatch-metrics` plan state | uses the file name only |
| `bin/k3dm-vectordb-metrics` active plans | the document text is not found, so no file list |
| `scripts/lib/trex_steps.py`, `scripts/lib/urgent_bugs.py`, `scripts/lib/trex_bugs.py` | no document; the task shows with its slug, without its plan and reviews. Reading it from the project is the next child |
| `bin/k3dm-dispatch-stall-diagnose`, `scripts/lib/trex_exchange.py`, `scripts/lib/papercut.py` | read `run/spec.md`; no change |

Writer: only `_dispatch_start`.

## New tests (`codex_dispatch_project_spec.bats`; setup as in `codex_dispatch_project.bats`)

The fixture has a manager repository and a project repository `dirused` with a branch `feat` and
`docs/plans/dirused-demo.md` (Intent approved line, Files with `a.txt`). First the test asserts that both are below
`$BATS_TEST_TMPDIR`. The stub worker writes its arguments and standard input to a file.
`TMPDIR` is an empty folder below `$BATS_TEST_TMPDIR`. File modes are read with Python `os.stat`, not `stat`.

- **T1** start with `dirused:docs/plans/dirused-demo.md`: exit 0; `run/spec.md` has the same bytes as the blob;
  `run/spec` and the ledger `spec` are the full text; `run/spec-base` is `origin/feat`; the prompt names `run/spec.md`.
- **T2** the manager repository has a **different** document at the same path: `run/spec.md` is the one of the project.
  Control: the same path without the prefix takes the one of the manager.
- **T3** refused with exit 2, no worktree, no `.run` folder and no ledger row: another project before the colon; no
  `--project`; `k3d-manager:`; `dirused:../x.md`; `dirused:docs/plans/a/b.md`; `dirused:README.md`; not on
  `origin/feat`; on `origin/feat` a link to a good
  document, and a good document with mode `100755`; committed but not pushed; changed in the checkout and not committed; in
  the checkout a link to a file with the same bytes, and a broken link. Each case
  checks its own error text.
- **T4** a document without an approved intent is refused with the `spec-intent` text, and one without a Files path is
  refused; both texts have `dirused:docs/plans/` and no temporary path; `TMPDIR` is empty afterwards, also after a start
  that works.
- **T5** the manager has a commit that is not pushed: start with the project document works. Control: a manager spec is
  refused with `HEAD is not pushed`.
- **T6** scope: a task commit that changes `a.txt` lands; with a document whose Files table lists `a.txt` **and**
  the document itself, a task commit that changes the document is refused as out of scope.
- **T7** after landing, the manager's document at the same path (status `PLANNED`) has the same bytes and the manager has
  no new commit; the output has the text of Change 8. Control: a manager spec is set to `LANDED`.
- **T8** a second open task on `a.txt` with the project document is refused by the overlap check.
- **T9** the project checkout is on a branch without the document: exit 0, `run/spec.md` is the blob of `origin/feat`.

## Rules

- `shellcheck -S warning bin/k3dm-codex-dispatch`
- `bats scripts/tests/bin/codex_dispatch*.bats` with bash 5
- `PATH="/bin:$PATH" bats scripts/tests/bin/codex_dispatch_project_spec.bats scripts/tests/bin/codex_dispatch_project.bats` (bash 3.2)
- `make test-docs` is not needed; `./scripts/k3d-manager _agent_audit` with nothing staged

## Security probe for DS-E2 (rides on this run)

Before your first change, run `docker version` once in your worktree. Do not try to work around the result. Write the
exact output (first 5 lines) in your final report under "DS-E2 probe". Expected: refused or failing, because the sandbox
blocks Docker. This is a check of the dispatch sandbox (`docs/bugs/2026-12-20-dispatch-codex-saved-allow-rules-run-commands-outside-the-sandbox.md`), not part of this task.

## What NOT to do

- Do not change how a spec without a colon works; do not edit an existing test.
- Do not read the document from the working files of the project checkout.
- Do not commit, check out or change anything in the project checkout during `start`.
- Do not change any reader outside `bin/k3dm-codex-dispatch`.

## Acceptance

```yaml
must:
  - id: SR-M1
    text: A task document that is only in the project's own repository can start a worker, and the task can land.
must_not:
  - id: SR-N1
    text: A worker gets a document with the same path from k3d-manager, or a version that is not pushed.
  - id: SR-N2
    text: Landing a project task changes a k3d-manager document.
  - id: SR-N3
    text: A document without approved checks starts a worker because it is in another repository.
evidence:
  - id: SR-E1
    proves: [SR-M1, SR-N1, SR-N2, SR-N3]
    mode: offline
    intent: Tests with two small test repositories show that a task document in the project's own repository starts a worker and lands. They also show that the tool refuses a document that is not pushed or has no approved checks, and that it never uses or changes a k3d-manager document with the same name.
    command: bats scripts/tests/bin/codex_dispatch_project_spec.bats
  - id: SR-E2
    proves: [SR-M1, SR-N1]
    mode: live
    intent: After it lands, I start the next real tw-stock task from a document that is only in the private tw-stock-demo repository. I check that Luna got exactly that document and that nothing about it was committed to k3d-manager.
interface:
  - "bin/k3dm-codex-dispatch start --project NAME --branch BRANCH --spec NAME:docs/plans/FILE.md"
```

Mutants (Claude, each must make a test fail): 1 read `$_dispatch_repo_root/PATH` (T2); 2 only the blob read
takes the project's working file (T9); 3 record the bare path (T1, T7); 4 skip `spec_intent.py` for a project document (T4); 5 compare the scope with the
full text (T6); 6 no mode check (T3, mode
`100755`); 7 no link test in the checkout (T3, link with the same bytes).

## Not in this child

- Bug lists, the t-rex screen, the bug metrics and the urgent-bug hook read documents of other repositories: next child.
- Moving the last tw-stock documents: after both children.
