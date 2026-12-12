# Review brief — Hermes reachability check runs out of time (fix spec rev 1) (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable and Astra (`gpt-6.3-astra`), each blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-12: "yes, please write the fix spec, review by Fable/Astra then send me intents"
**Intent approval words:** "yes, please write the fix spec, review by Fable/Astra then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that asking all public addresses at once makes Hermes report a full outage as an outage, without miscounting answers or raising false outages.

## What to review

The fix spec in the first file below, against the code. Build it in a scratch copy under `$TMPDIR` and run its tests and mutants under bash 5 and `/bin/bash` 3.2 with stub `curl` and `sleep`. Look hardest at: bash 3.2 behaviour of the process substitution and background jobs; `set -e`; lost or mixed lines; what happens when a job cannot start; flaky tests; whether parallel requests could cause a false outage that one-at-a-time requests did not; whether any other reader or test depends on call order or on `000000`; whether intents are honest. Report only findings that would make the fix wrong, a test unreliable or a guarantee false, and say what you would cut.

## Files

- `docs/bugs/2026-12-12-reachability-probe-outlasts-runner-timeout-reads-unknown.md`
- `bin/public-endpoint-probe`
- `scripts/tests/bin/public_endpoint_probe_hosts.bats`
- `bin/k3dm-hermes`
- `scripts/lib/hermes/sensors.py`
- `Makefile`

## Rules

Read-only: no file edits in the worktree, commits, network calls, Keychain, live clusters or hosts.

## Output

Verdict: READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix; real output of what you ran; say what you checked and found fine.
