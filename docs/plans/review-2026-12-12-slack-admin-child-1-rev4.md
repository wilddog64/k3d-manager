# Review brief — Slack admin-command fix, child 1 rev 4 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewers:** Fable and Astra (`gpt-6.3-astra`), each blind to the other's review. Do not read anything in `docs/assets/`; the findings tables in the parent and the child are fine to read.
**Approval:** operator 2026-12-12, standing request: "then write specs, review by fable/astra/neon then send me intents"
**Intent approval words:** "then write specs, review by fable/astra/neon then send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that no Slack path can tear down Hostinger or the hub or bring Hostinger up, that an allowed teardown hits only the provider named, and that every attempt is recorded with who sent it.

## What to review

Child 1 only, against the code at `e04a6aac` or later (later commits are documents only). Rev 3 was reviewed and did not pass; the child's findings table says which test covers each point. Check that the important ones are really closed, then try to break it with inputs the spec does not test. Build it in a scratch copy under `$TMPDIR` from the spec text alone. Look hardest at:

- any remaining route from Slack to a Hostinger or hub teardown, or to bringing Hostinger up, including the ArgoCD upgrade;
- an allowed command that can hit another provider through arguments, environment, Make variables or defaults, and a dry run that is not dry;
- the audit line: missing, doubled, saying allowed for a refusal, leaking message text, or blocking a command when it cannot be written;
- the NEW route `/api/v1/slack-refusal`: who can call it, whether it can do anything except write one denied line, forged or flooding entries, and an old webhook that does not know it;
- the shared Worker and Python table: inputs where the two still disagree;
- tests that pass for the wrong reason, and existing tests whose assertions were changed;
- whether child 1 is safe and honest landed alone, before child 2, and while the webhook and Worker are deployed at different times;
- whether the 14 open questions are correct, and which of them the operator really has to answer.

Report only findings that would make the fix wrong, a test unreliable or a guarantee false, and say what you would cut. If what remains is small, say so plainly: READY WITH FIXES is a useful answer.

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
