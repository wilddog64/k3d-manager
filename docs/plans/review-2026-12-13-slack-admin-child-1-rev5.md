# Review brief — Slack admin-command fix, child 1 rev 5 (blind, read-only, short)

**Status:** READY — 2026-12-13 (Claude)
**Reviewers:** Astra (`gpt-6.3-astra`). Do not read anything in `docs/assets/`; the findings tables in the parent and the child are fine to read.
**Approval:** operator 2026-12-12, standing request: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that no Slack path can tear down Hostinger or the hub or bring Hostinger up, that an allowed teardown hits only the provider named, and that every attempt is recorded with who sent it.

## What to review

Child 1 only, on the checked-out commit. Rev 4 did not pass; the child's table "Rev 5: every review finding" says which test covers each point. Claude has already rebuilt rev 5 from the spec text, compared it with the writer's tree and run its suites (266 policy tests, 84 unittests, 69 Worker tests pass; the same tests fail on the old code). Do not repeat that. Build it once in a scratch copy under `$TMPDIR` and spend the time on inputs and sequences the spec does not test:

- is each rev 4 finding really closed, by the code and not only by its test;
- any remaining route from Slack or the API to a Hostinger or hub teardown, or to bringing Hostinger up;
- an allowed command that can hit another provider through arguments, environment or Make variables;
- a lifecycle attempt with no audit line, two lines, or a line that says allowed for a refusal or the reverse, including the wrapper that writes the line when the API answers;
- the detached kill: marker, retry and repeat;
- the refusal route: anything it can do except write one denied line;
- webhook first, then Worker: is every step of that order safe, and does anything else read what changed.

Keep it short: do not run suites that have nothing to do with these files, and stop when the questions above are answered. Report only findings that would make the fix wrong, a test unreliable or a guarantee false. If what remains is small, say so plainly: READY WITH FIXES is a useful answer.

## Files

- `docs/bugs/2026-12-12-slack-admin-child-1-console-only-teardown-and-audit.md`
- `docs/bugs/2026-12-12-slack-bot-runs-admin-commands-from-any-app-posting-as-operator.md`
- `bin/k3dm-webhook`
- `scripts/lib/webhook/policy.py`
- `scripts/lib/webhook/lifecycle.py`
- `workers/slack-relay/index.js`
- `Makefile`
- `bin/cluster-down`

## Rules

Read-only: no file edits in the worktree, commits, network calls, Slack, Keychain, live clusters or hosts. NEVER run `make down`, `make -n down`, `bin/cluster-down` or any lifecycle command, not even as a dry run. Run the lifecycle tests only with the spec's spawner guard in place, with a scratch `HOME`, and with stub `make`, `ssh`, `kubectl`, `k3d`, `helm` and `security` commands first in `PATH`. Never print an environment. The Mac runs warm: one test command at a time, started with `nice -n 15`.

## Output

Verdict READY / READY WITH FIXES / NOT READY; findings as BLOCKING / SHOULD / NIT with file:line evidence, a concrete failing input and the smallest fix; mark each reproduced or reasoning only; real output of what you ran; what you checked and found fine.
