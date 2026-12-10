# Blind review brief — v1.49.0 lane L235 (codex-dispatch close for finished review runs)

**Status:** REVIEW BRIEF round 1 — 2026-12-07 (spec rev 1) · reviewer: Neon (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "please write specs for 4 P2 bug fixes" / "we should complete Plan 2 instead pushing it to next release so let's get that start" / "get start small idea lane L235, L232 started" (covers writing and blind-reviewing these specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-lane-codex-dispatch-close-review-runs.md` (the spec under review); bin/k3dm-codex-dispatch (abandon, open, status, event writers), bin/k3dm-dispatch-metrics (outcome scoring ~:1071-1100, :1412, coverage), bin/k3dm-vectordb-metrics (:340-360), scripts/etc/grafana/dashboards/grafana-dashboard-agent-dispatch.yaml (Run outcomes, coverage panels), scripts/tests/bin/test_dispatch_metrics.py, docs/ideas.md line 235; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. Is every reader of terminal events (land/abandon) updated to know close, found by grep? Anything that treats an unknown event as still-open or as failed?
2. Does the new reviewed outcome render in every dispatch dashboard panel (fixed label lists, value mappings, layout tests pinning nine labels)?
3. Are the refusals (primary, non-zero exit, resumed, already terminal, dirty tree with --remove) each tested red pre-change?
4. Can a test touch the real ledger under ~/.local/share/k3d-manager?

Also check generally: every file:line citation is accurate at HEAD; every must_not is red on pre-change code or tied to a named non-equivalent mutant; every new test is named; ## Files lists every file the change touches, including existing tests that need edits; contract readers were found by grep.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
