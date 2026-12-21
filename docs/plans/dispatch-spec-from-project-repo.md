# Plan: `codex-dispatch start` reads a task document from the project's own repository

**Status:** PLANNED — rev 1, 2026-12-20 (Claude); next: blind Neon review, then intents SR-E1 and SR-E2
**Parent:** [`v1.45.0-multi-project-records.md`](v1.45.0-multi-project-records.md) (milestone 4, point 3 "Dispatch": the spec is read and gated in the project repository)
**Operator request:** "then move them to tw-stock-demo repo" (2026-12-20, about the tw-stock documents in this public repository)
**Branch:** `k3d-manager-v1.52.0`; start only after `fix-dispatch-ignore-rules-luna` has landed (same file)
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
- For a project task the worker, `land`, `resume` and the prior-art lookup already use the snapshot `run/spec.md` with
  its hash, not the repository file. Only `start` must learn a second place.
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
   another project, with no `--project`, with `k3d-manager`, or with another path: refused, exit 2, before any `git` call
   that writes. A `--spec` without a colon works exactly as today, also with `--project`.
2. **Source.** The document is read from the pushed branch: after the existing `fetch` of `origin/$target`, take
   `origin/$target:PATH`. It must be a normal file (`git ls-tree` mode `100644`); missing, a link, a folder or an
   executable file: `spec is not a normal file on origin/<branch>: <PATH>`, exit 2.
3. **Not pushed.** If the project checkout has a file at `PATH` (or a link) and its `git hash-object` differs from the
   blob on `origin/$target`: `spec in the project checkout differs from origin/<branch>; commit and push it`, exit 2. No
   file there (another branch is checked out): go on. Nothing else in the checkout is checked.
4. **One local file for all checks.** The blob goes into a temporary file (mode 600), removed at exit also after a
   refusal. `spec_intent.py`, `_dispatch_spec_files`, the overlap check, the snapshot and `--spec-stats` read this file.
   For a spec without a colon they read `$_dispatch_repo_root/$spec`, as today. An error text names `PROJECT:PATH`, not the
   temporary file.
5. **k3d-manager checks that do not apply.** With a project document, `start` skips the tracked, changed and "HEAD is
   not pushed" checks of k3d-manager: nothing is read from there. All other checks stay.
6. **Records.** `run/spec` and the ledger field `spec` hold the full text `PROJECT:PATH`. `run/spec-base` is the commit
   of `origin/$target` the document came from (the same commit as `run/base`). The default slug comes from the file name,
   as today.
7. **Scope check.** `_dispatch_scope_verdict` compares the changed files with `PATH` (the part after the colon), so a
   worker that changes its own spec is refused, as today.
8. **After landing.** `_dispatch_mark_plan_landed` changes nothing for a project document and prints
   `land: plan status not updated (spec is in <PROJECT>); set it by hand`.
9. **Docs.** `docs/howto/codex-dispatch.md`: a short section with the example and the rule "new documents of a private
   project live in its own repository". Usage text of `start`. `CHANGELOG.md`: one line.

## Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | Change 1 to 8 |
| `scripts/tests/bin/codex_dispatch_project_spec.bats` | new, T1 to T8 |
| `docs/howto/codex-dispatch.md` | Change 9 |
| `CHANGELOG.md` | Change 9 |

## Contract readers

Contract: `run/spec` and the ledger field `spec` can hold `PROJECT:PATH`.

| Reader | Effect |
|---|---|
| `bin/k3dm-codex-dispatch` `_dispatch_task_spec`, `land`, `resume`, `status` | read `run/spec.md`; the text is a name only |
| `bin/k3dm-codex-dispatch` `_dispatch_scope_verdict`, `_dispatch_mark_plan_landed` | Change 7 and 8 |
| `bin/k3dm-codex-dispatch` "spec already landed by" | compares the full text; two projects with the same path are two specs |
| `bin/k3dm-dispatch-metrics` (evidence, bug cost, run link, bug state) | no match: counted as unknown, no bug row, link to the branch page |
| `bin/k3dm-dispatch-metrics` plan state, `bin/k3dm-vectordb-metrics` active plans | use the file name only; the document text is not found, so no file list |
| `scripts/lib/trex_steps.py`, `scripts/lib/urgent_bugs.py` | no document; the task shows without its plan. Reading it from the project is the next child |
| `bin/k3dm-dispatch-stall-diagnose`, `scripts/lib/trex_exchange.py`, `scripts/lib/papercut.py` | read `run/spec.md`; no change |

Writer: only `_dispatch_start`.

## New tests (`codex_dispatch_project_spec.bats`; setup as in `codex_dispatch_project.bats`)

The fixture has a manager repository and a project repository `dirused` with a branch `feat` and
`docs/plans/dirused-demo.md` (Intent approved line, Files with `a.txt`). First the test asserts that both are below
`$BATS_TEST_TMPDIR`. The stub worker writes its arguments and standard input to a file.

- **T1** start with `dirused:docs/plans/dirused-demo.md`: exit 0; `run/spec.md` has the same bytes as the blob;
  `run/spec` and the ledger `spec` are the full text; `run/spec-base` is `origin/feat`; the prompt names `run/spec.md`.
- **T2** the manager repository has a **different** document at the same path: `run/spec.md` is the one of the project.
  Control: the same path without the prefix takes the one of the manager.
- **T3** refused with exit 2, no worktree, no `.run` folder and no ledger row: another project before the colon; no
  `--project`; `k3d-manager:`; `dirused:../x.md`; `dirused:docs/plans/a/b.md`; `dirused:README.md`; not on
  `origin/feat`; a link on `origin/feat`; committed but not pushed; changed in the checkout and not committed. Each case
  checks its own error text.
- **T4** a document without an approved intent is refused with the `spec-intent` text, and one without a Files path is
  refused; the text has `dirused:docs/plans/` and no temporary path; no temporary file is left in `TMPDIR`.
- **T5** the manager has a commit that is not pushed: start with the project document works. Control: a manager spec is
  refused with `HEAD is not pushed`.
- **T6** scope: a task commit that changes `a.txt` lands; a task commit that changes `docs/plans/dirused-demo.md` is
  refused as out of scope.
- **T7** after landing, the manager's document at the same path (status `PLANNED`) has the same bytes and the manager has
  no new commit; the output has the text of Change 8. Control: a manager spec is set to `LANDED`.
- **T8** a second open task on `a.txt` with the project document is refused by the overlap check.

## Rules

- `shellcheck -S warning bin/k3dm-codex-dispatch`
- `bats scripts/tests/bin/codex_dispatch*.bats` with bash 5 and with `/bin/bash` 3.2 (`PATH="/bin:$PATH"`)
- `make test-docs` is not needed; `./scripts/k3d-manager _agent_audit` with nothing staged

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

Mutants (Claude, each must make a test fail): 1 read `$_dispatch_repo_root/PATH` (T2); 2 read the project's working file
(T3); 3 record the bare path (T1, T7); 4 skip `spec_intent.py` for a project document (T4); 5 compare the scope with the
full text (T6); 6 no mode check (T3 link).

## Not in this child

- Bug lists, the t-rex screen, the bug metrics and the urgent-bug hook read documents of other repositories: next child.
- Moving the last tw-stock documents: after both children.
