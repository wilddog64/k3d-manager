# v1.48.0 release PR #169 — Copilot review findings

**Date:** 2026-12-04
**PR:** https://github.com/wilddog64/k3d-manager/pull/169 (Copilot reviewed `5951c37b`; head `6e45626c` adds memory-bank only)
**Reviewer:** Copilot (requested via API; GraphQL showed the request, timeline did not)
**Verdict:** Changes recommended — 2 high

| # | Finding | Claude check | Origin | Proposed disposition |
|---|---|---|---|---|
| 1 | `.github/workflows/ci.yml:78`: on a branch-creation push (`before` all zeros) `--commits "$PUSH_SHA" --not --remotes` lists no commits, so the email allowlist check passes without checking anything | **Confirmed.** Run 47437725172 `lint` checkout fetched `+refs/heads/*:refs/remotes/origin/*` (`actions/checkout@v7`, `fetch-depth: 0`), so the new branch is itself a remote ref. Local simulation: `git log HEAD --not --remotes` = 0 commits; `--not origin/main` = 348. `check-commit-emails` does not refuse an empty list. The PR event still checks `base..head`, so a release PR is covered; only the first push of a new branch escapes. | Introduced in v1.48.0 (`07b68a34`, commit-email guard) | Fix in v1.48.0: exclude `origin/main` instead of `--remotes` (push CI runs only for `k3d-manager-v*`, cut from `main`), plus a test that the branch-creation case lists commits |
| 2 | `scripts/plugins/e2e_remote.sh:961` (`e2e_runner_replay`): `backenv` puts `E2E_M2_PUBLISH_BACK_HOST` and `E2E_M2_PUBLISH_BACK_KEY` unquoted into the remote command; a space or shell metacharacter word-splits or runs on the runner | **Confirmed.** `repo_url_q` and `sha_q` use `printf %q`; `backenv` does not. Values come from the operator's local e2e config, not from a request, so it is a hygiene/robustness defect (CLAUDE.md A03 "double-quote every expansion"), not a remote injection path. | Pre-existing (in `main` since v1.27.0 `62c9ff27`) | Capture as a P3 bug; fix in a later patch with a live replay check (publish-back was live-verified 2026-12-04, so a change here needs a fresh live check) |

**Operator decision (2026-12-04):** "yes" to both. #1 → fix spec `docs/bugs/2026-12-04-ci-commit-email-check-skips-new-branch-first-push.md` (v1.48.0). #2 → captured P3 `docs/bugs/2026-12-04-e2e-runner-replay-publish-back-env-unquoted.md`.

**Outcome:** #1 fixed in `80ebd257` (thread replied and resolved). #2 captured P3 (thread replied and resolved 2026-12-04).
