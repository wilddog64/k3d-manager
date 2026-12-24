# Neon review brief: v1.52.0 batch 2a rev 3, secret-header helper, Keycloak and cluster-up (spec, third look)

**Status:** review brief, 2026-12-22
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a secret this batch still leaves in a process argument, a way the new helper can leak its file, a request Keycloak or Kubernetes would receive differently, or a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review rev 3 of `docs/plans/v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md` against the code at the branch head. Judge it as it stands. Every probe you start must end by itself: put a time limit on each socket, thread and command. Answer:

1. Are the facts true (file:line)? Which secret in `scripts/plugins/keycloak.sh` or `bin/cluster-up` still reaches a
   process argument on the Mac after Change 1–3?
2. Is the helper right: pipe on fd 9 in a subshell, `-H @/dev/fd/9`, `set +x`, CR/LF refusal, `_curl` through
   `_run_command` (does it log, retry, close fd 9 or use `sudo`)? Is it the same under bash 3.2? Which caller now goes on
   after a failure that stopped the run before, because `_err` ends only the subshell?
3. Do the cluster-up function extractions keep the order and the variables the rest of `bin/cluster-up` uses?
4. Is the form body of the admin login the same as today's `-d` (encoding of special characters in the password)?
5. Which must_not has no test that fails on the current code? Do the `PATH` stubs see what `ps` would see?
6. Is a reader or writer missing under "Contract readers", or an existing test that breaks and is not named?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md`
- `scripts/plugins/keycloak.sh`
- `bin/cluster-up`
