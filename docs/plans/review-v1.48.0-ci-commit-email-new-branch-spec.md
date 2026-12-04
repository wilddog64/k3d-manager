# Blind spec review brief — CI commit-email check on a new branch's first push (v1.48.0, PR #169 Copilot #1)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; low risk, Neon alone)
**Repo / branch:** k3d-manager `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "yes" (go-ahead to fix Copilot finding 1 in v1.48.0; the spec's E1 intent goes to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-04-ci-commit-email-check-skips-new-branch-first-push.md`; `.github/workflows/ci.yml`; `scripts/ci/check-commit-emails`; `scripts/tests/lib/commit_email_allowlist.bats`; `scripts/tests/lib/ci_workflow_no_stage2.bats`; `scripts/tests/python_yaml.bash` | read only |

## Questions

0. From the bug doc's "What happened" alone: what priority (P0–P3), in one line?
1. Is the diagnosis right: with `actions/checkout` `fetch-depth: 0` fetching `+refs/heads/*:refs/remotes/origin/*`, does
   `--commits "$PUSH_SHA" --not --remotes` list nothing on a branch-creation push? Is `--not refs/remotes/origin/main`
   correct for every branch the push trigger matches, and does failing closed when origin/main is missing break any
   real case?
2. Will the new test go red on the current (pre-fix) step, and does running the step's own `run` text (read from
   `ci.yml`) in the fixture faithfully reproduce CI? Can the test pass without the fix (for example, if it picks the
   wrong step, or the fixture's refs differ from CI's)?
3. Are Files, What NOT to do and Contract readers complete? Anything that would make the worker touch another file?

## Output

Answer 0 first, then a verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT) and numbered findings: severity,
file:line, problem, concrete fix. No praise.
