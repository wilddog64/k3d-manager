# Review brief — adversary-checks slice 2 firewall pass spec, rev 1 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`), blind
**Intent approval words:** "please fix specs" (2026-12-12)
**Intent approved:** operator, 2026-12-12
**Spec:** [`adversary-checks-slice-2-firewall-pass.md`](adversary-checks-slice-2-firewall-pass.md)

**Intent:** An independent reviewer confirms this one-line change is safe: the check can say the firewall is on only when
macOS says exactly that.

## Task

Review the spec read-only against the private repo `/Users/cliang/src/gitrepo/personal/adversary-checks`, branch `slice-2`
at `b4cd84c` (use `git -C <repo> show b4cd84c:<path>`). Report BLOCKING / SHOULD / NIT findings, each with the spec section or
file:line and a concrete failing input, plus a verdict: READY TO DISPATCH / READY WITH FIXES / NOT READY. Focus: any
reply that gives a wrong `pass`; which existing tests change result when `firewall` can pass; line numbers and the test
count; whether each mutant is caught by the test named for it. Keep the review short. You may copy the repo at that
commit into `$TMPDIR` and run code and unit tests there.

## Files

- `docs/plans/adversary-checks-slice-2-firewall-pass.md`
- `docs/plans/adversary-checks-slice-2-host-posture.md`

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
