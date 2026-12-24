# Blind review brief: children A1 and A2 (adversary-checks)

**Status:** review brief, 2026-12-20
**Repo / branch:** spec in `k3d-manager`, `k3d-manager-v1.52.0`; code in the private checkout `~/src/gitrepo/personal/adversary-checks`, `main`; read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews; no separate go was asked for this one)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/` or `docs/reviews/`

## What to review

Two specs against the code they name: `docs/plans/adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md`, then `docs/plans/adversary-checks-v0.2.0-child-a2-data-in-the-home-folder.md`. They replace one
larger spec. Change nothing, contact no host. Never write a name, hardware id or path from `targets.toml` or `known-agent-files.toml` into the answer.

1. A1: does the guard test pass on clean files and fail on every real name? Which private word would it miss through its exceptions, and is that acceptable?
2. A1: can it be built and tested while the data files still lie in the checkout? Is any tracked file with a private name missing from `## Files`?
3. A2: is every case of owner, rights, link, errno and missing file in exactly one of the three states? Name one that is not.
4. A2: can `import-data` damage or lose anything, alone or twice at once? Is a reader during the writing safe?
5. A2: can every test run without touching the real home folder?
6. For both: would each `must_not` be red on the old code or on its named break? Which existing tests need a change the spec does not name?

Answer for each spec: READY, READY WITH FIXES or NOT READY, then findings, blocking ones first, each with file:line and a concrete failing case.

## Files

- `docs/plans/adversary-checks-v0.2.0-child-a1-no-private-names-in-the-program.md`
- `docs/plans/adversary-checks-v0.2.0-child-a2-data-in-the-home-folder.md`
