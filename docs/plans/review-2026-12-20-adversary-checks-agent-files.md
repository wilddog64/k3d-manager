# Review brief — adversary-checks agent config files spec (blind, read-only)

**Status:** READY — 2026-12-20 (Claude); round 2: spec rev 2 (blind, as round 1)
**Reviewers:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/reviews/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15; standing practice for spec reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a way a planted agent file could pass the planned check, or the check could write to GitHub, before it is built.

## What to review

`docs/plans/adversary-checks-agent-config-files.md` against `/Users/cliang/src/gitrepo/personal/adversary-checks` (`main`,
`00e1b44`) and its first child `docs/plans/adversary-checks-model-files.md` (not built yet). Answer:

1. Can a planted or changed file that an agent or editor loads stay unreported as specified? Consider submodules, tags,
   file names that differ only in Unicode form, nested checkouts, linked worktrees, and paths missing from the list.
2. Can any allowed call write, or can a hostile repository or branch name change the call that is made?
3. Can anything that was not read end as `pass`? Consider pages, truncated trees, a repository that vanishes, time limits.
4. Can a token, file content, commit message or escape sequence reach the output or result file?
5. Is a file known in one repository but planted in another a gap that matters? What is the smallest fix?
6. Are the 24 tests buildable with the fake `gh`, and is every must_not red for its mutant? What could a worker misread?

## Files

- `docs/plans/adversary-checks-agent-config-files.md`

## Output

Verdict first (READY / READY WITH FIXES / NOT READY), then findings as Blocking / Should / Nit, each with file:line and a
concrete fix. Read-only: do not edit any file, run no test and no network command.
