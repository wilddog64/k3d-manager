# Brief: are these 21 old P3 bugs still in the code? (part 3 of 3, read only)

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

- `docs/bugs/2026-11-22-hub-promote-tty-driver-10s-deadline-fails-under-load.md`
- `docs/bugs/2026-11-25-dr-drill-preflight-snapshots-clone-takes-15-minutes.md`
- `docs/bugs/2026-11-28-dr-drill-publish-run-host-not-in-make-help.md`
- `docs/bugs/2026-12-01-hub-deploy-diff-quiet-logged-as-git-failure.md`
- `docs/bugs/2026-12-03-hub-promote-bats-fails-27-under-macos-bash-3-2.md`
- `docs/bugs/2026-12-06-dev-hub-bats-fails-under-bash32.md`
- `docs/bugs/2026-12-08-deploy-argocd-ignores-its-flags-placeholder-parser.md`
- `docs/bugs/2026-11-17-parallel-discovery-parity-test-copies-find.md`
- `docs/bugs/2026-11-17-standalone-test-pytest-ignores-resolved-pytest.md`
- `docs/bugs/2026-11-18-dirused-e3-timeout-flake.md`
- `docs/bugs/2026-11-18-lib-foundation-run-parallel-claim-loop-unbounded-and-key-edge-cases.md`
- `docs/bugs/2026-11-22-test-all-failures-not-attributable-to-host.md`
- `docs/bugs/2026-11-23-web-console-bats-lock-busy-test-races-10s-stale-window.md`
- `docs/bugs/2026-11-24-dirused-root-shared-open-cleanup-race.md`
- `docs/bugs/2026-11-24-fast-gate-sshd-suite-exceeds-900s-under-load.md`
- `docs/bugs/2026-11-25-e2e-gnudf-tests-miss-reason-cap-and-home-fallback.md`
- `docs/bugs/2026-11-27-fast-gate-misses-sed-extracted-function-tests.md`
- `docs/bugs/2026-11-27-operator-acceptance-combine-review-oracle-gaps.md`
- `docs/bugs/2026-11-29-cluster-up-bats-two-tests-fail-under-bash-3-2.md`
- `docs/bugs/2026-11-29-e2e-basket-cart-items-rate-limit-429.md`
- `docs/bugs/2026-12-04-tw-stock-demo-bars-axis-test-cannot-fail.md`
