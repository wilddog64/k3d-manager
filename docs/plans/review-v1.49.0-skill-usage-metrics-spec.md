# Blind spec review brief — skill-usage metrics and missed-skill rate

**Status:** REVIEW BRIEF — 2026-12-05 · reviewers: Neon and Fable (blind, independent)
**Repo:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "go for that" (build the skill-usage dashboard)
**Role:** review — change no files, make no network request, do not read `~/.claude`; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-skill-usage-metrics.md`; `bin/k3dm-dispatch-metrics`; `scripts/etc/launchd/com.k3d-manager.dispatch-metrics.plist.tmpl`; `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-*.yaml`; `scripts/tests/bin/test_dispatch_metrics.py`; `scripts/tests/plugins/agent_dispatch_dashboard.bats`; `docs/ideas.md` | read only |

## Questions

1. Privacy: can any transcript content, argument, path or command reach the payload, cache, or a log line? Are the
   N1 tests and mutants enough?
2. Are the three opportunity rules sound, and is "missed" defined so a real use is never counted as missed (consider
   a skill invoked by the user as a slash command, a skill invoked before compaction in the same file, a land in a
   session where verify-dispatch ran in a subagent)?
3. Pushgateway: the job is a PUT of the whole group — any way the change drops or alters existing dispatch metrics?
   Label cardinality and naming (gauges vs `_total`)?
4. Is the plug-in into `bin/k3dm-dispatch-metrics` the right design versus a separate collector? Contract readers,
   files and tests complete?
5. Acceptance: is every must_not provable red (pre-fix or mutant)? Is E1's real-transcript comparison sound?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Under 700 words.
