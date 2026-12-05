# CI commit-email check passes without checking anything on the first push of a new release branch

**Status:** VERIFIED — `80ebd257` (2026-12-05, dispatch `v148-ci-email-new-branch`); Claude verify: yamllint clean, bats 17/17 bash 5 and 3.2, test red on the pre-fix step, 4/4 mutants red; offline_tested mark recorded; CI green on `80ebd257` (every check-run success, GitGuardian neutral), 2026-12-05
**Priority:** P2 (the check is skipped on one push per release branch; the release PR's `base..head` check still runs)
**Introduced by:** 07b68a34 (v148-commit-email-guard)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (both)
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

## Fix spec (rev 2)

**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Risk:** low (one CI branch of one step; a test that runs the step's own script)
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (E1, as shown 2026-12-04)
**Review:** Neon blind spec review `v148-ci-email-spec-neon` on rev 1: NEEDS FIXES (1 blocker, 2 medium, 2 nits), all
taken in rev 2 (top-level headings for dispatch; yamllint 80-column limit; fixture that kills the "no exclusion" and
"tip only" mutants; test helper path; contract readers).

## Change

1. `.github/workflows/ci.yml`, step "Check commit email allowlist", the `PUSH_BEFORE_SHA =~ ^0+$` branch (`:75-77`):
   - First `git rev-parse --verify --quiet refs/remotes/origin/main >/dev/null`; if that fails, print
     `commit-email check: origin/main missing` to stderr and `exit 1`.
   - Then `scripts/ci/check-commit-emails --commits "$PUSH_SHA" --not refs/remotes/origin/main`.
   - **Every line of `ci.yml` stays at most 80 characters** (yamllint's default `line-length`; there is no
     `.yamllint`; the file's longest line today is 79). At this indentation the commands need `\` continuation
     lines, as the existing call at `:76-77` already uses.
   - The `pull_request` branch and the non-zero `before` branch do not change. Nothing else in `ci.yml` changes.
2. `scripts/tests/lib/commit_email_allowlist.bats`: one new test, "CI step checks a new branch's first push against
   origin/main". Inside the test, `source "${BATS_TEST_DIRNAME}/../python_yaml.bash"` and read the step's `run` text
   from `ci.yml` with `k3dm_python_yaml` (as `scripts/tests/lib/ci_workflow_no_stage2.bats:4,8` does), asserting first
   that exactly one step is named "Check commit email allowlist". Then, in the existing fixture:
   - **main:** on top of `$base` make one commit with a **disallowed** author (`old@example.com`); point
     `refs/remotes/origin/main` at it (`main_tip`). This stands for the old disallowed commits on the real `main`.
   - **Case A (disallowed, non-tip):** branch from `main_tip`; make a commit with a disallowed author
     (`someone@example.com`), then an allowed tip commit on top of it. Point `refs/remotes/origin/k3d-manager-v9.9.9`
     at that tip (the post-checkout state). Run the step text with `bash -c` inside the fixture with
     `EVENT_NAME=push`, `PUSH_BEFORE_SHA=0000000000000000000000000000000000000000`, `PUSH_SHA=<tip>`: status 1; the
     output names `someone@example.com` and the disallowed commit's short sha, and does not name `old@example.com`.
   - **Case B (positive control):** a fresh branch from `main_tip` whose only new commit has an allowed author; move
     `refs/remotes/origin/k3d-manager-v9.9.9` to it; same env with its sha: status 0.
   - **Case C (fail closed):** on Case B's clean tip, delete `refs/remotes/origin/main`; same env: status 1 and the
     output contains `origin/main missing`.

## Files

| File | Change |
|---|---|
| `.github/workflows/ci.yml` | 1 |
| `scripts/tests/lib/commit_email_allowlist.bats` | 2 |

## What NOT to do

- Do not change the email checker script, the hooks, the allowlist or any other workflow step.
- Do not weaken or delete an existing test. Do not edit the frozen run spec. Do not commit.

## Worker gate

`yamllint .github/workflows/ci.yml`;
`bats scripts/tests/lib/commit_email_allowlist.bats scripts/tests/lib/ci_workflow_no_stage2.bats`; and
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
    command: Claude runs yamllint on ci.yml and commit_email_allowlist.bats, ci_workflow_no_stage2.bats outside the sandbox under bash 5 and bash 3.2; the new test is red with the pre-fix ci.yml step; mutants each make it red - restore --not --remotes, drop the exclusion (--commits "$PUSH_SHA" only), check only the tip (-1), drop the origin/main check; then CI green on the pushed head
    intent: "Proves before release that the first push of a new release branch really checks the commit emails, instead of passing with nothing checked."
```

## Contract readers

The step text is read by GitHub Actions only. The new test reads it from `ci.yml`
(`grep -rn "Check commit email allowlist"`: `.github/workflows/ci.yml:57` only, before this change). Other parsers of
`ci.yml`, unchanged by this fix and run by the worker gate: `scripts/tests/bin/test_test_shard.py:95-102`
(`test_e3_workflow_contract`, joins the `lint` steps' `run` text) and `scripts/tests/lib/ci_workflow_no_stage2.bats:8`.
