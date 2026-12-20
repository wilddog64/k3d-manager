# Blind spec review — combined /ask guard fix rev 2 (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/assets/`, `memory-bank/` or `docs/reviews/`.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks the combined /ask guard fix before Luna builds it: today's Claude Code commands run, quoted commands decode exactly, and nothing altered gets through.

Review `docs/plans/v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md` (it includes Parts W1/T of
`docs/plans/v1.49.0-fix-ask-prelude-quote-escape.md` by reference) against `bin/k3dm-ask-bash:50-70`,
`scripts/tests/bin/ask_bash_scope.bats` and the fixtures it names. You may prototype part R in a scratch dir under
both `/bin/bash` 3.2 and bash 5.

Report, each with file:line and severity (blocker / should-fix / nit):
1. Part R (cut out an exact rebuilt block, regex unchanged): any input other than one exact block built from one `G`
   that gets cut out; any legitimate prelude that gets refused; bash 3.2 pitfalls (quoted patterns, patsub).
2. Does combining parts Q and R interact badly (quoted text in the inner command vs the `head` split; decode order)?
3. Tests Q1-Q3, R1-R6: each discriminates; positive controls; missing cases.
4. Files, Contract readers, What NOT to Do, Acceptance (every must_not red on pre-fix; mutants), Rules/gates.

End with a one-line verdict: ready / ready after fixes / not ready.

## Files

- `docs/plans/v1.51.0-fix-ask-guard-rm-guard-and-quote-escape.md`
