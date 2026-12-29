# Brief: are these 21 old P3 bugs still in the code? (part 2 of 3, read only)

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

- `docs/bugs/2026-11-26-test-metrics-exporter-exits-zero-when-push-fails.md`
- `docs/bugs/2026-11-29-agent-cost-quota-source-tiles-colour-inverted.md`
- `docs/bugs/2026-12-03-waiting-queue-shows-ok-while-ci-running.md`
- `docs/bugs/2026-12-05-agent-skills-dashboard-half-width-and-raw-label-columns.md`
- `docs/bugs/2026-11-18-hermes-resolve-during-approval-resample-skips-withdraw.md`
- `docs/bugs/2026-11-18-hermes-sealed-root-cause-card-recommends-other-repairs.md`
- `docs/bugs/2026-11-18-hermes-vault-seal-unknown-when-one-pod-unlabelled.md`
- `docs/bugs/2026-11-21-hermes-e2e-pass-line-hides-skipped.md`
- `docs/bugs/2026-11-22-restart-webhook-prints-transient-bootstrap-error.md`
- `docs/bugs/2026-11-25-cloud-approval-card-wording-with-none-and-repair-dialog.md`
- `docs/bugs/2026-11-25-cloud-request-helper-concurrent-waits-race-on-fetch-ref.md`
- `docs/bugs/2026-11-26-cloud-request-wait-final-times-out-for-actions-without-final.md`
- `docs/bugs/2026-11-26-notify-route-combine-review-minors.md`
- `docs/bugs/2026-11-28-wcb-capture-api-resolution-misses-real-cloudflare-responses.md`
- `docs/bugs/2026-12-05-webhook-bats-slack-cap-test-cubic-under-bash32.md`
- `docs/bugs/2026-12-07-webhook-analyze-routing-oversize-body-econnreset-under-load.md`
- `docs/bugs/2026-11-13-deploy-hub-behind-alert-r2-test-gaps-and-detached-head.md`
- `docs/bugs/2026-11-13-dev-hub-b-dry-run-and-untested-probe-paths.md`
- `docs/bugs/2026-11-13-dev-hub-dry-run-captures-preview-lines-as-values.md`
- `docs/bugs/2026-11-15-dev-hub-up-helm-waits-full-timeout-on-dead-vcluster-proxy.md`
- `docs/bugs/2026-11-21-hub-deploy-no-tool-preflight-gh-envsubst.md`
