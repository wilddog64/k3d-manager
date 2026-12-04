# CI commit-email check passes without checking anything on the first push of a new release branch

**Status:** OPEN — fix spec written; intents await operator approval
**Priority:** P2 (the check is skipped on one push per release branch; the release PR's `base..head` check still runs)
**Introduced by:** 07b68a34 (v148-commit-email-guard)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (both)
**Waiting on:** operator decision — since 2026-12-04 (approve the E1 intent)
**Triage:** P2 → v1.48.0 (operator, 2026-12-04: "yes" to fixing Copilot finding 1 in v1.48.0)
**Branch:** k3d-manager-v1.48.0
**Source:** Copilot review of PR #169, thread `4806759194`; dispositions `docs/issues/2026-12-04-pr169-copilot-review.md`
**Prior art:** not run — `make find-similar-docs` had no vector store (`k3d-k3d-cluster` context missing). Slug glob `commit-email`: `docs/bugs/2026-12-03-commit-email-test-fails-in-ci-when-ai-lint-enabled.md` (read, different root cause: a missing `_agent_lint` stub)

## What happened

`.github/workflows/ci.yml` "Check commit email allowlist" (`:57-82`, `lint` job). On a push whose `github.event.before` is
all zeros (a new branch), it runs `scripts/ci/check-commit-emails --commits "$PUSH_SHA" --not --remotes` (`:76-77`).

Proof, run 47437725172 (`lint`, 2026-12-04, `actions/checkout@v7` with `fetch-depth: 0`, `:50-52`): the checkout runs
`git fetch … origin +refs/heads/*:refs/remotes/origin/* +refs/tags/*:refs/tags/*`. The pushed branch is therefore
already `refs/remotes/origin/<branch>`, `--not --remotes` excludes `$PUSH_SHA` itself, and `git log` lists nothing.
`check-commit-emails` (`:85-88`) accepts an empty list and exits 0. Local simulation on `k3d-manager-v1.48.0`
(origin ref equal to HEAD, as after that fetch): `git log HEAD --not --remotes` = 0 commits; `git log HEAD --not
origin/main` = 348.

Push CI runs only for `k3d-manager-v*` (`:9-11`), and those branches are cut from `main`.

## Fix spec

**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Risk:** low (one CI branch of one step; a test that runs the step's own script)

### Change

1. `.github/workflows/ci.yml`, step "Check commit email allowlist", the `PUSH_BEFORE_SHA =~ ^0+$` branch (`:75-77`):
   - First `git rev-parse --verify --quiet refs/remotes/origin/main >/dev/null`; if that fails, print
     `commit-email check: origin/main is missing; cannot find the new branch's commits` to stderr and `exit 1`.
   - Then `scripts/ci/check-commit-emails --commits "$PUSH_SHA" --not refs/remotes/origin/main`.
   - The `pull_request` branch and the non-zero `before` branch do not change. Nothing else in `ci.yml` changes.
2. `scripts/tests/lib/commit_email_allowlist.bats`: one new test, "CI step checks a new branch's first push against
   origin/main". It reads the step's `run` text from `ci.yml` with `k3dm_python_yaml` (as
   `scripts/tests/lib/ci_workflow_no_stage2.bats` does; source `../python_yaml.bash` inside the test), asserting
   first that exactly one step is named "Check commit email allowlist". In the existing fixture it:
   - makes `refs/remotes/origin/main` point at `$base` and, after one commit with a disallowed author
     (`someone@example.com`), `refs/remotes/origin/k3d-manager-v9.9.9` point at the new HEAD (the post-checkout
     state); then runs the step text with `bash -c` inside the fixture with `EVENT_NAME=push`,
     `PUSH_BEFORE_SHA=0000000000000000000000000000000000000000`, `PUSH_SHA=<HEAD>`: status 1, output names the
     disallowed email and the commit's short sha;
   - positive control: a fresh branch whose only new commit has an allowed author, same refs layout: status 0;
   - with `refs/remotes/origin/main` deleted: status 1 and the "origin/main is missing" message.

### Files

| File | Change |
|---|---|
| `.github/workflows/ci.yml` | 1 |
| `scripts/tests/lib/commit_email_allowlist.bats` | 2 |

### What NOT to do

- Do not change `scripts/ci/check-commit-emails`, the hooks, the allowlist or any other workflow step.
- Do not weaken or delete an existing test. Do not edit the frozen run spec. Do not commit.

### Worker gate

`bats scripts/tests/lib/commit_email_allowlist.bats scripts/tests/lib/ci_workflow_no_stage2.bats` and
`make test-pytest`, under bash 5; report output verbatim.

## Acceptance

```yaml
must:
  - id: M1
    text: On a branch-creation push, the CI step checks every commit on the new branch that is not on origin/main and fails on a disallowed author or committer.
  - id: M2
    text: The CI step fails closed, with a message, when origin/main is not present.
must_not:
  - id: N1
    text: The branch-creation push passes with a disallowed commit on the new branch.   # red on 07b68a34's step (--not --remotes lists nothing)
interface:
  - .github/workflows/ci.yml "Check commit email allowlist" push branch
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1]
    command: Claude runs commit_email_allowlist.bats and ci_workflow_no_stage2.bats outside the sandbox under bash 5 and bash 3.2; the new test is red with the pre-fix ci.yml step; mutants each make it red - restore --not --remotes, drop the origin/main check; then CI green on the pushed head
    intent: "Proves before release that the first push of a new release branch really checks the commit emails, instead of passing with nothing checked."
```

## Contract readers

The step text is read by GitHub Actions only. The new test reads it from `ci.yml`
(`grep -rn "Check commit email allowlist"`: `.github/workflows/ci.yml:57` only, before this change).
