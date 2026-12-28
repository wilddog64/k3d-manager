# Brief: are these 21 old P3 bugs still in the code? (part 1 of 3, read only)

**Status:** review brief, 2026-12-27
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "yes for both" (operator, 2026-12-27, to "The 63 bugs: shall a worker first check each one in the code, with nothing closed until you've seen the result?")
**Intent approved:** operator, 2026-12-27
**Reviewer role:** read-only. Change no file, commit nothing.

## Task

For each bug document below: read it, then read the code or test that it names as it is **now** on this branch. Decide from the code, not from the Status line of the document. Several of these were written weeks ago, and other work may have repaired them.

Give one of these words:

- `GONE`: the fault is not in the code any more. Proof: file:line of the code that is right now, and the commit that changed it (`git log -S` or `git blame`).
- `VISIBLE`: the fault is still there, and a person sees it when it happens (a wrong colour, a clear error, a test that turns red, a missing line in a help text). Proof: file:line of the fault.
- `SILENT`: the fault is still there, and nobody notices when it happens: a success is reported after a failure, a test cannot fail, an alert does not fire, a number is wrong without a sign, a check is skipped without a word. Proof: file:line of the fault.
- `UNCLEAR`: the code does not decide it, or the code is in another repository. Say what is missing.

A document with several faults gets the most serious word that is true for one of them: `SILENT` before `VISIBLE` before `GONE`. Name the ones that are gone.

You may run a read-only command or one single test file if it answers the question in less than a minute. Do not run `make test`, a live program or anything that sends data. Many programs in `bin/` ignore `--help` and start for real: read them, do not start them.

Rather `UNCLEAR` than a guess. Do not copy a secret or an address out of a document.

## Answer

One line for each document, in the order of the list, nothing between the lines:

`<file name> | GONE, VISIBLE, SILENT or UNCLEAR | <file:line, and the commit for GONE> | <what happens today, at most 25 words> | <repair: small, middle or large>`

After the last line one line with the count of each word.

## Files

- `docs/bugs/2026-11-16-dispatch-metrics-xhigh-tier-runs-unpriced.md`
- `docs/bugs/2026-11-17-dispatch-stall-db-fallback-misses-resumed-agy-run.md`
- `docs/bugs/2026-11-17-dispatch-stall-metrics-cannot-answer-effectiveness-questions.md`
- `docs/bugs/2026-11-17-stall-watch-e4-test-does-not-assert-git-failure.md`
- `docs/bugs/2026-11-17-stall-watch-ledger-events-lack-project.md`
- `docs/bugs/2026-11-18-codex-dispatch-branch-scheme-project-version-is-branch-name.md`
- `docs/bugs/2026-11-18-codex-dispatch-land-numstat-uses-k3d-manager-release-in-other-repo.md`
- `docs/bugs/2026-11-18-codex-dispatch-multi-project-low-findings.md`
- `docs/bugs/2026-11-18-codex-dispatch-non-semver-highest-tag-resets-project-version.md`
- `docs/bugs/2026-11-18-codex-dispatch-resolve-version-slug-reused-across-projects.md`
- `docs/bugs/2026-11-20-toy-dispatch-staged-in-production-root-real-codex.md`
- `docs/bugs/2026-11-21-web-console-first-install-host-key-warning-noise.md`
- `docs/bugs/2026-11-24-dispatch-worker-partial-edit-left-in-main-checkout.md`
- `docs/bugs/2026-11-26-dispatch-identity-flags-optional.md`
- `docs/bugs/2026-11-27-dispatch-land-cannot-replay-subtree-pull.md`
- `docs/bugs/2026-12-07-codex-dispatch-project-p2-p4-fail-under-bash32.md`
- `docs/bugs/2026-11-14-plan-dashboard-lags-push-by-up-to-20-minutes.md`
- `docs/bugs/2026-11-14-quota-efficiency-panels-compare-only-last-two-readings.md`
- `docs/bugs/2026-11-19-dashboard-change-not-live-after-hub-promote.md`
- `docs/bugs/2026-11-21-host-disk-free-panel-always-red.md`
- `docs/bugs/2026-11-26-k3dm-tests-summary-panels-max-across-targets-hide-stale-test-all.md`
