# Dependabot auto-merge does not start in the shopping cart repos

**Status:** OPEN — captured
**Priority:** P2 (proposed; Neon classifies) — safe updates, also security updates, wait for a person; workaround: merge a green Dependabot PR by hand
**Introduced by:** unknown (first failure in payment 2026-12-04; the last change of the workflow file there is `6a49aa7f`, 2026-11-27, PR #104)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-23
**Prior art:** docs/bugs/2026-10-17-dependabot-automerge-github-token-skips-main-ci.md (name search) — different problem (merges did not start the main CI); similarity search not run

## What happened

Read-only, `gh run list --workflow dependabot-automerge.yml`, 2026-12-23. Each of the newest three runs (payment, order, basket, frontend, product-catalog) has the result `startup_failure`; the newest are from 2026-12-18 to 2026-12-22. In payment, all runs from 2026-11-06 to 2026-11-27T10:35Z were good, and all three runs since 2026-12-04 failed. GitHub says only: "This run likely failed because of a workflow file issue."

## Not known

- The cause. PR #104 (`actions/create-github-app-token` 3.3.0 to 3.4.0) merged at 2026-11-27T10:39Z, between the last good run and the first bad run. That is a time match, not a proof.
- The Actions policy of the payment repo permits all actions, so that policy is not the cause.

## Related gap

Payment PR #105 groups all minor and patch updates. While Spring Boot 4.2 does not start with `rabbitmq-client` 1.1.0, Dependabot offers only 4.2.x, and the group blocks the 4.1.x patches, also security patches. A rule in `.github/dependabot.yml` that ignores minor versions of Spring Boot until the 4.2 task is done closes this gap.
