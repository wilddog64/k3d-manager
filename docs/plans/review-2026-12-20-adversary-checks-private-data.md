# Blind review brief: private data outside the program (adversary-checks)

**Status:** review brief, 2026-12-20
**Repo / branch:** spec in `k3d-manager`, `k3d-manager-v1.52.0`; code in the private checkout `~/src/gitrepo/personal/adversary-checks`, `main`; read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews; no separate go was asked for this one)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; do not read `memory-bank/` or `docs/reviews/`

## What to review

The spec `docs/plans/adversary-checks-v0.2.0-child-a-private-data-outside-the-program.md` against the code it names. Change nothing, contact no host. Never write a name, hardware id or path from
`targets.toml` or `known-agent-files.toml` into the answer.

1. Are the facts complete? Is there another place that reads a data file, writes a result, or holds the account or a Mac's name?
2. Are the three states (not set up, right, error) unambiguous for each check, also when only one of the three files is missing?
3. Can `import-data` really leave nothing behind after an error, and what happens when two run at once?
4. Is "not set up" for `host-posture` safe, or can a broken set-up look like it?
5. Does the guard test find the names it must, without printing one, and is its skip visible?
6. Would each `must_not` be red on the present code or on its named break? Which existing tests need a change the spec does not name?
7. Is this too much for one build? If so, where is the best cut?

Answer: READY, READY WITH FIXES or NOT READY, then findings, blocking ones first, each with file:line and a concrete failing case.

## Files

- `docs/plans/adversary-checks-v0.2.0-child-a-private-data-outside-the-program.md`
