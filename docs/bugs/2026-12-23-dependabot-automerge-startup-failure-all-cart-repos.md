# Dependabot auto-merge does not start in the shopping cart repos

**Status:** OPEN — the operator added the Actions policy in all five repos on 2026-12-23; the workflow starts again in `payment`, `order`, `basket`, `product-catalog`; `frontend` not proven (Dependabot did not react to `@dependabot recreate` on #154), and no PR has merged by itself yet
**Priority:** P2 (proposed; Neon classifies) — safe updates, also security updates, wait for a person; workaround: merge a green Dependabot PR by hand
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Dependabot auto-merge fails across all five repos, delaying security updates; manual merging of green PRs is the workaround."
**Introduced by:** GitHub policy change of 2026-12-02 (not our code)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-23
**Prior art:** docs/bugs/2026-10-17-dependabot-automerge-github-token-skips-main-ci.md (name search) — different problem (merges did not start the main CI); similarity search not run

## What happened

Read-only, `gh run list --workflow dependabot-automerge.yml`, 2026-12-23. Each of the newest three runs (payment, order, basket, frontend, product-catalog) has the result `startup_failure`; the newest are from 2026-12-18 to 2026-12-22. In payment, all runs from 2026-11-06 to 2026-11-27T10:35Z were good, and all three runs since 2026-12-04 failed. GitHub says only: "This run likely failed because of a workflow file issue."

## Cause (external, checked 2026-12-23)

- GitHub blocks the event `pull_request_target` by default in public repositories since 2026-12-02, unless an Actions event policy permits it: https://github.blog/changelog/2026-12-02-github-actions-will-block-pull-request-target-by-default-in-affected-public-repo/
- `dependabot-automerge.yml` starts on `pull_request_target`. The five repos are public, and code search finds the event in no other checked repo (`shopping-cart-infra`, `k3d-manager`, `lib-foundation`, `t-rex`, `tw-stock-demo`; four more repos not checked, API limit).
- Dates agree: frontend and basket had good runs on 2026-12-01; the first failure of each repo is on 2026-12-04 or later. PR #104 and its copies are not the cause: frontend and basket had good runs after them.
- Not yet proved: a run that starts after the event is permitted.

## Fix direction

Permit `pull_request_target` by an event policy for the file `dependabot-automerge.yml` only, in the five repos (operator, repo settings). The workflow does not check out or run code of the PR; it reads metadata and turns on auto-merge, only for Dependabot's own PRs. GitHub names this as the condition to permit the event. Part of the follow-up plan with the Dependabot rule below (operator 2026-12-23: "ok, go with your recommendation": payment fix first, then the two links as one small follow-up).

## Related gap

Payment PR #105 groups all minor and patch updates. While Spring Boot 4.2 does not start with `rabbitmq-client` 1.1.0, Dependabot offers only 4.2.x, and the group blocks the 4.1.x patches, also security patches. A rule in `.github/dependabot.yml` that ignores minor versions of Spring Boot until the 4.2 task is done closes this gap.
