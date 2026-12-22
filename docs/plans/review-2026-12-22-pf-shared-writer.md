# Neon review brief: P1 frontend forward fix, shared port-forward writer (spec)

**Status:** review brief, 2026-12-22
**Repo / branch:** `k3d-manager` `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a way the new frontend forward can still hang, restart a good connection, or bind another address or service, and for a test that would pass without the fix, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `docs/bugs/2026-12-22-hub-frontend-forward-zombie-loop-never-restarts.md` from `## Cause` on, against the code at the branch head. Answer:

1. Are the facts true (file:line)? Do the three new bodies pass the same values as the old ones (argument order of
   `_argocd_write_port_forward_wrapper`)?
2. Can the shared loop harm the frontend: `_clear_stale_listeners` on `127.0.0.2:18082`, the lock directory, the context
   fallback, the startup wait, a restart by launchd?
3. Does an existing test break that the spec does not name, for example one that stubs these functions or lacks the template?
4. Which must_not has no test that fails on the current code? Can a test reach a real process on the Mac?
5. Is a reader or writer missing under "Contract readers"? Is any part bigger than the problem needs?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
Write the review as your final message.

## Files

Read only; the review writes nothing.

- `docs/bugs/2026-12-22-hub-frontend-forward-zombie-loop-never-restarts.md`
- `scripts/lib/providers/k3s-hostinger.sh`
- `scripts/lib/port_forward_wrapper.sh`
- `scripts/etc/argocd/port-forward-wrapper.sh.tmpl`
- `scripts/tests/lib/provider_contract.bats`
