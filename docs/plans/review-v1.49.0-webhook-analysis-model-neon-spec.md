# Blind spec review brief — webhook AI analysis default model (Flash retired) + fallback visibility

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind)
**Repo:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "go with your suggestion, and wait for code fix then verify"
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-webhook-analysis-model-neon.md`; `docs/bugs/2026-12-01-webhook-ai-analysis-defaults-to-withdrawn-flash-model.md`; `scripts/lib/webhook/agent.py`; `scripts/tests/bin/test_webhook_ai_fallback.py`; `docs/guides/ai-analysis-fallback.md`; `bin/k3dm-webhook-setup`; `bin/k3dm-hub-deploy`; `Makefile` (`restart-webhook`) | read only |

## Questions

1. Is dropping the plist-template change justified (restart-webhook reloads, does not re-render)? Is the code default
   really the only writer, and does the change reach the hub on `make hub-deploy`?
2. Do the new tests catch N1-N4 and go red on pre-fix `agent.py`? Any vacuous assertion (stderr capture that cannot
   see the subprocess or module write, a marker that never reaches the code path)?
3. Can the log line leak anything: are the `failures` strings guaranteed free of CLI output (check
   `record_failure` callers, including the `type(exc).__name__` path)?
4. Is the replacement id proof sufficient (m4 agy 1.5.25 list; hub agy 1.5.17 unproven until E2)? Should E2 or the spec
   require an agy upgrade or a hub model-list capture first?
5. Contract readers and the list of existing tests: anything missed?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
