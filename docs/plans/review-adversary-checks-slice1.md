# Blind review brief — adversary-checks harness, slice 1 (repo bootstrap, scope guard, secret-exposure check)

**Status:** review brief, 2026-12-09
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "so can you have fable/neon review the plans and present intents after that"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/adversary-checks-harness-bootstrap.md`: the Goal, What NOT, Delivery and Customer engagements sections
(design context) and **Slice 1** with its Acceptance block (what will be built). Background:
`docs/security/threat-intel/2026-12-09-artex.md` (the attacker this defends against). The slice builds a new private
repository; there is no existing code to check, so review the design, the safety properties and the tests.

## Files

| File | Change |
|---|---|
| `docs/plans/adversary-checks-harness-bootstrap.md` | read only (start here) |
| `docs/security/threat-intel/2026-12-09-artex.md` | read only |

## Questions

1. **Defensive-only guarantee:** the stated goal is defense, never attacking others. Can slice 1 as written be pointed
   at a target we do not own through any path (CLI, env, config, symlink, URL parsing, redirect during clone, a git
   submodule or LFS fetch, gitleaks fetching anything)? Is "allowlist path fixed relative to the package" enough?
2. **Secret handling:** can a secret value leak through gitleaks output, git error text, tracebacks, the temp mirror
   left on disk under `results/`, or the results JSON? Is `--redact` plus a field post-filter sufficient? Should the
   mirror be deleted after the scan?
3. **Tests and Acceptance:** does each `must_not` have a test that would fail if the property broke, and is the named
   mutant a real check? Can the socket guard really detect a listener or an outbound call in Python? Is the fake
   `gitleaks` built from a real capture a sound approach? Anything in E2 (live) unsafe or insufficient?
4. **Gaps:** what is missing for slice 1 to be trustworthy (pinning and verifying the gitleaks binary, clone size or
   time limits, rate limits against GitHub, handling of very large repos, the customer `verification` record format)?
5. **Scope:** right size for one dispatch? Anything to cut or defer?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings, each with severity (blocker / should / nit),
the spec section or Acceptance id, the problem, and a concrete fix. No praise, no restating the spec.
