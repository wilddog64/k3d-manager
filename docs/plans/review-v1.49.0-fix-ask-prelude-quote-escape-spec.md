# Blind review brief — v1.49.0 /ask claude prelude quote-escape fix (spec rev 2, round 2)

**Status:** REVIEW BRIEF — 2026-12-08 · reviewer: Neon high (blind; the change edits a security wrapper's input handling)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "Can you start those three: 1, 2, and 3" (spec work; this review precedes the spec's own intent approval)
**Role:** review — change no files, make no network request; your last message is the review.

## What to review

The spec `docs/plans/v1.49.0-fix-ask-prelude-quote-escape.md` against the current code.

## Files

| File | Why |
|---|---|
| `docs/plans/v1.49.0-fix-ask-prelude-quote-escape.md` | the spec under review |
| `bin/k3dm-ask-bash` | the wrapper (unwrap block `:56-68`) Part W1 changes |
| `scripts/tests/bin/ask_bash_scope.bats` | `cc_prelude`, P1-P8, where Q1-Q3 go |
| `scripts/tests/fixtures/claude-code-2.1.339-quoted-prelude.txt`, `…-quoted-inner.txt` | the provided fixtures |
| `scripts/tests/fixtures/claude-code-2.1.337-prelude.txt` | the template Q2/Q3 build from |

## Round 2

Rev 2 applies all five round 1 findings: Q2 now uses `printf '%s%s' 'Q2_' 'RAN'` and checks `Q2_RAN` is absent; Q1/Q2
export the job dir; exact `sq`-based constructions for Q2 and Q3(a)-(e); the Q3 positive control runs the real spliced
prelude with the P2 cwd rewrite; new case Q3(e) `echo '"ok"'`; the half-escape mutant added to N4; line citations
fixed. Check each fix, then look for anything new.

## Questions

1. Security first: with `_ask_cc_q="([^']|'\"'\"')*"`, can any crafted inner text make the regex extract a string
   whose decode (`'"'"'` → `'`) differs from what bash's `eval '…'` would receive? Consider overlapping sequences
   (`'"'"'"'"'`), `'"'"` at the end before `' < /dev/null`, newlines, and greedy matching against the fixed suffix.
2. Is dropping the `'\''` form right, given the spec's facts 1-3 (neither 2.1.337 nor 2.1.339 emits it)?
3. Bash 3.2: the two new assignment lines' escaping (what string does each variable hold?), `[[ =~ ]]` with `"` in
   the pattern variable, and the decode `${var//"$esc"/$sq}`.
4. Are Q1-Q3 specified tightly enough for a worker to write without guessing (especially building Q2/Q3 inner texts
   without `${//}`), and does Q3's positive control prove the canary would be created?
5. Are the Acceptance mutants real (each makes its named test fail), and does every `must_not` go red on pre-fix
   code or a named mutant? Anything missing from Files or Contract readers?

Also check generally: file:line citations are accurate at the current head, and the fixtures hold no personal path.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
