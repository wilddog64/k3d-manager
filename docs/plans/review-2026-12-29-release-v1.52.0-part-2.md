# Review brief: release v1.52.0, part 2 of 2 (secrets, CVE, second Mac, drill)

**Status:** READY for review, 2026-12-29
**Intent approved:** standing approval, 2026-12-29
**Intent approval words:** the four points hold: a review only reads; no live system; no choice about access or loss; a repository document. GitHub took no Copilot request for pull request 179
**Role:** blind, read-only review of a code change. Change no file. Run no whole test suite, no Docker command, no kubectl and no ssh. Small runs of `jq`, `sh`, `python3 -I` or one test in a temporary folder are fine.

The change is `git diff origin/main...HEAD` for the paths below. Several authors wrote it, and the same people wrote the tests. Trust neither.
Part 1 of the review reads the rest; do not spend time there.

Look in this order. Each finding has file and line, what goes wrong, a concrete example that you followed in the code, and blocking or not:

1. **Secrets.** `scripts/etc/argocd/platform-ops/argocd-credential-rotator.yaml`, `grafana-credential-rotator.yaml`, `keycloak-credential-rotator.yaml` and `notify.sh` in the same folder; `scripts/lib/secret_backends/vault.sh`, `scripts/plugins/ldap.sh`, `scripts/plugins/vault.sh`, `scripts/lib/directory_service.sh`, `scripts/lib/dirservices/activedirectory.sh`, `scripts/lib/secret_argv.py`: does a secret reach a program argument, a log, a file that others can read, or an error text? If a step fails half way, is an empty, cut or different password stored in one place and not in the other, or is success reported?
2. **CVE re-scan.** `scripts/etc/argocd/platform-ops/app-cve-scan.sh`, `cve-remediation-verify.sh`, `vulnerability-inventory-exporter.yaml` and `grafana-dashboard-cve-autopatch.yaml` in the same folder: a CVE called fixed that is not, one that is back and not seen, a failed scan read as "no CVE", a message sent again each day, dates that are lost.
3. **Tests on the second Mac.** `bin/k3dm-remote-test`, `bin/k3dm-remote-test-host`, `scripts/lib/remote_test/`, `scripts/etc/remote-test/`: a way out of the container or of the restricted key, a red or cut run reported as passed, a fault reported as caught that was never applied, something left running or deleted that it did not create.
4. **Recovery drill.** `bin/dr-drill`, `bin/dr-drill-unattended`, `bin/dr-drill-publish`, `scripts/plugins/hub_data.sh`, the two LaunchAgent templates: can it touch the live hub, delete a cluster that is not its own, or publish an old or failed result as good?
5. **Hub and dispatcher.** `bin/k3dm-hub-deploy`, `bin/k3dm-codex-dispatch`, `Makefile`: wrong commit, wrong cluster, a stop half way without a word. bash 3.2 of macOS counts.
6. **Anything else** outside part 1 that breaks a user of `main` after the merge.

A finding without an example that you followed is a question; put it under "Questions". Do not repeat a secret value in your answer.
End with one line: `VERDICT: READY`, `VERDICT: READY WITH FIXES` or `VERDICT: NOT READY`.

## Files

- `CHANGELOG.md` (read only)
