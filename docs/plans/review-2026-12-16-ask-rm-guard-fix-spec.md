# Blind spec review — /ask rm-guard prelude fix (read-only, change no files)

**Status:** READY — 2026-12-16 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind. Do not read `docs/assets/`, `memory-bank/` or any review output.
**Approval:** operator, standing rule for review runs
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the /ask guard fix lets today's Claude Code commands run without weakening the guard, and that its tests would catch a weakened guard, before anything is built.

Review the section "Fix spec — rm-guard prelude (rev 1)" and the sections after it in
`docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md`, against `bin/k3dm-ask-bash`
(lines 56-66 and how `CMD` is used after), `scripts/tests/bin/ask_bash_scope.bats` (helpers, P1-P8) and the fixtures
`scripts/tests/fixtures/claude-code-2.1.3{37,39,47,48}-*prelude.txt`. The 2.1.347/2.1.348 fixtures are exact captures.

Report, each with file:line and severity (blocker / should-fix / nit):
1. Can any string other than the two captured block forms (with one identical guard directory) pass the new regex? Try
   to construct one (bash `=~` ERE semantics, quoting inside `[[ ]]`, newline handling, `${...}` text).
2. Group-index shift: is the inner command still extracted exactly; any case where the wrong group is run?
3. Tests P9-P13: each would fail on a weakened guard? cases missing? positive controls present?
4. Files, Contract readers, What NOT to do, Acceptance (every must_not red on pre-fix), and Q1.

End with a one-line verdict: ready / ready after fixes / not ready.

## Files

- `docs/bugs/2026-12-08-ask-claude-every-command-refused-claude-code-shell-prelude.md`
