# webhook.bats "Slack event over the Slack cap returns 413" never finishes under bash 3.2

**Status:** OPEN — triaged operator, groom 2026-12-06
**Priority:** P3
**Classified:** P3 by Neon (gemini-4-neon-medium), 2026-12-06
**Triage:** carry → v1.50.0 (test-only batch with dev-hub bash 3.2; operator, groom 2026-12-06)
**Branch:** `k3d-manager-v1.50.0`
**Introduced by:** cc88386c (v1.42.0, 2026-10-09, test added with the Slack cap)
**Should have been caught by:** offline test (one bats run under `/bin/bash` 3.2 shows it)
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-06
**Prior art:** docs/issues/2026-06-01-webhook-bats-mismatch-path-normalization.md (0.755) — read, different root cause (top matches are other webhook.bats failures: kubectl stub, path normalization, Python 3.15 loader, local server, cluster parser; none about bash 3.2). Identifier pass: `over the Slack cap` hits only the test's origin bug and run logs where it passed under bash 5.

## What happened

`scripts/tests/lib/webhook.bats:403-413` builds a 70,000-byte body with `printf '%70000s'` and then
`body="${body// /x}"`. Pattern substitution in macOS `/bin/bash` 3.2.57 grows about cubically with the string length,
so under bash 3.2 the test runs for hours; bash 5 does it in a fraction of a second.

Evidence (m4, 2026-12-05, verifying `v149-webhook-model-neon`):

- The bats run under bash 3.2 stopped in test 24 (`bats-exec-test … Slack_event_over_the_Slack_cap_returns_413`) for
  more than 11 minutes, with no child process. The same hang occurs on the base branch, so the dispatch did not cause it.
- Timing of the substitution alone, outside the suite:

  | length | bash 3.2.57 | bash 5.3.20 |
  |---|---|---|
  | 5,000 | 5.76 s | 0.14 s |
  | 10,000 | 44.02 s | 0.16 s |

  Doubling the length costs about 8×, so 70,000 would take roughly 44 s × 7³ ≈ 4 hours.
- With only this test skipped (scratch copy), `webhook.bats` passed 70/70 under bash 3.2.

Effect: CI runs bash 5 and is unaffected. Local verification under bash 3.2, which `/verify-dispatch` requires, hangs
until killed, and the suite's later results are lost unless the test is skipped.

## Fix options (for triage)

- Build the body without bash substitution: `body="$(head -c 70000 /dev/zero | tr '\0' x)"` or `python3 -c`. The
  assertion is unchanged, and the test stays meaningful under both shells.
- Or send the body from a file with `curl --data-binary @file`.
