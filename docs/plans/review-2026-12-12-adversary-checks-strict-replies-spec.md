# Review brief — adversary-checks strict replies spec, rev 2 recheck (read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`), blind
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (standing request)
**Intent approved:** operator, 2026-12-12

**Intent:** An independent reviewer confirms the fix for the PR #5 findings is correct and complete before it is built.

## Task

Review `docs/plans/adversary-checks-slice-2-strict-replies.md` against the private repo
`/Users/cliang/src/gitrepo/personal/adversary-checks` at `de9aedd`. Report BLOCKING / SHOULD / NIT findings, each with a
section or file:line and a concrete failing input, plus a verdict: READY / READY WITH FIXES / NOT READY. Focus:

- Apply the diff in a copy under `$TMPDIR` and run the suite. Does it close every row of the Problem table, and does any
  input still give a wrong `pass`, leak an identity, or crash the run?
- Does it make any reply or listener row that macOS really prints `unknown`?
- Is each of tests 1-9 red at `de9aedd`, and is each of the fifteen mutants red on its named test?
- Are the rev 1 findings closed (see Review dispositions)? Report only what still fails or what rev 2 introduced.
- Is the "S2, no change" reasoning sound?

## Files

- `docs/plans/adversary-checks-slice-2-strict-replies.md`
- `docs/plans/adversary-checks-slice-2-host-posture.md`
- `docs/assets/2026-12-12-adversary-checks-pr5-astra-review.md`
- `docs/assets/2026-12-12-adversary-checks-strict-replies-r1-astra-review.md`

## What NOT to Do

- Do not edit any file in either repo, commit, push, use sudo or the network, run `host-posture` on this Mac, or read
  real dotfiles, `~/.ssh` or anything under the adversary-checks `results/` folder.
- Report findings only; do not rewrite the spec.

## Acceptance

```yaml
must:
  - id: M1
    text: Every BLOCKING or SHOULD finding names a spec section or file:line and a concrete failing input.
must_not:
  - id: N1
    text: The review edits a file in either repo, reads a real credential file, or runs a networked command.
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "Claude reads the review, checks each finding against the code, and both repos show no changes."
```
