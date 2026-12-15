# Review brief — v1.51.0 agent page stays current, spec rev 2 (blind, read-only)

**Status:** READY — 2026-12-15 (Claude)
**Reviewers:** Neon (`gemini-4-neon-medium`) and Fable, each blind. Do not read another review's output, `docs/assets/`, `docs/reviews/` or `memory-bank/`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "yes. next review just go to fable/neo and send intents back to me. this does not need to ask approval" (2026-12-15)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks that the public agent page cannot go stale unnoticed and that nothing reaches the public site the operator did not approve, before anything is built.

## What to review

`docs/plans/v1.51.0-agent-page-stays-current.md` against the code on `k3d-manager-v1.51.0`. Answer:

1. Can one worker build it from the spec alone? Name anything that must be guessed: the line-based reading of the
   `const F={...};` block (`docs/artifacts/agent-line/index.html:123`, `zh-tw.html:166`), how `rules:` entries and
   `loops:` pairs are counted, how a Chinese-only section is matched, the content hash, the stamp patterns.
2. Does approving a content hash and publishing the pages **from the tag** really survive a squash merge? Can any
   sequence publish bytes the operator did not approve (a retag, a tag fetched from a fork, a working-tree edit, a
   `gh-pages` commit made between the check and the push, a rollback)?
3. Do the four fact patterns in section 1 each match exactly once on today's tree, and will the two agent-fact patterns
   match the tiering rows section 2 asks for? Is any page sentence in the table absent from the pages today?
4. Can `check` pass because it could not look (block not found, a section renamed, a tab missing, a source file moved,
   an empty `facts.json`)? Which `must_not` (N1-N5) has no named test that would fail with that check removed?
5. CI: the release check runs on every `pull_request` (all into `main`). Does it break open Dependabot PRs into `main`
   or any existing test that reads `.github/workflows/ci.yml` (`scripts/tests/bin/test_ci_supply_chain.py`,
   `scripts/tests/bin/test_test_shard.py`, `scripts/tests/lib/ci_workflow_no_stage2.bats`,
   `scripts/tests/lib/commit_email_allowlist.bats`)? Is `make test-pytest` still safe on the hub
   (`scripts/lib/webhook/make_targets.py:35`) with the new dependency?
6. The 900 s wait rests on a probe (`cache-control: max-age=600`, a query string still `x-cache: HIT`). Is that enough
   proof, and is the timeout behaviour honest about a push that landed but is not served yet?
7. Are the Contract readers complete (grep `agent-line`, `gh-pages`, `Model tiering`, the footer stamp)? Is any file the
   worker must touch missing from Files?
8. Are the intents of E1 and E2 honest about what each piece of evidence shows? Comment on Open questions Q1 and Q2
   only if a code fact bears on them.

Report only findings that make the spec wrong, unsafe or not buildable, each with file:line and a way to show it.

## Files

- `docs/plans/v1.51.0-agent-page-stays-current.md`
- `docs/artifacts/agent-line/index.html`, `docs/artifacts/agent-line/zh-tw.html`
- `docs/process/verification-and-review.md`, `docs/process/rules.md`
- `scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml`
- `.github/workflows/ci.yml`, `Makefile`, `CHANGELOG.md`
- `origin/gh-pages` (read with `git show` / `git log`)

## Rules

Read-only: no file edits, commits, pushes, Keychain, live clusters or hosts. Network: none, except that you may read the
public page `https://wilddog64.github.io/k3d-manager/` with a plain GET. Never print an environment. One test command
at a time, started with `nice -n 15`.

## Output

A verdict: READY / READY WITH FIXES / NOT READY. Findings as BLOCKING / SHOULD / NIT with file:line evidence and a
concrete fix. Say what you checked and found fine.
