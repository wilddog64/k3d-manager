# Fable blind review — /ask rm-guard prelude fix spec rev 1 (2026-12-16)

Verdict: **ready after fixes**. The regex design held: tested under bash 3.2.57 and 5, nothing but the two captured block forms with a well-shaped guard dir passed, and the inner command was extracted exactly at the shifted index.

| # | Severity | Finding | Fix |
|---|---|---|---|
| 1 | blocker | P11 inner `echo "$PATH"` is refused by the `$letter` rule (`bin/k3dm-ask-bash:276`); test fails or passes vacuously; 2.1.347 form never runs `G/rm` | `printenv PATH`; assert status 0 and output not starting with the guard dir; split 2.1.347 (PATH) and 2.1.348 (canary + PATH); `TEST_CC_CWD` for the plain-bash control |
| 2 | should-fix | open quote-escape bug: Claude Code writes `'"'"'`, `_ask_cc_q` accepts only `'\''`; P13 tests a form never sent; `docs/plans/v1.49.0-fix-ask-prelude-quote-escape.md` edits the same lines | sequence or fold (operator: fold, one dispatch) |
| 3 | should-fix | Change 2 under-specified (six G captures, three empty); P12(a) one case; `/tmp/evil` rejected by the regex, never reaches the comparison | per-occurrence cases for each form; mutants "compare two of three", "skip for 2.1.348"; or rebuild the literal block from the first G and require equality |
| 4 | should-fix | P12 not run against both forms; missing hybrid block, block after `eval`, newline in block, 31/33/uppercase hex; no positive source+block case; canary non-discriminating | add; assert blocked log contains `builtin`; assert base accepted and each tampered string differs from base |
| 5 | should-fix | unescaped `+` / `.` slips accept `${PATH:::$PATH}` / `Xclaude` | P12 cases or literal equality |
| 6 | should-fix | G shape unproven for the real /ask child (`CLAUDE_CONFIG_DIR` inherited, `scripts/lib/webhook/agent.py:1071`) | record G from job 1fe10537's log or prove `CLAUDE_CONFIG_DIR` unset on the hub |
| 7 | should-fix | not dispatchable until Q1 and intents settled | rewrite P10, P11, M1, E1 unconditionally |
| 8 | nit | fixtures not exact captures (no source prefix, marker, real home) | say "sanitized"; sanitize home |
| 9 | nit | `cc_prelude_v` substitution of the three G unspecified | global replace + assert three replaced |
| 10 | nit | assert P1 log line unchanged under the new index | add |
| 11 | nit | E2 needs the hub on 2.1.347/348 at promote | note ordering with the pin spec |
| 12 | nit | mutant list should name finding 3's two and `*` instead of `?` | add |
