# Neon review brief: v1.52.0 batch 2, secrets out of process arguments (spec)

**Status:** review brief, 2026-12-21
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a secret this fix still leaves in a process argument, a request the services would receive differently, or a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/plans/v1.52.0-batch-2-secrets-out-of-argv.md` against its two bug docs and the code at the branch head.
Answer:

1. Are the facts true (each file:line in the sites table)? Which site that passes a token, password, client secret or
   secret payload in a `curl`, `jq`, `kubectl` (or other program) argument is missing, in `scripts/` or `bin/`?
2. Do the helpers in Change 1 really keep the value out of every argv (for example `printf` builtin vs `/usr/bin/printf`,
   `jq -Rs`, `--from-file=/dev/stdin` on macOS and Linux, here-strings)? Does `curl --config` with a quoted header value
   break on a value that holds `"` or `\`?
3. Can the header file leak (trap order, `set -e`, a subshell, `mktemp` location, umask before `chmod`)?
4. Does the repo check in Change 3 have false negatives (multi-line commands, `"${arr[@]}"`, variables with other names)
   or block existing safe lines?
5. Which must_not has no test that fails on the current code? Are the stubs able to see argv the way `ps` would?
6. Is a reader or writer missing under "Contract readers"?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/plans/v1.52.0-batch-2-secrets-out-of-argv.md`
- `scripts/plugins/keycloak.sh`
- `scripts/plugins/vault.sh`
- `scripts/plugins/shopping_cart.sh`
- `bin/cluster-up`
