# Blind review brief — v1.49.0 /ask claude shell-prelude unwrap (spec rev 2, round 2)

**Status:** REVIEW BRIEF — 2026-12-08 · reviewer: Neon high (blind; the change edits a security wrapper's input handling)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "yes, please" (fix forward; this review precedes the spec's own intent approval)
**Role:** review — change no files, make no network request; your last message is the review.

## What to review

The spec `docs/plans/v1.49.0-fix-ask-claude-shell-prelude.md` against the current code.

## Files

| File | Why |
|---|---|
| `docs/plans/v1.49.0-fix-ask-claude-shell-prelude.md` | the spec under review |
| `bin/k3dm-ask-bash` | the wrapper Part W1 changes |
| `scripts/tests/bin/ask_bash_scope.bats` | where P1-P8 go |
| `scripts/lib/webhook/agent.py` | how the claude child is given the wrapper (`CLAUDE_CODE_SHELL`) |

## Round 2

Rev 2 applies all seven round 1 findings (decode via variables for bash 3.2; P7 snapshot form; P6 rebuilt with
an allowed inner command, prefix and bare-quote cases and a `builtin` check; `source` path class; P2 snapshot and cwd
canaries; Contract readers; `cc_prelude` by prefix/suffix split). Check each fix, then look for anything new. Claude
reran the Part W1 code under `/bin/bash` 3.2.57 and bash 5.3.20 (fact 6, 11/11).

## Questions

1. Security first: can any input that is not a byte-exact Claude Code prelude get its command rewritten? Can a crafted
   inner command (quotes, `'\''` sequences, newlines, NUL-free control bytes, very long input) make the regex extract
   something other than what Claude Code would `eval`? Is decoding `'\''` → `'` exactly bash's single-quote semantics?
2. Does the unwrap run before every check, so nothing is checked against the prelude and run as the inner command, or
   the reverse? Do `CMD`, `_CMD`, `_KUBECTL_SCAN`, the scope loop and `_record_command` all see the decoded command?
3. Is dropping `-l` and the snapshot `source` safe for Claude Code (fact 5), and does P8's positive control prove the
   login profile would have run?
4. Bash 3.2: `[[ =~ ]]` with this pattern, `BASH_REMATCH` group numbering (group 4 is the command?), `set -u` with
   `${1-}`, the `${var//pat/rep}` decode.
5. Are the Acceptance mutants real (each would make its named test fail), and does every `must_not` go red on pre-fix
   code or a named mutant? Anything missing from Files or Contract readers?

Also check generally: file:line citations are accurate at the current head.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
