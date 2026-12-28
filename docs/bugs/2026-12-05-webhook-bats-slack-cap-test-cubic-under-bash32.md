# webhook.bats "Slack event over the Slack cap returns 413" never finishes under bash 3.2

**Status:** CLOSED — won't fix (operator, 2026-12-27): still in the code (scripts/tests/lib/webhook.bats:405-409), visible when it happens and harmless; a recurrence that hurts opens it again
**Priority:** P3
**Classified:** P3 by Neon (gemini-4-neon-medium), 2026-12-06
**Triage:** close — operator, 2026-12-27 (was: carry → v1.50.0)
**Branch:** `k3d-manager-v1.50.0`
**Introduced by:** cc88386c (v1.42.0, 2026-10-09, test added with the Slack cap)
**Should have been caught by:** offline test (one bats run under `/bin/bash` 3.2 shows it)
**Introducing change reviewed:** unknown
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

## Recurrence — 2026-12-07 (Claude, m4)

A bash 3.2 `webhook.bats` run during `v149-ask-stale-a` verification stuck at test 24 for 14 minutes. Its test webhook
server kept port 17443 (`_WEBHOOK_PORT`, `scripts/tests/lib/webhook.bats:11`), so the next `git push` pre-push gate ran
`webhook.bats` against a port it could not bind: about 30 HTTP tests failed (no `"status":"queued"`, wrong codes) and
the push was refused. Two more orphans from an earlier session (`v149-fix-ask-readonly` worktree) had sat at test 24 for
about 3h50m each at ~97% CPU. Timing on m4: `${b// /x}` under `/bin/bash` 3.2 takes 0.53 s at 2,000 chars, 3.89 s at
4,000 and 29.4 s at 8,000 (about 7.5× per doubling); bash 5 does 70,000 in 1.8 s. Impact beyond the original report:
one abandoned run blocks every later webhook.bats run on the machine until it is killed. Recovery: kill the stuck
`bats-exec-test` and its `bin/k3dm-webhook` child, then confirm `lsof -nP -iTCP:17443 -sTCP:LISTEN` is empty. Priority
unchanged (P3, test-only), but the fix (build the body with `printf '%70000s' '' | tr ' ' x`) is cheap and could ride
with any v1.49.0 test change if the operator wants it sooner.
