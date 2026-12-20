# Review brief — adversary-checks model files spec (blind, read-only)

**Status:** READY — 2026-12-20 (Claude); round 2: spec rev 2 (blind, as round 1)
**Reviewers:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/reviews/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15; standing practice for spec reviews)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a way a poisoned model file could pass the planned check, before it is built.

## What to review

`docs/plans/adversary-checks-model-files.md` against `/Users/cliang/src/gitrepo/personal/adversary-checks` (`main`, `00e1b44`)
and the reader it starts from, `/Users/cliang/src/gitrepo/personal/tax-returns/scripts/phase0/check-model.py`. Answer:

1. Is there a GGUF file with hidden data, or a command that a model runner would use as chat text, that passes as specified?
   Consider other metadata keys, nested arrays, gaps, padding, alignment, split files and other folders.
2. Can anything that was not read, or changed during the read, end as `pass`?
3. Can output, errors or the result file show template text, a token or an escape sequence?
4. Are the 21 tests buildable with made-up files, and is every must_not red for its mutant?
5. Does moving the identity check out of `_host_posture` break a test that patches it? Cite file:line.
6. What in the spec could a worker misread? What is missing from the Files table?

## Files

- `docs/plans/adversary-checks-model-files.md`

## Output

Verdict first (READY / READY WITH FIXES / NOT READY), then findings as Blocking / Should / Nit, each with file:line and a
concrete fix. Read-only: do not edit any file, run no test and no network command.
