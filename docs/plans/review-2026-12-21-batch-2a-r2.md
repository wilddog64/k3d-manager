# Neon review brief: v1.52.0 batch 2a rev 2, secret-header helper, Keycloak and cluster-up (spec, second look)

**Status:** review brief, 2026-12-21
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a secret this batch still leaves in a process argument, a way the new helper can leak its file, a request Keycloak or Kubernetes would receive differently, or a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review rev 2 of `docs/plans/v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md` against the code at the branch head. Rev 2 was rewritten after a first review; judge it as it stands. Answer:

1. Are the facts true (file:line)? Which secret in `scripts/plugins/keycloak.sh` or `bin/cluster-up` still reaches a
   process argument on the Mac after Change 1–3?
2. Is the helper safe: subshell `EXIT` trap, `INT`/`TERM`, `umask 077`, `mktemp` in `TMPDIR`, CR/LF refusal, `_curl`
   passing `-H @file` through `_run_command` (does `_run_command` log or trace arguments, retry, or use `sudo`)?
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
