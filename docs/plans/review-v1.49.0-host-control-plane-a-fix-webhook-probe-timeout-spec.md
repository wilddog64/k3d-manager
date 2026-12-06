# Blind spec review brief — v1.49.0 bug-fix spec `host-control-plane-a-fix-webhook-probe-timeout`

**Status:** REVIEW BRIEF — 2026-12-06 · reviewer: Neon (blind; low risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "for P0 ... P2 need to address now. P3 can be left for triage" (fix now, which includes the standard spec review; the spec's own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-host-control-plane-a-fix-webhook-probe-timeout.md` (the spec under review); scripts/lib/host_status/probes.py, scripts/lib/host_status/classify.py, scripts/tests/bin/test_host_status.py, scripts/tests/fixtures/host-status/, bin/k3dm-heartbeat (`_webhook`, `_reader_token`), scripts/lib/webhook/smoke.py (`_smoke_test_services`), bin/k3dm-webhook-doctor (`HEALTH_TIMEOUT`), docs/howto/host-status.md, docs/bugs/2026-12-06-host-status-webhook-probe-timeout-below-smoke-timeout.md; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

1. Is every `must_not` red on pre-fix code or on the named mutant, and is each "no effect" item paired with a positive control?
2. Is 15 s the right bound given the server's parallel 8 s per-backend probes (note: urllib's timeout does not bound DNS resolution), and does the positive control really prove the timeout still applies?
3. Are Files and Contract readers complete (grep with file:line)? Will any existing test break that the spec says stays green?
4. Can the worker build this from the spec alone (no parent spec access), with no network or live host? What is ambiguous?
5. Any path to a state change, privileged call, or secret reaching output?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise.
