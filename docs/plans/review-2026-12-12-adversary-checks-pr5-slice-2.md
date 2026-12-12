# Review brief — adversary-checks PR #5, slice 2 host posture (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`), blind
**Intent approval words:** "Yes" (2026-12-12, to the slice 2 live check), standing rule: every PR gets a blind review before merge
**Intent approved:** operator, 2026-12-12

**Intent:** An independent reviewer confirms the host check is safe to merge: it only reads, never shows a secret value,
refuses any Mac that is not listed, and never says "pass" for something it could not read.

## Task

Review the code of the private repo `/Users/cliang/src/gitrepo/personal/adversary-checks`, `main...slice-2` at `de9aedd`
(use `git -C <repo> diff main...de9aedd` and `git -C <repo> show de9aedd:<path>`). Report BLOCKING / SHOULD / NIT findings,
each with file:line and a concrete failing input, plus a verdict: READY TO MERGE / READY WITH FIXES / NOT READY. Focus:

- Any path that prints, logs or stores a secret value, hardware ID, user name or link target, including tracebacks.
- Any input that gives a wrong `pass`, or a crash where `unknown` or `error` is expected (undecodable output included).
- The host gate: a Mac that is not listed, or a name and ID that do not match, must run nothing beyond the identity check.
- File access: symlinks, FIFOs, foreign owners, size caps, descriptor leaks.
- `README.md` and `CHARTER.md` against what the code does.

The specs in this repo give the intended behaviour. You may copy the repo at that commit into `$TMPDIR` and run the unit
tests there.

## Files

- `docs/plans/adversary-checks-slice-2-host-posture.md`
- `docs/plans/adversary-checks-slice-2-fix-live-findings.md`
- `docs/plans/adversary-checks-slice-2-firewall-pass.md`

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
