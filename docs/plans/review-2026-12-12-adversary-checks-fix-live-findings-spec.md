# Review brief — adversary-checks slice 2 fix spec, rev 1.1 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`), blind
**Intent approval words:** "please fix specs" (2026-12-12)
**Intent approved:** operator, 2026-12-12
**Spec:** [`adversary-checks-slice-2-fix-live-findings.md`](adversary-checks-slice-2-fix-live-findings.md)

**Intent:** An independent reviewer confirms the three fixes are safe to build: the port check cannot hide a program
that is open to the network, following a linked dotfile cannot be tricked into reading a file outside the home folder,
and recording the tool version never changes a result.

## Task

Review the spec read-only against the private repo `/Users/cliang/src/gitrepo/personal/adversary-checks`, branch `slice-2`
at `f8c41ec` (use `git -C <repo> show f8c41ec:<path>`). Report BLOCKING / SHOULD / NIT findings, each with the spec
section or file:line and a concrete failing input, plus a verdict: READY TO DISPATCH / READY WITH FIXES / NOT READY. Focus:

- `_bind_kind` and the `_listen` loop: any LISTEN row open to the network that ends as ignored or `pass`.
- `_walk_open`, `_follow_open`, `_read_limited`: races, fd leaks, errno differences on macOS, a missing file against a
  dangling link, case-insensitive paths, hard links, a home folder that is itself reached through a link.
- `_repo_commit`: git run only after the gate, absolute path, scrubbed environment; what `git` reads from the repo's
  own configuration; worktree or tarball checkouts.
- Tests 1-16: each implementable with the existing fixtures, red or green on `f8c41ec` as stated, and each mutant caught by
  the test named for it.
- Files and Contract readers complete; fits one worker run.

You may copy the repo at that commit into `$TMPDIR` and run code and the unit tests there.

## Files

- `docs/plans/adversary-checks-slice-2-fix-live-findings.md`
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
