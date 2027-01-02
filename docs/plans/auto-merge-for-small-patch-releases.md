# A small patch release merges by itself when GitHub itself has seen every check

**Status:** DRAFT — 2027-01-01; not for dispatch before the open questions are answered
**Priority:** step 1 belongs to the security track; steps 2 and 3 get their release at the groom of 2027-01-03
**Operator's words:** 2027-01-01, "I thinking if we can allow patch release auto-merged!", then "sure" to a plan with the required checks on `main` first
**Idea rows:** `docs/ideas.md`, 2026-11-30 (fast lane with auto-merge, staged path agreed 2026-12-06) and 2026-12-05 (risk tiers)

## Facts (read only, GitHub API, 2027-01-01)

- `main` needs one review and `enforce_admins` is on. The list of **required checks was empty** until step 1: GitHub would have accepted a merge with red tests.
- The ruleset `main` forbids only a deletion and a forced push.
- Auto-merge is switched off for the repository.
- All commits come from the operator's account, and nobody can approve their own PR. So each release needs `enforce_admins` off for some minutes. In this time every rule of `main` is off for the owner, also a required check.
- A merge to `main` deploys nothing. The hub reads `deploy/hub`, and only the operator moves it.
- v1.52.1 had 204 files, v1.51.2 had 240, v1.51.1 had 624. With the conditions below, v1.52.1 would have waited for the operator: it changed gates and had an open gap.

## Step 1: GitHub requires the checks (useful also without auto-merge)

**Done 2027-01-01** (operator: "yes" to "Shall I run this command now, so that `main` of k3d-manager requires these nine checks?"). Read back: nine checks, each bound to its app; one review and `enforce_admins` as before. Way back: the same call with an empty list.

Required on `main`, from the CI of PR #180: `lint`, `test (1)` to `test (4)`, `test-python`, `alertmanager-behaviour`, `CodeQL`, `GitGuardian Security Checks`. The operator or Claude sets them by one API call, after the operator's yes; the command, the state before and the way back are shown first.

Proven 2027-01-01 with four small PRs (#181 to #184) against a protected throwaway branch with the same nine checks, each bound to its app; closed and deleted after the test:

| PR | GitHub says |
|---|---|
| one check red | `BLOCKED` |
| all green | `CLEAN` |
| `alertmanager-behaviour` skipped | `CLEAN`: **a skipped job counts as green** |
| the whole group `test` skipped | `BLOCKED`: the four names never appear |

The two open Dependabot PRs (#170, #176) have all nine; there `CodeQL` is `NEUTRAL`, which GitHub's rules count as passed (to be seen on `main` after the change).

What this does not stop: a PR that changes `.github/workflows/ci.yml` itself, for example to skip a job. So step 2 sends every PR that touches `.github/` to the operator.

## Step 2: the conditions as one check, `release-ready`

A patch release may merge by itself only if all of this is true for the **last commit** of the PR:

1. every required check is green, and no review comment is open
2. no file of the gate and security list changed (the fixed core of `scripts/lib/spec_intent.py`, `.github/`, the rule files, Vault, ESO, branch protection)
3. no known gap is open: no bug that names this release as its origin waits for the operator
4. the hub ran the same code, and the live checks passed on it (`docs/plans/live-checks-that-run-by-themselves.md`)
5. the operator approved the agent pages by hash

A fact that cannot be read counts as "no". Then the PR waits for the operator, as today.

## Step 3: who merges

Only after step 2 has run for three releases and only reported, without a merge. See question 2.

## Never by itself

Minor and major releases, deploys to the hub, changes on Hostinger, Promote in raptor, and each change to these rules.

## Open questions for the operator, asked one at a time

1. Answered, 2027-01-01: "yes"; step 1 is done.
2. Who gives the one review that `main` needs? (a) a small GitHub App that approves only when `release-ready` is green; (b) no required review any more, the required checks replace it. Recommendation: (a), because (b) opens `main` for every other PR too. The security lead reads this first.
3. How many files may a patch release have to merge by itself? Recommendation: 50, without documents.

## Security review (security lead, 2027-01-02): cleared for dispatch once these points are in

- **Before the app gives reviews:** turn on "dismiss stale reviews" for `main`. Else the app approves commit X, commit Y is pushed, and Y merges on the approval of X.
- **Base is current:** turn on "up to date before merge" for `main`, or `release-ready` proves it. Else the checks ran on an older `main`.
- **Skipped or neutral is not passed.** `release-ready` reads the result of CodeQL, GitGuardian and the gate checks on the head commit itself. Only "success" counts. A merge by the operator keeps the behaviour of today.
- **The protected list is exact paths, and holds itself:** `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `docs/process/rules.md`, `.githooks/`, the `block-*` hooks, `scripts/check-*.py`, `scripts/lib/spec_intent.py`, the plugins and templates of Vault and ESO, `.github/`, and the list file. Each entry gets a `must_not`. A change of branch protection is never by itself.
- **The live result** names its commit and is written by the trusted runner only, never by a file of the pull request.
- **Question 2:** the security lead also recommends the GitHub App, for this repository only, with the right to approve and no other, and only when `release-ready` is green for that commit. The way without a required review weakens every pull request. With the app, nobody has to turn off `enforce_admins` for a merge.
- **Reported by the security lead, 2027-01-02:** the operator has seen this recommendation and is comfortable with the app. The plan assumes it. The operator's own yes to the app and to the two switches of the branch protection is still asked before the build.
