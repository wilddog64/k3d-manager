# Brief: review the spec "secrets out of process arguments in the rotators" before the build

**Status:** review brief, 2026-12-27
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file

Read `docs/plans/in-pod-rotators-secrets-out-of-argv.md` and the files of its table. Another agent wrote it; it is a change of live jobs that rotate passwords once a month, so a mistake shows only at night on the first of a month.

Answer these questions, each with file and line:

1. **Rollback:** go through each of the three scripts step by step with the changes of the spec. Is there a point of failure where the old password is not restored as it is today, the exit code differs, or a temporary file stays? Mind `set -e` with functions in a trap, a failure inside `restore`, and the order `restore; cleanup`.
2. **Same bytes:** does each changed `jq`, `curl` and `kubectl` call send exactly the bytes that it sends today, for an empty value, a line break and a quote in a password?
3. **busybox:** does everything work with the `sh`, `mktemp` and `grep` of `alpine/k8s:1.33.13`, as user 65534, with 128 MB of memory? (`grep -Fqf`, `umask` in a subshell, `trap` with two commands.)
4. **Missed secrets:** is there a secret in an argument of these four files that the spec does not name? Is one written to a log?
5. **Tests:** which `must_not` could stay green with the fault still in the code? Can the tests run on Linux in CI?
6. **Files table:** does a change of the spec need a file that is not in the table?

This is rev 4. An earlier version had nine findings: `restore` stopped by `set -e`, `exit 1` in the trap, the guard, two test files, the Slack part, the flags of jq, the tests, Linux. Check that they are solved, and look with fresh eyes at the three phases of the trap: walk through each script for a good run, for a failure at each step, and for a failure after the rotation is complete, and say for each what is in Vault at the end.

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

- `docs/plans/in-pod-rotators-secrets-out-of-argv.md`
- `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml`
- `scripts/etc/argocd/platform-ops/keycloak-credential-rotator.yaml`
- `scripts/etc/argocd/platform-ops/argocd-credential-rotator.yaml`
- `scripts/etc/argocd/platform-ops/notify.sh`
- `scripts/lib/secret_argv.py`
