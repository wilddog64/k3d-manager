# Brief: review the spec "Mac-side Vault writes keep values out of process arguments" before the build

**Status:** review brief, 2026-12-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file

Read `docs/plans/mac-vault-writes-secrets-out-of-argv.md` and the files of its table. Another agent wrote it. It changes how passwords are written to Vault during a deploy, so a mistake shows as a wrong or missing password.

This is the second and last review round; the first reviewer found faults in rev 3 that rev 4 repairs. So look first at the repairs themselves: the file for the JSON, `--no-exit`, the tracing that each caller switches off and on again, the prefix of the names, the two deletions in `ldap.sh`.

Answer these questions, each with file and line:

1. **Same content:** does the new way store the same keys and values as today at each of the four places, for an empty value, a line break at the end, a quote, `=`, `%`, a backslash and a letter that is not ASCII? What does `vault kv put <path> -` do with a JSON object whose value is an empty string?
2. **Failure:** follow a refused write, a missing `jq`, a `mktemp` that fails and a pod that is not found through the helper, `_vault_exec_stream`, `__vault_exec_kubectl`, `_err` and each caller. Is each one reported as a failure, and is the temporary folder gone? Mind the retries, and `set -e` or `pipefail` on and off.
3. **Trace:** with `set -x`, is there still a line in one of the four paths that prints a value: in the caller before the helper, in the loop over the arguments, in `_vault_exec_stream` or in the error message?
4. **Shell:** is a nameref safe here when the caller's array has the same name as a variable of the helper? Does each file work where it is sourced today (bash 5, `scripts/plugins/vault.sh:37` needs 4 or newer)?
5. **Missed places:** is there another write in these files that puts a secret into an argument and is not named in the section on the split?
6. **Tests:** which `must_not` could stay green with the fault still in the code?

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

- `docs/plans/mac-vault-writes-secrets-out-of-argv.md`
- `scripts/plugins/vault.sh`
- `scripts/lib/secret_backends/vault.sh`
- `scripts/lib/secret_backend.sh`
- `scripts/plugins/ldap.sh`
- `scripts/lib/dirservices/activedirectory.sh`
- `scripts/lib/secret_argv.py`
